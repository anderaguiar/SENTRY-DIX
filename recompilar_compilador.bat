@echo off
setlocal

echo ============================================================================
echo  SENTRY-DIX - Recompilando o Compilador DIX (compilador_src\*.erl -^> bin\)
echo ============================================================================

where erlc >nul 2>&1
if errorlevel 1 (
    echo [ERRO] 'erlc' nao encontrado no PATH. Instale o Erlang/OTP.
    exit /b 1
)

if not exist "%~dp0bin" mkdir "%~dp0bin"

for %%F in ("%~dp0compilador_src\dix_*.erl") do (
    echo [BUILD] Compilando %%~nxF...
    erlc -o "%~dp0bin" "%%F"
    if errorlevel 1 (
        echo [ERRO] Falha ao compilar %%~nxF
        exit /b 1
    )
)

echo.
echo [SUCESSO] Compilador DIX atualizado em bin\
echo Agora voce pode compilar o projeto com:
echo   .\dix.bat -c -esp32 src\sentry_esp32.dix
exit /b 0
