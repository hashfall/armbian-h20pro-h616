# AGENTS.md — Armbian H20 Pro (H616) — boot pelo SD

## Regras mestras (permanentes, ver `.opencode/rules/00-regras-mestras.md`)

- **FEL é proibido**: nunca mencionar, sugerir ou usar FEL/`sunxi-fel`. Recuperação é SD + UART.
- **TX/RX/GND da UART estão sempre ligados e bons**: nunca duvidar, nunca pedir
  para conferir fios/adaptador. Serial muda = lado da caixa (ou enlace usbip do PC).
- Não dizer que "estragou o SD" nem culpar hardware já validado.
- **SD no PC é o caminho para arquivo**: qualquer `.ko`/DTB/firmware/log vai
  pelo leitor do PC, nunca por UART. UART só para console e comandos curtos.
  Nada de dezenas de reboots por serial — planeje **1 boot** por rodada e leia
  o log com o SD no PC.

## Objetivo atual

- **Layout atual (2026-12-01, decisão do usuário):** o sistema roda do
  **eMMC** (`/dev/mmcblk2p1`, UUID `33dff017-47a2-466f-8096-4033c4e147f9`) e o
  **SD é só o `/home/glenda`** (`/dev/mmcblk0p1`, ext4, label `home-glenda`,
  UUID `16262e60-330d-44f9-a133-5c47cba819af`). O rootfs antigo do SD **não
  existe mais** (o usuário formatou o cartão).
- **2026-12-02:** o home passou para um **SD de 128 GB** (clone com o mesmo
  UUID/label, `-m 1`, ~117 GB livres; setores 1..2047 zerados). O SD antigo de
  58 GB foi formatado em FAT32 (`SD58`) a pedido do usuário: **não há mais
  backup frio do home**. Detalhes em `docs/logs/2026-12-02-home-sd-128g.md`.
- Armbian funcional: HDMI, Ethernet 100M, Wi-Fi/BT interno (AIC8800D80) e USB.
- Build do kernel em `../armbian-build/`; firmware stock em `../9front-h20pro/H20 PRO 5G_20240409.zip`; notas de HDMI em `docs/`.

## Fatos confirmados (NÃO re-perguntar)

- O **monitor 2K e o cabo HDMI são conhecidos bons**: o usuário já testou
  monitor + cabo no notebook. **Nunca** peça para repetir esse teste, nunca
  sugira trocar cabo/monitor e nunca trate `HPD=0`/`EDID=0` como “monitor
  ausente” ou “culpa do cabo”.
- Se `HPD=0`/`EDID=0`, a causa está no **lado da caixa** (pinagem, 5 V, DTS,
  U-Boot ou driver mainline), não no monitor/cabo.
- Não peça confirmação de fatos que o usuário já declarou. Repetir pergunta
  já respondida é tratado como desrespeito.

## Regras duras

- Não rode `scripts/emmc-install.sh` e **não crie** `/boot/emmc-install/allow-emmc-install`. O instalador é legado e apaga o eMMC (que agora é o sistema).
- Não grave nada no SD fora da partição (setores 16..2047 foram zerados de
  propósito): se aparecer um U-Boot ali, o BROM boota o SD em vez do eMMC.
- Não escreva em `boot0`/`boot1` e não leia `mmcblk2boot1` (relato de `hung_task` no projeto 9front).
- Confira o layout: `findmnt -no SOURCE /` = `/dev/mmcblk2p1` (eMMC) e
  `findmnt -no SOURCE /home/glenda` = `/dev/mmcblk0p1` (SD). O `/home/glenda`
  monta com `nofail`: sem o SD a caixa boota e usa a cópia antiga (200 MB,
  2026-12-01) que ficou no eMMC por baixo do ponto de montagem.
- Espaço no eMMC é curto (~1,9 GB livres de 7,1 GB): dados do usuário vão no
  home (SD); evite encher `/`.
- **2026-12-04:** `/nix`, `/var/lib/docker` e `/var/lib/containerd` são bind
  mounts de `/home/glenda/.h20pro-store/{nix,docker,containerd}` (SD), via
  `fstab` com `nofail,x-systemd.requires-mounts-for=/home/glenda`. As units
  do Nix são **cópias reais** em `/etc` (não links para `/nix`). Sem o SD,
  Nix/Docker não sobem. Detalhes em `docs/logs/2026-12-04-nix-docker-sd.md`.
