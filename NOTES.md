# NOTES — goodix-55a4-fedora

Memória do projeto. Uma entrada datada por sessão. Hipóteses marcadas como **[HIPÓTESE]**.

---

## 2026-10-08 — Sessão 1: Fase 0 + Fase 1 (somente leitura)

Regra da sessão: nada que escreva no sensor. `FLASH AUTORIZADO` **não** foi dado.

### Checklist da sessão

- [x] F0: identidade da máquina
- [x] F0: `lsusb` mostra 27c6:55a4
- [x] F0: três repositórios clonados em `vendor/` (no `.gitignore`)
- [x] F0: venv Python do projeto (`.venv/`, no `.gitignore`)
- [x] F0: pacotes de build (`dnf install`) — rodado pelo Luiz
- [x] F0: `sudo lsusb -v` → `logs/lsusb-v.txt`
- [x] F1.1: auditoria leitura/escrita do goodix-fp-dump e do flash-tool do jith
- [x] F1.2: `tools/probe_readonly.py` escrito e rodado → `dumps/probe-20261008-005703.json`
- [x] F1.3: captura usbmon do fprintd de estoque
- [x] F1.4: re-enumeração após suspend (1 teste)

### Fase 0 — inventário

| Item | Valor |
|---|---|
| `product_name` | **`20RB002BBR`** (⚠️ não é 20RA — ver abaixo) |
| `product_version` | ThinkPad E14 |
| BIOS | `R16ET30W (1.16)`, 01/17/2021 |
| Fedora | 44 (KDE Plasma) |
| Kernel | 7.2.8-200.fc44.x86_64 |
| libfprint | 1.94.100-1.fc44 |
| fprintd / fprintd-pam | 1.94.5-5.fc44 |
| opencv | `opencv` (meta) não instalado; `opencv-core-4.13.0-1.fc44` |
| libusb1 | 1.0.30-1.fc44 |
| dnf | dnf5 5.4.6 → versionlock vem de `dnf5-plugins` (**já instalado**) |
| fprintd | `inactive` (ativado sob demanda via D-Bus) |
| Sensor | Bus 001 Device 003, porta 9, `27c6:55a4`, iface 0 vendor-specific, EP 0x01 OUT / 0x82 IN bulk 512 B, sem driver de kernel; `bcdDevice 1.00`, sem serial. Nó `/dev/bus/usb/001/003` é `root:root 0664` → acesso exige root ou regra udev |

Evidência: `logs/lsusb-v-nonroot.txt` (sem root: descritores ok, strings/status faltando).

**Modelo 20RB vs 20RA.** A máquina é **20RB**, não 20RA. 20RA e 20RB são ambos machine types
do ThinkPad E14 Gen 1 (Intel) e compartilham a família de BIOS `R16ET..` — o driver Windows
que contém o 10062 se chama `r16gf09w`, mesmo prefixo `R16`, o que sugere mesma plataforma.
**[HIPÓTESE]** a diferença 20RA/20RB é de configuração de venda (região/SKU), não de placa
ou de leitor. O que importa de fato é o sensor: mesmo VID:PID 27c6:55a4 — firmware, IAP e OTP
serão confirmados pelo probe. Até lá, "testado no 20RA" vale para nós só por analogia.

Repositórios (`vendor/`, não versionado):

| Repo | Commit | Data |
|---|---|---|
| goodix-fp-dump | `cc43bb3` | 2023-05-30 (submódulo firmware `7b9a828`) |
| jith-55a4 | `e8ee5bc` | 2026-09-17 |
| libfprint-55b4 (TheWeirdDev, `55b4-experimental`) | `c1937b9` | 2026-08-03 — bate com o snapshot `upstream/...-c1937b9.tar.xz` do jith |

Observações sobre o repo do jith:
- Patches presentes: **0001, 0002, 0008, 0010, 0011** (não 0001..0011 contíguos; 0003–0007 e
  0009 não existem no repo). Ajustar PLAN Fase 2.
- `firmware/GF3208_RTSEC_APP_10062.bin` sha256 `faeb4810…7df3` — **byte-idêntico** a
  `vendor/goodix-fp-dump/firmware/5503/GF3208_RTSEC_APP_10062.bin` (repo oficial
  goodix-firmware). Ou seja, o 10062 não depende só da redistribuição do jith.
- `GF3268_RTSEC_APP_10041.bin` idêntico ao de `goodix-fp-dump/firmware/55x4/`.
- `flash-tool/{goodix,protocol,tool,driver_5503}.py` são **idênticos** aos do goodix-fp-dump
  (diff vazio). Só `flash_55a4_universal.py` é do jith.

### Fase 1.1 — Auditoria leitura/escrita (goodix-fp-dump `cc43bb3` + flash-tool do jith)

Transporte (`protocol.py`, `USBProtocol`): `__init__` faz `usb.core.find`, `get_status`,
`detach_kernel_driver` se houver, e **`set_configuration()`** (request USB padrão, não é
comando Goodix; reseta o estado de interface). Escrita em blocos de 0x40. `protocol.py`
importa `periphery` e `spidev` no topo (SPI) → não dá pra importar sem esses pacotes.

Framing (`goodix.py`): pacote `[flags=0xa0][len LE16][sum]` + mensagem
`[cmd][len+1 LE16][payload][checksum = 0xaa - sum]`; resposta: ACK (`0xb0`) + mensagem.

#### Comandos do protocolo (`goodix.py`, classe `Device`)

