# ssh

## VS Code Remote Tunnel (onerilen)

Hoca PC (yonetici PowerShell):

```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
iwr https://github.com/adzetto/ssh/archive/refs/heads/main.zip -OutFile $env:TEMP\ssh.zip
Expand-Archive $env:TEMP\ssh.zip $env:USERPROFILE\Desktop -Force
cd $env:USERPROFILE\Desktop\ssh-main
.\3_hoca_pc_vscode_tunnel.ps1
```

Baglanmak: https://vscode.dev/tunnel/hoca-pc veya VS Code > Remote Explorer > Tunnels (ayni GitHub hesabi).

## Tailscale + SSH (alternatif)

`1_hoca_pc_kurulum.ps1 [-AuthKey tskey-...]`, ardindan baglanan PC'de `2_baglanan_pc_kurulum.ps1`. Ayrintilar: BENIOKU.txt
