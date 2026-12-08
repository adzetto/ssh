$HOST_ALIAS = "hoca-pc"
$WORK = "C:\kosular"
$PY = "C:\ProgramData\miniconda3\python.exe"

$cmd = if ($args.Count -gt 0) { $args[0] } else { "yardim" }
$a1 = if ($args.Count -gt 1) { $args[1] } else { "" }
$a2 = if ($args.Count -gt 2) { $args[2] } else { "" }
$a3 = if ($args.Count -gt 3) { $args[3] } else { "" }

function Remote($code, [switch]$tty) {
    $b = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
    if ($tty) { ssh -t $HOST_ALIAS "powershell -NoProfile -EncodedCommand $b" }
    else { ssh $HOST_ALIAS "powershell -NoProfile -NonInteractive -EncodedCommand $b" }
}

function Need($v, $what) { if (-not $v) { Write-Host "Eksik: $what. 'kosu yardim' yazin." -ForegroundColor Red; exit 1 } }

switch ($cmd) {

    "baglan" { ssh $HOST_ALIAS }

    "gonder" {
        Need $a1 "yerel klasor"
        $src = (Resolve-Path $a1).Path.TrimEnd("\")
        $name = Split-Path $src -Leaf
        $parent = Split-Path $src -Parent
        $tgz = Join-Path $env:TEMP "kosu_$name.tgz"
        $ex = @("--exclude=__pycache__", "--exclude=results")
        if ($a2 -ne "runs") { $ex += "--exclude=runs" }
        tar -czf $tgz -C $parent @ex $name
        scp -q $tgz "${HOST_ALIAS}:$($WORK -replace '\\','/')/_gelen_$name.tgz"
        Remote "tar -xzf '$WORK\_gelen_$name.tgz' -C '$WORK'; Remove-Item '$WORK\_gelen_$name.tgz'; Get-ChildItem '$WORK\$name' | Select-Object -ExpandProperty Name"
        Remove-Item $tgz
        Write-Host "Gonderildi: $WORK\$name  (runs klasoru da gitsin isterseniz: kosu gonder $a1 runs)" -ForegroundColor Green
    }

    "baslat" {
        Need $a1 "uzak klasor adi"
        $w = if ($a2) { $a2 } else { "1" }
        $t = if ($a3) { $a3 } else { "0" }
        Remote @"
`$r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = '"$PY" "$WORK\kosu_baslat.py" "$WORK\$a1" $w $t'; CurrentDirectory = '$WORK\$a1' }
if (`$r.ReturnValue -eq 0) { "Baslatildi: $a1  (isci $w, isci basi thread $t; 0 = otomatik)  baslatici pid " + `$r.ProcessId } else { "Baslatilamadi, kod " + `$r.ReturnValue }
"@
        Write-Host "Izlemek icin: kosu izle $a1" -ForegroundColor Green
    }

    "izle" {
        Need $a1 "uzak klasor adi"
        $k = if ($a2) { $a2 } else { "1" }
        Write-Host "Ctrl+C sadece izlemeyi birakir, kosu devam eder." -ForegroundColor Yellow
        Remote "Get-Content '$WORK\$a1\kosu_logs\worker$k.log' -Wait -Tail 25" -tty
    }

    "durum" {
        Remote @"
`$p = Get-CimInstance Win32_Process -Filter "Name like 'python%'" | Where-Object { `$_.CommandLine -like '*2_flagellum_driver.py*' }
"Calisan surucu sayisi: " + @(`$p).Count
`$p | ForEach-Object { '  pid ' + `$_.ProcessId + '  ' + `$_.CommandLine }
""
Get-ChildItem '$WORK' -Directory | ForEach-Object {
    `$d = `$_.FullName
    `$done = @(Get-ChildItem `$d\runs -Recurse -Filter *.txt -ErrorAction SilentlyContinue).Count
    `$run = @(Get-ChildItem `$d\runs -Recurse -Filter *.running -ErrorAction SilentlyContinue | ForEach-Object { `$_.BaseName })
    '{0,-22} biten {1,3}   calisan: {2}' -f `$_.Name, `$done, (`$run -join ', ')
}
""
`$c = Get-CimInstance Win32_Processor; `$m = Get-CimInstance Win32_OperatingSystem
'CPU yuku %' + [math]::Round((`$c | Measure-Object LoadPercentage -Average).Average) + '   bos RAM ' + [math]::Round(`$m.FreePhysicalMemory/1MB,1) + ' GB'
"@
    }

    "durdur" {
        Need $a1 "uzak klasor adi"
        Remote @"
`$p = Get-CimInstance Win32_Process -Filter "Name like 'python%'" | Where-Object { `$_.CommandLine -like '*$WORK\$a1\*' }
`$p | ForEach-Object { Stop-Process -Id `$_.ProcessId -Force; 'durduruldu pid ' + `$_.ProcessId }
Get-ChildItem '$WORK\$a1\runs' -Recurse -Filter *.running -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item `$_.FullName; 'silindi ' + `$_.Name }
"@
    }

    "al" {
        Need $a1 "uzak klasor adi"
        $dest = if ($a2) { $a2 } else { Join-Path (Get-Location) $a1 }
        New-Item -ItemType Directory -Force $dest | Out-Null
        Remote "Set-Location '$WORK\$a1'; `$i = @('runs'); if (Test-Path kosu_logs) { `$i += 'kosu_logs' }; if (Test-Path results) { `$i += 'results' }; tar -czf '$WORK\_giden_$a1.tgz' @i"
        $tgz = Join-Path $env:TEMP "kosu_al_$a1.tgz"
        scp -q "${HOST_ALIAS}:$($WORK -replace '\\','/')/_giden_$a1.tgz" $tgz
        Remote "Remove-Item '$WORK\_giden_$a1.tgz'"
        tar -xzf $tgz -C $dest
        Remove-Item $tgz
        Write-Host "Sonuclar indirildi: $dest" -ForegroundColor Green
    }

    "liste" { Remote "Get-ChildItem '$WORK' -Directory | Select-Object Name, LastWriteTime | Format-Table -AutoSize" }

    "komut" {
        Need $a1 "komut"
        Remote ($args[1..($args.Count - 1)] -join " ")
    }

    default {
        Write-Host @"
kosu - Hoca PC'de analiz kosturma

  kosu baglan                          SSH ile Hoca PC'ye baglan
  kosu gonder <yerel klasor> [runs]    klasoru $WORK altina gonder (runs haric; 'runs' yazilirsa onu da)
  kosu baslat <klasor> [isci] [thread] 2_flagellum_driver.py'yi arka planda baslat (SSH kopsa da devam eder)
  kosu izle <klasor> [isci no]         canli log (Ctrl+C sadece izlemeyi birakir)
  kosu durum                           calisan kosular, biten sayilari, CPU ve RAM
  kosu durdur <klasor>                 o klasordeki kosulari durdur, .running dosyalarini sil
  kosu al <klasor> [yerel hedef]       runs ve loglari indir
  kosu liste                           uzaktaki klasorler
  kosu komut <powershell komutu>       uzakta tek bir komut calistir

Ornek:
  kosu gonder C:\Users\ben\Desktop\1001_files\12.chiral_flagellum\results\16_mesh_study\al20x6
  kosu baslat al20x6 3
  kosu durum
  kosu al al20x6 C:\Users\ben\Desktop\1001_files\12.chiral_flagellum\results\16_mesh_study\al20x6
"@
    }
}