| Op | Função | Classe | Observação |
|---|---|---|---|
| 0x00 | `nop` | neutro | usado no init de todos os fluxos |
| 0xa8 | `firmware_version` | **LEITURA** | string da app (ou do IAP se estiver no bootloader) |
| 0xf6 | `get_iap_version(25)` | **LEITURA** | versão do bootloader |
| 0xa6 | `read_otp` | **LEITURA** | payload fixo `00 00`; nos fluxos é chamado após `reset` |
| 0xe4 | `preset_psk_read(flags)` | **LEITURA** | `0xbb020007` devolve hash do PMK; comparado com `PMK_HASH` (PSK zero) |
| 0x82 | `read_sensor_register` | **LEITURA** | chip ID em 0x0000; nos fluxos é após `reset` |
| 0xf2 | `read_firmware(off,len)` | **LEITURA** (só no IAP) | nenhum fluxo usa; exige estar no bootloader → H3 |
| 0xae | `query_mcu_state(payload)` | ambíguo | payload `000132`/`010032` sem semântica documentada → tratar como não-leitura |
| 0xd6 | `pov_image_check` | ambíguo | não usar |
| 0xd2 | `mcu_get_pov_image` | ambíguo | não usar |
| 0x20 | `mcu_get_image` | estado (RAM) | captura; precisa TLS |
| 0x32/0x34/0x36 | `mcu_switch_to_fdt_*` | estado (RAM) | |
| 0x50 | `nav` | estado | |
| 0x60/0x70/0x92 | sleep/idle modes | estado (RAM) | |
| 0x94 | `set_powerdown_scan_frequency` | estado | |
| 0x96 | `enable_chip` | estado | |
| 0xc4 | `set_drv_state` | estado | |
| 0xd0/0xd4 | TLS request / established | sessão | 0xd0 só abre handshake; sem PSK certa falha |
| 0x80 | `write_sensor_register` | **ESCRITA** (registrador do sensor, volátil?) | **[HIPÓTESE]** volátil; não usar |
| 0x90 | `upload_config_mcu` | **ESCRITA** (config do MCU) | **[HIPÓTESE]** RAM; não usar |
| 0xac | `set_pov_config` | **ESCRITA** (config) | persistência desconhecida |
| 0xa2 | `reset(sensor, soft_mcu, t)` | **reset** | não grava flash, mas `soft_reset_mcu=True` re-enumera o device; não usar nesta sessão |
| 0xe0 | `preset_psk_write(flags, payload)` | ⛔ **ESCRITA PERSISTENTE** | grava a PSK (`0xbb010003` + `PSK_WHITE_BOX`) |
| 0xa4 | `mcu_erase_app` | ⛔ **ESCRITA DESTRUTIVA** | apaga a app; device reaparece no bootloader IAP |
| 0xf0 | `write_firmware` | ⛔ **ESCRITA PERSISTENTE** | só no IAP |
| 0xf4 | `check_firmware(crc, hmac)` | ⛔ **ESCRITA/commit** | valida/ativa firmware gravado (HMAC derivado da PSK) |

#### Funções de alto nível (driver_55x4.py / driver_5503.py — idênticas em estrutura)

| Função | Escreve? | O que faz |
|---|---|---|
| `init_device` | não | `Device(...)` + `nop()` (+ `set_configuration` USB) |
| `check_psk` | não | `preset_psk_read(0xbb020007)`, compara com `PMK_HASH` |
| `write_psk` | ⛔ **SIM** | `preset_psk_write(0xbb010003, PSK_WHITE_BOX)` |
| `erase_firmware` | ⛔ **SIM** | `mcu_erase_app(50)` |
| `update_firmware` | ⛔ **SIM** | `write_firmware` em blocos de 256 + `check_firmware`; em erro chama `erase_firmware` |
| `run_driver` | sim (RAM/estado) | `reset`, OTP, TLS com PSK zero, `upload_config_mcu`, capturas |
| **`main()`** | ⛔ **SIM — perigosíssimo** | ver abaixo |

**`main()` (chamado por `run_55a4.py`, `run_55b4.py` e `flash_55a4_universal.py`):**
1. lê firmware, PSK-hash, IAP; aborta se IAP ≠ `MILAN_RTSEC_IAP_10027`;
2. se firmware == alvo e PSK não-zero → **`write_psk`** (grava PSK no app em execução!);
3. se firmware casa `GF32[0-9]{2}_RTSEC_APP_100[0-9]{2}` e ≠ alvo → **`erase_firmware`
   imediato**, sem outra confirmação;
4. se está no IAP → `write_psk` (se preciso) + `update_firmware`.

⇒ **Rodar `run_55a4.py` no nosso sensor (10039) apagaria a app na primeira iteração**, e então
gravaria o **10041** (GF3268, que o jith reporta como ruim neste chip). O `flash_55a4_universal.py`
do jith faz o mesmo caminho mas com alvo 10062. Nenhum deles será executado.

Notas para a Fase 3:
- **H1** (só PSK): no código, `write_psk` é chamado **com a app rodando** (passo 2) — ou seja,
  o comando 0xe0 é aceito pela app em pelo menos um firmware (10041/10062). Se a app 10039
  aceita 0xe0 sobrescrevendo uma PSK do Windows é **[HIPÓTESE]** não testada.
- Ordem no `update_firmware`: o HMAC do firmware é derivado da PSK (zero) → o IAP valida o
  firmware com a PSK atual; por isso o fluxo grava a PSK zero **antes** do firmware.
- **H3**: `read_firmware` (0xf2) existe no código, mas nenhum fluxo o usa e exige o device
  no IAP (= erase da app antes). Ler de volta o 10039 *antes* de apagá-lo não é possível por
  esse caminho. **[HIPÓTESE]** existe outro jeito de entrar no IAP sem erase — nada no código.