- **2026-12-04:** Wake-on-LAN do desktop: `h20pro-wol.service` (porta 8099,
  só Tailscale desde 2026-12-09). Código/conf no SD em `/home/glenda/.h20pro-store/wol/`
  (fonte em `scripts/wol/`); CLI `/usr/local/sbin/wol-pc`. Detalhes em
  `docs/logs/2026-12-04-wake-on-lan.md`. **2026-12-09:** também **desliga**
  o PC: SSH com chave restrita a `shutdown` no OpenSSH do Windows
  (`desligar.key`; ativar com `windows-permitir-desligar.ps1` + `setup-desligar.sh`).
- **2026-12-04:** **Syncthing** (`syncthing@glenda`, GUI `:8384`) sincroniza
  `/srv/arquivos` (bind do SD; o SSD USB futuro deve montar no mesmo
  caminho). Binário de release no SD (`/home/glenda/.h20pro-store/`).
  Detalhes em `docs/logs/2026-12-04-syncthing-agate.md`.
- **2026-12-07:** o **Agate (Gemini) foi desativado** por decisão do usuário:
  servir Gemini/Gopher de casa exige porta aberta ou uma VPS de ponte, e não
  vale a pena. `agate.service` está `disabled`/parado; o binário e os certificados
  continuam em `/home/glenda/.h20pro-store/agate` (2 MB) e o conteúdo em `~/gemini`.
  Não reative sem o usuário pedir.
- **2026-12-09:** acesso **só por chave SSH e só pela tailnet**:
  `h20pro-firewall.service` (chain `H20PRO-IN`, aceita só `lo`/`tailscale0`
  + Syncthing 22000/21027, mDNS, DHCP, WireGuard 41641). SSH só chave
  (`99-access.conf` removido), xrdp sem root, WoL sem LAN. A senha do
  `glenda`/sudo continua `glenda` por decisão do usuário: não troque. Sem
  Tailscale, a recuperação é pela UART (`h20pro-firewall stop`). Detalhes em
  `docs/logs/2026-12-09-hardening.md`.
- Acesso web pelo Tailscale: `tailscale serve` na porta 80. `http://h20pro/` é a
  página inicial (`scripts/portal/`), `/files/` leva ao Syncthing e `/desktop/` ao WoL.
  Sem a barra final, o `tailscale serve` não redireciona e as páginas quebram.
  O proxy Caddy (`scripts/caddy/`) que resolveria isso **não foi instalado**:
  aguarda decisão do usuário.
- **Nix na caixa (1 GB): nunca `nix-env -i NOME`** (avalia o nixpkgs inteiro e
  derruba a caixa por OOM). Use `-iA nixpkgs.NOME`/`nix profile install`, ou
  binário de release.
- Não remova checagens de segurança dos scripts para “testar”.
- **Updates congelados** (`scripts/install-update-guard.sh`): pin −1 + hold +
  hook `h20pro-apt-guard` para `linux-image/dtb/headers/u-boot-*` e
  `armbian-bsp-cli-*`. Não remova; para atualizar de propósito use
  `H20PRO_UNFREEZE=1` e o procedimento de `docs/logs/2026-12-01-update-guard.md`.
  `h20pro-selfcheck` roda em todo boot (`/run/h20pro-selfcheck.txt`);
  snapshot de recuperação em `/home/glenda/.h20pro-backup/ultimo`
  (`h20pro-restore`). Depois de mudança deliberada, rode o script de novo.

## Boot / hardware

- Imagem base: **X96Q LPDDR3** (sun50iw9). A X96 Mate (DDR3 1333) falha em `This DRAM setup is currently not supported.`.
- Console: `ttyS0`, 115200 8N1, getty habilitado. Use UART para debug; o HDMI pode falhar até o patch 0006.
- O BROM do H616 tenta o SD primeiro; como o SD de dados não tem U-Boot, a
  caixa boota pelo eMMC (validado com o SD inserido, 2026-12-01).
- **2026-12-01**: o eMMC recebeu um **clone do SD** antigo
  (`scripts/clone-sd-to-emmc.sh`, disk-id `0xd125ac40`; `/etc/h20pro-clone-info`)
  e virou o sistema. Depois o SD foi formatado pelo usuário e virou o
  `/home/glenda` (`scripts/setup-home-sd.sh`). Detalhes em
  `docs/logs/2026-12-01-clone-sd-emmc.md` e `docs/logs/2026-12-01-home-sd.md`.
- Arquivos para a caixa: com o SD sendo o home, o caminho é **rede (SSH/scp)**,
  ou montar o SD no PC (só contém o home).
- Login `glenda`/`glenda` (senha fraca; troque).

## Build e patches (HDMI)

- Build: `../armbian-build/`. `scripts/build-kernel.sh` copia `patches/*.patch` para
  `../armbian-build/userpatches/kernel/archive/sunxi-6.18/`.
