# 2026-12-04 — Servidor Wake-on-LAN (liga o desktop pela box)

Objetivo: ligar o desktop principal (mesma LAN) a partir da H20 Pro, de dentro de casa ou de fora (Tailscale).

## Onde ficam os arquivos

Como o `/` (eMMC) tem pouco espaço, o código e a configuração ficam no SD.
No `/`, só ficam a unit e um link.

| Arquivo | Onde |
|---|---|
| `scripts/wol/wol.py` | `/home/glenda/.h20pro-store/wol/wol.py` (SD; root 0755) |
| `scripts/wol/wol.conf` | `/home/glenda/.h20pro-store/wol/wol.conf` (SD) |
| `scripts/wol/h20pro-wol.service` | `/etc/systemd/system/h20pro-wol.service` |
| link `wol-pc` | `/usr/local/sbin/wol-pc` → `wol.py` |
| `scripts/wol/setup-desligar.sh` | `/home/glenda/.h20pro-store/wol/setup-desligar.sh` (SD) |
| chave do desligar | `/home/glenda/.h20pro-store/wol/desligar.key` (glenda 0600) e `known_hosts` |
| `scripts/wol/windows-permitir-desligar.ps1` | roda no Windows (não vai para a caixa) |

O servidor usa só a stdlib do Python (nenhum pacote apt) e roda como `glenda`
com hardening do systemd (`ProtectSystem=strict`, `NoNewPrivileges` e sem capabilities).
Ele tem `RequiresMountsFor=` no diretório do SD: sem o SD, o serviço não sobe.

## Uso

- Página: `http://h20pro:8099/` (Tailscale) ou `http://192.168.0.163:8099/` (LAN). Tem um botão "Ligar".
- API: `curl -X POST http://h20pro:8099/api/acordar/desktop`. O estado sai em `GET /api/alvos`.
- CLI na caixa: `/usr/local/sbin/wol-pc acordar desktop` e `wol-pc estado desktop`.
  O `/usr/local/sbin` não está no PATH do `glenda`; use o caminho completo ou `sudo`.
- Acesso permitido só para loopback, Tailscale (`100.64.0.0/10`, `fd7a:115c:a1e0::/48`)
  e LAN `192.168.0.0/24`. Os outros recebem 403. Não há senha.
- O magic packet sai 3× para `192.168.0.255` e `255.255.255.255`, nas portas 9 e 7.
- O "estado" vem da tabela ARP: o IP do alvo aparece completo ou não.
  Um Windows suspenso com ARP offload pode aparecer como "responde".

## Alvo

`alvo desktop = 04:7c:16:d5:c9:04 192.168.0.74`. Esse MAC é de placa-mãe MSI
e foi visto na ARP da box como `192.168.0.74`. Ele bate com o nó Windows
`hashfall` do Tailscale, que estava offline. **Falta o usuário confirmar o MAC
e testar o acordar.** Se mudar, edite o `wol.conf` e rode `sudo systemctl restart h20pro-wol`.

## Lado do desktop (necessário para funcionar)

- O desktop precisa estar no **cabo** de rede (WoL por Wi-Fi quase nunca funciona).
- BIOS da MSI: ligar `Resume By PCI-E/Networking Device` (ou "Wake on LAN") e **desligar `ErP Ready`**.
  Com o ErP ligado, a placa corta a energia da rede quando desliga.
- No Windows, nas propriedades da placa de rede:
  - Gerenciamento de Energia: marcar "Permitir que este dispositivo ative o computador" e "Somente pacote mágico".
  - Avançado: deixar `Wake on Magic Packet` = Ativado.
- No Windows: **desativar a Inicialização Rápida** (Opções de energia → "Escolher a função dos botões").
  Com ela ativa, o WoL a partir do PC desligado costuma falhar.

## Validado

- Serviço ativo; `GET /` 200 via loopback, IP do Tailscale, IP da LAN e a partir do PC remoto (`http://h20pro:8099/`).
- `GET /api/alvos`: desktop "não responde" (estava desligado).
- O `/` não mudou (74%). O `wol/` ocupa 16 KB no SD.
- **Nenhum magic packet foi enviado ainda.**

## 2026-12-09 — Desligar pela rede

A página (`/desktop/`) ganhou o botão **Desligar** (com confirmação). Também
há `POST /api/desligar/NOME` e `wol-pc desligar NOME`. O botão só aparece se o
alvo tiver `desligar NOME = usuario@host` no `wol.conf`.

Como funciona: a box faz SSH (`ssh -F /dev/null`, `BatchMode`,
`StrictHostKeyChecking=yes` com o `known_hosts` da pasta `wol/`) para o
**OpenSSH Server do Windows** usando uma chave ed25519 só para isso
(`desligar.key`, comentário `h20pro-desligar`). No Windows, a chave está no
`administrators_authorized_keys` com `restrict,command="shutdown /s /t 15 ..."`.
Por isso a chave não abre shell e só consegue desligar. O Windows mostra um aviso por 15 s.
Para cancelar nesse tempo, rode `shutdown /a` no próprio PC.

Os POSTs (ligar e desligar) agora recusam `Sec-Fetch-Site: cross-site` (403).
Isso impede que outro site aberto no navegador dispare o desligar (CSRF).
`curl` e a própria página continuam funcionando.

### Ativar (falta fazer no Windows)

1. No Windows, abrir o PowerShell **como Administrador** e rodar:
   `powershell -ExecutionPolicy Bypass -File windows-permitir-desligar.ps1 -Chave "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIlekHxjgUbMVfaihK1+S4fb4wHBMZSvYy4ls0PoGnhq h20pro-desligar"`.
   O script instala e ativa o OpenSSH Server e troca a regra de firewall da porta 22
   por uma que só aceita `192.168.0.163` e `100.89.228.86`. Ele também grava a chave
   restrita com as ACLs que o `sshd` exige e imprime a impressão digital do host e o usuário.
   A conta precisa ser **administradora**.
2. Na box: `sudo /home/glenda/.h20pro-store/wol/setup-desligar.sh 192.168.0.74`.
   Confira se a impressão digital é igual à que o Windows mostrou; o script grava o `known_hosts`.
3. Edite o `wol.conf` com `desligar desktop = USUARIO@192.168.0.74` e rode
   `sudo systemctl restart h20pro-wol`.

Validado em 2026-12-09: serviço ativo; a página mostra "Ligar"; o API de desligar sem
configuração responde 502 com uma mensagem clara; o POST cross-site recebe 403;
`/desktop/` pelo Tailscale responde 200. O `ssh` roda dentro do sandbox do serviço
(recusa host desconhecido). O CLI contra o Windows dá timeout na porta 22: o OpenSSH
ainda não foi instalado. Backup do código anterior: `wol.py.bak-20261209`.
**O desligar real ainda não foi testado.**

Ativado em 2026-12-09: o OpenSSH Server foi instalado no Windows. O script `.ps1` foi colado
direto no PowerShell de Administrador, dentro de `& { ... } -Chave "..."`, porque o arquivo não estava no PC.
A impressão digital do host é `SHA256:RBz31BcGvnNYKl/cFKQKG8FYbX+/OazBnnOEf2KdnoI`, a mesma na caixa e no
Windows, e o `known_hosts` foi gravado. O `wol.conf` da caixa agora tem `desligar desktop = hashf@192.168.0.74`
(backup em `wol.conf.bak-20261209-desligar`). Com o serviço reiniciado, a página mostra **Desligar**.
A caixa está no **Wi-Fi** (`wlan0` 192.168.0.163), que é a origem liberada no firewall do Windows.
O teste real (que desliga o PC) ficou com o usuário.
