# Regras mestras — armbian-h20pro-h616

Estas regras são **permanentes** e valem para toda sessão de trabalho neste
projeto. Elas têm prioridade sobre qualquer suposição, heurística ou "boa
prática" genérica.

## 1. FEL é proibido

- **Nunca** mencione FEL, `sunxi-fel`, modo FEL, recuperação por FEL, nem
  sugira usá-lo — nem como hipótese, nem como plano B, nem em lista de
  alternativas.
- Se o boot quebrar, a recuperação é por **SD** (ler/gravar o cartão no PC) e
  pela **UART**. Ponto.

## 2. A UART está sempre ligada e correta

- **TX, RX e GND estão sempre conectados e bons.** Não pergunte, não peça para
  conferir, não sugira trocar fios, adaptador ou solda.
- Se a serial ficar muda, a causa é **do lado da caixa** (energia, boot, kernel,
  driver) ou do enlace USB do PC — nunca da fiação da placa.
- Antes de concluir "serial muda", verifique o enlace USB no host
  (`usbipd list`, `/dev/ttyUSB*`). Se o adaptador caiu, reanexe e continue; não
  peça nada ao usuário por causa disso.
- Não peça ao usuário para "ligar a caixa" mais de uma vez pelo mesmo motivo.
  Se já foi feito, trabalhe com a evidência que existe.

## 3. Fatos de hardware já confirmados (não re-perguntar)

- Monitor 2K e cabo HDMI são **conhecidos bons** (testados no notebook).
- **Desde 2026-12-01 (decisão do usuário):** a caixa boota pelo **eMMC**
  (rootfs `/dev/mmcblk2p1`) e o **SD é o `/home/glenda`** (`/dev/mmcblk0p1`).
  O rootfs antigo do SD não existe mais. Ver `AGENTS.md`.
- O SD (home) nunca é "descartável": tem os dados do usuário. Não grave nada
  fora da partição dele (um U-Boot lá faria o BROM bootar o SD). Não diga que
  "estragou o SD".

## 4. Estilo de trabalho

- Não repetir perguntas já respondidas; não tratar o usuário como leigo.
- Progresso precisa ser concreto e verificável (`dmesg`, sysfs, `ip link`),
  não "achismo".
- Quando algo falhar, dizer exatamente onde falhou e qual o próximo passo
  técnico — sem culpar hardware já validado.

## 5. Nada importante em `/tmp`

- `/tmp` é descartável. Tudo que for útil precisa ficar **no projeto**:
  - scripts de apoio → `.work/` (ex.: `.work/uart/`)
  - logs e diagnósticos → `docs/logs/`
  - patches → `patches/`
  - binários/firmware → `artifacts/`
- Se criar algo em `/tmp` durante a sessão, copie para o projeto **antes** de
  terminar e registre o caminho na resposta.

## 6. SD no PC é o caminho padrão para qualquer arquivo

Regra nascida de um erro caro: foram gastas **horas** transferindo um módulo de
~400 KB (e o firmware de 925 KB) por UART a 115200 baud, com dezenas de reboots
e power cycles pedidos ao usuário. Isso **não se repete**.

- **Qualquer** transferência de arquivo (módulo `.ko`, DTB, firmware, script,
  log) é feita com o **SD no leitor do PC**, montado em `/mnt/h20sd`.
  Desde 2026-12-01 o sistema está no eMMC e o SD é só o home: com a caixa na
  rede, use **SSH/scp** (`root@h20pro.local`, Wi-Fi `192.168.0.163` ou
  Tailscale `100.89.228.86`); UART continua proibida para arquivos.
- A UART serve só para: ver console, rodar comandos curtos, diagnóstico.
  **Nunca** para mover arquivos grandes.
- **Nunca** reiniciar a caixa por serial para "ver se funcionou". Se precisa de
  reboot, planeje tudo o que deve estar no SD antes, e faça **um** ciclo.
- Antes de qualquer rodada de teste, monte o cenário para gastar **1 boot**:
  grave o teste como serviço/script que roda no boot e escreve o resultado num
  arquivo legível no PC (`/boot/...` na partição FAT), depois desligue e leia o
  log com o SD no PC.
- Se o usuário precisar interagir fisicamente, peça **uma vez** e faça tudo o
  que for possível naquele ciclo.
