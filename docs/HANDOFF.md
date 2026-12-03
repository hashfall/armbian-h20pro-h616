# HANDOFF — continuar em outro PC

Tudo que é necessário para reproduzir o trabalho está **neste repositório**.
Arquivos grandes ficam em `artifacts/` (kernel pronto) e o firmware stock em
`H20 PRO 5G_20240409.zip` (raiz).

## 1. Hardware

- TV box **X96Q LPDDR3 / H20 Pro**, SoC **Allwinner H616 (H313)**, 1 GiB.
- PMIC **AXP313A**; eMMC 8 GB; SD de 64 GB.
- Monitor 2K na HDMI; UART em `ttyS0` **115200 8N1**.
- **Regra do projeto: boot e sistema somente pelo SD; eMMC intocado.**

## 2. Repositórios e versões

| item | valor |
|---|---|
| framework de build | `armbian/build` (clone `--depth 1`, commit `1ce67c2`) |
| kernel | stable `linux-6.18.y`, commit `fd7cfd39c885` (o build busca sozinho) |
| família | `sunxi64`, board `x96q`, release `trixie`, `KERNEL_ONLY=yes` |
| firmware stock analisado | `H20 PRO 5G_20240409.zip` (sha256 começa com `64ce8ddd…`) |

O build fica em `../armbian-build` (fora do repo); ele é recriado pelo
`scripts/build-kernel.sh`.

## 3. Preparar o PC

```bash
sudo ./scripts/setup-host.sh
```

Instala Docker, `qemu-user-static` (ou `qemu-user-binfmt` em releases novas,
como Ubuntu 26.04), `dtc` e registra o binfmt **estático** de aarch64
(necessário para `chroot` no rootfs do SD). Testado em Arch/CachyOS e em
Ubuntu 26.04.

### WSL2 (Windows)

O WSL2 não vê USB por padrão. Use `usbipd-win`:

```powershell
winget install dorssel.usbipd-win
usbipd list
usbipd bind --busid 1-8      # admin, uma vez (CP2102 = UART)
usbipd bind --busid 1-9      # admin, uma vez (leitor de SD)
usbipd attach --wsl --busid 1-8
usbipd attach --wsl --busid 1-9
```

Dentro do WSL aparecem `/dev/ttyUSB0` (UART CP2102) e `/dev/sde1` (SD).
`wsl --mount` não serve para dispositivos USB e exige elevação.

## 4. Patches (ordem léxica = ordem de aplicação)

| patch | o que faz |
|---|---|
| `0003-drm-sun4i-tcon-pad-select.patch` | liga o pad-select do TCON (redundante no 6.18, inofensivo) |
| `0005-drm-sun4i-h616-hdmi-phy-stock-tables.patch` | **97 entradas** de PLL/terminação extraídas do kernel stock (phy301) |
| `0006-drm-bridge-dw-hdmi-select-phy-i2c.patch` | escreve `JTAG_PHY_CONFIG (0x3034)=0x10` antes de configurar a PHY |
| `0010-drm-sun4i-hdmi-phy-debug.patch` | **diagnóstico**: readback I2C da PHY, estado no power-on, clock TMDS real |
| `0011-drm-sun4i-hdmi-phy-reset-pulse.patch` | **correção**: pulso real de reset na PHY (deassert → assert → deassert) |
| `0012-drm-sun4i-h616-hdmi-phy-stock-config.patch` | **correção**: `configure_phy` H616 fiel ao phy301 (sem 0x13/0x05, SVSRET, MSM em 594 MHz) |

`0005`/`0006` vêm da engenharia reversa do stock (ver
`docs/hdmi-stock-re.md`). `0010`/`0011` podem ser removidos quando o HDMI
estiver estável. O suporte H616 base vem do patch do próprio Armbian
(`patches.drm/0039`), aplicado antes dos userpatches.

## 5. Compilar

```bash
./scripts/build-kernel.sh
# debs em ../armbian-build/output/debs/
```

Ou manualmente:

```bash
cd ../armbian-build
./compile.sh kernel BOARD=x96q BRANCH=current RELEASE=trixie \
  BUILD_MINIMAL=yes KERNEL_ONLY=yes KERNEL_CONFIGURE=no DOCKER=yes
```

## 6. Instalar no SD (pelo PC)

1. Desligue a caixa e ponha o SD no PC.
2. `lsblk` para conferir o dispositivo (ex.: `/dev/mmcblk0p1`).
3. 