- O suporte H616 do mainline vem do patch do Armbian
  `patch/kernel/archive/sunxi-6.18/patches.drm/0039-srm-sun4i-Add-support-for-H616-HDMI-PHY.patch`
  (não é preciso manter um `0004` local).
- Ordem dos patches deste repo: 0003 → 0005 → 0006 → 0010 → 0011 → 0012.
  `0005` substitui as tabelas H616; `0006` seleciona I2C/JTAG; `0010` é
  diagnóstico; `0011` dá um pulso real de reset; `0012` implementa o
  `configure_phy` fiel ao stock phy301.
- `0006` só atua se o nó HDMI mantiver o compatible `allwinner,sun50i-h616-dw-hdmi`; não remova esse compatible do DTS.
- O kernel 6.18 já tem `CONFIG_AC300_PHY=y`, `CONFIG_DWMAC_SUN8I=m`, `CONFIG_WLAN_UWE5622=m`, `CONFIG_TTY_OVERY_SDIO=m`.

## HDMI (fatos do stock)

- O stock usa DWC HDMI 2.0 com PHY **phy301** (não phy303), I2C `0x69`, GMP=3. A tabela tem 97 clocks; as entradas de 1080p/297 MHz do patch batem com o stock, mas 65 MHz e 594 MHz não. Leia `docs/hdmi-stock-re.md`.
- `docs/h616_phy_tables.c` é referência gerada a partir do kernel stock; não edite à mão. O patch real é `patches/0005`.
- Sintoma no mainline: `sun8i-dw-hdmi 6000000.hdmi: PHY PLL failed to lock`. Para testar sem EDID, force `video=HDMI-A-1:1024x768@60`.

## Ethernet / WiFi

- Ethernet: `gmac1` em `0x05030000`, RMII, PHY interno **AC300**. **FUNCIONA**
  (2026-11-26): link 100M Full, DHCP 192.168.0.219, DNS, HTTPS e `apt-get update` OK. O
  "NO-CARRIER" que aparecia antes era só o **cabo desconectado** — não é mais
  preciso mexer em DTS/driver para o Ethernet. DTS que funciona: `emac1` com
  `allwinner,sun50i-h616-internal-emac`, `phy-mode = "rmii"`, `mdio-mux` +
  `ac300_ephy`, `ac300-clk` (PWM5 2 MHz, `clock-names = "ephy","pwm"`) e
  `nvmem-cells = <&ephy_calibration>` (calibração lida: `0x0506`).
  Detalhes em `docs/logs/2026-11-26-ethernet.md`.
- Acesso remoto: **RDP via `xrdp` + `xorgxrdp`** (não VNC: o TigerVNC do
  Debian 13 não tem `vncpasswd`). **Nome fixo: `h20pro.local`** (mDNS/Avahi,
  resolve para o IP atual mesmo se o DHCP mudar; Windows resolve nativo).
  `ssh root@h20pro.local` (chave) ou `mstsc` → `h20pro.local`, usuário
  `glenda`/`glenda` (trocar senha). 1080p, `max_bpp=24`.
  **Desktop padrão = Plan 9**: plan9port em `/opt/plan9port`, `rdap/rio` como
  window manager X11 e `9term` rodando `rc` (`~/.xsession` do `glenda`).
  Detalhes em `docs/logs/2026-11-26-acesso-remoto.md` e
  `docs/logs/2026-11-26-plan9-rio.md`.
- Acesso de **fora da rede**: **Tailscale** (`tailscaled` ativo, nó `h20pro`,
  IP `100.89.228.86`, MagicDNS `h20pro.tail000f1a.ts.net`). Cliente no PC com a
  mesma conta acessa `h20pro` por RDP/SSH de qualquer lugar, sem abrir porta no
  roteador. Detalhes em `docs/logs/2026-11-26-tailscale.md`.
- Restauração do SD: se o rootfs vier de imagem `mkfs`, **preserve o UUID**
  (`f89ac43f-4b93-42f6-8aa3-cc6c777022c1`) ou o `boot.scr` não acha o root e a
  caixa cai no eMMC.
- **`apt upgrade` sobrescreve o nosso DTB** (`linux-dtb-current-sunxi64` grava
  `/boot/dtb/allwinner/sun50i-h313-x96q-lpddr3.dtb`), o que quebra o Ethernet no
  boot seguinte. Os pacotes `linux-dtb-current-sunxi64`,
  `linux-image-current-sunxi64` e `linux-u-boot-x96q-current` estão em
  **`apt-mark hold`**. Se precisar atualizar kernel/DTB: reinstalar
  `dtb/sun50i-h313-x96q-lpddr3-final.dtb` depois do upgrade, conferir o sha
  (`e65d5a38…`), reboot e validar `end0`. Detalhes em
  `docs/logs/2026-11-27-apt-upgrade.md`.
