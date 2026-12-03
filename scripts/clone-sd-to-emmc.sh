#!/bin/bash
# ---------------------------------------------------------------------------
# clone-sd-to-emmc.sh
#
# Clona o Armbian que esta rodando no cartao SD para o eMMC, sem alterar o SD.
#
#   1. confere que o root e o SD (/dev/mmcblk0p1) e que o alvo e o eMMC;
#   2. copia o bootloader do SD (8 KiB .. 4 MiB) para o eMMC, byte a byte;
#   3. mantem a particao unica do eMMC (4 MiB .. fim) e troca o disk-id;
#   4. recria o ext4 do eMMC com as mesmas features do SD e UUID NOVO
#      (o SD continua com f89ac43f-...; sem colisao de UUID/PARTUUID);
#   5. copia o rootfs com rsync a partir de um bind mount somente leitura do /;
#   6. aponta fstab/armbianEnv.txt do eMMC para o UUID novo e confere tudo.
#
# O SD so e LIDO (o bind mount de origem e remontado read-only). Arquivos de
# trabalho e log ficam em /run/emmc-clone (tmpfs).
#
# Uso (na caixa, como root):  ./clone-sd-to-emmc.sh --sim-apagar-emmc
# ---------------------------------------------------------------------------
set -Eeuo pipefail

SD_DISK=/dev/mmcblk0
SD_PART=/dev/mmcblk0p1
EMMC=/dev/mmcblk2
EMMC_PART=/dev/mmcblk2p1
SD_UUID=f89ac43f-4b93-42f6-8aa3-cc6c777022c1
WORK=/run/emmc-clone
SRC=$WORK/src
DST=$WORK/dst
LOG=$WORK/clone.log
EXT4_FEATURES=none,has_journal,ext_attr,resize_inode,dir_index,orphan_file,filetype,extent,64bit,flex_bg,metadata_csum_seed,sparse_super,large_file,huge_file,dir_nlink,extra_isize,metadata_csum

mkdir -p "$WORK"
exec > >(tee -a "$LOG") 2>&1

log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
die() {
	log "ERRO: $*"
	exit 1
}
cleanup() {
	set +e
	mountpoint -q "$DST" && umount "$DST"
	mountpoint -q "$SRC" && umount "$SRC"
}
trap cleanup EXIT
trap 'log "FALHOU (rc=$?) na linha $LINENO: $BASH_COMMAND"' ERR

[[ "${1:-}" == "--sim-apagar-emmc" ]] ||
	die "Isto APAGA o eMMC. Rode com --sim-apagar-emmc para confirmar."
[[ $EUID -eq 0 ]] || die "Rode como root."

log "=== Clone SD -> eMMC ==="

# ---------------------------------------------------------------------------
# Checagens de seguranca
# ---------------------------------------------------------------------------
[[ "$(findmnt -no SOURCE /)" == "$SD_PART" ]] || die "O root nao e $SD_PART."
[[ "$(cat /sys/block/mmcblk0/device/type)" == "SD" ]] || die "mmcblk0 nao e SD."
[[ "$(cat /sys/block/mmcblk2/device/type)" == "MMC" ]] || die "mmcblk2 nao e eMMC."
[[ "$(cat /sys/block/mmcblk2/removable)" == "0" ]] || die "mmcblk2 e removivel."
if grep -q '^/dev/mmcblk2' /proc/mounts; then
	die "Ha particao do eMMC montada."
fi
EMMC_SIZE=$(blockdev --getsize64 "$EMMC")
EMMC_SECTORS=$((EMMC_SIZE / 512))
log "eMMC: $EMMC ($((EMMC_SIZE / 1024 / 1024)) MiB, $EMMC_SECTORS setores)"
((EMMC_SIZE > 4 * 1024 * 1024 * 1024)) || die "eMMC pequeno demais."

USED=$(df -B1 --output=used / | tail -n1 | tr -d ' ')
log "Usado no SD: $((USED / 1024 / 1024)) MiB"

for s in docker containerd nix-daemon; do
	if systemctl is-active -q "$s" 2>/dev/null; then
		log "Parando $s durante a copia"
		systemctl stop "$s" || true
	fi
done

# ---------------------------------------------------------------------------
# Bootloader: 8 KiB .. 4 MiB, identico ao SD
# ---------------------------------------------------------------------------
log "Copiando o bootloader do SD (8 KiB .. 4 MiB) para o eMMC..."
dd if="$SD_DISK" of="$EMMC" bs=1k skip=8 seek=8 count=4088 conv=fsync,notrunc status=none
SD_BL=$(dd if="$SD_DISK" bs=1k skip=8 count=4088 status=none | sha256sum | cut -d' ' -f1)
EM_BL=$(dd if="$EMMC" bs=1k skip=8 count=4088 status=none | sha256sum | cut -d' ' -f1)
[[ "$SD_BL" == "$EM_BL" ]] || die "Bootloader do eMMC difere do SD."
log "Bootloader conferido: $SD_BL"

# ---------------------------------------------------------------------------
# Tabela de particoes: 1 particao 4 MiB .. fim, disk-id novo
# ---------------------------------------------------------------------------
SD_ID=$(sfdisk --disk-id "$SD_DISK")
NEW_ID=$SD_ID
while [[ "$NEW_ID" == "$SD_ID" ]]; do
	NEW_ID=0x$(od -An -N4 -tx4 /dev/urandom | tr -d ' ')