```bash
sudo ./scripts/install-kernel-to-sd.sh /dev/mmcblk0p1
```

O script monta, instala `linux-image`/`linux-dtb`, gera initramfs/uInitrd,
grava `dtb/sun50i-h313-x96q-lpddr3-final.dtb` e desmonta. Sem argumento, ele
procura um SD removível de 30–90 GB com ext4 e hostname `h20pro`.

Artefatos prontos (sem rebuild): `artifacts/linux-image-*.deb` e
`artifacts/linux-dtb-*.deb`.

## 7. DTB final

`dtb/sun50i-h313-x96q-lpddr3-final.dts` → `.dtb` contém:

- PHY H616 (`allwinner,sun50i-h616-hdmi-phy`);
- limites de MMC (25 MHz, sem DDR/1.8 V) para o SD/eMMC desta caixa;
- pinctrl do DDC (`PI0/PI1/PI2` em função `hdmi`);
- resets iguais ao DTB vendor.

Regerar:

```bash
dtc -I dts -O dtb -o dtb/sun50i-h313-x96q-lpddr3-final.dtb \
    dtb/sun50i-h313-x96q-lpddr3-final.dts
```

## 8. Diagnóstico na caixa

UART (ferramenta incluída): `tools/uart.py -t 5 'comando'`.

```bash
uname -r
cat /sys/class/drm/card0-HDMI-A-1/status
cat /sys/class/drm/card0-HDMI-A-1/modes
tail -400 /var/log/kern.log | grep -iE 'hdmi|phy|pll|edid'
```

Regmap em debugfs:

```bash
cat /sys/kernel/debug/regmap/6000000.hdmi/registers
cat /sys/kernel/debug/regmap/6010000.hdmi-phy-phy/registers
```

O kernel com `0010` imprime:

```
PHY readback: 00=.. 05=.. 06=.. 09=.. 0e=.. 10=.. 13=..
PHY power_on: mpixel=.. conf0=.. stat0=.. clkdis=.. phyrstz=..
PHY lock loop: i=.. val=.. stat0=..
```

## 9. Estado em 2026-11-20

- Boot SD, UART, SSH local e eMMC intocado OK.
- HDMI: `PHY PLL failed to lock`.
  - O readback provou que a configuração I2C da PHY **chega** (valores lidos
    iguais aos escritos) e que a PHY está ligada (`conf0=0x2e`).
  - O PLL não trava em 65 MHz nem em 172,78 MHz (500 ms de espera).
  - EDID lê tudo zero e o DDC (`/dev/i2c-1`) dá EAGAIN; o vendor usa
    `hdmi_skip_bootedid=1`, então EDID pode não existir nesta caixa.
  - Aplicados agora: tabelas exatas do stock (0005) + select I2C/JTAG (0006)
    + reset pulse (0011). **Falta testar.**
- Se ainda falhar: próximo passo documentado em `docs/hdmi-stock-re.md` §6 —
  `configure_phy` específico de H616 que não escreve 0x13/0x05 e usa
  `MSM_CTRL=0x8006` em 594 MHz.

## 10. Segurança

- Não rode `scripts/emmc-install.sh`; não crie
  `/boot/emmc-install/allow-emmc-install`.
- Não escreva em `mmcblk2`, `mmcblk2boot0/1`.
- Confirme `findmnt -no SOURCE /` = `/dev/mmcblk0p1` antes de qualquer ajuste.
- Sempre `sync` + `umount` antes de tirar o SD do PC.

## 11. Registro — 2026-11-20 (última gravação no SD)

**Build instalado no SD:** `6.18.64` hash
`6.18.64-Sfd7c-D7c7d-Pf987-C42c5-Hfaa2-HK01ba-Vc222-Bdf9b-R448a`
(`linux-image`/`linux-dtb` em `artifacts/`).

Patches aplicados nesse build:

- `0003` pad-select;
- `0005` tabelas stock (97 entradas, phy301);
- `0006` `JTAG_PHY_CONFIG = 0x10`;
- `0010` debug/readback;
- `0011` pulso de reset da PHY.

**Evidência de gravação (PC):**

- `dpkg -i` no SD concluiu, `update-initramfs`/`uInitrd` gerados;
- DTB gravado com md5 `b0b9993961fbaa05bd7701fd97212522`, igual ao
  `dtb/sun50i-h313-x96q-lpddr3-final.dtb`;
- script terminou com `INSTALACAO_OK` e desmontou o SD.

