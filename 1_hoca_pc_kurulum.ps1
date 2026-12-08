param([string]$AuthKey = "")
$ErrorActionPreference = "Stop"
$VerbosePreference = "Continue"
$ProgressPreference = "Continue"

$HOSTNAME_TS = "hoca-pc"
$USER_NAME = "kosu"
$WORK_DIR = "C:\kosular"
$PY_DIR = "C:\ProgramData\miniconda3"
$PY_PACKAGES = "numpy scipy numba matplotlib openpyxl"
$INSTALL_RUSTDESK = $true
$ACTIVE_HOURS_START = 8
$ACTIVE_HOURS_END = 2


function Step($n, $msg) { Write-Host ""; Write-Host "[$(Get-Date -Format HH:mm:ss)] ADIM $n : $msg" -ForegroundColor Cyan }
function Info($msg) { Write-Host "    $msg" }

function Connect-Tailscale($ts, $upArgs, $setArgs) {
    try { Start-Service Tailscale -ErrorAction Stop } catch { Info "Tailscale servisi: $($_.Exception.Message)" }
    Info "Tailscale servisi: $((Get-Service Tailscale -ErrorAction SilentlyContinue).Status)"
    try { $nc = Test-NetConnection controlplane.tailscale.com -Port 443 -WarningAction SilentlyContinue; Info "controlplane.tailscale.com:443 erisim: $($nc.TcpTestSucceeded)" } catch { }
    $st = $null
    try { $st = & $ts status --json | Out-String | ConvertFrom-Json } catch { }
    Info "Tailscale durumu: $($st.BackendState)"
    if ($st.BackendState -eq "Running") {
        Info "Zaten giris yapilmis. Ayarlar guncelleniyor: tailscale set $setArgs"
        if ($setArgs) { & $ts set $setArgs.Split(" ", [StringSplitOptions]::RemoveEmptyEntries); Info "tailscale set cikis kodu: $LASTEXITCODE" }
        return
    }
    if ($AuthKey) {
        Info "Auth key ile giris yapiliyor (tarayici gerekmez)..."
        & $ts up $upArgs.Split(" ", [StringSplitOptions]::RemoveEmptyEntries) --authkey=$AuthKey --timeout=120s
        Info "tailscale up cikis kodu: $LASTEXITCODE"
        if ($LASTEXITCODE -ne 0) { throw "Auth key ile giris basarisiz" }
        return
    }
    $o = Join-Path $env:TEMP "ts_up_out.txt"
    $e = Join-Path $env:TEMP "ts_up_err.txt"
    Info "Calistiriliyor: tailscale up $upArgs"
    $p = Start-Process $ts -ArgumentList "up $upArgs".Trim() -NoNewWindow -PassThru -RedirectStandardOutput $o -RedirectStandardError $e
    $shown = ""
    $last = ""
    $t0 = Get-Date
    while ($true) {
        Start-Sleep 3
        $st = $null
        try { $st = & $ts status --json | Out-String | ConvertFrom-Json } catch { }
        $state = "$($st.BackendState)"
        if ($state -ne $last) { Info "Tailscale durumu: $state"; $last = $state }
        if ($st.AuthURL -and $st.AuthURL -ne $shown) {
            $shown = $st.AuthURL
            Write-Host ""
            Write-Host "    GIRIS LINKI: $shown" -ForegroundColor Yellow
            Write-Host "    Tarayicida aciliyor; acilmazsa linki kopyalayip acin ve giris yapin." -ForegroundColor Yellow
            try { Start-Process $shown } catch { }
        }
        if ($state -eq "Running") { break }
        if ($p.HasExited) {
            Get-Content $o, $e -ErrorAction SilentlyContinue | ForEach-Object { Info "tailscale: $_" }
            if ($state -ne "Running") { throw "tailscale up bitti ama baglanti yok (cikis $($p.ExitCode))" }
        }
        $sec = [int]((Get-Date) - $t0).TotalSeconds
        if ($sec % 30 -lt 3) { Info "bekleniyor... $sec sn (giris yapilmasi bekleniyor)" }
        if ($sec -gt 900) { throw "15 dakikada Tailscale girisi yapilmadi" }
    }
    if (-not $p.HasExited) { Start-Sleep 3 }
}