done
log "Recriando a tabela do eMMC (disk-id $NEW_ID; SD = $SD_ID)..."
sfdisk --wipe never --wipe-partitions always --no-reread -q "$EMMC" <<EOF
label: dos
label-id: $NEW_ID
unit: sectors

start=8192, size=$((EMMC_SECTORS - 8192)), type=83
EOF
blockdev --rereadpt "$EMMC"
udevadm settle || true
[[ -b "$EMMC_PART" ]] || die "$EMMC_PART nao apareceu."
EM_BL2=$(dd if="$EMMC" bs=1k skip=8 count=4088 status=none | sha256sum | cut -d' ' -f1)
[[ "$EM_BL2" == "$SD_BL" ]] || die "A tabela de particoes alterou o bootloader."

# ---------------------------------------------------------------------------
# ext4 novo, mesmas features do SD, UUID novo
# ---------------------------------------------------------------------------
NEW_UUID=$(cat /proc/sys/kernel/random/uuid)
[[ "$NEW_UUID" != "$SD_UUID" ]] || die "UUID repetido."
log "Criando ext4 no eMMC (UUID $NEW_UUID)..."
mkfs.ext4 -F -q -L armbi_root -U "$NEW_UUID" -b 4096 -I 256 -m 1 \
	-O "$EXT4_FEATURES" -E nodiscard "$EMMC_PART"

# ---------------------------------------------------------------------------
# Copia do rootfs
# ---------------------------------------------------------------------------
mkdir -p "$SRC" "$DST"
mount --bind / "$SRC"
mount -o remount,bind,ro "$SRC"
mount "$EMMC_PART" "$DST"

AVAIL=$(df -B1 --output=avail "$DST" | tail -n1 | tr -d ' ')
log "Livre no eMMC: $((AVAIL / 1024 / 1024)) MiB"
((AVAIL > USED + 256 * 1024 * 1024)) || die "Nao cabe no eMMC."

RSYNC_OPTS=(-aHAXx --numeric-ids
	--exclude=/dev/* --exclude=/proc/* --exclude=/sys/* --exclude=/run/*
	--exclude=/tmp/* --exclude=/lost+found)

# rc 24 = arquivo sumiu durante a copia (normal com o sistema rodando)
run_rsync() {
	local rc=0
	rsync "${RSYNC_OPTS[@]}" "$@" "$SRC"/ "$DST"/ || rc=$?
	((rc == 0 || rc == 24)) || die "rsync falhou (rc=$rc)."
}
log "Copiando o rootfs (passo 1)..."
run_rsync --info=stats2
log "Copiando o rootfs (passo 2, alteracoes recentes)..."
run_rsync --delete --info=stats1

# ---------------------------------------------------------------------------
# Ajustes do eMMC (UUID novo)
# ---------------------------------------------------------------------------
log "Apontando fstab e armbianEnv.txt do eMMC para o UUID novo..."
sed -i "s/$SD_UUID/$NEW_UUID/g" "$DST/etc/fstab" "$DST/boot/armbianEnv.txt"
grep -q "^UUID=$NEW_UUID[[:space:]]\+/[[:space:]]" "$DST/etc/fstab" || die "fstab do eMMC sem o UUID novo."
grep -q "^rootdev=UUID=$NEW_UUID$" "$DST/boot/armbianEnv.txt" || die "armbianEnv.txt do eMMC sem o UUID novo."
if grep -q "$SD_UUID" "$DST/etc/fstab" "$DST/boot/armbianEnv.txt"; then
	die "Ainda ha UUID do SD no eMMC."
fi
grep -q "$SD_UUID" /etc/fstab /boot/armbianEnv.txt || die "O SD perdeu o UUID dele (nao deveria)."

cat >"$DST/etc/h20pro-clone-info" <<EOF
Clone do SD para o eMMC
data: $(date -u '+%F %T UTC')
origem: $SD_PART (UUID $SD_UUID, disk-id $SD_ID)
destino: $EMMC_PART (UUID $NEW_UUID, disk-id $NEW_ID)
EOF

# ---------------------------------------------------------------------------
# Conferencia
# ---------------------------------------------------------------------------
log "Conferindo arquivos de boot..."
for f in boot/boot.scr boot/Image boot/uInitrd boot/dtb/allwinner/sun50i-h313-x96q-lpddr3.dtb; do
	a=$(sha256sum "$SRC/$f" | cut -d' ' -f1)
	b=$(sha256sum "$DST/$f" | cut -d' ' -f1)
	[[ "$a" == "$b" ]] || die "$f difere entre SD e eMMC."
	log "  ok $f ${a:0:16}"
done

log "Diferencas restantes SD x eMMC (esperado: fstab, armbianEnv, clone-info, arquivos vivos):"
rsync "${RSYNC_OPTS[@]}" -n --delete --out-format='  %i %n' "$SRC"/ "$DST"/ 2>&1 | head -n 60 || true

df -h "$DST" | tail -n1
sync
umount "$DST"
umount "$SRC"

log "fsck do eMMC (somente leitura)..."
e2fsck -fn "$EMMC_PART"

blkid "$SD_PART" "$EMMC_PART"
sfdisk -d "$EMMC"
log "=== CLONE CONCLUIDO ==="
log "Para bootar pelo eMMC: desligue, remova o SD e ligue (o BROM prefere o SD)."
trap - ERR
