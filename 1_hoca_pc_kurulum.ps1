$ErrorActionPreference = "Stop"

$HOSTNAME_TS = "hoca-pc"
$USER_NAME = "kosu"
$WORK_DIR = "C:\kosular"
$PY_DIR = "C:\ProgramData\miniconda3"
$PY_PACKAGES = "numpy scipy numba matplotlib openpyxl"
$INSTALL_RUSTDESK = $true
$ACTIVE_HOURS_START = 8
$ACTIVE_HOURS_END = 2


function New-RandomPassword($n) {
    $chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!#%+=?@"
    $bytes = New-Object byte[] $n
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
}

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Write-Host "Bu script yonetici olarak calistirilmali (PowerShell > sag tik > Yonetici olarak calistir)." -ForegroundColor Red; exit 1 }

$HERE = Split-Path -Parent $MyInvocation.MyCommand.Path
$PKG = Join-Path ([Environment]::GetFolderPath("Desktop")) "baglanti_paketi"
New-Item -ItemType Directory -Force $PKG | Out-Null
$ts = "C:\Program Files\Tailscale\tailscale.exe"
if (-not (Test-Path $ts)) {
    winget install --id Tailscale.Tailscale -e --silent --accept-source-agreements --accept-package-agreements | Out-Null
}
if (-not (Test-Path $ts)) { throw "Tailscale kurulamadi" }
& $ts up --unattended --hostname=$HOSTNAME_TS
$TS_IP = (& $ts ip -4 | Select-Object -First 1).Trim()
$PASS = New-RandomPassword 20
$sec = ConvertTo-SecureString $PASS -AsPlainText -Force
if (Get-LocalUser -Name $USER_NAME -ErrorAction SilentlyContinue) {
    Set-LocalUser -Name $USER_NAME -Password $sec -PasswordNeverExpires $true
} else {
    New-LocalUser -Name $USER_NAME -Password $sec -PasswordNeverExpires -AccountNeverExpires -Description "Uzaktan analiz kosulari" | Out-Null
}
try { Add-LocalGroupMember -SID "S-1-5-32-545" -Member $USER_NAME -ErrorAction Stop } catch { }
try { Add-LocalGroupMember -SID "S-1-5-32-555" -Member $USER_NAME -ErrorAction Stop } catch { }
$cap = Get-WindowsCapability -Online -Name "OpenSSH.Server*" | Select-Object -First 1
if ($cap.State -ne "Installed") { Add-WindowsCapability -Online -Name $cap.Name | Out-Null }
Set-Service -Name sshd -StartupType Automatic
Start-Service sshd
New-ItemProperty -Path "HKLM:\SOFTWARE\OpenSSH" -Name DefaultShell -Value "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -PropertyType String -Force | Out-Null
$key = Join-Path $PKG "kosu_anahtar"
Remove-Item "$key", "$key.pub" -ErrorAction SilentlyContinue
cmd /c "ssh-keygen -t ed25519 -f `"$key`" -N `"`" -q -C kosu@$HOSTNAME_TS"
if (-not (Test-Path "$key.pub")) { throw "ssh-keygen basarisiz" }
$auth = "C:\ProgramData\ssh\kosu_authorized_keys"
Copy-Item "$key.pub" $auth -Force
icacls $auth /inheritance:r /grant "*S-1-5-18:F" "*S-1-5-32-544:F" "${USER_NAME}:R" | Out-Null
$cfg = "C:\ProgramData\ssh\sshd_config"
if (-not (Test-Path "$cfg.yedek")) { Copy-Item $cfg "$cfg.yedek" }
$orig = Get-Content "$cfg.yedek"
$head = @(
    "PubkeyAuthentication yes",
    "PasswordAuthentication no",
    "AllowUsers $USER_NAME",
    "ClientAliveInterval 30",
    "ClientAliveCountMax 20",
    "TCPKeepAlive yes",
    ""
)
$tail = @(
    "",
    "Match User $USER_NAME",
    "       AuthorizedKeysFile __PROGRAMDATA__/ssh/kosu_authorized_keys"
)
$body = $orig | Where-Object { $_ -notmatch '^\s*(PubkeyAuthentication|PasswordAuthentication|AllowUsers|ClientAliveInterval|ClientAliveCountMax|TCPKeepAlive)\b' }
[IO.File]::WriteAllLines($cfg, [string[]]($head + $body + $tail), (New-Object Text.UTF8Encoding($false)))
Restart-Service sshd
Get-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -ErrorAction SilentlyContinue | Disable-NetFirewallRule
Remove-NetFirewallRule -Name "kosu-ssh-tailscale" -ErrorAction SilentlyContinue
New-NetFirewallRule -Name "kosu-ssh-tailscale" -DisplayName "SSH (yalnizca Tailscale)" -Direction Inbound -Protocol TCP -LocalPort 22 -RemoteAddress "100.64.0.0/10" -Action Allow | Out-Null
powercfg /change standby-timeout-ac 0 | Out-Null
powercfg /change hibernate-timeout-ac 0 | Out-Null
powercfg /change monitor-timeout-ac 30 | Out-Null
$ux = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
New-Item -Path $ux -Force | Out-Null
Set-ItemProperty -Path $ux -Name ActiveHoursStart -Value $ACTIVE_HOURS_START -Type DWord
Set-ItemProperty -Path $ux -Name ActiveHoursEnd -Value $ACTIVE_HOURS_END -Type DWord
$au = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
New-Item -Path $au -Force | Out-Null
Set-ItemProperty -Path $au -Name NoAutoRebootWithLoggedOnUsers -Value 1 -Type DWord
$py = Join-Path $PY_DIR "python.exe"
if (-not (Test-Path $py)) {
    $inst = Join-Path $env:TEMP "miniconda.exe"
    Invoke-WebRequest "https://repo.anaconda.com/miniconda/Miniconda3-latest-Windows-x86_64.exe" -OutFile $inst -UseBasicParsing
    Start-Process -Wait $inst -ArgumentList "/InstallationType=AllUsers", "/RegisterPython=0", "/AddToPath=0", "/S", "/D=$PY_DIR"
}
if (-not (Test-Path $py)) { throw "Python kurulamadi" }
& $py -m pip install --upgrade pip | Out-Null
& $py -m pip install -q $PY_PACKAGES.Split(" ") | Out-Null
& $py -c "import numpy, scipy, numba, matplotlib"
if ($LASTEXITCODE -ne 0) { throw "Python paketleri kurulamadi" }
New-Item -ItemType Directory -Force $WORK_DIR | Out-Null
icacls $WORK_DIR /grant "${USER_NAME}:(OI)(CI)M" | Out-Null
Copy-Item (Join-Path $HERE "kosu_baslat.py") (Join-Path $WORK_DIR "kosu_baslat.py") -Force
Copy-Item (Join-Path $HERE "2_baglanan_pc_kurulum.ps1"), (Join-Path $HERE "kosu.ps1"), (Join-Path $HERE "BENIOKU.txt") $PKG -Force