function New-RandomPassword($n) {
    $chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!#%+=?@"
    $bytes = New-Object byte[] $n
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
}

$HERE = Split-Path -Parent $MyInvocation.MyCommand.Path
$PKG = Join-Path ([Environment]::GetFolderPath("Desktop")) "baglanti_paketi"
New-Item -ItemType Directory -Force $PKG | Out-Null
$LOG = Join-Path $PKG "kurulum_log.txt"
try { Stop-Transcript | Out-Null } catch { }
try { Start-Transcript -Path $LOG -Force | Out-Null; $TR = $true } catch { $TR = $false; Write-Host "Not: log dosyasi acilamadi ($($_.Exception.Message)), devam ediliyor." -ForegroundColor Yellow }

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
Info "Script klasoru: $HERE"
Info "Paket klasoru : $PKG"

Step 1 "Tailscale"
$ts = "C:\Program Files\Tailscale\tailscale.exe"
if (-not (Test-Path $ts)) {
    Info "Tailscale yok, winget ile kuruluyor (birkac dakika surebilir)..."
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { throw "winget bulunamadi. Microsoft Store'dan 'App Installer' kurun veya tailscale.com/download adresinden Tailscale'i elle kurun." }
    winget install --id Tailscale.Tailscale -e --silent --accept-source-agreements --accept-package-agreements
    Info "winget cikis kodu: $LASTEXITCODE"
} else { Info "Tailscale zaten kurulu." }
if (-not (Test-Path $ts)) { throw "Tailscale kurulamadi ($ts yok)" }
Connect-Tailscale $ts "--unattended --reset --hostname=$HOSTNAME_TS" "--unattended --hostname=$HOSTNAME_TS"
$TS_IP = (& $ts ip -4 | Select-Object -First 1).Trim()
Info "Tailscale IP: $TS_IP"
& $ts status

Step 2 "Kullanici: $USER_NAME"
$PASS = New-RandomPassword 20
$sec = ConvertTo-SecureString $PASS -AsPlainText -Force
if (Get-LocalUser -Name $USER_NAME -ErrorAction SilentlyContinue) {
    Info "Kullanici var, sifre yenileniyor."
    Set-LocalUser -Name $USER_NAME -Password $sec -PasswordNeverExpires $true
} else {
    Info "Kullanici olusturuluyor."
    New-LocalUser -Name $USER_NAME -Password $sec -PasswordNeverExpires -AccountNeverExpires -Description "Uzaktan analiz kosulari" | Out-Null
}
try { Add-LocalGroupMember -SID "S-1-5-32-545" -Member $USER_NAME -ErrorAction Stop; Info "Users grubuna eklendi." } catch { Info "Users grubu: $($_.Exception.Message)" }
try { Add-LocalGroupMember -SID "S-1-5-32-555" -Member $USER_NAME -ErrorAction Stop; Info "Remote Desktop Users grubuna eklendi." } catch { Info "Remote Desktop Users grubu: $($_.Exception.Message)" }

Step 3 "OpenSSH Server"
$cap = Get-WindowsCapability -Online -Name "OpenSSH.Server*" | Select-Object -First 1
Info "$($cap.Name) durum: $($cap.State)"
if ($cap.State -ne "Installed") {
    Info "Kuruluyor (Windows Update'ten iner, 2-10 dakika surebilir, takilmis gibi gorunebilir)..."
    Add-WindowsCapability -Online -Name $cap.Name
}
Set-Service -Name sshd -StartupType Automatic
Start-Service sshd
Info "sshd: $((Get-Service sshd).Status)"
New-ItemProperty -Path "HKLM:\SOFTWARE\OpenSSH" -Name DefaultShell -Value "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -PropertyType String -Force | Out-Null
Info "Varsayilan kabuk: PowerShell"

