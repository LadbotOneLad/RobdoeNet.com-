#Requires -Version 5.1
$ErrorActionPreference = 'Stop'

Write-Host "`n[1/3] Running Multi-Lane Contender Sweep & ERC-721 Mint..." -ForegroundColor Cyan
& 'C:\RobclawD\robdoenet_chain\robdoe_multilane_sweep.ps1'

Write-Host "`n[2/3] Launching ROBDOE PTY TLD Chromatic Firewall & Live Witness Beacon..." -ForegroundColor Cyan
& 'C:\RobclawD\robdoenet_chain\Invoke-GlobalSovereignCore.ps1'

if (Test-Path 'C:\RobclawD\Invoke-RobclawDMasterSeal.ps1') {
    Write-Host "`n[3/3] Sealing Workspace via Invoke-RobclawDMasterSeal.ps1..." -ForegroundColor Cyan
    & 'C:\RobclawD\Invoke-RobclawDMasterSeal.ps1'
}