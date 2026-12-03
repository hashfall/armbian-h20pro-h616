#!/bin/bash
# ---------------------------------------------------------------------------
# install-update-guard.sh
#
# Protege o sistema da H20 Pro (eMMC) contra updates do Armbian que desfariam
# o nosso trabalho (kernel com patches, DTBs do Ethernet/Wi-Fi, U-Boot que
# funciona, boot.cmd, driver AIC8800).
#
#   1. pin APT (prioridade -1) para kernel/dtb/headers/u-boot/bsp-cli
#      (+ apt-mark hold): o apt nao tem candidato nem pedindo explicitamente;
#   2. hook DPkg::Pre-Install-Pkgs que recusa instalar esses pacotes por
#      qualquer caminho do apt (inclusive armbian-config). Liberar so de
#      proposito: H20PRO_UNFREEZE=1 apt ...;
#   3. h20pro-selfcheck.service: confere tudo a cada boot e avisa no login;
#   4. snapshot de recuperacao (/boot, modulos, /etc, firmware, U-Boot do
#      eMMC) no SD + h20pro-restore.
#
# Uso (na caixa): sudo ./install-update-guard.sh
# Reexecutar depois de qualquer mudanca deliberada atualiza o "estado bom".
# ---------------------------------------------------------------------------
set -Eeuo pipefail

die() {
	echo "ERRO: $*" >&2
	exit 1
}
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }

[[ $EUID -eq 0 ]] || die "Rode como root."
[[ "$(findmnt -no SOURCE /)" == /dev/mmcblk2p1 ]] || die "Root nao e o eMMC."

KVER=$(uname -r)
EMMC=/dev/mmcblk2
FROZEN_RE='^(linux-image-|linux-dtb-|linux-headers-|linux-u-boot-|armbian-bsp-cli-)'
CONF_DIR=/etc/h20pro
BACKUP_DIR=/home/glenda/.h20pro-backup

mapfile -t FROZEN < <(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' |
	awk '$1 ~ /^[hi]i/ {print $2}' | grep -E "$FROZEN_RE")
