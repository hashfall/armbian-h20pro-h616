#!/bin/bash
# Etapa 1: binario do Syncthing no SD + /srv/arquivos (bind mount do SD).
set -Eeuo pipefail
trap 'echo "ERRO na linha $LINENO" >&2' ERR

V=v2.1.7
ST=/home/glenda/.h20pro-store
SY=$ST/syncthing
URL=https://github.com/syncthing/syncthing/releases/download/$V

[[ $EUID -eq 0 ]] || { echo "Rode como root." >&2; exit 1; }
[[ "$(findmnt -no SOURCE /home/glenda)" == /dev/mmcblk0p1 ]] || { echo "/home/glenda nao esta no SD; parando." >&2; exit 1; }

echo "== baixando $V"
DL=$(mktemp -d "$ST/.dl-syncthing.XXXXXX")
curl -fsSL --max-time 300 -o "$DL/st.tar.gz" "$URL/syncthing-linux-arm64-$V.tar.gz"
curl -fsSL --max-time 60 -o "$DL/sha256sum.txt.asc" "$URL/sha256sum.txt.asc"
esperado=$(grep -E " syncthing-linux-arm64-$V\.tar\.gz$" "$DL/sha256sum.txt.asc" | cut -d' ' -f1)
achado=$(sha256sum "$DL/st.tar.gz" | cut -d' ' -f1)
[[ -n "$esperado" && "$esperado" == "$achado" ]] || { echo "sha256 nao confere ($esperado / $achado)" >&2; exit 1; }
echo "sha256 OK: $achado"
tar -xzf "$DL/st.tar.gz" -C "$DL"
src="$DL/syncthing-linux-arm64-$V"

echo "== instalando em $SY"
install -d -o root -g root -m 0755 "$SY" "$SY/bin"
install -o root -g root -m 0755 "$src/syncthing" "$SY/bin/syncthing"
install -o root -g root -m 0644 "$src/etc/linux-systemd/system/syncthing@.service" "$SY/syncthing@.service.upstream"
echo "$V $achado" >"$SY/VERSION"
rm -rf "$DL"
"$SY/bin/syncthing" --version

echo "== /srv/arquivos (SD por enquanto; depois o SSD monta no mesmo lugar)"
install -d -o glenda -g glenda -m 0750 "$ST/arquivos"
install -d -o root -g root -m 0755 /srv/arquivos
if ! grep -qE '[[:space:]]/srv/arquivos[[:space:]]' /etc/fstab; then
	cp -a /etc/fstab "/etc/fstab.bak-$(date +%Y%m%d-%H%M%S)"
	cat >>/etc/fstab <<EOF
# Arquivos sincronizados (Syncthing). Hoje no SD; quando o SSD USB chegar,
# trocar esta linha pelo SSD montado em /srv/arquivos.
$ST/arquivos	/srv/arquivos	none	bind,nofail,x-systemd.requires-mounts-for=/home/glenda	0 0
EOF
fi
systemctl daemon-reload
systemctl start srv-arquivos.mount
findmnt /srv/arquivos
ls -ld /srv/arquivos
