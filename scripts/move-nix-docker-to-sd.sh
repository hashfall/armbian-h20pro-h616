#!/bin/bash
# Move /nix e prepara /var/lib/docker + /var/lib/containerd para o SD (bind mount).
set -Eeuo pipefail
trap 'echo "ERRO na linha $LINENO" >&2' ERR

ST=/home/glenda/.h20pro-store
P=/nix/var/nix/profiles/default

[[ $EUID -eq 0 ]] || { echo "Rode como root." >&2; exit 1; }
[[ "$(findmnt -no SOURCE /)" == /dev/mmcblk2p1 ]] || { echo "root nao e o eMMC; parando." >&2; exit 1; }
[[ "$(findmnt -no SOURCE /home/glenda)" == /dev/mmcblk0p1 ]] || { echo "/home/glenda nao esta no SD; parando." >&2; exit 1; }
! grep -qE '[[:space:]](/nix|/var/lib/docker|/var/lib/containerd)[[:space:]]' /etc/fstab || { echo "fstab ja tem entradas; parando." >&2; exit 1; }
[[ ! -e /nix.old-emmc ]] || { echo "/nix.old-emmc ja existe; parando." >&2; exit 1; }
! mountpoint -q /nix || { echo "/nix ja e ponto de montagem; parando." >&2; exit 1; }

echo "== backup do fstab"
cp -a /etc/fstab "/etc/fstab.bak-$(date +%Y%m%d-%H%M%S)"

echo "== units do Nix viram arquivos reais (nao dependem do SD no boot)"
for u in nix-daemon.socket nix-daemon.service; do
	src=$(readlink -f "/etc/systemd/system/$u")
	rm -f "/etc/systemd/system/$u"
	cp "$src" "/etc/systemd/system/$u"
	chmod 0644 "/etc/systemd/system/$u"
done
sed -i "s|^ExecStart=@/nix/store/[^ ]*/bin/nix-daemon |ExecStart=@$P/bin/nix-daemon |" /etc/systemd/system/nix-daemon.service
grep '^ExecStart=' /etc/systemd/system/nix-daemon.service
src=$(readlink -f /etc/tmpfiles.d/nix-daemon.conf)
rm -f /etc/tmpfiles.d/nix-daemon.conf
cp "$src" /etc/tmpfiles.d/nix-daemon.conf
chmod 0644 /etc/tmpfiles.d/nix-daemon.conf
rm -f /etc/systemd/system/sockets.target.wants/nix-daemon.socket

echo "== parando nix-daemon"
systemctl stop nix-daemon.socket nix-daemon.service
sleep 1
if pgrep -x nix-daemon >/dev/null; then echo "nix-daemon ainda rodando; parando." >&2; exit 1; fi

echo "== copiando /nix para o SD"
install -d -o root -g root -m 0755 "$ST"
install -d -o root -g root -m 0755 "$ST/nix"
install -d -o root -g root -m 0710 "$ST/docker"
install -d -o root -g root -m 0711 "$ST/containerd"
rsync -aHAX --numeric-ids --info=stats1 /nix/ "$ST/nix/"

echo "== trocando /nix pelo ponto de montagem"
mv /nix /nix.old-emmc
install -d -o root -g root -m 0755 /nix
install -d -o root -g root -m 0710 /var/lib/docker
install -d -o root -g root -m 0711 /var/lib/containerd

cat >>/etc/fstab <<EOF
# Nix e Docker no SD (o eMMC tem pouco espaco). Sem o SD, nao montam e os
# servicos nix-daemon/docker/containerd nao sobem (RequiresMountsFor).
$ST/nix	/nix	none	bind,nofail,x-systemd.requires-mounts-for=/home/glenda	0 0
$ST/docker	/var/lib/docker	none	bind,nofail,x-systemd.requires-mounts-for=/home/glenda	0 0
$ST/containerd	/var/lib/containerd	none	bind,nofail,x-systemd.requires-mounts-for=/home/glenda	0 0
EOF
findmnt --verify --tab-file /etc/fstab || true

echo "== drop-ins do docker/containerd"
for u in docker.service containerd.service; do
	install -d -m 0755 "/etc/systemd/system/$u.d"
	cat >"/etc/systemd/system/$u.d/h20pro-sd.conf" <<'EOF'
[Unit]
# Imagens/containers ficam no SD: nao subir sem o bind mount.
RequiresMountsFor=/var/lib/docker /var/lib/containerd
EOF
done

systemctl daemon-reload
systemctl start nix.mount var-lib-docker.mount var-lib-containerd.mount
findmnt /nix; findmnt /var/lib/docker; findmnt /var/lib/containerd

echo "== religando nix-daemon"
systemctl enable nix-daemon.socket
systemctl start nix-daemon.socket
echo "OK. /nix antigo em /nix.old-emmc (apagar depois de validar)."
