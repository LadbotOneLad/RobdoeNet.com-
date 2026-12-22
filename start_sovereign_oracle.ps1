$Utf8 = New-Object System.Text.UTF8Encoding($false); $BaseDir = (Get-Location).Path
$MasterLines = @(
'#Requires -Version 5.1',
'param([switch]$Continuous, [string]$CsvPath = "")',
'$ErrorActionPreference = "Stop"',
'Write-Host "================================================================================" -ForegroundColor Cyan',
'Write-Host " MASTER SOVEREIGN LAUNCHER // AIAGENCY101.XYO // FULL STACK EXECUTION" -ForegroundColor White',
'Write-Host "================================================================================" -ForegroundColor Cyan',
'if (Test-Path .\reconcile_portfolio_truth.ps1) { .\reconcile_portfolio_truth.ps1 -CsvPath $CsvPath }',
'if (Test-Path .\multiverse_72day_oracle.ps1)   { .\multiverse_72day_oracle.ps1 -Cycles 2 }',
'if (Test-Path .\oracle_hut_72.ps1) { if ($Continuous) { .\oracle_hut_72.ps1 -Continuous } else { .\oracle_hut_72.ps1 -Cycles 4 } }',
'if (Test-Path .\mint_onchain.ps1) { .\mint_onchain.ps1 }'
)
[IO.File]::WriteAllLines((Join-Path $BaseDir "start_sovereign_oracle.ps1"), $MasterLines, $Utf8)
if (Get-Command git -ErrorAction SilentlyContinue) { git add DiamondHutOracleNFT.sol start_sovereign_oracle.ps1 2>$null; git commit --allow-empty -q -m "MASTER-LAUNCHER+ONCHAIN-SVG" }
.\start_sovereign_oracle.ps1
