# ssh

Hoca PC (yonetici PowerShell):

```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
iwr https://github.com/adzetto/ssh/archive/refs/heads/main.zip -OutFile $env:TEMP\ssh.zip
Expand-Archive $env:TEMP\ssh.zip $env:USERPROFILE\Desktop -Force
cd $env:USERPROFILE\Desktop\ssh-main
.\1_hoca_pc_kurulum.ps1
```

Ayrintilar: BENIOKU.txt
