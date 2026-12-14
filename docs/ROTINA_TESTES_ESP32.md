# Rotina Prática de Testes — ESP32 com Linguagem DIX v0.1.0 + `esptool`

Guia passo a passo para preparar, gravar, monitorar e testar programas **DIX** na família **ESP32** usando o firmware **AtomVM v0.6.6** e o **`esptool`**.

---

## 1. Pré-requisitos no Windows

1. **Python 3** instalado e no `PATH`.
2. Instale o `esptool` e o `pyserial` (para monitor serial no terminal):
   ```powershell
   pip install esptool pyserial
   ```
3. **Driver USB-Serial** (se a placa não aparecer como `COMx`):
   - **CP2102 / CP2104** (Silicon Labs) ou **CH340 / CH341** (WCH) — muito comuns em placas ESP32 DevKit.
   - Placas **ESP32-S2 / S3 / C3 / C6** com USB nativo geralmente são reconhecidas automaticamente pelo Windows.
4. **Cabo USB de dados** (evite cabos apenas de carregamento).

### Descobrir a porta `COM` no PowerShell
```powershell
Get-CimInstance Win32_SerialPort | Select-Object DeviceID, Description
```
*(Ou abra o **Gerenciador de Dispositivos → Portas (COM e LPT)** e anote o número, ex.: `COM3`, `COM4`, `COM7`.)*

---

## 2. Tabela de Firmwares e Offsets (`DIX-LANG/firmware_esp32/`)

