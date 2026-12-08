$ErrorActionPreference = "Stop"

$TUNNEL_NAME = "hoca-pc"
$CLI_DIR = "C:\vscode-cli"
$WORK_DIR = "C:\kosular"
$PY_DIR = "C:\ProgramData\miniconda3"
$PY_PACKAGES = "numpy scipy numba matplotlib openpyxl"
$ACTIVE_HOURS_START = 8
$ACTIVE_HOURS_END = 2


function Step($n, $msg) { Write-Host ""; Write-Host "[$(Get-Date -Format HH:mm:ss)] ADIM $n : $msg" -ForegroundColor Cyan }
function Info($msg) { Write-Host "    $msg" }

$HERE = Split-Path -Parent $MyInvocation.MyCommand.Path
$LOG = Join-Path $HERE "vscode_tunnel_kurulum_log.txt"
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

Step 0 "Yonetici kontrolu"
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Info "Yonetici: $admin   Kullanici: $env:USERNAME   PowerShell: $($PSVersionTable.PSVersion)"
if (-not $admin) { throw "Bu script yonetici olarak calistirilmali (PowerShell > sag tik > Yonetici olarak calistir)." }
try { $nc = Test-NetConnection global.rel.tunnels.api.visualstudio.com -Port 443 -WarningAction SilentlyContinue; Info "VS Code tunnel sunucusu erisim: $($nc.TcpTestSucceeded)" } catch { }

Step 1 "Guc ve Windows Update"
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
powercfg /change monitor-timeout-ac 30
Info "Uyku kapali."
$ux = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
New-Item -Path $ux -Force | Out-Null
Set-ItemProperty -Path $ux -Name ActiveHoursStart -Value $ACTIVE_HOURS_START -Type DWord
Set-ItemProperty -Path $ux -Name ActiveHoursEnd -Value $ACTIVE_HOURS_END -Type DWord
$au = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
New-Item -Path $au -Force | Out-Null
Set-ItemProperty -Path $au -Name NoAutoRebootWithLoggedOnUsers -Value 1 -Type DWord
Info "Otomatik yeniden baslatma kapali, aktif saatler $ACTIVE_HOURS_START-$ACTIVE_HOURS_END."

Step 2 "Python ($PY_DIR)"
$py = Join-Path $PY_DIR "python.exe"
if (-not (Test-Path $py)) {
    $inst = Join-Path $env:TEMP "miniconda.exe"
    Info "Miniconda indiriliyor..."
    Invoke-WebRequest "https://repo.anaconda.com/miniconda/Miniconda3-latest-Windows-x86_64.exe" -OutFile $inst -UseBasicParsing
    Info "Miniconda kuruluyor (sessiz, 3-10 dakika surebilir)..."
    $p = Start-Process -Wait -PassThru $inst -ArgumentList "/InstallationType=AllUsers", "/RegisterPython=0", "/AddToPath=0", "/S", "/D=$PY_DIR"
    Info "Kurulum cikis kodu: $($p.ExitCode)"
} else { Info "Python zaten var." }
if (-not (Test-Path $py)) { throw "Python kurulamadi ($py yok)" }
& $py --version
Info "Paketler kuruluyor: $PY_PACKAGES"
& $py -m pip install --upgrade pip
& $py -m pip install $PY_PACKAGES.Split(" ")
& $py -c "import numpy, scipy, numba, matplotlib; print('numpy', numpy.__version__, 'scipy', scipy.__version__, 'numba', numba.__version__)"
if ($LASTEXITCODE -ne 0) { throw "Python paketleri kurulamadi" }

Step 3 "Calisma klasoru $WORK_DIR"
New-Item -ItemType Directory -Force $WORK_DIR | Out-Null
Copy-Item (Join-Path $HERE "kosu_baslat.py") (Join-Path $WORK_DIR "kosu_baslat.py") -Force
Info "kosu_baslat.py kopyalandi."

Step 4 "VS Code CLI ($CLI_DIR)"
$code = Join-Path $CLI_DIR "code.exe"
if (-not (Test-Path $code)) {
    New-Item -ItemType Directory -Force $CLI_DIR | Out-Null
    $zip = Join-Path $env:TEMP "vscode_cli.zip"
    Info "Indiriliyor..."
    Invoke-WebRequest "https://code.visualstudio.com/sha/download?build=stable&os=cli-win32-x64" -OutFile $zip -UseBasicParsing
    Expand-Archive $zip $CLI_DIR -Force
} else { Info "Zaten var." }
if (-not (Test-Path $code)) { throw "code.exe bulunamadi ($code)" }
& $code --version

Step 5 "GitHub girisi (cihaz kodu)"
Info "Asagida bir kod ve github.com/login/device linki cikacak."
Info "Linki HERHANGI bir cihazda (kendi PC'n, telefon) ac, kodu gir, GitHub hesabinla onayla."
& $code tunnel user login --provider github
Info "login cikis kodu: $LASTEXITCODE"
& $code tunnel user show
if ($LASTEXITCODE -ne 0) { throw "GitHub girisi yapilamadi" }

Step 6 "Tunnel servisi ($TUNNEL_NAME)"
try { & $code tunnel service uninstall 2>&1 | ForEach-Object { Info "$_" } } catch { }
& $code tunnel service install --accept-server-license-terms --name $TUNNEL_NAME
Info "service install cikis kodu: $LASTEXITCODE"
if ($LASTEXITCODE -ne 0) { throw "Tunnel servisi kurulamadi: VS Code tunnel sunucusuna (global.rel.tunnels.api.visualstudio.com) ulasilamiyor" }
Start-Sleep 10
& $code tunnel status

Write-Host ""
Write-Host "KURULUM BITTI. Tunnel adi: $TUNNEL_NAME" -ForegroundColor Green
Write-Host "Baglanmak: tarayicida https://vscode.dev/tunnel/$TUNNEL_NAME  veya VS Code > Remote Explorer > Tunnels" -ForegroundColor Green
Write-Host "Not: tunnel bu Windows oturumuyla calisir; PC yeniden baslarsa $env:USERNAME ile oturum acilmali." -ForegroundColor Yellow
Write-Host "Log: $LOG"
if ($TR) { try { Stop-Transcript | Out-Null } catch { } }