Uma tentativa posterior de montar `/dev/mmcblk0p1` no PC falhou com
`can't read superblock` **porque o cartão já estava na caixa** (dmesg:
`mmc0: card 0001 removed`). Não é falha de gravação.

**Pendente/observação:** a caixa subiu com esse SD, mas a leitura do UART
voltou apenas sequências de terminal (`[!p]104...[6n`), sem prompt nem log.
Falta capturar:

```
uname -r
tail -400 /var/log/kern.log | grep -iE 'PHY (init state|power_on|lock loop|readback)|PLL|EVENT|EDID'
cat /sys/class/drm/card0-HDMI-A-1/status
```

para confirmar se o PLL travou com as tabelas stock + select I2C/JTAG.

**Regra:** não iniciar outro build até registrar/avaliar este resultado.

## 12. Resultado do build Pf987 (lido do box em 2026-11-20)

Log completo: `docs/logs/2026-11-20-pf987.md`.

- `uname -r` = `6.18.64-current-sunxi64`; root = `/dev/mmcblk0p1` (SD);
  DTB md5 = `b0b99939…`; HDMI `connected`; EDID = 0 bytes.
- **Patch 0005 aplicado**: readback da PHY mudou de
  `06=0040 09=8039 0e=022b 10=0019` para
  `06=0051 09=8009 0e=0230 10=001b`.
- **Patch 0006 aplicado** (JTAG/I2C) e **não resolveu**.
- I2C da PHY funciona: o readback devolve exatamente os valores escritos.
- PLL continua sem travar (100 × 5 ms) em 172,78 MHz:
  `stat0=00`, `conf0=2e`.
- **O pulso de reset (0011) não foi aplicado**: `reset_control_assert()`
  dispara `WARNING ... reset/core.c:483` porque o bootloader deixou o reset
  deassertado e o driver nunca chamou `deassert()` (contador 0). Os
  registradores externos da PHY seguem iguais aos do bootloader
  (`ana1=00000f80 ana2=0c0040d8 ana3=02700203 pll1=000c6023`).

**Próximo build (em PC mais potente):**

1. corrigir o reset: `deassert()` antes de `assert()` (ou
   `reset_control_reset()`), para realmente pulsar a PHY;
2. se ainda falhar, `configure_phy` específico de H616 fiel ao stock:
   não escrever 0x13/0x05, alternar SVSRET por modo e usar
   `MSM_CTRL=0x8006` em 594 MHz (`docs/hdmi-stock-re.md` §6);
3. manter `0005`/`0006` e o debug `0010`.

Não iniciar build até isso ser feito no PC mais potente.

## 13. Continuar sem os arquivos grandes

Sim. O repositório é autossuficiente para o trabalho de kernel/patches; os
arquivos grandes são **regeneráveis ou dispensáveis**:

| arquivo | tamanho | precisa? | como obter/regenerar |
|---|---:|---|---|
| `H20 PRO 5G_20240409.zip` | 1,24 GB | não para o passo atual | o que importava (tabelas phy301, sequência, JTAG) já está em `docs/` e nos patches `0005`/`0006`. Só volte a precisar se for extrair mais do BSP stock |
| `artifacts/*.deb` | ~178 MB | não | `scripts/build-kernel.sh` recompila (rede + ~20–30 min + ~20 GB de disco) |
| `armbian-build/` | 18 GB | não | o script clona `armbian/build` de novo e aplica os patches |
| SD com Armbian | — | sim, para testar | use o SD atual ou grave de novo a imagem X96Q LPDDR3 |

O firmware stock, se precisar, está publicado em sites de firmware
(androidpctv, “Hongtop H20PRO H616”); confira o sha256 começando por
`64ce8ddd…`. O kernel compilado no teste foi o stable `linux-6.18.y` commit
`fd7cfd39c885`.

**Receita em um PC novo (sem copiar nada grande):**

```bash
git clone https://github.com/hashfall/armbian-h20pro-h616
cd armbian-h20pro-h616
sudo ./scripts/setup-host.sh
./scripts/build-kernel.sh          # clona ../armbian-build e compila
sudo ./scripts/install-kernel-to-sd.sh /dev/mmcblk0p1
```

O que **não** é regenerável sozinho: o estado do SD (sistema já configurado,
credenciais, rootfs expandido). Se o SD for perdido, grave a imagem Armbian
X96Q LPDDR3 de novo e reaplique login/rootfs.

Para repetir exatamente o build, fixe o commit do kernel:

```bash
KERNELBRANCH=commit:fd7cfd39c885 ./scripts/build-kernel.sh
```

