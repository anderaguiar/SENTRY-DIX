@echo off
setlocal enabledelayedexpansion

REM ============================================================================
REM DIX-LANG v0.1.0 - Gravador Rapido para ESP32 via Porta Serial (esptool v5)
REM Exemplos:
REM   .\flash_esp32.bat COM9 src\sentry_esp32.dix
REM   .\flash_esp32.bat COM9 build\sentry_esp32.avm
REM   .\flash_esp32.bat COM9 --firmware
REM   .\flash_esp32.bat COM9 --firmware esp32s3
REM   .\flash_esp32.bat COM9 --monitor
REM ============================================================================

if "%~1"=="" goto :uso
if "%~2"=="" goto :uso

set "PORTA=%~1"
set "ACAO=%~2"
set "CHIP=%~3"
if "%CHIP%"=="" set "CHIP=esp32"

REM Verifica se Python esta disponivel
python --version >nul 2>&1
if errorlevel 1 (
    echo [ERRO] Python nao encontrado no PATH. Instale Python 3 para usar o esptool.
    exit /b 1
)

REM Verifica se esptool esta instalado
python -m esptool version >nul 2>&1
if errorlevel 1 goto :instalar_esptool
goto :dispatch

:instalar_esptool
echo [INFO] esptool nao encontrado. Instalando esptool e pyserial...
python -m pip install esptool pyserial
if errorlevel 1 (
    echo [ERRO] Falha ao instalar esptool. Verifique sua conexao com a internet.
    exit /b 1
)

:dispatch
if /I "%ACAO%"=="--monitor" goto :modo_monitor
if /I "%ACAO%"=="--firmware" goto :modo_firmware
goto :modo_arquivo

:modo_monitor
echo [DIX-ESP32] Abrindo monitor serial em %PORTA% - 115200 bps. Para sair: Ctrl+]
python -m serial.tools.miniterm %PORTA% 115200
exit /b %errorlevel%

:modo_firmware
set "OFFSET=0x1000"
if /I "%CHIP%"=="esp32s3" set "OFFSET=0x0"
if /I "%CHIP%"=="esp32c2" set "OFFSET=0x0"
if /I "%CHIP%"=="esp32c3" set "OFFSET=0x0"
if /I "%CHIP%"=="esp32c6" set "OFFSET=0x0"
if /I "%CHIP%"=="esp32h2" set "OFFSET=0x0"
if /I "%CHIP%"=="esp32p4" set "OFFSET=0x2000"

set "IMG=%~dp0firmware_esp32\AtomVM-%CHIP%-0.6.6-dix.img"
if not exist "!IMG!" set "IMG=%~dp0firmware_esp32\AtomVM-%CHIP%-v0.6.6.img"
if not exist "!IMG!" (
    echo [ERRO] Firmware nao encontrado: !IMG!
    echo Chips suportados: esp32, esp32s2, esp32s3, esp32c2, esp32c3, esp32c6, esp32h2, esp32p4
    exit /b 1
)
echo [DIX-ESP32] Gravando firmware AtomVM [!IMG!] em %PORTA% [chip=%CHIP%, offset=!OFFSET!]...
python -m esptool --chip %CHIP% --port %PORTA% --baud 460800 write-flash !OFFSET! "!IMG!"
exit /b %errorlevel%

:modo_arquivo
if not exist "%ACAO%" (
    echo [ERRO] Arquivo nao encontrado: %ACAO%
    exit /b 1
)

for %%F in ("%ACAO%") do (
    set "NOME=%%~nF"
    set "EXT=%%~xF"
)

if /I "%EXT%"==".avm" (
    set "AVM=%ACAO%"
    goto :gravar_avm
)

echo [DIX-ESP32] Compilando %ACAO% para ESP32...
call "%~dp0dix.bat" -c -esp32 "%ACAO%"
if errorlevel 1 (
    echo [ERRO] Compilacao falhou. Gravacao cancelada.
    exit /b 1
)

set "AVM=%~dp0build\%NOME%.avm"
if not exist "%AVM%" (
    echo [ERRO] Pacote AVM nao encontrado: %AVM%
    exit /b 1
)

:gravar_avm
if exist "%AVM%.sha256" (
    echo [SEGURANCA] Validando integridade SHA-256 de %AVM%...
    python -c "import hashlib, sys; p=sys.argv[1]; exp=open(p+'.sha256').read().strip().split()[0].lower(); got=hashlib.sha256(open(p,'rb').read()).hexdigest().lower(); sys.exit(0 if exp==got else 1)" "%AVM%"
    if errorlevel 1 (
        echo [ERRO] Falha na verificacao SHA-256 de %AVM%! Arquivo corrompido ou adulterado. Gravacao abortada.
        exit /b 1
    )
    echo [SEGURANCA] SHA-256 verificado com sucesso!
)
echo [DIX-ESP32] Gravando %AVM% em %PORTA% [chip=%CHIP%, offset=0x210000]...
python -m esptool --chip %CHIP% --port %PORTA% --baud 460800 write-flash 0x210000 "%AVM%"
if errorlevel 1 (
    echo [ERRO] Falha ao gravar no ESP32. Dica: feche o monitor serial ou segure o botao BOOT.
    exit /b 1
)

echo.
echo [SUCESSO] Programa gravado no ESP32! Para ver a saida serial:
echo   .\flash_esp32.bat %PORTA% --monitor
exit /b 0

:uso
echo ============================================================================
echo  DIX-LANG v0.1.0 - Gravador Direto para ESP32 via Porta Serial
echo ============================================================================
echo Uso:
echo   .\flash_esp32.bat COM9 src\programa.dix [chip]    Compila e grava na placa
echo   .\flash_esp32.bat COM9 build\programa.avm [chip]  Grava pacote .avm direto
echo   .\flash_esp32.bat COM9 --firmware [chip]          Grava AtomVM-DIX 0.6.6
echo   .\flash_esp32.bat COM9 --monitor                  Abre monitor 115200 bps
echo.
echo Chips suportados - padrao esp32:
echo   esp32, esp32s2, esp32s3, esp32c2, esp32c3, esp32c6, esp32h2, esp32p4
exit /b 1
