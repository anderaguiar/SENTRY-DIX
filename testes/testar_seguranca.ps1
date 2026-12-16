$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

$TmpDir = Join-Path $Root "testes\_tmp"
New-Item -ItemType Directory -Force -Path $TmpDir | Out-Null

$falhas = 0
function Assert-Ok($cond, $msg) {
    if ($cond) {
        Write-Host "[PASS] $msg" -ForegroundColor Green
    } else {
        Write-Host "[FAIL] $msg" -ForegroundColor Red
        $script:falhas++
    }
}

function Write-Utf8NoBom($path, $content) {
    $enc = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($path, $content, $enc)
}

Write-Host "============================================================"
Write-Host " SUITE DE TESTES DE SEGURANCA NATIVA DA LINGUAGEM DIX"
Write-Host "============================================================"

# 0) Verifica criacao automatica da pasta SECURITY/ sem precisar de comandos
$SecDir = Join-Path $Root "SECURITY"
$SecPolicy = Join-Path $SecDir "policy.conf"
$SecRegras = Join-Path $SecDir "regras.dix"
if (Test-Path $SecDir) { Remove-Item -Recurse -Force $SecDir }

# 1) Fixture inseguro: senha hardcoded + http:// externo + wifi_ap fraco
$ArqInseguro = Join-Path $TmpDir "teste_inseguro.dix"
Write-Utf8NoBom $ArqInseguro @"
WIFI_SENHA = "segredo123"
API_URL = "http://api.externa-insegura.com/dados"
r = wifi_ap("MEU-AP", "123")
out(r)
"@

# 1a) Modo DEV: deve criar SECURITY/ automaticamente, avisar e NAO bloquear
$outDev = & .\dix.bat -c -esp32 $ArqInseguro 2>&1 | Out-String
$rcDev = $LASTEXITCODE
Assert-Ok ((Test-Path $SecPolicy) -and (Test-Path $SecRegras)) "Pasta SECURITY/ (policy.conf + regras.dix) criada automaticamente"
Assert-Ok ($rcDev -eq 0) "Modo DEV compila com avisos sem bloquear (exit=$rcDev)"
Assert-Ok ($outDev -match "SEC001" -and $outDev -match "SEC002" -and $outDev -match "SEC003") "Modo DEV detectou SEC001, SEC002 e SEC003"

# 1b) Modo PROD via flag (--prod): DEVE bloquear
$outProd = & .\dix.bat -c -esp32 --prod $ArqInseguro 2>&1 | Out-String
$rcProd = $LASTEXITCODE
Assert-Ok ($rcProd -ne 0) "Modo --prod bloqueia credencial hardcoded / HTTP externo / AP fraco (exit=$rcProd)"

# 1c) Modo PROD via SECURITY/policy.conf (sem passar --prod na CLI!): DEVE bloquear
$policyOrig = Get-Content $SecPolicy -Raw
Write-Utf8NoBom $SecPolicy "modo=prod`nexigir_wdt=true`n"
$outPolicyProd = & .\dix.bat -c -esp32 $ArqInseguro 2>&1 | Out-String
$rcPolicyProd = $LASTEXITCODE
Assert-Ok ($rcPolicyProd -ne 0) "SECURITY/policy.conf (modo=prod) bloqueia automaticamente sem flag CLI"
Write-Utf8NoBom $SecPolicy $policyOrig

# 1d) Flag --no-sec-lint: compila silenciosamente
$outNoLint = & .\dix.bat -c -esp32 --no-sec-lint $ArqInseguro 2>&1 | Out-String
$rcNoLint = $LASTEXITCODE
Assert-Ok ($rcNoLint -eq 0 -and -not ($outNoLint -match "SEC001")) "Flag --no-sec-lint desabilita lint de seguranca"

# 2) Fixture seguro + LAN privada + Watchdog + fallback ?? + SHA-256
$ArqSeguro = Join-Path $TmpDir "teste_seguro.dix"
Write-Utf8NoBom $ArqSeguro @"
WIFI_SENHA = ""
SERVER_URL = "http://192.168.1.50:3000"
wdt_init(15000)
wdt_feed()
pin_mode(2, "saida")
digital_write(2, 0)
resp = http_get(SERVER_URL) ?? ""
out(resp)
"@

$outSegProd = & .\dix.bat -c -esp32 --prod $ArqSeguro 2>&1 | Out-String
$rcSegProd = $LASTEXITCODE
Assert-Ok ($rcSegProd -eq 0) "Codigo seguro com LAN privada + WDT + ?? passa em --prod (exit=$rcSegProd)"

$AvmSeg = Join-Path $Root "build\teste_seguro.avm"
$ShaSeg = "$AvmSeg.sha256"
Assert-Ok ((Test-Path $AvmSeg) -and (Test-Path $ShaSeg)) "Build gerou teste_seguro.avm e teste_seguro.avm.sha256"

$pyCheck = "import hashlib, sys; p=sys.argv[1]; exp=open(p+'.sha256').read().strip().split()[0].lower(); got=hashlib.sha256(open(p,'rb').read()).hexdigest().lower(); sys.exit(0 if exp==got else 1)"
python -c $pyCheck $AvmSeg
Assert-Ok ($LASTEXITCODE -eq 0) "Verificacao SHA-256 aprova pacote .avm integro"

$bytesOrig = [System.IO.File]::ReadAllBytes($AvmSeg)
$bytesAdul = $bytesOrig.Clone()
$bytesAdul[0] = $bytesAdul[0] -bxor 1
[System.IO.File]::WriteAllBytes($AvmSeg, $bytesAdul)
python -c $pyCheck $AvmSeg
Assert-Ok ($LASTEXITCODE -ne 0) "Verificacao SHA-256 rejeita pacote .avm adulterado (1 bit alterado)"
[System.IO.File]::WriteAllBytes($AvmSeg, $bytesOrig)

# 3) Exemplo oficial 19_seguranca_dominio.dix usando import "SECURITY/regras"
$outEx19 = & .\dix.bat -i src\19_seguranca_dominio.dix 2>&1 | Out-String
$rcEx19 = $LASTEXITCODE
Assert-Ok ($rcEx19 -eq 0) "Exemplo 19_seguranca_dominio.dix (import SECURITY/regras) executou sem erros"
Assert-Ok ($outEx19 -match "Spike corrigido=50%" -and $outEx19 -match "mantido=4C" -and $outEx19 -match "atuador=seguro \| fail_safe=true") "Regras de dominio (faixa, setpoint seguro e fail-safe) aprovadas"

$outEx19Mcu = & .\dix.bat -c -esp32 --prod src\19_seguranca_dominio.dix 2>&1 | Out-String
Assert-Ok ($LASTEXITCODE -eq 0) "Exemplo 19_seguranca_dominio.dix compila para ESP32 em --prod"

# Limpeza de artefatos temporarios de teste
Remove-Item -Recurse -Force $TmpDir -ErrorAction SilentlyContinue
Remove-Item (Join-Path $Root "build\teste_inseguro.*") -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $Root "build\teste_seguro.*") -Force -ErrorAction SilentlyContinue

Write-Host "============================================================"
if ($falhas -eq 0) {
    Write-Host " [SUCESSO] TODOS OS TESTES DE SEGURANCA PASSARAM!" -ForegroundColor Green
    exit 0
} else {
    Write-Host " [FALHA] $falhas teste(s) falharam." -ForegroundColor Red
    exit 1
}