## 14. Build P3e11 (2026-11-20) — reset retido da PHY

- Build **ok**: `6.18.64-...-P3e11-...`, instalado no SD; o U-Boot confirmou
  a Image nova (35.326.464 bytes).
- O `0012` reproduz o reset do BSP phy301: asserta `PHYRSTZ` enquanto
  `TXPWRON=0`, `PDDQ=1` e `SVSRET` vai de 0 para 1; só então libera o reset,
  escreve os registradores I2C e liga com `PDDQ=0` antes de `TXPWRON=1`.
- **Resultado: o PLL da PHY continua sem travar** — em 172,78 MHz **e** em
  65 MHz. O teste de 65 MHz usou clock exato, tabela stock correta
  (`06=0072 10=0008 15=0003 19=0004 09=8009 0e=0232`) e `stat0=00`.
- O `PLL_VIDEO0` da CCU está **lockado** (`pll0=b8004002 lock=1`) e o clock
  HDMI está habilitado; o dump completo dos 32 registradores I2C da PHY bate
  com o stock. A sequência completa reexecutada com clock já estável também
  falhou.
- **O que sobrou é hardware/clock de referência da PHY**: o DTB stock foi
  extraído e mostra `ddc_en_io_ctrl=0`/`power_io_ctrl=0` (não há GPIO de
  DDC/power); `hdmi_power0/1` são nomes de regulator que não existem como
  nós no DTB vendor (as rails do PMIC já estão ligadas). `HPD=0`/`EDID=0`
  **não** é culpa do monitor/cabo (conhecidos bons; testados no notebook).
- Relatório completo: `docs/logs/2026-11-20-p3e11.md`.
- **Não iniciar outro build** sem prova de hardware ou port do BSP vendor.

## 15. Parada em 2026-11-20 (atualizada em 2026-11-23)

- SD com kernel **6.18.65 (P34a2)** e DTB corretos; `/boot/armbianEnv.txt`
  foi restaurado para `video=HDMI-A-1:1920x1080@60e`.
  O kernel 6.18.65 instalado ainda contém o bypass `0013` (removido de
  `patches/`; um build limpo futuro o tira).
- `artifacts/` com os debs `P3e11`.
- Scripts corrigidos: seleção do deb mais novo no
  `install-kernel-to-sd.sh` e suporte a Ubuntu 26.04 no `setup-host.sh`.
- Regra registrada no `AGENTS.md`: monitor/cabo são conhecidos bons; não
  re-perguntar nem culpar o cabo/monitor por `HPD=0`/`EDID=0`.
- **Firmware stock baixado** (`64ce8ddd…`) e `sunxi.fex`/`sys_config.fex`
  extraídos em `.work/stock/`. O nó HDMI vendor tem
  `hdmi_power0="vcc-hdmi"`, `hdmi_power1="vdd-hdmi"`, `ddc_en_io_ctrl=0`,
  `power_io_ctrl=0`.
- **Build 6.18.65/P34a2 com `0013` (bypass STR_STATUS):** bootou com
  `STR_STATUS=0x0020` e o bypass aplicado; `fb0=1024x768`, connector
  `enabled/On`, **monitor preto**. O bit5 não é o lock; `0013` é falso e foi
  removido de `patches/`.
- **Testes de módulo feitos (2026-11-23, sem build):**
  - ANA/REXT (`0x6010004=0x80c00000`, `0x6010000=1`): sem lock.
  - `ENHPDRXSENSE=0` (conf0 `0x2a`): sem lock.
  - HEAC pós-reset (`0x01`): volta a `0x41` depois da sequência; sem lock.
  - `PHY_STAT0=0x00`, `heac=0x41`; `STR_STATUS` (I2C `0x1f`) = `0x0020`
    (não é o lock).
- **Candidatos esgotados:** tabela, JTAG, reset, clock, REXT, HPD sense,
  HEAC e bypass de `STR_STATUS`.
- **Incidente:** a caixa subiu pelo eMMC (`root@x96q`, 6.18.63) porque o SD
  estava no leitor do PC. Só `/tmp` foi criado/removido e o eMMC foi
  desligado limpo; nenhum pacote/DTB alterado. Conferir sempre
  `findmnt -no SOURCE /`.
- **Retomar por:** prova de hardware no conector HDMI (5 V/HPD e, se
  possível, clock TMDS) ou port do `phy_initialize`/`hdmi_configure` do BSP
  vendor para o mainline. Não repetir as tentativas já descartadas.
