# SENTRY-DIX — Pacote Completo de Desenvolvimento, Compilação e Gravação (ESP32)

Este diretório contém todo o ambiente autossuficiente do projeto **SENTRY ESP32** escrito na linguagem **DIX v0.1.0** (AtomVM 0.6.6-DIX), pronto para ser aberto diretamente no **Antigravity** ou **VS Code**, editado, compilado e gravado no microcontrolador **ESP32**.

---

## 1. Pré-requisitos na Máquina

1. **Erlang/OTP** instalado e no `PATH` (fornece os comandos `erl` e `erlc` usados pelo compilador DIX).
2. **Python 3** instalado e no `PATH` (o script `flash_esp32.bat` instala `esptool` e `pyserial` automaticamente na primeira execução se não estiverem presentes).
3. **Driver USB-Serial** da placa ESP32 (CP2102 ou CH340, conforme a placa utilizada).
4. *(Opcional)* Instalar a extensão de realce de sintaxe DIX: `extensao_vscode\dix-language-1.0.0.vsix`.

---

## 2. Estrutura da Pasta

| Pasta / Arquivo | Descrição |
|---|---|
| `src\sentry_esp32.dix` | Código-fonte principal do sistema SENTRY ESP32 |
| `build\sentry_esp32.avm` | Pacote compilado pronto para gravação direta no ESP32 (`offset 0x210000`) |
| `BIBLIOTECAS\MFRC522\` | Biblioteca oficial `mfrc522.dix` (auditada) + datasheet `MFRC522.PDF` |
| `BIBLIOTECAS\DHT\` | Biblioteca de referência `dht.dix` |
| `firmware_esp32\AtomVM-esp32-0.6.6-dix.img` | Firmware base customizado do AtomVM para ESP32 (SPI, IR RMT 38 kHz, DHT11 Open-Drain, NVS e Watchdog) |
| `bin\` | Módulos compilados (`.beam`) do compilador e runtime DIX |
| `compilador_src\` | Código-fonte Erlang (`.erl`) completo do compilador DIX |
| `docs\SENTRY_ESP32_Documentacao_Tecnica.pdf` | Documentação técnica completa (15 páginas) com pinout, arquitetura, máquina de estados, regras TOGGLE, Cache Flash Forma B, DHT11, IR e API REST |
| `docs\MANUAL_DIX_v0.1.0.pdf` / `.md` | Manual oficial da linguagem DIX |
| `docs\DIX_PARA_IAG_v0.1.0.md` | Guia resumido da linguagem DIX otimizado para agentes de IA (Antigravity) |
| `dix.bat` / `dix.ps1` | Compilador DIX via linha de comando |
| `flash_esp32.bat` | Gravador serial ESP32 (firmware, programa `.dix`/`.avm` e monitor serial) |
| `recompilar_compilador.bat` | Recompila os fontes em `compilador_src\*.erl` diretamente para `bin\` |

---

## 3. Comandos Principais (PowerShell / Terminal)

> **Importante:** Substitua `COM9` pela porta serial em que o seu ESP32 apareceu no Gerenciador de Dispositivos do Windows.

### A) Gravar o Firmware Base AtomVM-DIX (somente 1 vez em uma placa ESP32 nova)
```powershell
.\flash_esp32.bat COM9 --firmware
```

### B) Compilar o Código-Fonte DIX (`src\sentry_esp32.dix`)
```powershell
.\dix.bat -c -esp32 src\sentry_esp32.dix
```
Gera automaticamente `build\sentry_esp32.beam` e `build\sentry_esp32.avm`.

### C) Gravar o Programa Compilado no ESP32
```powershell
.\flash_esp32.bat COM9 build\sentry_esp32.avm
```
*(Ou compile e grave em um único comando: `.\flash_esp32.bat COM9 src\sentry_esp32.dix`)*

### D) Abrir o Monitor Serial (115200 bps — para sair pressione `Ctrl+]`)
```powershell
.\flash_esp32.bat COM9 --monitor
```

### E) Recompilar o Compilador DIX (somente se editar algum arquivo em `compilador_src\`)
```powershell
.\recompilar_compilador.bat
```

---

## 4. Usando esta Pasta no Antigravity

Ao abrir a pasta `SENTRY-DIX` como workspace no **Antigravity**:
- Leia `docs\SENTRY_ESP32_Documentacao_Tecnica.pdf` para entender toda a lógica, pinout e regras do projeto.
- O arquivo `docs\DIX_PARA_IAG_v0.1.0.md` serve como referência rápida de sintaxe da linguagem DIX para o agente de IA.
- Após qualquer edição em `src\sentry_esp32.dix`, basta pedir ao agente para compilar com `.\dix.bat -c -esp32 src\sentry_esp32.dix` e gravar na porta `COMx` com `.\flash_esp32.bat COMx build\sentry_esp32.avm`.
