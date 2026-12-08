param([string]$Token = "")
$ErrorActionPreference = "Stop"

$REPO_URL = "https://github.com/adzetto/kosu"
$RUNNER_NAME = "hoca-pc"
$RUNNER_DIR = "C:\actions-runner"
$WORK_DIR = "C:\kosular"
$PY = "C:\ProgramData\miniconda3\python.exe"


function Step($n, $msg) { Write-Host ""; Write-Host "[$(Get-Date -Format HH:mm:ss)] ADIM $n : $msg" -ForegroundColor Cyan }
function Info($msg) { Write-Host "    $msg" }

$HERE = Split-Path -Parent $MyInvocation.MyCommand.Path
$LOG = Join-Path $HERE "github_runner_kurulum_log.txt"
try { Stop-Transcript | Out-Null } catch { }
try { Start-Transcript -Path $LOG -Force | Out-Null; $TR = $true } catch { $TR = $false; Write-Host "Not: log dosyasi acilamadi, devam ediliyor." -ForegroundColor Yellow }

trap {
    Write-Host ""
    Write-Host "HATA: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Yer : $($_.InvocationInfo.PositionMessage)" -ForegroundColor Red
    Write-Host "Log : $LOG" -ForegroundColor Red
    if ($TR) { try { Stop-Transcript | Out-Null } catch { } }
    exit 1
}

Step 0 "Kontroller"
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Info "Yonetici: $admin"
if (-not $admin) { throw "Bu script yonetici olarak calistirilmali." }
if (-not $Token) { throw "Token yok. Kullanim: .\4_hoca_pc_github_runner.ps1 -Token XXXXX" }
if (-not (Test-Path $PY)) { throw "Python yok ($PY). Once 3_hoca_pc_vscode_tunnel.ps1 (ADIM 2) ile kurulmali." }
Info "Python: $PY"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$bad = 0
foreach ($u in "https://api.github.com", "https://pipelines.actions.githubusercontent.com", "https://broker.actions.githubusercontent.com", "https://results-receiver.actions.githubusercontent.com", "https://objects.githubusercontent.com") {
    try { Invoke-WebRequest $u -UseBasicParsing -TimeoutSec 20 | Out-Null; Info "$u -> erisim var" }
    catch {
        if ($_.Exception.Response) { Info "$u -> erisim var (HTTP $([int]$_.Exception.Response.StatusCode))" }
        else { Info "$u -> ERISIM YOK: $($_.Exception.Message)"; $bad++ }
    }
}
if ($bad -gt 0) { Write-Host "    Uyari: $bad adrese erisilemedi, runner calismayabilir. Devam ediliyor." -ForegroundColor Yellow }

Step 1 "Runner indir ($RUNNER_DIR)"
New-Item -ItemType Directory -Force $RUNNER_DIR | Out-Null
if (-not (Test-Path "$RUNNER_DIR\config.cmd")) {
    $rel = Invoke-RestMethod "https://api.github.com/repos/actions/runner/releases/latest" -UseBasicParsing
    $asset = $rel.assets | Where-Object { $_.name -like "actions-runner-win-x64-*.zip" } | Select-Object -First 1
    Info "Surum: $($rel.tag_name)  $($asset.name)"
    $zip = Join-Path $env:TEMP $asset.name
    Invoke-WebRequest $asset.browser_download_url -OutFile $zip -UseBasicParsing
    Expand-Archive $zip $RUNNER_DIR -Force
} else { Info "Zaten indirilmis." }

Step 2 "Runner kaydi ve servis"
Set-Location $RUNNER_DIR
if (Test-Path "$RUNNER_DIR\.runner") {
    Info "Eski kayit var, kaldiriliyor..."
    Get-Service "actions.runner.*" -ErrorAction SilentlyContinue | Stop-Service -Force -ErrorAction SilentlyContinue
    & .\config.cmd remove --token $Token
    Info "remove cikis kodu: $LASTEXITCODE"
}
& .\config.cmd --unattended --url $REPO_URL --token $Token --name $RUNNER_NAME --labels $RUNNER_NAME --work _work --runasservice --replace
Info "config cikis kodu: $LASTEXITCODE"
if ($LASTEXITCODE -ne 0) { throw "Runner kaydi basarisiz" }

Step 3 "Izinler ve klasor"
New-Item -ItemType Directory -Force $WORK_DIR | Out-Null
icacls $WORK_DIR /grant "*S-1-5-20:(OI)(CI)M"
if (Test-Path (Join-Path $HERE "kosu_baslat.py")) { Copy-Item (Join-Path $HERE "kosu_baslat.py") (Join-Path $WORK_DIR "kosu_baslat.py") -Force; Info "kosu_baslat.py kopyalandi." }
if (-not (Test-Path (Join-Path $WORK_DIR "kosu_baslat.py"))) { throw "C:\kosular\kosu_baslat.py yok" }

Step 4 "Servis durumu"
Start-Sleep 10
Get-Service "actions.runner.*" | Format-Table Name, Status, StartType -AutoSize
Get-ChildItem "$RUNNER_DIR\_diag" -Filter "Runner_*.log" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1 | ForEach-Object { Get-Content $_.FullName -Tail 8 }

Write-Host ""
Write-Host "KURULUM BITTI. Runner: $RUNNER_NAME  ($REPO_URL)" -ForegroundColor Green
Write-Host "Log: $LOG"
if ($TR) { try { Stop-Transcript | Out-Null } catch { } }