- **APT/mirrors**: componentes completos (`main contrib non-free
  non-free-firmware`, backports e security); Debian em `mirror.uepg.br` com
  fallback `deb.debian.org`. Repositórios extras: **Flathub** (flatpak, apps
  GUI arm64 — LibreWolf instalado) e **Docker CE** (containers). O repo APT do
  LibreWolf está com certificado expirado (usar Flatpak). Detalhes em
  `docs/logs/2026-11-27-apt-mirrors.md`.
- **Nix** (`nix-command flakes`, daemon ativo, 2.36.0) para o catálogo grande
  de pacotes; **JetBrainsMono Nerd Font** em
  `/usr/local/share/fonts/JetBrainsMonoNerd`. Shell padrão: **zsh + oh-my-zsh**
  com tema custom **`rc`** (prompt só `%`); terminal da sessão = **xterm branco**
  com a Nerd Font (`rio -term "xterm -e zsh -i"`, então o `New` do rio abre
  esse terminal). Em `/usr/local/bin` só os comandos do plan9port listados
  (nunca `ls`/`cat`/`grep`). Detalhes em
  `docs/logs/2026-11-27-nix-fonts-zsh.md`.
- WiFi por **dongle USB**: suportado pelo kernel (mt7921u, mt76, mt7601u,
  ath9k_htc, rt2800usb, rtl8xxxu/rtl8192cu). Helper
  `/usr/local/sbin/wifi-connect <SSID> <senha>` (wpa_supplicant +
  systemd-networkd no `wlan0`). Recomendado **MT7921AU** (2.4/5 GHz, mainline);
  evitar RTL8812AU (driver fora do mainline). Detalhes em
  `docs/logs/2026-12-01-wifi-usb.md`.
- WiFi/BT interno: **AICSemi AIC8800D80** (Wi-Fi 6 + BT 5.4), **NÃO é
  UWE5622/AW859A**. **FUNCIONA** (2026-12-01): SDIO `0xc8a1` func1 `0x0082`
  func2 `0x0182`; driver `radxa-pkg/aic8800` (SDIO) fora da árvore, firmware
  `/lib/firmware/aic8800_fw/SDIO/aic8800D80/`; `mmc1` a 50 MHz; 5 GHz VHT
  ~118/48 Mbit/s; BT na UART1 (`/dev/ttyS1`, H4, 1,5 Mbaud, RTS/CTS) via
  `aic8800-bluetooth.service`. Instalar com
  `scripts/install-aic8800.sh artifacts/aic8800` (aceita `ROOT=` para o SD no
  PC). Hoje instalado **só no eMMC**. Detalhes em
  `docs/logs/2026-12-01-wifi-aic8800.md`.
  - Os drivers Unisoc (`uwe5622_bsp_sdio`, `sprdwl_ng`, `sprdbt_tty`), o patch
    `0013-uwe5622…` e os serviços `aw859a-*` são do chip errado: ficam
    bloqueados/mascarados. Não volte a eles.
  - Pinos que continuam valendo: **PG18 = WL_REG_ON** (`regulator-fixed` com
    `enable-active-high`, usado como `vqmmc`), **PG19 = reset** via
    `mmc-pwrseq-simple`, 32 kHz em **PG10** (`clocks = <&rtc 1>`,
    `clock-names = "ext_clock"`).
  - Kernel novo: recompilar com `.work/wifi/aic8800-build.sh` e reinstalar (o
    DTB `-aic8800` fica em `dtb-<versão>/` e é escolhido por `fdtfile=`).
- Não use o DTB/imagem do T95: RAM (DDR3 vs LPDDR3), PMIC (AXP305 vs AXP313a) e pinagem são diferentes. Os drivers são reaproveitáveis; o DTB não.

## Verificação

- Não há suíte de testes. Para scripts: `bash -n scripts/*.sh` (e `shellcheck` se disponível).
- Na caixa: `findmnt -no SOURCE /`; `dmesg | grep -Ei 'hdmi|phy|dwmac|ac300|uwe|sprd'`; `cat /sys/class/drm/card*-HDMI-A-1/status`; `ip link`; `iw dev`.
- Kernel/DTB atualizados no SD pelo build em `../armbian-build`; não invente um fluxo de build neste repo.

## Convenções

- Scripts são Bash com `set -Eeuo pipefail` e mensagens em português; preserve o estilo.
- O foco é Armbian/mainline. Não proponha Android/stock como solução.
