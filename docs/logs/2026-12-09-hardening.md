# 2026-12-09 — Acesso só por chave e só pela tailnet

## Antes (auditoria)

- SSH: efetivamente só chave (`00-keys-only.conf` vence: no sshd vale o
  primeiro valor), mas `99-access.conf` tinha `PermitRootLogin yes` +
  `PasswordAuthentication yes` — bastava apagar o `00` para a senha voltar.
- Sem firewall: SSH (22), RDP (3389, com senha), Syncthing GUI (8384) e WoL
  (8099, LAN nos `permitidos`) abertos para a LAN inteira.
- xrdp com `AllowRootLogin=true`.

## O que foi feito (`scripts/hardening/aplicar-hardening.sh`)

- `99-access.conf` movido para o backup; `sshd_config` com
  `PermitRootLogin prohibit-password`. `sshd -T`: password/kbd `no`,
  root `without-password`.
- `sesman.ini`: `AllowRootLogin=false` (vale no próximo restart do
  `xrdp-sesman`/boot; não reiniciado para não derrubar a sessão RDP aberta).
- WoL: `192.168.0.0/24` removido dos `permitidos` (também em `scripts/wol/wol.conf`).
- Firewall `h20pro-firewall.service` (`/usr/local/sbin/h20pro-firewall`):
  chain `H20PRO-IN` no `iptables`/`ip6tables` (nf_tables; não há `nft` na
  caixa), anexada ao `INPUT` depois do `ts-input` do Tailscale. Aceita: `lo`,
  conexões estabelecidas, `tailscale0`, `docker0`/`br-+`, UDP 41641
  (WireGuard do Tailscale), Syncthing 22000 tcp/udp e 21027/udp, mDNS 5353,
  ICMP/ICMPv6, DHCP/DHCPv6 cliente. O resto cai.
- Backup em `/root/h20pro-hardening-backup/20261209-144223`.
- A senha do `glenda` (também a do sudo) **não** foi trocada, por decisão do usuário.

## Syncthing GUI

Tentei pôr a GUI em `127.0.0.1:8384`, mas aí o Syncthing passa a checar o
`Host` e o `tailscale serve` (`/files/`) recebe 403. Voltou para
`0.0.0.0:8384`: o firewall barra a LAN e pela tailnet ela pede usuário/senha.

## Validação

SSH novo pelo Tailscale OK, saída/DNS OK, `http://h20pro/` 200,
`/files/` 200, `/desktop/` 200, RDP pela tailnet OK. Rollback de 5 min
(`h20pro-firewall-rollback.timer`) cancelado após o teste.

## Recuperação

Se o Tailscale cair, só sobra a UART (`ttyS0`): `sudo h20pro-firewall stop`
(ou `systemctl disable --now h20pro-firewall`).
