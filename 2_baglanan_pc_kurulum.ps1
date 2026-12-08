param([string]$AuthKey = "")
$ErrorActionPreference = "Stop"

$HOST_ALIAS = "hoca-pc"
$USER_NAME = "kosu"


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

$HERE = Split-Path -Parent $MyInvocation.MyCommand.Path
$LOG = Join-Path $HERE "baglanan_kurulum_log.txt"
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

Step 0 "Paket kontrolu"
Info "Paket klasoru: $HERE"
$srcKey = Join-Path $HERE "kosu_anahtar"
if (-not (Test-Path $srcKey)) { throw "kosu_anahtar bulunamadi. Bu scripti baglanti_paketi klasorunun icinden calistirin." }
$IP = (Get-Content (Join-Path $HERE "ip.txt") | Select-Object -First 1).Trim()
Info "Hoca PC Tailscale IP: $IP"

Step 1 "Tailscale"
$ts = "C:\Program Files\Tailscale\tailscale.exe"
if (-not (Test-Path $ts)) {
    Info "Tailscale yok, winget ile kuruluyor..."
    winget install --id Tailscale.Tailscale -e --silent --accept-source-agreements --accept-package-agreements
    Info "winget cikis kodu: $LASTEXITCODE"
} else { Info "Tailscale zaten kurulu." }
if (-not (Test-Path $ts)) { throw "Tailscale kurulamadi" }
Info "Giris linki cikarsa Hoca PC'deki AYNI hesapla giris yapin."
Connect-Tailscale $ts "" ""
& $ts status

Step 2 "SSH istemcisi"
if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
    Info "ssh yok, yonetici penceresinde kuruluyor..."
    Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile -Command Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0"
}
Info "ssh: $((Get-Command ssh).Source)"

Step 3 "Anahtar ve ~/.ssh/config"
$sshDir = Join-Path $HOME ".ssh"
New-Item -ItemType Directory -Force $sshDir | Out-Null
$key = Join-Path $sshDir "hoca_pc_kosu"
Copy-Item $srcKey $key -Force
Copy-Item "$srcKey.pub" "$key.pub" -Force
icacls $key /inheritance:r
icacls $key /grant:r "$($env:USERDOMAIN)\$($env:USERNAME):F"
$cfg = Join-Path $sshDir "config"
$block = @"

Host $HOST_ALIAS
    HostName $IP
    User $USER_NAME
    IdentityFile ~/.ssh/hoca_pc_kosu
    IdentitiesOnly yes
    ServerAliveInterval 30
    ServerAliveCountMax 20
    TCPKeepAlive yes
    ConnectTimeout 20
    StrictHostKeyChecking accept-new
"@
$old = ""
if (Test-Path $cfg) { $old = [IO.File]::ReadAllText($cfg) }
$old = [regex]::Replace($old, "(?ms)^\r?\n?Host $HOST_ALIAS\r?\n(?:[ \t]+.*\r?\n?)*", "")
[IO.File]::WriteAllText($cfg, ($old.TrimEnd() + "`r`n" + $block + "`r`n"), (New-Object Text.UTF8Encoding($false)))
Info "Yazildi: $cfg"

Step 4 "kosu komutu"
$kdir = Join-Path $HOME "kosu"
New-Item -ItemType Directory -Force $kdir | Out-Null
Copy-Item (Join-Path $HERE "kosu.ps1") (Join-Path $kdir "kosu.ps1") -Force
try { Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force } catch { Info "ExecutionPolicy: $($_.Exception.Message)" }
if (-not (Test-Path $PROFILE)) { New-Item -ItemType File -Force $PROFILE | Out-Null }
$line = "function kosu { & `"$kdir\kosu.ps1`" @args }"
if (-not (Select-String -Path $PROFILE -SimpleMatch "kosu.ps1" -Quiet)) { Add-Content $PROFILE $line; Info "Profile eklendi: $PROFILE" } else { Info "Profile zaten var." }

Step 5 "Baglanti testi"
ssh -v $HOST_ALIAS "hostname; whoami"
if ($LASTEXITCODE -eq 0) { Write-Host "KURULUM BITTI, baglanti calisiyor: ssh $HOST_ALIAS / kosu yardim" -ForegroundColor Green }
else { Write-Host "Baglanti kurulamadi (cikis $LASTEXITCODE): Hoca PC acik mi, Tailscale ayni hesapla bagli mi (tailscale status)" -ForegroundColor Red }
Write-Host "Log: $LOG"
if ($TR) { try { Stop-Transcript | Out-Null } catch { } }
