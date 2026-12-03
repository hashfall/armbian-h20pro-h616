#!/bin/bash
# ---------------------------------------------------------------------------
# setup-home-sd.sh
#
# Usa o cartao SD (ja formatado em ext4, vazio) como /home/<usuario> do
# sistema que roda no eMMC.
#
#   1. confere: root no eMMC, SD com 1 particao ext4 vazia, nada montado;
#   2. zera o espaco antes da particao (setores 16..inicio-1), onde fica o
#      U-Boot antigo: sem isso o BROM boota o SD em vez do eMMC;
#   3. copia /home/<usuario> para o SD (rsync -aHAX, 2 passadas);
#   4. fstab: monta o SD em /home/<usuario> com nofail (sem o SD a caixa
#      boota e usa a copia antiga que continua no eMMC por baixo).
#
# Uso: sudo ./setup-home-sd.sh [usuario]   (padrao: glenda)
# ---------------------------------------------------------------------------
set -Eeuo pipefail

USER_NAME=${1:-glenda}
SD=/dev/mmcblk0
PART=/dev/mmcblk0p1
HOME_DIR=/home/$USER_NAME
STAGE=/run/home-sd
LABEL=home-$USER_NAME

die() {
	echo "ERRO: $*" >&2
	exit 1
}
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
trap 'mountpoint -q "$STAGE" && umount "$STAGE"' EXIT

[[ $EUID -eq 0 ]] || die "Rode como root."
id "$USER_NAME" >/dev/null || die "Usuario $USER_NAME nao existe."
[[ -d "$HOME_DIR" ]] || die "$HOME_DIR nao existe."

ROOT_SRC=$(findmnt -no SOURCE /)
[[ "$ROOT_SRC" == /dev/mmcblk2p* ]] || die "Root nao esta no eMMC ($ROOT_SRC)."
[[ "$(cat /sys/block/mmcblk0/device/type)" == "SD" ]] || die "mmcblk0 nao e SD."
if grep -q "^$SD" /proc/mounts; then
	die "O SD esta montado."
fi
if findmnt -n "$HOME_DIR" >/dev/null; then
	die "$HOME_DIR ja e um ponto de montagem."
fi

mapfile -t PARTS < <(lsblk -ln -o NAME "$SD" | tail -n +2)
[[ ${#PARTS[@]} -eq 1 && "${PARTS[0]}" == mmcblk0p1 ]] || die "Esperava so mmcblk0p1 no SD."
[[ "$(blkid -s TYPE -o value "$PART")" == "ext4" ]] || die "$PART nao e ext4."
UUID=$(blkid -s UUID -o value "$PART")
START=$(cat /sys/class/block/mmcblk0p1/start)
((START >= 2048)) || die "Particao comeca em $START (esperava >= 2048)."

mkdir -p "$STAGE"
mount "$PART" "$STAGE"
EXTRA=$(find "$STAGE" -mindepth 1 -maxdepth 1 ! -name lost+found | head -n1)
[[ -z "$EXTRA" ]] || die "O SD nao esta vazio ($EXTRA)."

# ---------------------------------------------------------------------------
# U-Boot antigo no espaco antes da particao
# ---------------------------------------------------------------------------
if dd if="$SD" bs=1k skip=8 count=1 status=none | grep -aq 'eGON.BT0'; then
	log "Zerando o U-Boot antigo do SD (setores 16..$((START - 1)))..."
	dd if=/dev/zero of="$SD" bs=512 seek=16 count=$((START - 16)) conv=fsync,notrunc status=none
fi
if dd if="$SD" bs=1k skip=8 count=1 status=none | grep -aq 'eGON.BT0'; then
	die "Assinatura de boot ainda presente no SD."
fi
[[ "$(blkid -s UUID -o value "$PART")" == "$UUID" ]] || die "Particao alterada (nao deveria)."

# ---------------------------------------------------------------------------
# Copia do home
# ---------------------------------------------------------------------------
e2label "$PART" "$LABEL"
chown "$USER_NAME:$USER_NAME" "$STAGE"
chmod --reference="$HOME_DIR" "$STAGE"
log "Copiando $HOME_DIR para o SD..."
rsync -aHAX --numeric-ids "$HOME_DIR"/ "$STAGE"/
log "Segunda passada..."
rsync -aHAX --numeric-ids --delete --exclude=/lost+found "$HOME_DIR"/ "$STAGE"/
sync
umount "$STAGE"

# ---------------------------------------------------------------------------
# fstab
# ---------------------------------------------------------------------------
cp -a /etc/fstab "/etc/fstab.antes-home-sd"
sed -i "\|[[:space:]]$HOME_DIR[[:space:]]|d" /etc/fstab
printf 'UUID=%s\t%s\text4\tdefaults,noatime,commit=120,nofail,x-systemd.device-timeout=10s,x-systemd.before=systemd-user-sessions.service\t0\t2\n' \
	"$UUID" "$HOME_DIR" >>/etc/fstab
systemctl daemon-reload
mount "$HOME_DIR"

findmnt "$HOME_DIR"
df -h "$HOME_DIR" | tail -n1
sudo -u "$USER_NAME" sh -c "touch '$HOME_DIR/.home-sd-ok' && rm '$HOME_DIR/.home-sd-ok'" ||
	die "$USER_NAME nao consegue escrever no home novo."
log "OK: $HOME_DIR agora e o SD (UUID $UUID). Copia antiga continua no eMMC por baixo."
