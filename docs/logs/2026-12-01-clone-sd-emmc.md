# Clone do SD para o eMMC (2026-12-01)

Feito a pedido explícito do usuário (o conteúdo antigo do eMMC podia ser
sobrescrito). O SD **não foi alterado**: a origem foi um bind mount read-only
do `/`, e script/log ficaram em `/run/emmc-clone` (tmpfs).

- Script: `scripts/clone-sd-to-emmc.sh --sim-apagar-emmc` (rodado com
  `systemd-run --unit=emmc-clone /bin/bash ...`; `/run` é `noexec`).
- Log completo: `docs/logs/2026-12-01-clone-sd-emmc.log`.

## O que foi feito

1. Bootloader do SD (8 KiB .. 4 MiB) copiado byte a byte para o eMMC
   (sha256 `3af6e483…`, conferido). É o mesmo U-Boot que já tinha bootado
   pelo eMMC em 2026-11-23.
2. MBR do eMMC: 1 partição `start=8192` até o fim, **disk-id novo
   `0xd125ac40`** (o SD continua `0x8b9de8b7`).
3. ext4 novo com as mesmas features do SD, `-m 1`, **UUID novo
   `33dff017-47a2-466f-8096-4033c4e147f9`**.
4. `rsync -aHAXx` em dois passos (5,67 GB, ~8 MB/s, ~13 min).
5. `fstab` e `boot/armbianEnv.txt` do eMMC apontam para o UUID novo;
   `/etc/h20pro-clone-info` marca a cópia.

Antes disso, o eMMC tinha **o mesmo UUID e o mesmo PARTUUID do SD** (sobra do
instalador antigo), o que deixava o `root=UUID=f89ac43f…` ambíguo. Agora não
há mais colisão.

## Verificação

- Diferenças finais SD × eMMC: só `fstab`, `armbianEnv.txt`, clone-info e
  arquivos vivos (`.xorgxrdp.10.log`, `timesync/clock`).
- `e2fsck -fn`: limpo, 186543 inodes.
- Boot **sem o SD**: `findmnt / = /dev/mmcblk2p1` (UUID `33dff017…`), kernel
  6.18.65, `end0` com 192.168.0.219, Tailscale, ssh, xrdp e avahi ativos,
  HDMI `connected`, nenhuma unit falhou. Uso: 5,8G de 7,1G (1,3G livres).
- `ubootpart=` sai vazio no boot pelo eMMC (o `boot.cmd` lê `mmc 0:1`, que é
  o SD ausente). Inofensivo.

## Como escolher o sistema

- **Com o SD inserido**, o BROM boota o SD (sistema original, `mmcblk0p1`).
- **Sem o SD**, boota o clone no eMMC (`mmcblk2p1`).
- Os dois sistemas são independentes a partir de agora (mesmo hostname,
  chaves SSH e nó Tailscale; só um roda por vez).