- driver libfprint (`goodix55x4.c`): checa firmware string, depois `preset_psk_read` e exige
  PSK == zero (`Invalid device PSK`). Patch 0010 do jith afrouxa a checagem de firmware para
  `GF32*_RTSEC_APP_100*` (aceitaria 10039) e decodifica OTP (`data[0x16]`, `data[0x17]`,
  `data[0x11]`) conforme `Wbdi.dll`.

#### Conjunto permitido no `tools/probe_readonly.py`

Whitelist rígida no transporte (qualquer outro opcode → exceção antes de tocar no USB):
`0x00 nop`, `0xa8 firmware_version`, `0xf6 get_iap_version`, `0xe4 preset_psk_read`,
`0xa6 read_otp`. Sem `set_configuration`, sem `reset`. Transporte reescrito (não importa
`protocol.py`). `read_sensor_register` (0x82) fica de fora: nos fluxos só roda após reset.

#### Validação do probe (sem USB)

`--dry-run`: os 5 frames gerados são **byte-idênticos** aos de `goodix.py` original
(`encode_message_pack(encode_message_protocol(...))`), e `command()`/`_write()` recusam
0xa4, 0xe0, 0xf0, 0xf4, 0xa2, 0x90, 0x80 (`NotAllowed`) antes de qualquer I/O.
Frames que serão enviados:
`a00800a80005000000000088` (nop), `a00600a6a803000000ff` (fw), `a00600a6f60300190098` (iap),
`a00c00ace40900070002bb00000000f9` (psk hash), `a00600a6a60300000001` (otp).

### Fase 1.2 — Resultado do probe (2026-10-08 00:57)

Evidência: `dumps/probe-20261008-005703.json`, `dumps/probe-20261008-005703.pcapng`,
`logs/probe-20261008-005703.log`, `logs/probe-20261008-005703-out-frames.txt`, `logs/lsusb-v.txt`.

**A captura usbmon confirma o que foi enviado:** 5 bulk OUT (exatamente os 5 frames da whitelist),
e no controle só requests padrão de leitura (GET_STATUS, 3× GET_DESCRIPTOR). Nenhum
SET_CONFIGURATION, nenhum outro comando. Probe terminou sem erro, sem retries.

| Campo | Lido | Esperado (PLAN) |
|---|---|---|
| Firmware (0xa8) | **`GF3268_RTSEC_APP_10062`** | `GF3208_RTSEC_APP_10039` ❗ |
| IAP (0xf6) | `MILAN_RTSEC_IAP_10027` (resposta traz 4 bytes extras após o NUL: `c7b93601`, sem significado conhecido) | ✅ |
| PSK hash (0xe4, flags 0xbb020007) | status 0x00, flags `0xbb020007`, len 32, `4e2f72445608d1ada6639ed1887460925fd3c8a9a46926dcd7af864f1005e10c` | ≠ `PMK_HASH` da PSK zero → **PSK não é a do Linux** |
| OTP (0xa6), 32 B | `08a6064b502cf7e5e82942a9020408dec20c925b0a94c73806000000c0bc7b44` | |

OTP decodificado (fórmula do patch 0010 do jith / `Wbdi.dll`):
- byte 0x16 = `0xc7`, 0x17 = `0x38` → soma 0xff → **calibração válida**
- **tcode = 0xd0** (unidade do jith: 0xf0); image tcode default do jith (3/5) = **0x70**
- **FDT delta = 0x17**
- byte 0x11 = `0x0c` → **FDT offset = 0**
- O OTP lido sem `reset` prévio veio com tamanho e checksum corretos.

#### Interpretação

1. **O sensor já está no firmware universal Lenovo 10062.** Não é o 10039 de fábrica.
   O prefixo `GF3268` é o mesmo que o jith mostra no README como saída OK
   (`Device firmware: "GF3268_RTSEC_APP_10062"`); o universal reporta a variante detectada.
2. **A PSK não é zero** → quem gravou por último foi o Windows, não uma ferramenta Linux
   (todas as ferramentas da comunidade gravam a PSK zero). **[HIPÓTESE]** forte: a instalação
   Windows de fábrica recebeu o driver Lenovo (`r16gf09w` ou parecido) por Windows Update/Vantage,
   que atualizou 10039 → 10062 pelo IAP e pareou com uma PSK própria. Que o firmware veio pelo
   driver Windows é inferência; não há registro do histórico desta unidade.
3. Fórmula do PMK hash: `sha256(pmk)`, `pmk = sha256((len‖psk)×2)` e `sha256(psk)` **não**
   reproduzem o `PMK_HASH` conhecido da PSK zero → a derivação do hash não está no código que
   temos. Aberto (Fase 3/H2: procurar no `Wbdi.dll`). Se descoberta, o hash lido vira um oráculo
   offline pra testar PSKs candidatas sem tocar no sensor.

#### ⚠️ Armadilha descoberta (importante pra Fase 4)

O `driver_5503.py` **upstream** usa `WORKING_FIRMWARE = "GF32[0,5]8_RTSEC_APP_10062"`, que **não**
casa com `GF3268_…_10062`. Rodando `run_5503.py` neste sensor, `main()` cairia em
`VALID_FIRMWARE` → **`erase_firmware` de um 10062 perfeitamente bom**. O `flash_55a4_universal.py`
do jith sobrescreve para `GF32[0-9]{2}_…_10062` e, no nosso estado, seguiria por
`write_psk` (só a PSK) + `run_driver`, sem flash. Mesmo assim: **não usar `main()` de nenhum
dos dois**; se chegarmos à Fase 4, a ferramenta deve ser nossa e chamar só `preset_psk_write`
+ `check_psk`.

#### Consequência para o plano

