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
