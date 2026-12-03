# APT — mirrors e componentes (2026-11-27)

## Diagnóstico

Os componentes **já estavam completos**:

- Debian (`/etc/apt/sources.list.d/debian.sources`):
  `main contrib non-free non-free-firmware` em `trixie`, `trixie-updates`,
  `trixie-backports` e `trixie-security`.
- Armbian: `main trixie-utils trixie-desktop` (beta).
- Tailscale: `main`.
- Armbian config: `main`.

Ou seja, não faltava "mirror"; faltava velocidade/redundância.

## Medições (da caixa, `Packages.xz`, 2 MB de range)

| Mirror | Velocidade |
|---|---|
| `mirror.uepg.br/debian` | **5.08 MB/s** |
| `deb.debian.org/debian` (CDN) | 4.44 MB/s |
| `ftp.br.debian.org/debian` | 3.92 MB/s |

## Configuração aplicada

`/etc/apt/sources.list.d/debian.sources` (backup em `.bak`):

```
Types: deb
URIs: http://mirror.uepg.br/debian http://deb.debian.org/debian
Suites: trixie trixie-updates trixie-backports
Components: main contrib non-free non-free-firmware

Types: deb
URIs: http://deb.debian.org/debian-security http://security.debian.org
Suites: trixie-security
Components: main contrib non-free non-free-firmware
```

- Dois URIs por stanza: o apt usa o primeiro e cai no segundo se falhar
  (redundância).
- O repositório Armbian (`beta.armbian.com`) redireciona para um espelho
  geográfico (`fi.mirror.armbian.de` no momento) — já é automático.

## Verificação

```
apt-get update  -> 14.4 MB em 4 s (~3.9 MB/s), sem erros
apt-cache policy firmware-misc-nonfree -> Candidate 20250410-2  (non-free ok)
apt-cache policy armbian-firmware      -> 26.11.0-trunk.146
apt list --upgradable -> 0
apt-get -s upgrade    -> nada a Inst/Conf
apt-mark showhold     -> os 3 pacotes de kernel/DTB/U-Boot seguem em hold
```

## Se quiser mais repositórios

Os básicos já cobrem o sistema. Coisas opcionais, só se houver uso:

- **Flathub** (`flatpak`) — apps gráficos sandbox, se for usar desktop pesado.
- **Docker** (repo próprio) — containers.
- **Debian Multimedia** — codecs/ferramentas de mídia (não é oficial).

Nada disso é necessário para o uso atual (RDP/Plan 9/Ethernet).

## Repositórios extras adicionados (2026-11-27)

### Flathub (app catalog grande, arm64)

```
apt install flatpak
flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
```

Instalar app: `flatpak install flathub <id>` / rodar: `flatpak run <id>`.
Primeiro app instala o runtime (`org.freedesktop.Platform/aarch64`).

Instalado como prova: **LibreWolf** `io.gitlab.librewolf-community` 161.0-1
(475 MB, aarch64).

### Docker CE (containers — qualquer software)

`/etc/apt/sources.list.d/docker.sources` (chave em
`/usr/share/keyrings/docker-archive-keyring.gpg`):

```
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: trixie
Components: stable
Architectures: arm64
```

`apt-cache policy docker-ce` → candidato `5:29.10.1-1~debian.13~trixie`.
Instalar com `apt install docker-ce docker-ce-cli containerd.io`.

### LibreWolf pelo APT: não dá (hoje)

O repositório oficial `deb.librewolf.net` está com **certificado TLS
expirado** (notAfter 14/09/2026) — `apt update` falha nele. Por isso o
`librewolf.sources` foi removido e o LibreWolf veio por Flatpak.

### deb-multimedia: deixado de fora de propósito

O repo usa a suite `trixie` (mesmo nome do Debian), o que exige pinning por
origin e pode sobrescrever libs de mídia do sistema. O `non-free` do Debian já
cobre os codecs principais; não vale o risco.

