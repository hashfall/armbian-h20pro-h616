# Lado Windows do "desligar" da H20 Pro. Rode no PowerShell como Administrador:
#   powershell -ExecutionPolicy Bypass -File windows-permitir-desligar.ps1 -Chave "ssh-ed25519 AAAA... h20pro-desligar"
# Instala/ativa o OpenSSH Server, libera a porta 22 SO para a H20 Pro e
# autoriza a chave dela a rodar apenas o shutdown (nada de shell).
param(
    [Parameter(Mandatory = $true)][string]$Chave,
    [string[]]$Origem = @("192.168.0.163", "100.89.228.86")
)
$ErrorActionPreference = "Stop"

if ($Chave -notmatch '^ssh-ed25519 [A-Za-z0-9+/=]+( .*)?$') {
    throw "Passe so a chave publica (ssh-ed25519 AAAA...)."
}

$cap = Get-WindowsCapability -Online -Name "OpenSSH.Server*"
if ($cap.State -ne "Installed") {
    Write-Host "Instalando OpenSSH Server..."
    Add-WindowsCapability -Online -Name $cap.Name | Out-Null
}
Set-Service sshd -StartupType Automatic
Start-Service sshd

# Firewall: a regra padrao do OpenSSH aceita qualquer origem; troca por uma so da H20 Pro.
Get-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -ErrorAction SilentlyContinue | Disable-NetFirewallRule
Get-NetFirewallRule -Name "H20Pro-SSH-Desligar" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -Name "H20Pro-SSH-Desligar" -DisplayName "SSH da H20 Pro (desligar)" `
    -Direction Inbound -Protocol TCP -LocalPort 22 -RemoteAddress $Origem -Action Allow -Profile Any | Out-Null

# Contas administradoras usam este arquivo (nao o ~\.ssh\authorized_keys).
$ak = "$env:ProgramData\ssh\administrators_authorized_keys"
$linha = 'restrict,command="shutdown /s /t 15 /c \"Desligado pela H20 Pro\"" ' + $Chave.Trim()
$atual = @()
if (Test-Path $ak) { $atual = @(Get-Content $ak | Where-Object { $_ -notmatch 'h20pro-desligar' }) }
Set-Content -Path $ak -Value ($atual + $linha) -Encoding ascii
# O sshd ignora o arquivo se outros usuarios puderem le-lo.
icacls $ak /inheritance:r /grant "*S-1-5-32-544:F" /grant "SYSTEM:F" | Out-Null

Write-Host "Pronto. Chave do host (confira com a que a H20 Pro mostrou):"
ssh-keygen -lf "$env:ProgramData\ssh\ssh_host_ed25519_key.pub"
Write-Host "Usuario para o wol.conf: $env:USERNAME"
