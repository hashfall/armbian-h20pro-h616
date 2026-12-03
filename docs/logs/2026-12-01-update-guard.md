# Proteção contra updates do Armbian (2026-12-01)

Script: `scripts/install-update-guard.sh` (rodado na caixa, sistema no eMMC).

## O que um update quebraria (levantado na caixa)

| pacote | efeito se atualizar/reinstalar |
|---|---|
| `linux-dtb-current-sunxi64` | `preinst` faz `rm -rf /boot/dtb-<versão>`: some o DTB do Ethernet (`e65d5a38…`) e o do Wi-Fi (`-aic8800`, `7e8d97dc…`) |
| `linux-u-boot-x96q-current` | `postinst` chama `write_uboot_platform` no disco do root (**eMMC**); o binário do pacote (`c50c9c97…`) **não** é o U-Boot que funciona |
| `linux-image-current-sunxi64` | troca o kernel com patches (HDMI etc.); `aic8800_*.ko` (fora da árvore) não carregam mais |
| `armbian-bsp-cli-x96q-current` | **não tinha hold** e já havia update (trunk.152); `postinst` com `BOOTSCRIPT_FORCE_UPDATE=yes` sobrescreve `boot.cmd`/`boot.scr` |
| `armbian-config` | tem menu que faz `apt-mark unhold` e atualiza kernel |
| `armbian-firmware`, Mesa, Debian | sem conflito (firmware AIC deles fica em `/lib/firmware/aic8800/`, o nosso em `aic8800_fw/`) |

`unattended-upgrades` não está instalado (o `apt-daily-upgrade.timer` não faz nada).

## Camadas instaladas

1. **Pin** `/etc/apt/preferences.d/90-h20pro-freeze`: `linux-image-*`,
   `linux-dtb-*`, `linux-headers-*`, `linux-u-boot-*`, `armbian-bsp-cli-*` com
   `Pin-Priority: -1` (+ `apt-mark hold`). Resultado: `Candidate: (none)`;
   nem `apt install --allow-change-held-packages …` consegue.
2. **Hook** `/etc/apt/apt.conf.d/05-h20pro-guard` →
   `/usr/local/sbin/h20pro-apt-guard` (`DPkg::Pre-Install-Pkgs`): recusa
   qualquer `.deb` desses nomes que passe pelo apt (inclusive
   `armbian-config` e `apt install ./arquivo.deb`). Testado com um pacote
   falso `linux-image-h20guard-test`: bloqueado; com `H20PRO_UNFREEZE=1`
   passa.
3. **Autoverificação** `h20pro-selfcheck.service` (todo boot) +
   `/usr/local/sbin/h20pro-selfcheck`: confere U-Boot do eMMC, `boot.cmd`,
   `boot.scr`, `fdtfile`, os dois DTBs, `Image`, `aic8800_fdrv.ko`, versões
   dos pacotes congelados, pin/hook, DT em uso (mmc1 50 MHz, emac1), driver,
   `wlan0` e `/home/glenda` no SD. Estado esperado em
   `/etc/h20pro/expected.conf`. Resultado em `/run/h20pro-selfcheck.txt`;
   falha → unit `failed` + aviso no login SSH (`/etc/update-motd.d/99-h20pro-selfcheck`).
   Teste negativo (U-Boot com sha falso): `FALHA` + rc 1.
4. **Snapshot** em `/home/glenda/.h20pro-backup/<data>/` (root, 700; link
   `ultimo`): `emmc-0-4MiB.bin` (MBR + U-Boot), `sistema.tar` (`/boot`,
   `/lib/modules/<kver>`, `/etc`, `/lib/firmware/aic8800_fw`,
   `/usr/local/{sbin,bin}`), `pacotes.txt`, `expected.conf`, `SHA256SUMS`
   (203 MB). Restauração: `sudo h20pro-restore --listar | --boot | --uboot`.

## O que fica livre

`apt upgrade` normal continua funcionando para todo o resto (Debian,
`armbian-firmware`, `armbian-config`, Mesa, `base-files`, Docker, Tailscale…).

## Limites (o que não dá para "garantir")

- `dpkg -i` direto (sem apt) não passa pelo hook — mas o selfcheck acusa no
  boot seguinte.
- Upgrade de release do Debian (trixie → forky) está fora do escopo.
- Se um update impedir o boot, o `h20pro-restore` não roda (precisa do sistema
  de pé): a recuperação é pela UART/U-Boot ou montando o eMMC a partir de
  outro sistema.

## Atualização deliberada do kernel (quando quiser)

1. Compilar no PC (`../armbian-build`, `scripts/build-kernel.sh`) e
   recompilar o AIC8800 contra a árvore nova (`.work/wifi/aic8800-build.sh`).
2. Na caixa: `sudo H20PRO_UNFREEZE=1 apt install --allow-change-held-packages ./linux-*.deb`
   (o pin só vale para o repositório; `.deb` local entra com a variável).
3. Reinstalar o DTB do Ethernet no `dtb-<nova>/`, rodar
   `scripts/install-aic8800.sh` (com `KVER=<nova>`).
4. Reboot, `h20pro-selfcheck`, e então `sudo ./install-update-guard.sh` de
   novo para gravar o novo "estado bom" e um snapshot novo.
