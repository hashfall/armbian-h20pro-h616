#!/bin/bash
# Prepara uma maquina Linux (Arch/CachyOS ou Debian/Ubuntu) para compilar o
# kernel e instalar no SD via chroot aarch64.
set -Eeuo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "rode como root (sudo $0)" >&2
    exit 1
fi

if command -v pacman >/dev/null 2>&1; then
    pacman -S --needed --noconfirm docker qemu-user-static qemu-user-binfmt \
        dtc gzip coreutils git
elif command -v apt-get >/dev/null 2>&1; then
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
        docker.io device-tree-compiler gzip git
    # Em releases novas (Ubuntu 26.04+) qemu-user-static virou pacote
    # virtual e o binfmt eh registrado pelo qemu-user-binfmt.
    if ! DEBIAN_FRONTEND=noninteractive apt-get install -y \
            qemu-user-static >/dev/null 2>&1; then
        DEBIAN_FRONTEND=noninteractive apt-get install -y \
            qemu-user-binfmt qemu-user
    fi
else
    echo "gerenciador de pacotes nao suportado" >&2
    exit 1
fi

systemctl enable --now docker >/dev/null 2>&1 || true

# binfmt para aarch64: aceita o qemu ESTATICO (chroot) ou o interpretador
# dinamico registrado pelo qemu-user-binfmt/systemd.
QEMU_AARCH64="$(command -v qemu-aarch64-static || command -v qemu-aarch64 || true)"
if [ ! -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]; then
    if [ -z "$QEMU_AARCH64" ]; then
        echo "qemu-aarch64 nao encontrado" >&2
        exit 1
    fi
    MAGIC='\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00'
    MASK='\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff'
    printf ':qemu-aarch64:M::%s:%s:%s:FP' \
        "$MAGIC" "$MASK" "$QEMU_AARCH64" > /proc/sys/fs/binfmt_misc/register
fi

echo "OK: host pronto"
echo "  docker: $(docker --version 2>/dev/null || echo ausente)"
echo "  qemu  : ${QEMU_AARCH64:-binfmt do sistema}"
