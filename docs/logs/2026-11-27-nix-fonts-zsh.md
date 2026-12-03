# Nix, Nerd Fonts e shell padrão (zsh com tema "rc")

## Nix (nixpkgs) — catálogo grande, isolado do apt

- Instalado em modo **daemon** (multi-user): `/nix`, usuários `nixbld*`,
  `nix-daemon` ativo; `nix --version` → **2.36.0**.
- `/etc/nix/nix.conf`: `experimental-features = nix-command flakes`.
- Teste real: `nix shell nixpkgs#hello -c hello` → `Hello, world!`.

```
nix search nixpkgs <termo>
nix shell nixpkgs#<pkg> -c <cmd>
nix profile install nixpkgs#<pkg>
```

## Shell padrão: zsh + oh-my-zsh, com tema que imita o rc

- `glenda` → `/usr/bin/zsh`; `~/.oh-my-zsh` instalado.
- **Tema custom `rc`** (`~/.oh-my-zsh/custom/themes/rc.zsh-theme`): prompt só com
  `% `, como o rc do Plan 9.

```zsh
# Imita o prompt do rc do Plan 9: apenas "% "
PROMPT='%% '
```

- `~/.zshrc`: `ZSH_THEME="rc"`, `plugins=(git)`.
- `root` continua em bash.

## Terminal: xterm branco com Nerd Font

`~/.Xresources` (carregado pelo `.xsession` via `xrdb -merge`):

```
XTerm*faceName: JetBrainsMono Nerd Font
XTerm*faceSize: 11
XTerm*utf8: 1
XTerm*background: white
XTerm*foreground: black
XTerm*geometry: 150x45
XTerm*loginShell: false
```

- JetBrainsMono NF em `/usr/local/share/fonts/JetBrainsMonoNerd/`.
- O 9term (plan9port) usa fontes bitmap do Plan 9 — glifos Nerd não aparecem
  nele; por isso o terminal da sessão é o **xterm**.

## Sessão RDP (`~/.xsession`)

```sh
#!/bin/sh
export PLAN9=/opt/plan9port
export PATH=$PATH:$PLAN9/bin
export DISPLAY=${DISPLAY:-:10.0}
export XAUTHORITY=${XAUTHORITY:-$HOME/.Xauthority}
xrdb -merge "$HOME/.Xresources" >/dev/null 2>&1
# rio (WM do Plan 9); "New" abre xterm branco com zsh
rio -term "xterm -e zsh -i" &
sleep 1
wallpaper-watch &
xterm -e zsh -i &
wait
```

**`New` do rio** (botão 3 no fundo) abre `xterm` com zsh. Sem `-term`, o rio
abriria `9term`.

## Correções que valem lembrar

- **xrdp ignorava o `~/.xsession`**: no trixie o `USERXSESSION` não é definido e
  `/etc/X11/Xsession` caía no `xfce4-session`. `/etc/xrdp/startwm.sh` foi
  patchado (backup `startwm.sh.bak`) para `exec "$HOME/.xsession"` quando
  existir.
- **Wallpaper**: `wallpaper-watch` reaplica `feh --bg-fill` quando a resolução
  muda, usando `xrandr --current | head -1 | cut -d, -f2` (o `sed` anterior não
  casava) e aplicando também na primeira volta.
- **Symlinks do plan9port**: só `rc 9term acme sam samterm mk 9p 9pfuse fontsrv
  devdraw plumb 9pserve page 9c 9l 9a 9ar 9nm 9objdump rio xshove` vão para
  `/usr/local/bin`. Ligar `bin/*` inteiro sombreia `ls`, `cat`, `grep` etc. com
  as versões do Plan 9 (e `ls -la` quebra).

Comprovante: `artifacts/zsh-rc-theme.png` (xterm branco com prompt `%`).
