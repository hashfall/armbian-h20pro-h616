# Acesso remoto de fora da rede — Tailscale

## Resultado

A caixa está no tailnet como **`h20pro`**:

```
100.89.228.86   h20pro   hashfall00@   linux   -
DNSName: h20pro.tail000f1a.ts.net
tailscaled: active (enabled no boot)
versão: 1.104.7
```

Método: VPN mesh WireGuard do Tailscale — **sem abrir porta no roteador, sem IP
público, sem DDNS**. Funciona atrás de NAT/CGNAT.

## O que foi feito na caixa

1. Instalação pelo script oficial (`curl -fsSL https://tailscale.com/install.sh | sh`).
2. `systemctl enable --now tailscaled`.
3. `tailscale up --hostname h20pro` e autenticação na conta (link
   `login.tailscale.com/a/...`).

## Como acessar de fora

No PC/cliente que estiver fora da rede:

1. Instalar o Tailscale (<https://tailscale.com/download>) e entrar **com a
   mesma conta** (`hashfall00@...`).
2. Acessar a caixa pelo nome do tailnet:

```
RDP:  mstsc  ->  h20pro            (ou 100.89.228.86)
SSH:  ssh root@h20pro              (ou root@100.89.228.86)
```

MagicDNS resolve `h20pro`; se estiver desligado no tailnet, use o IP `100.x`.

### Estado verificado (2026-11-26)

```
Windows: 100.80.124.32  hashfall  windows   (logado)
Caixa:   100.89.228.86  h20pro    linux     (idle, tráfego ok)
Resolve-DnsName h20pro -> h20pro.tail000f1a.ts.net -> 100.89.228.86
Test-NetConnection h20pro -Port 3389 -> True
Test-NetConnection h20pro -Port 22   -> True
```

## Observações de segurança

- Esse acesso **não** expõe a caixa na internet: só nós do tailnet chegam.
  Nada de port forward de 22/3389 no roteador.
- Ainda assim: troque a senha do `glenda` (`passwd glenda`) e mantenha a chave
  SSH do root só no seu PC.
- Se quiser restringir mais, dá para usar ACLs no painel do Tailscale
  (ex.: só a sua conta acessa `h20pro:3389` e `h20pro:22`).
- `tailscale status` / `tailscale ip -4` na caixa mostram o estado.
