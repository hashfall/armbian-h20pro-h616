#!/usr/bin/env bash
# Endurece o acesso da H20 Pro (rodar na caixa, com sudo, de dentro desta pasta):
#   sudo ./aplicar-hardening.sh
# - SSH so por chave (remove o 99-access.conf que reabilitava senha/root);
# - xrdp sem login de root;
# - GUI do Syncthing continua em 0.0.0.0:8384 (em 127.0.0.1 ela recusa o Host
#   do tailscale serve com 403); o firewall e que barra a LAN;
# - WoL sem a LAN nos "permitidos";
# - firewall: servicos so por loopback e tailscale0.
# O firewall entra com rollback automatico em 5 min: confirme com
#   sudo systemctl stop h20pro-firewall-rollback.timer
# depois de testar um SSH novo pelo Tailscale.
# A senha do glenda NAO e alterada.
set -Eeuo pipefail

AQUI=$(cd "$(dirname "$0")" && pwd)
BK=/root/h20pro-hardening-backup/$(date +%Y%m%d-%H%M%S)
WOL=/home/glenda/.h20pro-store/wol/wol.conf

[[ $EUID -eq 0 ]] || { echo "rode com sudo" >&2; exit 1; }
mkdir -p "$BK"
echo "backup em $BK"

echo "== SSH"
if [[ -f /etc/ssh/sshd_config.d/99-access.conf ]]; then
    mv /etc/ssh/sshd_config.d/99-access.conf "$BK/"
fi
cp -a /etc/ssh/sshd_config "$BK/"
# O sshd_config principal tambem dizia PermitRootLogin yes (sem efeito por
# causa do 00-keys-only, mas fica coerente).
sed -i 's/^PermitRootLogin yes$/PermitRootLogin prohibit-password/' /etc/ssh/sshd_config
sshd -t
systemctl reload ssh
sshd -T | grep -Ei '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin) '

echo "== xrdp"
cp -a /etc/xrdp/sesman.ini "$BK/"
sed -i 's/^AllowRootLogin=true$/AllowRootLogin=false/' /etc/xrdp/sesman.ini
grep '^AllowRootLogin' /etc/xrdp/sesman.ini
echo "(vale no proximo restart do xrdp-sesman/boot; nao reinicio para nao derrubar a sessao RDP aberta)"

echo "== WoL"
if [[ -f $WOL ]]; then
    cp -a "$WOL" "$BK/"
    sed -i -E '/^permitidos *=/ s# 192\.168\.0\.0/24##' "$WOL"
    grep '^permitidos' "$WOL"
    systemctl restart h20pro-wol
fi

echo "== firewall"
install -m 0755 "$AQUI/h20pro-firewall" /usr/local/sbin/h20pro-firewall
install -m 0644 "$AQUI/h20pro-firewall.service" /etc/systemd/system/h20pro-firewall.service
systemctl daemon-reload
systemd-run --unit=h20pro-firewall-rollback --on-active=300 \
    /usr/local/sbin/h20pro-firewall stop
systemctl enable --now h20pro-firewall.service
h20pro-firewall status
echo
echo "Rollback do firewall em 5 min. Teste um SSH novo pelo Tailscale e confirme:"
echo "  sudo systemctl stop h20pro-firewall-rollback.timer"