Todos os arquivos `.img` abaixo já estão prontos em `DIX-LANG\firmware_esp32\` com a `atomvmlib` embutida:

| Placa / Chip | `--chip` | Arquivo de Firmware | Offset Firmware | Offset App `.avm` |
| :--- | :--- | :--- | :--- | :--- |
| **ESP32 clássico** (WROOM / WROVER) | `esp32` | `AtomVM-esp32-v0.6.6.img` | `0x1000` | `0x210000` |
| **ESP32-S2** | `esp32s2` | `AtomVM-esp32s2-v0.6.6.img` | `0x1000` | `0x210000` |
| **ESP32-S3** | `esp32s3` | `AtomVM-esp32s3-v0.6.6.img` | `0x0` | `0x210000` |
| **ESP32-C2** | `esp32c2` | `AtomVM-esp32c2-v0.6.6.img` | `0x0` | `0x210000` |
| **ESP32-C3** | `esp32c3` | `AtomVM-esp32c3-v0.6.6.img` | `0x0` | `0x210000` |
| **ESP32-C6** | `esp32c6` | `AtomVM-esp32c6-v0.6.6.img` | `0x0` | `0x210000` |
| **ESP32-H2** | `esp32h2` | `AtomVM-esp32h2-v0.6.6.img` | `0x0` | `0x210000` |
| **ESP32-P4** *(sem rede na v0.6.6)* | `esp32p4` | `AtomVM-esp32p4-v0.6.6.img` | `0x2000` | `0x210000` |

> **Atenção:** Nos comandos abaixo, execute sempre dentro da pasta `c:\PROJETOS\LANGUAGE\DIX-LANG` e substitua `COM3` e `esp32` pela porta e pelo chip da sua placa.

---

## 3. Rotina Completa de Gravação (Passo a Passo)

### Passo 1 — Testar comunicação com o ESP32
Confirma que o cabo, o driver e a porta `COM` estão funcionando e identifica o modelo exato do chip e o tamanho da flash:
```powershell
python -m esptool --port COM3 chip-id
python -m esptool --port COM3 flash-id
```
> **Dica:** Se aparecer `Connecting........_____`, **segure o botão `BOOT`** da placa enquanto conecta e solte assim que começar a gravar/responder.

### Passo 2 — Limpar a Flash (recomendado na 1ª vez)
Remove resquícios de firmwares antigos (Arduino, MicroPython, partições NVS antigas):
```powershell
python -m esptool --chip esp32 --port COM3 erase-flash
```

### Passo 3 — Gravar o Firmware AtomVM v0.6.6 (apenas 1 vez por placa)

**ESP32 clássico (offset `0x1000`):**
```powershell
python -m esptool --chip esp32 --port COM3 --baud 460800 write-flash 0x1000 firmware_esp32\AtomVM-esp32-v0.6.6.img
```

**ESP32-S2 (offset `0x1000`):**
```powershell
python -m esptool --chip esp32s2 --port COM3 --baud 460800 write-flash 0x1000 firmware_esp32\AtomVM-esp32s2-v0.6.6.img
```

**ESP32-S3 / C2 / C3 / C6 / H2 (offset `0x0`, exemplo para ESP32-S3):**
```powershell
python -m esptool --chip esp32s3 --port COM3 --baud 460800 write-flash 0x0 firmware_esp32\AtomVM-esp32s3-v0.6.6.img
```

> *(Se a gravação for estável na sua placa, você pode usar `--baud 921600` para gravar mais rápido; se der erro de sincronismo, reduza para `115200`.)*

### Passo 4 — Compilar o programa DIX para ESP32 (`.avm`)
Use a flag `-c -esp32` no `dix.bat` para gerar o pacote `.avm` com o runtime MCU/ESP32:
```powershell
.\dix.bat -c -esp32 src\seu_programa.dix
```
Isso gera `build\seu_programa.avm`.

### Passo 5 — Gravar o programa DIX (`.avm`) na partição `0x210000`
Sempre que alterar o código `.dix`, basta repetir **apenas os Passos 4 e 5** (não precisa regravar o AtomVM):
```powershell
python -m esptool --chip esp32 --port COM3 --baud 460800 write-flash 0x210000 build\seu_programa.avm
```

### Passo 6 — Abrir o Monitor Serial (`115200 bps`)
Para ver o boot do AtomVM e todas as saídas `out(...)`:
```powershell
python -m serial.tools.miniterm COM3 115200
```
*(Para sair do `miniterm`, pressione `Ctrl + ]`. Lembre-se de **fechar o monitor serial antes de gravar novamente** com o `esptool`, senão a porta `COM` ficará ocupada!)*

---

## 4. Atalho Direto para Alunos (`flash_esp32.bat`)

Para não precisar digitar os comandos do `esptool` toda vez, use o script **`flash_esp32.bat`** dentro de `DIX-LANG\`:

```powershell
# 1. Gravar o firmware AtomVM (apenas 1 vez por placa — detecta offset automaticamente)
.\flash_esp32.bat COM3 --firmware esp32

# 2. Compilar e gravar seu programa DIX direto pela porta serial em 1 comando
.\flash_esp32.bat COM3 src\06_hardware_gpio_pwm_adc.dix