$RD_ID = ""
$RD_PASS = ""
if ($INSTALL_RUSTDESK) {
    try {
        $rd = "C:\Program Files\RustDesk\rustdesk.exe"
        if (-not (Test-Path $rd)) { winget install --id RustDesk.RustDesk -e --silent --accept-source-agreements --accept-package-agreements | Out-Null }
        if (Test-Path $rd) {
            $RD_PASS = New-RandomPassword 14
            Start-Sleep 5
            & $rd --password $RD_PASS | Out-Null
            Start-Sleep 3
            $RD_ID = (& $rd --get-id | Out-String).Trim()
        }
    } catch { }
}

$info = @"
HOCA PC BAGLANTI BILGILERI  (gizli tutun, paylasmayin)
Olusturulma: $(Get-Date -Format "yyyy-MM-dd HH:mm")

Tailscale adi    : $HOSTNAME_TS
Tailscale IP     : $TS_IP
SSH kullanicisi  : $USER_NAME
SSH anahtari     : kosu_anahtar  (sifre gerekmez)
Kullanici sifresi: $PASS   (yalnizca RDP / yerel oturum icin; SSH sifreyle kabul etmez)
Calisma klasoru  : $WORK_DIR
Python           : $py
RustDesk ID      : $RD_ID
RustDesk sifresi : $RD_PASS

Baglanacak PC'de: bu klasoru (baglanti_paketi) kopyalayin ve icindeki
2_baglanan_pc_kurulum.ps1 dosyasini calistirin.
"@
$info | Set-Content (Join-Path $PKG "bilgiler.txt") -Encoding UTF8
"$TS_IP" | Set-Content (Join-Path $PKG "ip.txt") -Encoding ASCII
Write-Host "Kurulum bitti. Tailscale: $HOSTNAME_TS ($TS_IP). Paket: $PKG" -ForegroundColor Green
Write-Host "Elle: Tailscale panelinde $HOSTNAME_TS icin Disable key expiry; paketi USB ile tasiyin." -ForegroundColor Yellow
