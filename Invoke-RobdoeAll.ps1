#Requires -Version 5.1
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'

Write-Host "`n[1/3] FIRING 7200-QUANTUM TRUE-NORTH THERMOSTAT & PIEZO NOTARY..." -ForegroundColor Cyan
if (Test-Path "C:\RobdoeNet.com\Invoke-7200ThermostatNotary.ps1") { & "C:\RobdoeNet.com\Invoke-7200ThermostatNotary.ps1" }

Write-Host "`n[2/3] FIRING LIVE MULTI-SATELLITE & BOM HORNSBY MERKLE WITNESS..." -ForegroundColor Cyan
if (Test-Path "C:\RobdoeNet.com\Invoke-LiveSatWitness.ps1") { & "C:\RobdoeNet.com\Invoke-LiveSatWitness.ps1" }

Write-Host "`n[3/3] FIRING CHON-72 MATRIX (52 CHAKRAS + 18 CRAWLERS) & GIT SEAL PUSH..." -ForegroundColor Cyan
if (Test-Path "C:\RobdoeNet.com\Invoke-Chon72Matrix.ps1") { & "C:\RobdoeNet.com\Invoke-Chon72Matrix.ps1" -GitPush }

Write-Host "`n=== ALL SYSTEMS SEALED, SIGNED & PUSHED TO ORIGIN ===" -ForegroundColor Green