((${#FROZEN[@]} > 0)) || die "Nenhum pacote de kernel/u-boot/bsp encontrado."
log "Pacotes congelados: ${FROZEN[*]}"

# ---------------------------------------------------------------------------
# 1. pin + hold
# ---------------------------------------------------------------------------
cat >/etc/apt/preferences.d/90-h20pro-freeze <<'EOF'
# H20 Pro: kernel/DTB/U-Boot/BSP sao builds proprios com patches (HDMI,
# Ethernet AC300, Wi-Fi AIC8800). Nenhuma versao do repositorio pode entrar.
# Para atualizar de proposito: ver docs/logs/2026-12-01-update-guard.md.
Package: linux-image-* linux-dtb-* linux-headers-* linux-u-boot-* armbian-bsp-cli-*
Pin: version *
Pin-Priority: -1
EOF
apt-mark hold "${FROZEN[@]}" >/dev/null

# ---------------------------------------------------------------------------
# 2. hook do dpkg
# ---------------------------------------------------------------------------
cat >/usr/local/sbin/h20pro-apt-guard <<'EOF'
#!/bin/sh
# DPkg::Pre-Install-Pkgs: recebe no stdin os .deb que o apt vai instalar.
# Recusa kernel/dtb/headers/u-boot/bsp-cli. Liberar: H20PRO_UNFREEZE=1
[ "${H20PRO_UNFREEZE:-0}" = 1 ] && exit 0
blocked=""
while read -r deb; do
	pkg=$(basename "$deb")
	pkg=${pkg%%_*}
	case "$pkg" in
	linux-image-* | linux-dtb-* | linux-headers-* | linux-u-boot-* | armbian-bsp-cli-*)
		blocked="$blocked $pkg" ;;
	esac
done
if [ -n "$blocked" ]; then
	echo "h20pro-apt-guard: BLOQUEADO:$blocked" >&2
	echo "  Esses pacotes desfazem o kernel/DTB/U-Boot da H20 Pro." >&2
	echo "  Atualizacao deliberada: H20PRO_UNFREEZE=1 apt ... (ver docs)." >&2
	exit 1
fi
exit 0
EOF
chmod 755 /usr/local/sbin/h20pro-apt-guard
cat >/etc/apt/apt.conf.d/05-h20pro-guard <<'EOF'
DPkg::Pre-Install-Pkgs {"/usr/local/sbin/h20pro-apt-guard";};
EOF

# ---------------------------------------------------------------------------
# 3. estado esperado + autoverificacao
# ---------------------------------------------------------------------------
install -d -m 755 "$CONF_DIR"
FDTFILE=$(sed -n 's|^fdtfile=allwinner/||p' /boot/armbianEnv.txt)
[[ -n "$FDTFILE" ]] || die "fdtfile ausente no armbianEnv.txt."
{
	echo "# Estado bom da H20 Pro, gerado em $(date -u '+%F %T UTC') por install-update-guard.sh"
	echo "KVER=$KVER"
	echo "FDTFILE=$FDTFILE"
	echo "SHA_UBOOT=$(dd if=$EMMC bs=1k skip=8 count=4088 status=none | sha256sum | cut -d' ' -f1)"
	echo "SHA_BOOTCMD=$(sha256sum /boot/boot.cmd | cut -d' ' -f1)"
	echo "SHA_BOOTSCR=$(sha256sum /boot/boot.scr | cut -d' ' -f1)"
	echo "SHA_DTB_AIC=$(sha256sum "/boot/dtb/allwinner/$FDTFILE" | cut -d' ' -f1)"
	echo "SHA_DTB_BASE=$(sha256sum /boot/dtb/allwinner/sun50i-h313-x96q-lpddr3.dtb | cut -d' ' -f1)"
	echo "SHA_IMAGE=$(sha256sum "/boot/vmlinuz-$KVER" | cut -d' ' -f1)"
	echo "SHA_AIC_FDRV=$(sha256sum "/lib/modules/$KVER/updates/aic8800/aic8800_fdrv.ko" | cut -d' ' -f1)"
	echo "PKGS=\"$(dpkg-query -W -f='${Package}=${Version} ' "${FROZEN[@]}")\""
} >"$CONF_DIR/expected.conf"

cat >/usr/local/sbin/h20pro-selfcheck <<'EOF'
#!/bin/bash
# Confere se o sistema da H20 Pro continua como deixamos.
# Saida: /run/h20pro-selfcheck.txt; rc 1 se algo falhou.
set -u
. /etc/h20pro/expected.conf
OUT=/run/h20pro-selfcheck.txt
FAIL=0
ok() { echo "OK     $*"; }
bad() { echo "FALHA  $*"; FAIL=1; }
warn() { echo "AVISO  $*"; }
chk() { [[ "$2" == "$3" ]] && ok "$1" || bad "$1 (esperado ${3:0:16}, achado ${2:0:16})"; }
sha() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }
{
echo "h20pro-selfcheck $(date '+%F %T')"
[[ "$(findmnt -no SOURCE /)" == /dev/mmcblk2p1 ]] && ok "root no eMMC" || bad "root nao e o eMMC"
chk "kernel" "$(uname -r)" "$KVER"
chk "U-Boot do eMMC" "$(dd if=/dev/mmcblk2 bs=1k skip=8 count=4088 status=none | sha256sum | cut -d' ' -f1)" "$SHA_UBOOT"
chk "boot.cmd" "$(sha /boot/boot.cmd)" "$SHA_BOOTCMD"
chk "boot.scr" "$(sha /boot/boot.scr)" "$SHA_BOOTSCR"
grep -q "^fdtfile=allwinner/$FDTFILE$" /boot/armbianEnv.txt && ok "armbianEnv fdtfile" || bad "fdtfile mudou no armbianEnv.txt"
chk "DTB Wi-Fi ($FDTFILE)" "$(sha "/boot/dtb/allwinner/$FDTFILE")" "$SHA_DTB_AIC"
chk "DTB base" "$(sha /boot/dtb/allwinner/sun50i-h313-x96q-lpddr3.dtb)" "$SHA_DTB_BASE"
chk "Image" "$(sha "/boot/vmlinuz-$KVER")" "$SHA_IMAGE"
chk "aic8800_fdrv.ko" "$(sha "/lib/modules/$KVER/updates/aic8800/aic8800_fdrv.ko")" "$SHA_AIC_FDRV"
names=""
for p in $PKGS; do names="$names ${p%%=*}"; done
# shellcheck disable=SC2086
chk "pacotes congelados" "$(dpkg-query -W -f='${Package}=${Version} ' $names 2>/dev/null)" "$PKGS"
[[ -f /etc/apt/preferences.d/90-h20pro-freeze && -f /etc/apt/apt.conf.d/05-h20pro-guard ]] && ok "pin + hook do apt" || bad "pin/hook do apt ausente"
[[ "$(od -An -tx1 /proc/device-tree/soc/mmc@4021000/max-frequency | tr -d ' \n')" == 02faf080 ]] && ok "DT em uso: mmc1 50 MHz" || bad "DT em uso nao e o do Wi-Fi (mmc1 != 50 MHz)"
[[ -d /proc/device-tree/soc/ethernet@5030000 ]] && ok "DT em uso: emac1" || bad "DT em uso sem emac1"
for i in $(seq 1 30); do [[ -e /sys/class/net/wlan0 ]] && break; sleep 1; done
lsmod | grep -q '^aic8800_fdrv' && ok "driver aic8800" || bad "driver aic8800 nao carregou"
[[ -e /sys/class/net/wlan0 ]] && ok "wlan0" || bad "wlan0 ausente"
[[ "$(findmnt -no SOURCE /home/glenda)" == /dev/mmcblk0p1 ]] && ok "/home/glenda no SD" || warn "/home/glenda NAO esta no SD (usando a copia do eMMC)"
} >"$OUT" 2>&1
grep -q '^FALHA' "$OUT" && FAIL=1
cat "$OUT"
exit $FAIL
EOF
chmod 755 /usr/local/sbin/h20pro-selfcheck

cat >/etc/systemd/system/h20pro-selfcheck.service <<'EOF'
[Unit]
Description=H20 Pro: confere kernel/DTB/U-Boot/Wi-Fi depois de updates
After=multi-user.target aic8800-bluetooth.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/h20pro-selfcheck
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
ln -sfn /etc/systemd/system/h20pro-selfcheck.service \
	/etc/systemd/system/multi-user.target.wants/h20pro-selfcheck.service

cat >/etc/update-motd.d/99-h20pro-selfcheck <<'EOF'
#!/bin/sh
f=/run/h20pro-selfcheck.txt
[ -r "$f" ] || exit 0
if grep -q '^FALHA' "$f"; then
	echo
	echo "*** H20 Pro: ALGO MUDOU (update?) — veja $f ***"
	grep '^FALHA' "$f"
	echo "    Recuperacao: sudo h20pro-restore --listar"
	echo
fi
EOF
chmod 755 /etc/update-motd.d/99-h20pro-selfcheck

# ---------------------------------------------------------------------------
# 4. snapshot de recuperacao no SD
# ---------------------------------------------------------------------------
if [[ "$(findmnt -no SOURCE /home/glenda)" == /dev/mmcblk0p1 ]]; then
	SNAP=$BACKUP_DIR/$(date '+%Y%m%d-%H%M%S')
	install -d -m 700 -o root -g root "$BACKUP_DIR" "$SNAP"
	log "Snapshot em $SNAP ..."
	dd if=$EMMC of="$SNAP/emmc-0-4MiB.bin" bs=1M count=4 status=none
	tar --numeric-owner -cpf "$SNAP/sistema.tar" /boot "/lib/modules/$KVER" /etc /lib/firmware/aic8800_fw \
		/usr/local/sbin /usr/local/bin 2>/dev/null || true
	dpkg-query -W -f='${Package}\t${Version}\n' >"$SNAP/pacotes.txt"
	cp "$CONF_DIR/expected.conf" "$SNAP/"
	(cd "$SNAP" && sha256sum emmc-0-4MiB.bin sistema.tar >SHA256SUMS)
	ln -sfn "$SNAP" "$BACKUP_DIR/ultimo"
	du -sh "$SNAP"
else
	log "AVISO: /home/glenda nao esta no SD; snapshot nao criado."
fi

cat >/usr/local/sbin/h20pro-restore <<'EOF'
#!/bin/bash
# Restaura o estado bom da H20 Pro a partir do snapshot no SD.
#   h20pro-restore --listar            mostra snapshots e o selfcheck
#   h20pro-restore --boot [snap]       restaura /boot, modulos, firmware AIC
#   h20pro-restore --uboot [snap]      regrava o U-Boot (8 KiB..4 MiB) no eMMC
set -Eeuo pipefail
B=/home/glenda/.h20pro-backup
cmd=${1:---listar}
S=${2:-$B/ultimo}
[[ $EUID -eq 0 ]] || { echo "Rode como root." >&2; exit 1; }
case "$cmd" in
--listar)
	ls -la "$B"; cat /run/h20pro-selfcheck.txt 2>/dev/null ;;
--boot)
	(cd "$S" && sha256sum -c SHA256SUMS)
	tar --numeric-owner -xpf "$S/sistema.tar" -C / boot lib/modules lib/firmware/aic8800_fw
	depmod -a "$(sed -n 's/^KVER=//p' "$S/expected.conf")"
	sync; echo "Restaurado /boot + modulos + firmware. Reinicie." ;;
--uboot)
	(cd "$S" && sha256sum -c SHA256SUMS)
	dd if="$S/emmc-0-4MiB.bin" of=/dev/mmcblk2 bs=1k skip=8 seek=8 count=4088 conv=fsync,notrunc status=none
	sync; echo "U-Boot restaurado no eMMC." ;;
*)
	echo "uso: $0 --listar | --boot [snap] | --uboot [snap]" >&2; exit 2 ;;
esac
EOF
chmod 755 /usr/local/sbin/h20pro-restore

systemctl daemon-reload
log "Testando o selfcheck..."
/usr/local/sbin/h20pro-selfcheck || true
log "Pronto."