# 3. Abrir o monitor serial (115200 bps)
.\flash_esp32.bat COM3 --monitor
```
*(Para outros modelos como ESP32-S3 ou ESP32-C3, informe o chip como 3º argumento: `.\flash_esp32.bat COM3 src\programa.dix esp32s3`.)*

### Ciclo Rápido Manual (PowerShell)
```powershell
.\dix.bat -c -esp32 src\teste_esp32.dix; if ($LASTEXITCODE -eq 0) { python -m esptool --chip esp32 --port COM3 --baud 460800 write-flash 0x210000 build\teste_esp32.avm }
```

---

## 5. Roteiro Progressivo de Testes Recomendados

Siga esta ordem na bancada para validar cada camada isoladamente:

### Teste 1 — Boot e Saída Serial
Confirma que o AtomVM carregou seu `.avm` e o `out(...)` aparece no `miniterm` a `115200 bps`.
```dix
out("[ESP32] Boot OK! MAC={wifi_mac()}")
loop(n) = {
    out("Ciclo #{n}")
    sleep(1000)
    loop(n + 1)
}
loop(1)
```

### Teste 2 — GPIO (LED Interno no GPIO 2)
Na maioria dos **ESP32 DevKit v1**, o LED azul da placa fica no **GPIO 2**:
```dix
pin_mode(2, "saida")
piscar(v) = {
    digital_write(2, v)
    out("LED GPIO2 = {v}")
    sleep(500)
    piscar(1 - v)
}
piscar(1)
```

> **Mapa de pinos seguros no ESP32 clássico (WROOM):**
> - **Use livremente:** `GPIO 2, 4, 13, 14, 16, 17, 18, 19, 21, 22, 23, 25, 26, 27, 32, 33`.
> - **Apenas entrada (sem `digital_write` nem `pull_up` interno):** `GPIO 34, 35, 36, 39`.
> - **NUNCA use (conectados à memória Flash SPI interna):** `GPIO 6, 7, 8, 9, 10, 11`.
> - **Evite para botões/sensores no boot (pinos de strap):** `GPIO 0, 12, 15`.

### Teste 3 — Processos Paralelos (`&func()`) + Botão com `pull_up`
Testa concorrência BEAM real no ESP32 (ex.: LED piscando no `GPIO 2` enquanto outro processo lê um botão entre `GPIO 13` e `GND`).

### Teste 4 — Wi-Fi + HTTP (`GET` / `POST`)
Testa `wifi_connect(SSID, SENHA)`, `wifi_ip()`, `wifi_rssi()`, `http_get(...)` e `http_post(...)` contra a sua API Flask (`API/app.py`).

---

## 6. Diferenças Importantes: ESP32 (v0.6.6 oficial) vs Pico W (v0.6.6-dix)

Como os arquivos em `firmware_esp32/` são o **AtomVM v0.6.6 oficial** (enquanto a Pico W usa o firmware customizado `-dix`):

| Recurso | Pico W (`0.6.6-dix`) | ESP32 (`0.6.6 oficial`) |
| :--- | :--- | :--- |
| GPIO, PWM, ADC, Processos `&`, `send`/`recv` | Completo | Completo |
| `wifi_mac()` | `pico:get_mac/0` | `esp:get_mac(wifi_sta)` (nativo!) |
| `wifi_connect`, `http_get`, `http_post` | Completo | Completo (usa `network:start`/`stop`) |
| `wdt_init` / `wdt_feed` (Watchdog de hardware) | NIF `pico:wdt_*` ativo | Apenas controle lógico em software *(não ativa WDT de hardware ainda)* |
| `dht.read_int_x10` (DHT11 físico) | NIF `pico:dht_read/2` ativo | Precisa de NIF `esp:dht_read/2` se for usar DHT11 físico no ESP32 |
| Memória RAM | ~264 KB (RP2040) | ~320–520 KB SRAM (+ PSRAM em WROVER/S3) — bem mais folgado para Wi-Fi/TCP! |

---

## 7. Solução Rápida de Problemas com `esptool`

| Erro | Causa Provável | Como Resolver |
| :--- | :--- | :--- |
| `Failed to connect to ESP32: Timed out` | Placa não entrou em modo bootloader | Segure o botão **`BOOT`**, dê um toque em **`EN/RST`**, solte `RST` e só solte `BOOT` quando iniciar o upload |
| `PermissionError` / `could not open port COMx` | Monitor serial ainda aberto | Feche o `miniterm`, PuTTY ou Serial Monitor do VS Code |
| `Invalid head of packet` / `MD5 mismatch` | Baud rate alto demais ou cabo ruim | Reduza para `--baud 115200` e troque o cabo USB |
| Placa não inicia o `.avm` após gravar | Offset errado | Confira na tabela da Seção 2: firmware em `0x1000` (ESP32/S2) ou `0x0` (S3/C3/C6), e `.avm` **sempre** em `0x210000` |
| Caracteres estranhos no serial | Velocidade errada no monitor | Configure o monitor serial para **115200 bps, 8N1** |