- Caminho de **firmware** (10039 → 10062): **desnecessário**. Nada de erase/IAP/write_firmware.
- O que falta é só a **PSK**: H1 do PLAN vira o caminho principal (0xe0 com a app 10062
  rodando, exatamente o ramo `WORKING_FIRMWARE and not valid_psk` do `main()`).
  **[HIPÓTESE]** a app 10062 aceita sobrescrever uma PSK do Windows via 0xe0: o código
  pressupõe que sim, mas o jith só documenta o caminho com IAP (10041 → 10062).
- **H2** (recuperar a PSK do Windows): o Windows que pareou *este* sensor não existe mais
  (máquina sem Windows). A máquina do irmão tem outro sensor e outra PSK → não serve para
  recuperar a nossa, **a menos que** a PSK seja derivada de forma determinística de algo
  do próprio sensor (**[HIPÓTESE]**, só verificável analisando o `Wbdi.dll`). Esse é o único
  caminho conhecido que dispensa qualquer escrita.

### Fase 1.3 — fprintd de estoque (baseline)

Evidência: `logs/stock-fprintd-20261008-010227.log`, `dumps/stock-fprintd-20261008-010227.pcapng`.

- `fprintd-list` → `No devices available`; `fprintd-verify` → `NoSuchDevice`. O journal do
  fprintd só mostra start.
- A libfprint 1.94.100 do Fedora lista `usb:v27C6p55A4*` em **"Known unsupported devices"**
  (`/usr/lib/udev/hwdb.d/60-autosuspend-libfprint-2.hwdb:532`). Na prática só serve pra
  habilitar autosuspend (`power/control = auto`, delay 2000 ms).
- Tráfego pro sensor: **nenhum bulk**. Só 8 frames de controle padrão (GET_STATUS +
  3× GET_DESCRIPTOR), a **mesma** sequência que aparece no início da captura do probe.
  Origem não atribuída: a libgusb/pyusb abrindo o device, ou outro processo do sistema
  enumerando. São requests padrão de leitura.

### Fase 1.4 — Suspend

- Antes: `1-9`, devnum 3, enumerado em 20:45:29.
- Suspend `PM: suspend entry (deep)` → S3, `PM: suspend exit` às 01:03:00.
- Depois: `1-9` continua **devnum 3**, sem mensagem `new high-speed USB device` no kernel
  log → **não re-enumerou neste teste**. É um teste único e curto: o jith relata
  re-enumeração com o driver dele ativo (sensor em modo FDT/sleep); pode depender do
  estado do MCU antes do suspend. Repetir na Fase 2/5 com o driver carregado.
- Não chequei se o sensor responde a comandos depois do resume (exigiria outro probe).

### Status da Fase 1: concluída

Pronto-quando do PLAN:
- [x] tabela leitura/escrita em NOTES.md
- [x] `dumps/probe-*.json` com firmware, bootloader, OTP
- [x] sabemos o firmware: **10062** (não 10039 nem 10041)

Próximo: Fase 2 (RPM do libfprint patcheado; esperado parar em `Invalid device PSK` — agora
com o firmware certo, essa vai ser a **única** barreira). A Fase 3 precisa ser re-escopada:
o flash de firmware saiu do caminho e H1 (só PSK) virou o caminho principal.

### Pesquisa pós-probe — gravação só da PSK (2026-10-08, ~01:20)

Pergunta: a app Goodix aceita sobrescrever uma PSK do Windows via 0xe0, sem IAP?

**Evidência A — jith/goodix-55a4-fingerprint issue #1** (m1q, 2026-10-03, aberta, sem resposta
do jith): ThinkBook 15-IIL (20SM), **27c6:55a4**, firmware `GF3208_RTSEC_APP_10052` (fprintd
mostra `GF3268_…_10052`), IAP `MILAN_RTSEC_IAP_10027`, pareado pelo Windows. Fez um helper
"pairing-only" a partir do código do goodix-fp-dump: `preset_psk_read(0xbb020007)` → não
pareado com Linux → `preset_psk_write(0xbb010003, PSK_WHITE_BOX)` → releitura → hash bate.
**Sem erase, sem flash, sem reset.** Driver do jith funcionou: captura 108×88, enroll 40
amostras, verify OK, sudo + lockscreen. Firmware ficou 10052. Dual boot não testado.
→ Mesmo sensor, mesmo IAP, firmware "não-10062", PSK Windows: **caminho H1 confirmado por
terceiro** (n=1). Nosso caso é ainda melhor: já estamos no 10062, que é o firmware testado.

**Evidência B — TheWeirdDev/libfprint PR #3** (jedbillyb, aberta, 14 commits, sem review):
27c6:**55b4**, `GF3268_RTSEC_APP_10056`, pareado pelo Windows. Adiciona estado
`ACTIVATE_WRITE_PSK` no driver (grava white-box com flags 0xbb010003 quando o hash não bate).
Funcionou. Dois achados técnicos:
1. **Bug no fork**: `goodix_send_preset_psk_write` (goodix.c:1207) manda
   `sizeof(payload) + length` com `payload` sendo ponteiro → 8+len em vez de 12+len; PSK
   truncada, **sensor gravou hash errado/não-determinístico**. Confirmado lendo o código do
   nosso snapshot c1937b9 (mesma linha). O driver do jith **não chama** essa função (grep nos
   patches: nada) → RPM da Fase 2 não grava nada. **Regra: nunca gravar PSK pelo libfprint;
   só pela ferramenta Python auditada.**
