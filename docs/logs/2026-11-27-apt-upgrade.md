# `apt upgrade` e o DTB — o que aconteceu (2026-11-26/27)

## Resposta curta

`apt upgrade` **não** quebra o sistema em si, mas **reinstala
`linux-dtb-current-sunxi64`** e o postinst dele **sobrescreve**:

```
/boot/dtb/allwinner/sun50i-h313-x96q-lpddr3.dtb
```

Esse é o arquivo com o **nosso DTB** (nós AC300/`mdio-mux` → Ethernet). O
pacote gravou um DTB diferente (`997b6366…`); no próximo boot o Ethernet
(de `end0`) deixaria de funcionar.

## O que foi feito

1. Detectado durante o upgrade (sha do DTB mudou de `e65d5a38…` para
   `997b6366…`).
2. Aguardado o apt terminar; DTB restaurado do projeto:
   ```
   scp dtb/sun50i-h313-x96q-lpddr3-final.dtb \
       root@h20pro:/boot/dtb/allwinner/sun50i-h313-x96q-lpddr3.dtb
   ```
   sha conferido: `e65d5a38c5bdac2606299e1cb94045a5504aa116ac9860fae1e667856a60a8fa`
3. Pacotes segurados para não acontecer de novo:
   ```
   apt-mark hold linux-dtb-current-sunxi64 linux-image-current-sunxi64 linux-u-boot-x96q-current
   ```
4. Reboot testado: sobe do SD, `end0` UP com IP, internet ok, `xrdp`/`ssh`/
   `tailscaled`/`avahi` ativos, Tailscale com os dois nós.

## Estado atual

```
apt-mark showhold:
  linux-dtb-current-sunxi64
  linux-image-current-sunxi64
  linux-u-boot-x96q-current
apt list --upgradable -> 0
```

## Regra para o futuro

- `apt upgrade`/`apt full-upgrade` de **outros** pacotes é seguro (os três
  acima estão em hold).
- Se algum dia for preciso atualizar **kernel/DTB**, depois do upgrade:
  1. reinstalar o DTB do projeto em
     `/boot/dtb/allwinner/sun50i-h313-x96q-lpddr3.dtb`;
  2. conferir o sha (`e65d5a38…` para o DTB atual);
  3. reboot e conferir `ip -br link` (`end0` UP) e o link 100M;
  4. manter o hold de novo.
- O backup do SD (rootfs + 32 MB do bootloader) está em
  `/home/hashfall/armbian-sd-backup/`.
