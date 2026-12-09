#!/usr/bin/env bash
# Prepara o "desligar" do Wake-on-LAN na H20 Pro (rodar na caixa, com sudo):
#   sudo setup-desligar.sh 192.168.0.74
# Gera a chave dedicada (se nao existir), grava o known_hosts do Windows
# e imprime a linha para o administrators_authorized_keys do Windows.
set -Eeuo pipefail

DIR=/home/glenda/.h20pro-store/wol
HOST=${1:?uso: setup-desligar.sh IP_DO_WINDOWS}
CHAVE=$DIR/desligar.key
KH=$DIR/known_hosts

[[ $EUID -eq 0 ]] || { echo "rode com sudo" >&2; exit 1; }
[[ -d $DIR ]] || { echo "nao achei $DIR (SD montado?)" >&2; exit 1; }

if [[ ! -f $CHAVE ]]; then
    ssh-keygen -q -t ed25519 -N '' -C 'h20pro-desligar' -f "$CHAVE"
    echo "chave nova: $CHAVE"
fi
# O servico roda como glenda: so ele le a chave privada.
chown glenda:glenda "$CHAVE"
chmod 0600 "$CHAVE"
chmod 0644 "$CHAVE.pub"

echo "== chave do host $HOST (confira no Windows com: ssh-keygen -lf C:\\ProgramData\\ssh\\ssh_host_ed25519_key.pub)"
TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT
if ! ssh-keyscan -T 5 -t ed25519 "$HOST" >"$TMP" 2>/dev/null || [[ ! -s $TMP ]]; then
    echo "sem resposta SSH em $HOST:22 (OpenSSH Server ligado no Windows?)" >&2
    echo "== linha para o Windows (administrators_authorized_keys):"
    echo "restrict,command=\"shutdown /s /t 15 /c \\\"Desligado pela H20 Pro\\\"\" $(cat "$CHAVE.pub")"
    exit 1
fi
ssh-keygen -lf "$TMP"
# Substitui a entrada antiga desse host, se houver.
if [[ -f $KH ]]; then
    ssh-keygen -q -R "$HOST" -f "$KH" >/dev/null 2>&1 || true
    rm -f "$KH.old"
fi
cat "$TMP" >>"$KH"
chmod 0644 "$KH"
echo "known_hosts: $KH"

echo "== linha para o Windows (administrators_authorized_keys):"
echo "restrict,command=\"shutdown /s /t 15 /c \\\"Desligado pela H20 Pro\\\"\" $(cat "$CHAVE.pub")"
