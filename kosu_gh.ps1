$REPO = "adzetto/kosu"
$LOCAL = Join-Path $HOME "kosu_repo"

$cmd = if ($args.Count -gt 0) { $args[0] } else { "yardim" }
$a1 = if ($args.Count -gt 1) { $args[1] } else { "" }
$a2 = if ($args.Count -gt 2) { $args[2] } else { "" }
$a3 = if ($args.Count -gt 3) { $args[3] } else { "" }

function Need($v, $what) { if (-not $v) { Write-Host "Eksik: $what. 'kosu yardim' yazin." -ForegroundColor Red; exit 1 } }

function Run-WF($wf, $fields) {
    $before = gh run list -R $REPO --workflow $wf -L 1 --json databaseId -q ".[0].databaseId"
    $f = @()
    foreach ($k in $fields.Keys) { $f += "-f"; $f += "$k=$($fields[$k])" }
    gh workflow run $wf -R $REPO @f
    if ($LASTEXITCODE -ne 0) { exit 1 }
    $id = $before
    for ($i = 0; $i -lt 30 -and $id -eq $before; $i++) {
        Start-Sleep 2
        $id = gh run list -R $REPO --workflow $wf -L 1 --json databaseId -q ".[0].databaseId"
    }
    Write-Host "is $id bekleniyor (Hoca PC kapaliysa kuyrukta bekler)..." -ForegroundColor DarkGray
    gh run watch $id -R $REPO --exit-status --interval 3 | Out-Null
    $ok = $LASTEXITCODE
    $show = $false
    gh run view $id -R $REPO --log | ForEach-Object {
        $p = $_ -split "`t", 3
        if ($p.Count -eq 3) {
            $t = $p[2] -replace '^\W*\d{4}-\d\d-\d\dT\S+Z ?', ''
            if ($t -match '^##\[group\]') { $show = $false }
            elseif ($t -match '^##\[endgroup\]') { $show = ($p[1] -notmatch '^(Set up job|Complete job|Post |Run actions/)') }
            elseif ($show -and $t -notmatch '^##\[' -and $t -ne 'Cleaning up orphan processes') { Write-Host $t }
            elseif ($t -match '^##\[error\]') { Write-Host $t -ForegroundColor Red }
        }
    }
    if ($ok -ne 0) { Write-Host "Is basarisiz (run $id)" -ForegroundColor Red }
    return $id
}

switch ($cmd) {

    "gonder" {
        Need $a1 "yerel klasor"
        $src = (Resolve-Path $a1).Path.TrimEnd("\")
        $name = Split-Path $src -Leaf
        if (-not (Test-Path "$LOCAL\.git")) { gh repo clone $REPO $LOCAL -- -q }
        git -C $LOCAL pull -q
        $dst = Join-Path $LOCAL "kosular\$name"
        robocopy $src $dst /MIR /XD runs results __pycache__ kosu_logs .git /XF *.png *.mp4 *.gif *.xlsx *.pdf *.running /NFL /NDL /NJH /NJS /NP | Out-Null
        git -C $LOCAL add -A
        git -C $LOCAL commit -q -m "gonder $name"
        git -C $LOCAL push -q
        Run-WF "gonder.yml" @{ klasor = $name } | Out-Null
        Write-Host "Gonderildi: C:\kosular\$name" -ForegroundColor Green
    }

    "baslat" {
        Need $a1 "uzak klasor adi"
        $w = if ($a2) { $a2 } else { "1" }
        $t = if ($a3) { $a3 } else { "0" }
        $s = if ($args.Count -gt 4) { $args[4] } else { "2_flagellum_driver.py" }
        Run-WF "baslat.yml" @{ klasor = $a1; isci = $w; thread = $t; betik = $s } | Out-Null
    }

    "durum" { Run-WF "durum.yml" @{} | Out-Null }

    "izle" {
        Need $a1 "uzak klasor adi"
        $k = if ($a2) { $a2 } else { "1" }
        $n = if ($a3) { $a3 } else { "40" }
        Run-WF "izle.yml" @{ klasor = $a1; isci = $k; satir = $n } | Out-Null
    }

    "durdur" {
        Need $a1 "uzak klasor adi"
        Run-WF "durdur.yml" @{ klasor = $a1 } | Out-Null
    }

    "al" {
        Need $a1 "uzak klasor adi"
        $dest = if ($a2) { $a2 } else { Join-Path (Get-Location) $a1 }
        $id = Run-WF "al.yml" @{ klasor = $a1 }
        New-Item -ItemType Directory -Force $dest | Out-Null
        gh run download $id -R $REPO -n sonuc -D $dest
        Write-Host "Sonuclar indirildi: $dest" -ForegroundColor Green
    }

    "komut" {
        Need $a1 "komut"
        Run-WF "komut.yml" @{ komut = ($args[1..($args.Count - 1)] -join " ") } | Out-Null
    }

    default {
        Write-Host @"
kosu - Hoca PC'de analiz kosturma (GitHub runner uzerinden)

  kosu gonder <yerel klasor>           kodu C:\kosular altina gonder (runs, results, png/mp4 haric)
  kosu baslat <klasor> [isci] [thread] [betik]  betigi (varsayilan 2_flagellum_driver.py) arka planda baslat
  kosu durum                           calisan kosular, biten sayilari, CPU ve RAM
  kosu izle <klasor> [isci no] [satir] worker logunun son satirlari
  kosu durdur <klasor>                 o klasordeki kosulari durdur
  kosu al <klasor> [yerel hedef]       runs ve kosu_logs indir
  kosu komut <powershell komutu>       Hoca PC'de tek komut calistir (C:\kosular icinde)
"@
    }
}
