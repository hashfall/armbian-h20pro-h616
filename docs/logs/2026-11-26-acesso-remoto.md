# Acesso remoto com imagem boa e velocidade — RDP (xrdp) + XFCE

## Decisão: RDP, não VNC

Testei o caminho VNC (TigerVNC) e ele esbarra em dois problemas práticos:

1. O `tigervnc-standalone-server` do Debian 13 **não traz o `vncpasswd`**
   (só `tigervncserver`/`Xtigervnc`), então autenticação VNC precisaria de
   arquivo de senha gerado à mão ou túnel SSH.
2. VNC usa atualização por *framebuffer* + compressão na CPU; o H616 não tem
   encoder de vídeo, então tudo é feito nos 4 Cortex-A53.

RDP com `xorgxrdp` usa atualização por dano (só o que mudou), tem cliente
nativo no Windows (`mstsc`), autentica pelo usuário do sistema (PAM) e lida
melhor com 1080p em rede de 100 Mbps. Para desktop/escritório/navegação é a
melhor combinação neste hardware.

## O que foi instalado/ configurado

- `xfce4` (mínimo, `--no-install-recommends`) + `dbus-x11` + `xfce4-terminal`
- `xrdp` + `xorgxrdp`
- `~/.xsession` do usuário `glenda`: `startxfce4`
- `xrdp` habilitado no boot, porta 3389
- `max_bpp=24` no `/etc/xrdp/xrdp.ini` (25% menos bytes que 32 bpp)
- compositor do XFCE **desligado** (`xfwm4` `use_compositing=false`) —
  economiza CPU sem GPU
- senha do `glenda` redefinida para `glenda` **(troque com `passwd glenda`)**

Removido: serviço `vncserver@1` (a tentativa VNC) e a sessão de teste.

## Como conectar (Windows)

**Pelo nome (recomendado, não muda com o IP):** `h20pro.local`

1. `Win+R` → `mstsc` → Enter
2. Computador: **`h20pro.local`** (ou `192.168.0.219`)
3. Usuário: `glenda`  Senha: `glenda`
4. Em **Exibir**: resolução 1920x1080
5. Em **Experiência**: "LAN (10 Mbps ou superior)"

SSH: `ssh root@h20pro.local` ou `ssh glenda@h20pro.local`.

### Nome via mDNS (Avahi)

- `avahi-daemon` + `libnss-mdns` instalados e habilitados no boot.
- Nome anunciado: o `hostname` da caixa (`h20pro`) → **`h20pro.local`**.
- Resolve para o IP atual (IPv4/IPv6), então **o IP pode mudar** pelo DHCP que
  o nome continua valendo. Windows 10/11 resolve `.local` nativamente
  (confirmado: ping + TCP 3389/22 por `h20pro.local`).
- Se quiser fixar o IPv4 mesmo para outros fins, faça uma **reserva DHCP** no
  roteador para o MAC `02:00:11:55:0a:1a` (ou o MAC real do `end0`).

Dica: no XFCE, se quiser mais fluidez, `Configurações → Gerenciador de janelas
(avançado) → Compositor` já está desligado; evite temas com blur/transparência.

## Expectativa de desempenho

Rede: **100 Mbps Full** (link confirmado, ~25 ms de internet).
Hardware: 4x Cortex-A53, 969 MB RAM (829 MB livres em idle).

- Desktop, terminal, editor, arquivos, navegação leve: **fluido em 1080p**.
- Navegador com muitas abas/vídeo: limitado pela RAM (1 GB) e pela ausência de
  encode por hardware — vídeo (YouTube etc.) **não** fica suave.
- Se precisar de mais fluidez: 1600x900 ou 1280x720 no cliente; 16-bit color.

## Alternativa VNC (se um dia precisar)

Sem `vncpasswd`, o jeito seguro é VNC só em localhost + túnel SSH:

```
Xvnc :1 -geometry 1920x1080 -depth 24 -localhost yes -SecurityTypes None
ssh -L 5901:localhost:5901 glenda@192.168.0.219
```

## Verificação

```
systemctl is-active xrdp          -> active
ss -ltn | grep 3389               -> LISTEN
/var/log/xrdp.log, /var/log/xrdp-sesman.log
```
