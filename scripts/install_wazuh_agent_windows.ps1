# ==============================================================================
# PPE 301 — Déploiement de l'Agent Wazuh sur VM 3 (Windows 10 / 11)
# IP VM 3       : 192.168.10.50/24 (VLAN 10 — Cible / Production)
# Serveur Wazuh : 192.168.20.10 (VLAN 20 — SOC isolé)
# Exécution     : PowerShell en mode Administrateur
# ==============================================================================

param(
    [string]$WazuhManager = "192.168.20.10",
    [string]$AgentName    = "vm3-cible-win10",
    [string]$WazuhVersion = "4.9.2-1"
)

$ErrorActionPreference = "Stop"

Write-Host "=== [1/4] Vérification de la connectivité vers Wazuh Manager ($WazuhManager) ===" -ForegroundColor Cyan
Test-NetConnection -ComputerName $WazuhManager -Port 1514
Test-NetConnection -ComputerName $WazuhManager -Port 1515

Write-Host "=== [2/4] Téléchargement et installation silencieuse de l'agent Wazuh ===" -ForegroundColor Cyan
$MsiPath = "$env:TEMP\wazuh-agent-$WazuhVersion.msi"
$MsiUrl  = "https://packages.wazuh.com/4.x/windows/wazuh-agent-$WazuhVersion.msi"
Invoke-WebRequest -Uri $MsiUrl -OutFile $MsiPath

Start-Process msiexec.exe -Wait -ArgumentList @(
    "/i", "`"$MsiPath`"",
    "/q",
    "WAZUH_MANAGER=$WazuhManager",
    "WAZUH_AGENT_NAME=$AgentName",
    "WAZUH_REGISTRATION_SERVER=$WazuhManager"
)

Write-Host "=== [3/4] Démarrage du service WazuhSvc ===" -ForegroundColor Cyan
Start-Service -Name WazuhSvc
Get-Service -Name WazuhSvc

Write-Host "=== [4/4] Préparation de WinRM (5986) & dossier de quarantaine ===" -ForegroundColor Cyan
New-Item -ItemType Directory -Path "C:\Quarantine" -Force | Out-Null
Enable-PSRemoting -Force -SkipNetworkProfileCheck
New-NetFirewallRule -DisplayName "SOC-WinRM-HTTPS-5986" `
    -Direction Inbound -Protocol TCP -LocalPort 5986 `
    -RemoteAddress $WazuhManager -Action Allow -ErrorAction SilentlyContinue | Out-Null

Write-Host "[OK] Agent Wazuh ($AgentName) installé et connecté à $WazuhManager." -ForegroundColor Green