2. **TLS no OpenSSL 3.x**: fork usa `SSL_CTX_set_cipher_list(ctx, "ALL")` (goodixtls.c:95,124);
   "ALL" exclui suítes PSK e o seclevel default rejeita as que o sensor oferece →
   `SSL_accept` falha "cipher operation failed". Fix: `"PSK:@SECLEVEL=0"`. **Fedora 44 tem
   OpenSSL 3.5.9 e crypto-policies `@SECLEVEL=2`** (`/etc/crypto-policies/back-ends/opensslcnf.config`),
   mais restritivo que o Arch do jith. **[HIPÓTESE]** vamos precisar desse patch (0012) na
   Fase 2 — sintoma esperado: PSK OK mas handshake TLS falha.

**Evidência C — goodix-fp-dump issue #80** (5125, Huawei): autor reutilizou a PSK do Windows
extraída do próprio Windows, pergunta o que acontece no Windows após provisionar PSK Linux.
Sem respostas. Pra nós é irrelevante (sem Windows nesta máquina), mas confirma que extrair a
PSK do Windows é viável *quando o Windows ainda existe* — não é o nosso caso (máquina comprada
usada, Windows removido).

#### Decisão de plano

- **Não há caminho sem escrita.** A PSK do Windows deste sensor se perdeu com o Windows; a do
  sensor do irmão é outra. H2 morre (exceto se a PSK for derivável do hardware — hipótese
  fraca, só testável com Wbdi.dll, custo alto, ganho baixo agora que H1 tem precedente).
- **Flash de firmware: fora.** Nenhum erase/IAP/write_firmware. Firmware já é o ideal.
- **A única escrita será `preset_psk_write(0xbb010003, PSK_WHITE_BOX)`** (1 comando, ~100 B,
  sem passar por bootloader), com a app 10062 rodando, seguida de `preset_psk_read` pra
  verificar `== PMK_HASH`. Ainda exige `FLASH AUTORIZADO`. Rollback: a PSK Windows não
  volta (irrelevante aqui); o firmware fica intacto, então o pior caso plausível é
  "PSK gravada errada" → regravar. Pior caso improvável: app rejeita e trava → ainda temos o
  caminho IAP do jith como último recurso.
- Fontes: https://github.com/jith/goodix-55a4-fingerprint/issues/1 ,
  https://github.com/TheWeirdDev/libfprint/pull/3 ,
  https://github.com/goodix-fp-linux-dev/goodix-fp-dump/issues/80

### Fase 2 — build local (2026-10-08, ~01:15–01:30)

- Snapshot `c1937b9` (sha256 `56065bce…47c5` = PKGBUILD do jith) extraído em `build/`
  (gitignored). Patches 0001, 0002, 0008, 0010, 0011 aplicam limpos **em sequência** (0010
  depende de 0008; o dry-run isolado de 0010 falha — não é problema).
- `grep preset_psk_write goodix55x4.c` após os patches: **nada** → driver instalado só lê PSK.
- `meson setup` falhou: `doctest-devel` do Fedora só tem config CMake, sem `.pc`, e cmake não
  está instalado. Fix: **patch 0012** (`rpm/patches/0012-sigfm-optional-doctest.patch`):
  `doctest` opcional, `sigfm-tests` só se encontrado. Mesma ideia do PR #3 do TheWeirdDev.
- Com 0012: configura e **compila** no Fedora 44 (OpenSSL 3.5.9, opencv4 4.13.0). Só warnings.
  `fprint-list-supported-devices` lista `27c6:55a4 Goodix TLS Fingerprint Sensor 55X4`.
- NEEDED: glib/gio/gobject, libgusb.so.2, libssl/libcrypto.so.3, libopencv_{features2d,imgproc,core}.so.413,
  libstdc++. (jith no Arch linka opencv 5 `.so.500` — por isso o binário dele não serve no Fedora.)
- Instalação gera: `libfprint-2.so*`, headers `libfprint-2/`, `libfprint-2.pc`, `FPrint-2.0.{gir,typelib}`.
  **Sem udev rules/hwdb**: `udev_rules=auto` só liga pra drivers SPI (meson.build:249), e o hwdb
  é pulado porque systemd ≥ 248 já entrega (`/usr/lib/udev/hwdb.d/60-autosuspend-fingerprint-reader.hwdb`
  tem `v27C6p55A4`). O pacote stock do Fedora só traz regras pra ELAN SPI. Nosso RPM não precisa de udev.
- Pacote stock: sem scriptlets; `fprintd` depende só do soname `libfprint-2.so.2()(64bit)`,
  não de `libfprint` por nome → `Provides/Conflicts: libfprint` basta.

**Hipótese TLS/SECLEVEL testada offline** (`openssl s_server -cipher ALL` sob a crypto-policy
do Fedora, `s_client` com cada suíte PSK isolada): `PSK-AES128-CBC-SHA`, `PSK-AES256-CBC-SHA`,
`PSK-AES128-CBC-SHA256`, `PSK-AES128-GCM-SHA256` **negociam**; só `PSK-NULL-SHA` falha
(eNULL fora de "ALL" — esperado). → O fix `"PSK:@SECLEVEL=0"` do PR #3 **provavelmente não
é necessário no Fedora**; fica como contingência (patch pronto só se o handshake falhar na
Fase 4). Ressalva: não sabemos qual suíte o sensor oferece (só saberemos na captura da Fase 4).