Step 4 "SSH anahtari"
$key = Join-Path $PKG "kosu_anahtar"
Remove-Item "$key", "$key.pub" -ErrorAction SilentlyContinue
$kg = "C:\Windows\System32\OpenSSH\ssh-keygen.exe"
if (-not (Test-Path $kg)) { $kg = "ssh-keygen" }
Info "ssh-keygen: $kg"
cmd /c "`"$kg`" -t ed25519 -f `"$key`" -N `"`" -C kosu@$HOSTNAME_TS"
if (-not (Test-Path "$key.pub")) { throw "ssh-keygen basarisiz" }
Info "Anahtar: $key"
$auth = "C:\ProgramData\ssh\kosu_authorized_keys"
Copy-Item "$key.pub" $auth -Force
icacls $auth /inheritance:r /grant "*S-1-5-18:F" "*S-1-5-32-544:F" "${USER_NAME}:R"

Step 5 "sshd_config"
$cfg = "C:\ProgramData\ssh\sshd_config"
if (-not (Test-Path "$cfg.yedek")) { Copy-Item $cfg "$cfg.yedek"; Info "Yedek: $cfg.yedek" }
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
& "C:\Windows\System32\OpenSSH\sshd.exe" -t
Info "sshd -t cikis kodu: $LASTEXITCODE (0 = config gecerli)"
Restart-Service sshd
Info "sshd: $((Get-Service sshd).Status)"

Step 6 "Guvenlik duvari (port 22 sadece Tailscale)"
Get-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -ErrorAction SilentlyContinue | Disable-NetFirewallRule
Remove-NetFirewallRule -Name "kosu-ssh-tailscale" -ErrorAction SilentlyContinue
New-NetFirewallRule -Name "kosu-ssh-tailscale" -DisplayName "SSH (yalnizca Tailscale)" -Direction Inbound -Protocol TCP -LocalPort 22 -RemoteAddress "100.64.0.0/10" -Action Allow | Format-List Name, Enabled, Action

Step 7 "Guc ve Windows Update"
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

Step 8 "Python ($PY_DIR)"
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

Step 9 "Calisma klasoru $WORK_DIR"
New-Item -ItemType Directory -Force $WORK_DIR | Out-Null
icacls $WORK_DIR /grant "${USER_NAME}:(OI)(CI)M"
Copy-Item (Join-Path $HERE "kosu_baslat.py") (Join-Path $WORK_DIR "kosu_baslat.py") -Force
Copy-Item (Join-Path $HERE "2_baglanan_pc_kurulum.ps1"), (Join-Path $HERE "kosu.ps1"), (Join-Path $HERE "BENIOKU.txt") $PKG -Force
Info "Dosyalar kopyalandi."

$RD_ID = ""
$RD_PASS = ""
if ($INSTALL_RUSTDESK) {
    Step 10 "RustDesk (istege bagli)"
    try {
        $rd = "C:\Program Files\RustDesk\rustdesk.exe"
        if (-not (Test-Path $rd)) { winget install --id RustDesk.RustDesk -e --silent --accept-source-agreements --accept-package-agreements; Info "winget cikis kodu: $LASTEXITCODE" }
        if (Test-Path $rd) {
            $RD_PASS = New-RandomPassword 14
            Start-Sleep 5
            & $rd --password $RD_PASS | Out-Null
            Start-Sleep 3
            $RD_ID = (& $rd --get-id | Out-String).Trim()
            Info "RustDesk ID: $RD_ID"
        } else { Info "RustDesk kurulamadi, atlandi." }
    } catch { Info "RustDesk hatasi (onemli degil): $($_.Exception.Message)" }
}

Step 11 "Bilgi dosyalari"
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
Get-ChildItem $PKG | Format-Table Name, Length

Write-Host ""
Write-Host "KURULUM BITTI. Tailscale: $HOSTNAME_TS ($TS_IP). Paket: $PKG" -ForegroundColor Green
Write-Host "Elle: Tailscale panelinde $HOSTNAME_TS icin Disable key expiry; paketi USB ile tasiyin." -ForegroundColor Yellow
Write-Host "Log: $LOG"
if ($TR) { try { Stop-Transcript | Out-Null } catch { } }
