$ErrorActionPreference = "Stop"

$HOST_ALIAS = "hoca-pc"
$USER_NAME = "kosu"


$HERE = Split-Path -Parent $MyInvocation.MyCommand.Path
$srcKey = Join-Path $HERE "kosu_anahtar"
if (-not (Test-Path $srcKey)) { Write-Host "kosu_anahtar bulunamadi. Bu scripti baglanti_paketi klasorunun icinden calistirin." -ForegroundColor Red; exit 1 }
$IP = (Get-Content (Join-Path $HERE "ip.txt") | Select-Object -First 1).Trim()
$ts = "C:\Program Files\Tailscale\tailscale.exe"
if (-not (Test-Path $ts)) {
    winget install --id Tailscale.Tailscale -e --silent --accept-source-agreements --accept-package-agreements | Out-Null
}
if (-not (Test-Path $ts)) { throw "Tailscale kurulamadi" }
& $ts up
if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
    Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile -Command Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0"
}
$sshDir = Join-Path $HOME ".ssh"
New-Item -ItemType Directory -Force $sshDir | Out-Null
$key = Join-Path $sshDir "hoca_pc_kosu"
Copy-Item $srcKey $key -Force
Copy-Item "$srcKey.pub" "$key.pub" -Force
icacls $key /inheritance:r | Out-Null
icacls $key /grant:r "$($env:USERDOMAIN)\$($env:USERNAME):F" | Out-Null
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
$kdir = Join-Path $HOME "kosu"
New-Item -ItemType Directory -Force $kdir | Out-Null
Copy-Item (Join-Path $HERE "kosu.ps1") (Join-Path $kdir "kosu.ps1") -Force
try { Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force } catch { }
if (-not (Test-Path $PROFILE)) { New-Item -ItemType File -Force $PROFILE | Out-Null }
$line = "function kosu { & `"$kdir\kosu.ps1`" @args }"
if (-not (Select-String -Path $PROFILE -SimpleMatch "kosu.ps1" -Quiet)) { Add-Content $PROFILE $line }
ssh $HOST_ALIAS "exit" 2>$null
if ($LASTEXITCODE -eq 0) { Write-Host "Kurulum bitti, baglanti calisiyor: ssh $HOST_ALIAS / kosu yardim" -ForegroundColor Green }
else { Write-Host "Baglanti kurulamadi: Hoca PC acik mi, Tailscale ayni hesapla bagli mi (tailscale status)" -ForegroundColor Red }
