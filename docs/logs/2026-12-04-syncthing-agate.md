# 2026-12-04 — Syncthing ("Dropbox pessoal") e agate (Gemini)

Os dois rodam a partir do **SD** (binários de release, conferidos por sha256).
Nada foi instalado no `/` além das units do systemd. O `/` continua em 74%.

## Syncthing v2.1.7

- Binário: `/home/glenda/.h20pro-store/syncthing/bin/syncthing` (root 0755; `VERSION` ao lado).
  Fonte da instalação: `scripts/syncthing/install-syncthing.sh`.
- **Dados: `/srv/arquivos`**. Hoje é um bind mount de
  `/home/glenda/.h20pro-store/arquivos` (SD) pelo `fstab`. **Quando o SSD USB
  chegar:** pare o `syncthing@glenda`, copie o conteúdo com `rsync -aHAX`
  para o SSD e troque a linha do `fstab` para montar o SSD em `/srv/arquivos`.
  O Syncthing não muda nada.
- Unit: `/etc/systemd/system/syncthing@.service` (a oficial, só com o caminho do binário trocado)
  e drop-in `syncthing@glenda.service.d/h20pro.conf` (cópia em `scripts/syncthing/`):
  `RequiresMountsFor=/srv/arquivos …`, `STNOUPGRADE=1`, `GOMEMLIMIT=256MiB`, Nice/IO baixos.
- Config/chaves/banco: `~/.local/state/syncthing/` (SD).
- Device ID da box: `I5DWQO7-6BZ3QMJ-2KKC3KV-WHYDKAE-WBI6H65-TICFIJR-RW5M6BK-3NRK5AX`.
- Pasta `arquivos` (rótulo "Arquivos") → `/srv/arquivos`, versionamento **staggered**
  (padrão: guarda versões antigas por até 365 dias em `.stversions`).
- GUI: `http://h20pro:8384/` (Tailscale) ou `http://192.168.0.163:8384/`, usuário `glenda`.
  A senha foi gerada aleatoriamente e passada ao usuário; troque na GUI
  (Ações → Configurações → GUI). A GUI escuta em todas as interfaces
  (inclusive IPv6 global) e é protegida pela senha.
- Portas: 22000/tcp+udp (sync), 21027/udp (descoberta local). Descoberta global
  e relays estão ligados (padrão), então sincroniza de fora da rede mesmo sem Tailscale.
- RAM: ~37 MB RSS.

## Agate v3.3.25 (Gemini)

- Binário: `/home/glenda/.h20pro-store/agate/bin/agate` (root 0755).
- Conteúdo: `/home/glenda/gemini/` (`index.gmi` inicial em `scripts/agate/index.gmi`).
  Editar não exige reiniciar o serviço.
- Certificado próprio (ECDSA P-256, 10 anos) em `/home/glenda/.h20pro-store/agate/certs/{cert,key}.der`.
  SAN: `h20pro.tail000f1a.ts.net`, `h20pro`, `h20pro.local`, `localhost`, `100.89.228.86`,
  `192.168.0.163`, `127.0.0.1` e `::1`. SHA-256:
  `56:3D:2E:97:8C:96:1E:12:F3:E8:5B:F6:C4:C3:1A:0D:F0:F2:64:51:99:1E:66:3F:1E:66:6F:68:A3:7A:89:83`.
  O agate roda **sem `--hostname`**: com várias hostnames ele exige uma subpasta por vhost.
- Unit: `scripts/agate/agate.service` → `/etc/systemd/system/agate.service`. Roda como `glenda`,
  com `ProtectSystem=strict` e `ProtectHome=read-only`.
- Porta 1965 em `[::]` (dual stack). O aviso "Could not start listener on 0.0.0.0" é inofensivo.
- Testado: `gemini://h20pro/` responde `20 text/gemini;lang=pt-BR` localmente e via Tailscale. RAM: ~4 MB.

## Por que não pelo Nix

`nix-env -i agate` (sem `-A`) avalia o nixpkgs inteiro para achar o nome. Nesta caixa de 1 GB,
isso levou ao OOM: o kernel matou o `nix-env` e a caixa ficou sem resposta por alguns minutos.
Na caixa, use sempre `nix-env -iA nixpkgs.X` / `nix profile install nixpkgs#X`, ou binários de release.

## 2026-12-07 — Agate desativado

Decisão do usuário: Gemini (e Gopher) são cliente-servidor. Para serem públicos, exigem
port forward em casa ou uma VPS de ponte, e não vale a pena manter na box.

- `sudo systemctl disable --now agate.service`: parado, não sobe no boot, e a porta 1965 está fechada.
- O link do Gemini saiu da página inicial (`scripts/portal/index.html`).
- O binário e os certificados continuam em `/home/glenda/.h20pro-store/agate/` (2,1 MB), e o conteúdo em
  `/home/glenda/gemini/`. Para apagar: `sudo rm -rf /home/glenda/.h20pro-store/agate
  /etc/systemd/system/agate.service && sudo systemctl daemon-reload` (e `~/gemini`, se quiser).
