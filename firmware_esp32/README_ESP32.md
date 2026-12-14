# Firmware AtomVM v0.6.6 — Família ESP32 (DIX)

Esta pasta contém **todas as imagens oficiais pré-compiladas do AtomVM v0.6.6** para a família ESP32 (já com a `atomvmlib` embutida):

| Arquivo | Chip / Placa | Offset do Firmware | Offset do App `.avm` (DIX) |
| --- | --- | --- | --- |
| `AtomVM-esp32-0.6.6-dix.img` | **ESP32 clássico — Edição DIX (recomendada: DHT11/DHT22 + Watchdog HW + `otp_socket.c` blindado)** | `0x1000` | `0x210000` |
| `AtomVM-esp32-v0.6.6.img` | ESP32 clássico (WROOM / WROVER — oficial) | `0x1000` | `0x210000` |
| `AtomVM-esp32s2-v0.6.6.img` | ESP32-S2 | `0x1000` | `0x210000` |
| `AtomVM-esp32s3-v0.6.6.img` | ESP32-S3 | `0x0` | `0x210000` |
| `AtomVM-esp32c2-v0.6.6.img` | ESP32-C2 | `0x0` | `0x210000` |
| `AtomVM-esp32c3-v0.6.6.img` | ESP32-C3 | `0x0` | `0x210000` |
| `AtomVM-esp32c6-v0.6.6.img` | ESP32-C6 | `0x0` | `0x210000` |
| `AtomVM-esp32h2-v0.6.6.img` | ESP32-H2 | `0x0` | `0x210000` |
| `AtomVM-esp32p4-v0.6.6.img` | ESP32-P4 *(experimental, sem rede na v0.6.6)* | `0x2000` | `0x210000` |
| `atomvmlib-v0.6.6.avm` | Biblioteca padrão AtomVM (standalone) | — | — |

## 1. Pré-requisito (`esptool`)

Instale o gravador oficial da Espressif e o monitor serial (requer Python):

```powershell
pip install esptool pyserial
```

## 2. Gravar o Firmware AtomVM (apenas 1 vez por placa)

Substitua `COM3` pela porta serial da sua placa (confira no Gerenciador de Dispositivos do Windows — sintaxe `esptool v5`):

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

**ESP32-P4 (offset `0x2000`):**
```powershell
python -m esptool --chip esp32p4 --port COM3 --baud 460800 write-flash 0x2000 firmware_esp32\AtomVM-esp32p4-v0.6.6.img
```

## 3. Compilar e Gravar seu programa DIX (`.avm`)

1. Compile o programa DIX para gerar o pacote `.avm` na pasta `build/`:
   ```powershell
   .\dix.bat -c -esp32 src\06_hardware_gpio_pwm_adc.dix
   ```
2. Grave o `.avm` na partição de aplicação (`0x210000`), ajustando `--chip` e `--port`:
   ```powershell
   python -m esptool --chip esp32 --port COM3 --baud 460800 write-flash 0x210000 build\06_hardware_gpio_pwm_adc.avm
   ```

## 4. Ver a saída (`out(...)`) no Monitor Serial

Conecte em qualquer monitor serial (PuTTY, Tera Term, VS Code Serial Monitor ou `python -m serial.tools.miniterm COM3 115200`) na porta `COM` da placa com **115200 bps**. Para a rotina passo a passo completa de testes no ESP32, consulte `docs/ROTINA_TESTES_ESP32.md`.
