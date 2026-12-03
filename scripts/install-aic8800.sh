#!/bin/bash
# ---------------------------------------------------------------------------
# install-aic8800.sh
#
# Instala o Wi-Fi/BT interno da H20 Pro: o chip e um AICSemi AIC8800D80
# (SDIO vendor 0xc8a1, func1 0x0082, func2 0x0182) e NAO um UWE5622.
#
#   - modulos aic8800_bsp/aic8800_fdrv/aic8800_btlpm em updates/aic8800;
#   - firmware em /lib/firmware/aic8800_fw/SDIO;
#   - carrega aic8800_fdrv no boot e bloqueia os drivers Unisoc (uwe5622);
#   - DTB separado com mmc1 a 50 MHz, escolhido por fdtfile no armbianEnv.txt
#     (o DTB original fica intacto; sem o arquivo novo o boot.cmd cai no padrao).
#
# Uso:
#   na caixa:            sudo ./install-aic8800.sh <dir-com-ko-e-firmware>
#   rootfs montado (PC): sudo ROOT=/mnt/h20sd ./install-aic8800.sh <dir>
# O <dir> deve ter: aic8800_bsp.ko aic8800_fdrv.ko aic8800_btlpm.ko,
# fw/ (conteudo de src/SDIO/driver_fw/fw) e sun50i-h313-x96q-lpddr3-aic8800.dtb.
# ---------------------------------------------------------------------------
set -Eeuo pipefail

ROOT=${ROOT:-/}
ROOT=${ROOT%/}
KVER=${KVER:-6.18.65-current-sunxi64}
DTB_NAME=sun50i-h313-x96q-lpddr3-aic8800.dtb
SRC=${1:?uso: $0 <dir-com-ko-firmware-dtb>}

die() {
	echo "ERRO: $*" >&2
	exit 1
}

[[ $EUID -eq 0 ]] || die "Rode como root."
[[ -d "$ROOT/lib/modules/$KVER" ]] || die "Kernel $KVER nao existe em $ROOT/lib/modules."
for f in aic8800_bsp.ko aic8800_fdrv.ko aic8800_btlpm.ko "$DTB_NAME"; do
	[[ -f "$SRC/$f" ]] || die "Falta $SRC/$f"
done
[[ -d "$SRC/fw/aic8800D80" ]] || die "Falta $SRC/fw/aic8800D80"
ENV="$ROOT/boot/armbianEnv.txt"
[[ -f "$ENV" ]] || die "Falta $ENV"
DTB_DIR="$ROOT/boot/dtb-$KVER/allwinner"
[[ -d "$DTB_DIR" ]] || die "Falta $DTB_DIR"

echo "Instalando em ${ROOT:-/} (kernel $KVER)"

install -d "$ROOT/lib/modules/$KVER/updates/aic8800"
install -m 644 "$SRC"/aic8800_{bsp,fdrv,btlpm}.ko "$ROOT/lib/modules/$KVER/updates/aic8800/"

install -d "$ROOT/lib/firmware/aic8800_fw/SDIO"
cp -a "$SRC/fw/." "$ROOT/lib/firmware/aic8800_fw/SDIO/"

cat >"$ROOT/etc/modules-load.d/aic8800.conf" <<'EOF'
# Wi-Fi interno da H20 Pro: AICSemi AIC8800D80 (SDIO 0xc8a1:0x0082)
aic8800_fdrv
EOF

cat >"$ROOT/etc/modprobe.d/aic8800.conf" <<'EOF'
# O chip interno e AIC8800D80, nao UWE5622: os drivers Unisoc nunca devem
# pegar o cartao SDIO (o sdiohal tem tabela coringa).
blacklist uwe5622_bsp_sdio
blacklist sprdwl_ng
blacklist sprdbt_tty
install uwe5622_bsp_sdio /bin/false
install sprdwl_ng /bin/false
EOF

# O eFuse do chip nao tem MAC: sem isto o driver sorteia um a cada boot.
# Usa o mesmo endereco do DT (wifi@1/local-mac-address) e fixa o nome wlan0.
install -d "$ROOT/etc/systemd/network"
cat >"$ROOT/etc/systemd/network/10-wlan-aic8800.link" <<'EOF'
[Match]
Driver=aicwf_sdio

[Link]
Name=wlan0
MACAddressPolicy=none
MACAddress=12:00:11:55:0a:1a
EOF

# Bluetooth: o aic8800_bsp carrega o patch de BT pelo SDIO junto com o Wi-Fi e
# deixa o BT na UART1 (/dev/ttyS1, PG6-PG9) a 1,5 Mbaud, H4, RTS/CTS.
cat >"$ROOT/etc/systemd/system/aic8800-bluetooth.service" <<'EOF'
[Unit]
Description=Bluetooth AIC8800D80 (UART1, H4 1,5 Mbaud)
Before=bluetooth.service
After=systemd-modules-load.service

[Service]
Type=simple
ExecStartPre=/sbin/modprobe hci_uart
ExecStartPre=/usr/bin/timeout 60 /bin/sh -c 'until [ -e /sys/class/net/wlan0 ]; do sleep 1; done'
ExecStartPre=/bin/stty -F /dev/ttyS1 1500000 crtscts raw -echo
ExecStart=/usr/bin/btattach -B /dev/ttyS1 -P h4 -S 1500000
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
install -d "$ROOT/etc/systemd/system/multi-user.target.wants"
ln -sfn /etc/systemd/system/aic8800-bluetooth.service \
	"$ROOT/etc/systemd/system/multi-user.target.wants/aic8800-bluetooth.service"

# Servicos antigos do UWE5622 (chip errado): mascarados.
for u in aw859a-wifi.service aw859a-bluetooth.service; do
	if [[ ! -e "$ROOT/etc/systemd/system/$u" || -L "$ROOT/etc/systemd/system/$u" ]]; then
		ln -sfn /dev/null "$ROOT/etc/systemd/system/$u"
	fi
done

if [[ -f "$SRC/wifi-connect" ]]; then
	install -D -m 755 "$SRC/wifi-connect" "$ROOT/usr/local/sbin/wifi-connect"
fi

install -m 644 "$SRC/$DTB_NAME" "$DTB_DIR/$DTB_NAME"

if grep -q '^fdtfile=' "$ENV"; then
	sed -i "s|^fdtfile=.*|fdtfile=allwinner/$DTB_NAME|" "$ENV"
else
	echo "fdtfile=allwinner/$DTB_NAME" >>"$ENV"
fi

depmod -b "${ROOT:-/}" "$KVER"

echo "OK:"
grep '^fdtfile=' "$ENV"
ls -la "$ROOT/lib/modules/$KVER/updates/aic8800/" "$DTB_DIR/$DTB_NAME"
