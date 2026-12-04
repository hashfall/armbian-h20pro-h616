# 2026-12-04 — /nix e Docker no SD (bind mount)

Motivo: o `/` (eMMC, 7,1 GB) estava em 84%. O nix-store e as imagens de
container lotam o eMMC rápido.

Script: `scripts/move-nix-docker-to-sd.sh` (já executado na caixa; recusa
rodar de novo se o `fstab` já tiver as entradas).

## O que mudou

- Dados no SD: `/home/glenda/.h20pro-store/{nix,docker,containerd}` (root:root).
- `/etc/fstab` (backup em `/etc/fstab.bak-<data>`):

  ```
  /home/glenda/.h20pro-store/nix         /nix                 none bind,nofail,x-systemd.requires-mounts-for=/home/glenda 0 0
  /home/glenda/.h20pro-store/docker      /var/lib/docker      none bind,nofail,x-systemd.requires-mounts-for=/home/glenda 0 0
  /home/glenda/.h20pro-store/containerd  /var/lib/containerd  none bind,nofail,x-systemd.requires-mounts-for=/home/glenda 0 0
  ```

- O `/nix` **não pode ser symlink** (o Nix recusa), por isso o bind mount.
  Para manter igual, o Docker também usa bind mount, e o `daemon.json` não foi alterado.
- `nix-daemon.socket`, `nix-daemon.service` e `/etc/tmpfiles.d/nix-daemon.conf`
  eram **links para dentro do `/nix`**. Com o `/nix` vindo do SD, o systemd
  não acharia as units no boot (elas carregam antes do SD montar). Viraram
  cópias reais. O `ExecStart` aponta para
  `/nix/var/nix/profiles/default/bin/nix-daemon` (sobrevive a upgrade/GC).
  Ao atualizar o Nix, recopie as units do profile se elas mudarem.
- Drop-ins `docker.service.d/h20pro-sd.conf` e `containerd.service.d/h20pro-sd.conf`
  com `RequiresMountsFor=/var/lib/docker /var/lib/containerd`.
  Na data desta mudança, o Docker **ainda não estava instalado** (só o repo `docker.sources`).
  Ao instalar, ele já grava no SD.

## Validação

- `rsync -n` entre o `/nix` antigo e o novo: idêntico (só o socket do daemon difere).
- `nix store info --store daemon` OK (2.36.0, Trusted 1). O `nix-store --verify` não reportou erro.
- `nix.mount` requer `home-glenda.mount`; `nix-daemon.socket` vem `After=nix.mount`.
- `/nix.old-emmc` apagado. `/`: 84% → 74% (1,9 GB livres).
- Falta validar um reboot real.

## Sem o SD

O `/nix` e o `/var/lib/docker` ficam vazios no eMMC e não montam
(`nofail`). Nesse caso, `nix-daemon`, `docker` e `containerd` não sobem, e o resto boota normal.

## Próximo candidato

`/var/lib/flatpak` = 1,7 GB (o maior item do eMMC depois de `/usr`).