Pendência Fase 5: `gh` não está instalado (`dnf install gh`) — necessário pra criar o repo
público e o COPR. Luiz quer o repo público + "binário único" (RPM/COPR no Fedora; no Arch/Omarchy
usa-se o pacote do jith — issue #1 do jith foi justamente num Omarchy).

### Fase 2 — instalação e primeiro teste (2026-10-08 01:29)

Evidência: `logs/phase2-fprintd-20261008-012957.log`.

- `dnf swap libfprint → libfprint-goodixtls-55a4-1.94.6-0.1.c1937b9.fc44` OK; versionlock OK;
  drop-in `/etc/systemd/system/fprintd.service.d/50-goodix-debug.conf` (G_MESSAGES_DEBUG=all).
- `fprintd-list`: **`found 1 devices` — "Goodix TLS Fingerprint Sensor 55X4"**, enroll stages 41,
  scan type press. Primeira vez que o fprintd enxerga o sensor nesta máquina.
- `fprintd-verify` abortou em `NoEnrolledPrints` **antes** do activate → a checagem de
  firmware/PSK (que roda no `dev_activate`) ainda não foi exercitada. Próximo:
  `tools/phase2_enroll_test.sh` (um `fprintd-enroll`, sem dedo) — deve parar em `Invalid device PSK`.
- Claim/open/close do device OK (USB claim pelo fprintd funciona com SELinux enforcing).
- **AVC**: `fprintd_t` negado `read` em `/proc/sys/vm/nr_hugepages` (`sysctl_vm_t`). Origem:
  OpenCV sondando hugepages na inicialização (libopencv_core). Inofensivo (fallback silencioso).
  Não é o motivo de o leitor nunca ter funcionado (o libfprint stock não tem driver pro 55a4).
  Fase 5: módulo SELinux local `dontaudit`/`allow` pra silenciar, ou reportar ao
  selinux-policy do Fedora como "fprintd + opencv".

### Fase 2 — fechada (2026-10-08 01:33)

Evidência: `logs/phase2-enroll-20261008-013355.log`. `fprintd-enroll` → activate:
estados 0–3 OK (nop, reset/idle…), `Device firmware: "GF3268_RTSEC_APP_10062"`,
`Checking PSK` → `Device PSK: 0x4e2f7244…e10c`, flags `0xbb020007` →
**`Invalid device PSK`** no estado 4. Idêntico ao hash lido pelo `probe_readonly.py`.
Nenhuma outra falha antes da PSK. Pronto-quando da Fase 2: todos ✅.
Próximo: Fase 4 (gravar a PSK), condicionada a `FLASH AUTORIZADO`.

### Fase 4 — autorização (2026-10-08 ~01:40)

`FLASH AUTORIZADO` digitado pelo Luiz na sessão após ler o dossiê e a explicação sobre
Windows/dual boot. Pré-condições vistas sem root: AC=1, bateria 100 %, fprintd inactive,
sensor em bus 1 dev 3 (mesmo devnum desde o boot). Próximo: `sudo tools/run_pair_captured.sh`.

### Fase 4 — PSK gravada ✅ (2026-10-08 01:41)

Evidência: `logs/pair-20261008-014143.log`, `dumps/pair-20261008-014143.json`,
`dumps/pair-20261008-014143.pcapng`, `dumps/probe-20261008-014143-{before,after}.json`.

- Primeira tentativa abortou (fprintd re-ativado via D-Bus); script ajustado pra parar o fprintd.
- Probe antes: 10062 / IAP 10027 / hash `4e2f…` (inalterado desde a Fase 1).
- `preset_psk_write(0xbb010003, PSK_WHITE_BOX)` → reply `00` (OK).
- Hash depois: **`81b8ff490612022a121a9449ee3aad2792f32b9f3141182cd01019945ee50361`** = PSK zero.
- Probe depois: firmware, IAP e OTP idênticos aos de antes.
- **Confirma a hipótese H1 neste sensor: a app 10062 aceita 0xe0 sobrescrevendo uma PSK do
  Windows, sem IAP.** Terceiro relato público (jith#1, PR#3, este), primeiro em 10062 Windows-paired.

### Fase 5 — enroll + verify ✅ (2026-10-08 01:45)

Evidência: `logs/phase5-enroll-verify-20261008-014748.log` (journal do fprintd).

- **TLS abriu com o fork sem patch de cipher** (`"ALL"` + crypto-policies SECLEVEL=2 do Fedora):
  `Got TLS msg`/`Got TLS data msg` normais, nenhuma falha de handshake.
  → **Hipótese "precisa de PSK:@SECLEVEL=0 no Fedora" REFUTADA** neste sensor/firmware.
  Patch 0012-TLS descartado.
- Enroll guiado (`tools/enroll.sh`, indicador direito): **40/40 estágios**, `Enrollment completed`.
- `fprintd-verify` ×3: **3/3 verify-match**, scores SIGFM 4 533 823 / 2 152 551 / 213 914
  (threshold 200).
- Qualidade de imagem com a calibração OTP deste sensor (tcode 0xd0 → image 0x70):
  valley depth 0,27–0,54 e ridge score 33–66 — acima dos gates (0,18 / 12) e acima do que o
  jith relata na unidade dele (0,19–0,31). Nenhum ajuste de tuning necessário por enquanto.

### Fase 5 — PAM (2026-10-08 ~01:50)

`authselect current` agora lista `with-fingerprint` (não habilitado por mim; apareceu entre
01:45 e 01:50 — Luiz ou o KCM de usuários do KDE). `/etc/authselect/system-auth` linha 8:
`auth sufficient pam_fprintd.so` antes do `pam_unix.so` → regra 4 (sufficient, senha mantida) OK.
`sudo` inclui system-auth → digital no sudo. KDE lockscreen usa `password-auth` (sem fprintd)
+ `/etc/pam.d/kde-fingerprint` (Plasma usa em paralelo). Não há `/etc/pam.d/sddm` nesta
instalação (grep vazio) — login gráfico não foi configurado por nós; a verificar o que o
Fedora 44 KDE usa como greeter. `authselect check`: configuração válida.

### Fase 5 — testes do Luiz (2026-10-08 ~02:00)

Relato do Luiz: "tudo ok, funcionou" — sudo por digital com fallback de senha, tela de
bloqueio do KDE, e suspend/resume com `tools/check-libfprint.sh` + `fprintd-verify`.
(Relato verbal; logs não coletados. Re-enumeração após suspend não observada neste teste.)
Decisões: SELinux módulo fica **opcional** no README (só silencia alerta). Publicação
simplificada: GitHub público + RPM anexado em Release (COPR fica como passo futuro opcional).
Nome do repo escolhido pelo Luiz: `fingerprint-goodix-55a4-lenovo-fedora`.

### Publicação (2026-10-08 ~02:20)

- Repo público: https://github.com/f360c4/fingerprint-goodix-55a4-lenovo-fedora (branch `main`,
  topics fingerprint/goodix/libfprint/fprintd/fedora/thinkpad/lenovo).
- Release **v0.1.0** com o RPM x86_64 (fc44) e o SRPM, sha256 nas notas da release.
- READMEs (en + pt-BR) com seção "por que não está no kernel/Fedora", tabela de firmware,
  outras distros, palavras-chave de busca.
- Pendentes de contribuição upstream (precisam de OK do Luiz antes de postar, são públicos):
  1. comentário em jith/goodix-55a4-fingerprint#1 (segundo caso pairing-only, 10062 Windows-paired);
  2. issue em TheWeirdDev/libfprint sobre `goodix_send_preset_psk_write` (sizeof de ponteiro)
     — o PR #3 já corrige; comentar lá confirmando é suficiente;
  3. COPR (opcional, futuro).
- Limpeza opcional na máquina: `sudo tools/debug-off.sh` (tira o debug do fprintd do journal).

### Contribuição upstream postada (2026-10-08 ~02:30, com OK do Luiz)

- jith/goodix-55a4-fingerprint#1: https://github.com/jith/goodix-55a4-fingerprint/issues/1#issuecomment-6060189736
- TheWeirdDev/libfprint PR #3: https://github.com/TheWeirdDev/libfprint/pull/3#issuecomment-6060190177
- README.pt-BR ganhou seção "Omarchy / Arch": usar `scripts/install.sh` + `enroll.sh` do jith,
  pular o flash; sensor já pareado. COPR descartado (Release no GitHub cumpre o papel).

## 2026-10-08 (manhã) — Fase 6: pacotes .deb

Pedido do Luiz: `.deb` pra Debian/Ubuntu "no meu repo apenas". Empacotamento Debian em `deb/`
(control/rules/install/copyright + `build.sh` que roda podman por imagem). Fatos levantados nos
contêineres (`logs/deb-build-*.log`):
- Ubuntu 24.04: fprintd 1.94.3 exige `libfprint-2-2 (>= 1:1.94.1)`; a lib real está em
  `libfprint-2-tod1` 1:1.94.7 (libfprint-2-2 é shim que depende do tod1). opencv 4.6, glib 2.80.
- Ubuntu 26.04: fprintd 1.94.5 exige `libfprint-2-2 (>= 1:1.94.9)`; tod1 1:1.95.1; opencv 4.10, glib 2.88.
- Debian 13: fprintd 1.94.5 exige `libfprint-2-2 (>= 1:1.94.9)`; libfprint-2-2 1:1.94.9; opencv 4.10.
→ Versão do pacote `1:1.94.9+goodix55a4.1.94.6.c1937b9-1~<distro>` (satisfaz o `>=` do fprintd;
  o "+goodix…1.94.6" documenta a base real). `Provides/Conflicts/Replaces: libfprint-2-2,
  libfprint-2-tod1`. Formato `3.0 (native)`, patches aplicados antes do `dpkg-buildpackage -b`.
- Primeira rodada do Ubuntu 24.04 compilou e instalou, mas o script morreu num `ls` com
  `set -e` antes de copiar os .deb (contêiner `--rm` → perdidos). Corrigido: cópia logo após o
  build, testes com `set +e`.
- **Debian 13 ✅**: build OK; instala removendo `libfprint-2-2 1:1.94.9-1`; `ldd -r` do
  `/usr/libexec/fprintd` sem símbolos indefinidos; deps resolvem; lib contém
  `FpiDeviceGoodixTls55X4`; NEEDED opencv `.so.410`. Não testado com sensor real (sem Debian aqui).
- Rodada paralela: Ubuntu 26.04 falhou com "Permission denied" no tarball — montagens `:Z`
  (rótulo SELinux privado) em diretório compartilhado por 3 contêineres; trocado por `:z`
  e relançado.
- **Ubuntu 24.04 ✅**: build OK; instala removendo `libfprint-2-2` e `libfprint-2-tod1`
  1:1.94.7+tod1; fprintd 1.94.3 sem símbolos indefinidos; deps resolvem; driver 55X4 na lib;
  NEEDED opencv `.so.406`.
- **Ubuntu 26.04 ✅** (após fix `:z`): build OK; instala removendo `libfprint-2-tod1` e
  `libfprint-2-2` 1:1.95.1+tod1; fprintd 1.94.5 sem símbolos indefinidos; deps resolvem.
- Resultado: 3 pares (.deb + -dev) em `deb/out/`, anexados à release v0.1.0 com sha256.
  README (en + pt-BR) com seção Debian/Ubuntu marcada **experimental** (sem teste em hardware).
- Limpeza: `build/`, `rpm/_topdir`, `deb/_work`, `__pycache__` removidos; imagens podman
  removidas. Pendente do Luiz: `sudo tools/debug-off.sh` (tirar G_MESSAGES_DEBUG do fprintd).

**Fase 6 ✅.** Projeto completo: Fedora funcionando no hardware; RPM + 3 .deb publicados;
contribuições postadas em jith#1 e TheWeirdDev PR#3.

## 2026-10-08 (manhã, cont.) — Fase 7: pacote Arch / Omarchy no nosso repo

Pedido do Luiz: espelhar a parte Arch pra não depender do repo do jith. Os scripts do jith não
têm licença explícita (só patches LGPL e flash-tool MIT) → **não copiados**; escrevi os nossos
em `arch/` (PKGBUILD, build.sh com podman, install.sh, pacman-hook, enable-sudo.sh), MIT.
Nada de firmware/flash no pacote nem no instalador.
- 1ª tentativa falhou no meson: "distributor issue… glib-2.0 provider" — Arch moveu
  glib-mkenums/gdbus-codegen pro pacote `glib2-devel`; adicionado em makedepends.
- Build OK (`logs/arch-build.log`): `libfprint-goodixtls-55a4-1.94.6.c1937b9-1-x86_64.pkg.tar.zst`.
- Teste de instalação em contêiner novo (`logs/arch-install-test.log`): remove `libfprint 1.94.100-1`,
  fprintd 1.94.5-2 sem símbolos indefinidos, deps resolvem, driver 55X4 presente. Arch de hoje:
  opencv 5.0.0-12 (`libopencv_*.so.500`), glib2 2.90.1, openssl 3.6.5. `arch/out/needed-libs.txt`
  guarda os sonames; `install.sh` compara com `ldconfig -p` antes de usar o pré-compilado.
- Anexado à release v0.1.0 (+ needed-libs.txt). Não testado com sensor em Arch real.
- Luiz relata alerta SELinux a cada toque (fprintd é religado via D-Bus → OpenCV relê
  nr_hugepages). Passei: `sudo dnf install selinux-policy-devel && sudo selinux/install.sh`
  (dontaudit) + `sudo tools/debug-off.sh`.

## 2026-10-09 — resposta do m1q na issue #1 do jith

m1q (ThinkBook 15-IIL, 10052, Omarchy) confirmou: dois firmwares, mesmo IAP 10027, só pareamento;
blob de config idêntico entre os pacotes Lenovo 10052/10062; uma semana estável; apoia nosso
helper como PR upstream (jith ainda não respondeu). Aviso prático: `omarchy-setup-security-fingerprint`
reinstala `libfprint-git` por cima do driver → adicionado aos READMEs e ao `arch/enable-sudo.sh`.
LED do botão: comando 0xC6 aceito mas sem efeito; piscar vem do EC/BIOS (não é nosso problema).
Nada postado por nós; PR aguarda o jith.

## 2026-12-13 — Omarchy quebrou com OpenCV 5.1; recuperação no hardware e fit dinâmico

Omarchy 4.6.1-1 (f3-note-omarch) de Luiz: depois de `omarchy update` o leitor parou (fprintd em
failed, sudo voltou pra senha). Evidência completa em `logs/fprintd-opencv501-20261213.log`.
- Causa: exatamente o cenário do hook — Arch subiu opencv 5.0.0-12 → 5.1.0-5, soname
  `libopencv_*.so.500` → `.501`; a lib instalada (pré-compilada, linkada contra .500) não resolvia
  e o fprintd morria em exit 127 (`error while loading shared libraries`). openssl também mudou
  3.6.5 → 4.1.1 (`libssl.so.3` → `.so.4`; o sistema tem os dois por ora).
- Recuperação no hardware: makepkg local do nosso PKGBUILD+patches (tarball verificado por
  sha256), `pacman -U`, restart do fprintd. **Cadastro e pareamento intactos** (PSK fica no
  sensor): `fprintd-list` achou o #0 right-index-finger antigo e `fprintd-verify` deu
  `verify-match` com dedo real. O patch 0002 já cobria o pkg-config `opencv5`, então a fonte
  compilou contra OpenCV 5.1 sem nenhuma mudança de código.
- Artefato oficial: `arch/build.sh` de novo em archlinux:latest →
  `libfprint-goodixtls-55a4-1.94.6.c1937b9-1-x86_64.pkg.tar.zst` sha256
  `bf87e6bb37e3f728a9180705b20c51342c1a0c5aee2e5f0f2bc4280025a22424`; install-test no contêiner
  OK (remove libfprint 1.94.100-2, fprintd sem símbolos indefinidos, driver 55X4 presente).
  `needed-libs.txt` regenerado (.501/.so.4). build.sh agora exclui o pacote `-debug` do out/.
  Anexado à release v0.1.1; v0.1.0 continua com o build .500 pra sistemas antigos.
- `install.sh` redesenhado pra aceitar qualquer versão: `prebuilt_fits()` lê os NEEDED do
  libfprint DENTRO do pacote (`readelf -d`) e confere cada soname no `ldconfig -p` do alvo;
  `pick_prebuilt()` testa todos os candidatos em arch/out/ (mais novo primeiro);
  `fetch_release_prebuilt()` baixa os .pkg.tar.zst das últimas releases quando nada local bate,
  cada release em `out/<tag>/` (assets de releases diferentes têm o mesmo nome de arquivo).
  Testado na máquina quebrada: rejeitou o pacote .500 ("system lacks libopencv_stitching.so.500")
  e aceitou o .501. Sem mais lista estática — `needed-libs.txt` virou documentação.
- Em aberto: RPM/deb são da safra out/2026; se Fedora/Debian derem bump de opencv o rebuild é
  manual (`rpm/build.sh` / `deb/build.sh`) — o mecanismo de fit automático é só do install.sh Arch.
