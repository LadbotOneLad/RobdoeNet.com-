#Requires -Version 5.1
$ErrorActionPreference = "Stop"

$BaseDir      = "C:\bitcoin-erc721"
$ScriptPath   = Join-Path $BaseDir "scripts\assert_readback.ps1"
$ManifestPath = Join-Path $BaseDir "erc_metadata\mint_manifest.json"
$ReceiptPath  = Join-Path $BaseDir "erc_metadata\deployment_receipt.json"

$scriptBody = @'
#Requires -Version 5.1
$ErrorActionPreference = "Stop"

$BaseDir      = "C:\bitcoin-erc721"
$ManifestPath = Join-Path $BaseDir "erc_metadata\mint_manifest.json"
$ReceiptPath  = Join-Path $BaseDir "erc_metadata\deployment_receipt.json"

$manifest = ([System.IO.File]::ReadAllText($ManifestPath, [System.Text.Encoding]::UTF8) -replace "^\uFEFF", "") | ConvertFrom-Json
$receipt  = ([System.IO.File]::ReadAllText($ReceiptPath,  [System.Text.Encoding]::UTF8) -replace "^\uFEFF", "") | ConvertFrom-Json

Push-Location $BaseDir
try {
    $rawOut = (& npx hardhat run scripts\verify_readback.cjs --network localhost 2>&1) | Out-String
} finally {
    Pop-Location
}

$jsonStart = $rawOut.IndexOf("{")
if ($jsonStart -lt 0) {
    throw "verify_readback.cjs did not return JSON:`n$rawOut"
}
$live = ($rawOut.Substring($jsonStart)) | ConvertFrom-Json

$checks = @(
    @{ Name = "chain_id";          Expected = "31337";                                                              Actual = [string]$live.chain_id }
    @{ Name = "holder";            Expected = [string]$receipt.deployer;                                            Actual = [string]$live.holder }
    @{ Name = "erc20_balance";     Expected = [decimal]"1000000";                                                 Actual = [decimal]$live.erc20.balance_formatted }
    @{ Name = "erc721_owner";      Expected = [string]$receipt.deployer;                                            Actual = [string]$live.erc721.owner }
    @{ Name = "erc721_token_uri";  Expected = [string]$manifest.erc721_seal.token_uri;                              Actual = [string]$live.erc721.token_uri }
    @{ Name = "tri_merkle_root";   Expected = ([string]$manifest.erc721_seal.tri_merkle_root).ToLowerInvariant();   Actual = ([string]$live.erc721.tri_merkle_root).ToLowerInvariant() }
    @{ Name = "ledger_entry_hash"; Expected = ([string]$manifest.erc721_seal.ledger_entry_hash).ToLowerInvariant(); Actual = ([string]$live.erc721.ledger_entry_hash).ToLowerInvariant() }
    @{ Name = "btc_height";        Expected = [string]$manifest.erc721_seal.btc_height;                             Actual = [string]$live.erc721.btc_height }
    @{ Name = "utc_epoch_sec";     Expected = [string]$manifest.erc721_seal.utc_epoch_sec;                          Actual = [string]$live.erc721.utc_epoch_sec }
    @{ Name = "erc1155_balance";   Expected = [string]$manifest.erc1155_geo.amount;                                Actual = [string]$live.erc1155.balance }
    @{ Name = "geo_cell_hash";     Expected = ([string]$manifest.erc1155_geo.geo_cell_hash).ToLowerInvariant();     Actual = ([string]$live.erc1155.geo_cell_hash).ToLowerInvariant() }
    @{ Name = "audit_chain_tip";   Expected = ([string]$manifest.erc1155_geo.audit_chain_tip).ToLowerInvariant();   Actual = ([string]$live.erc1155.audit_chain_tip).ToLowerInvariant() }
    @{ Name = "regime";            Expected = [string]$manifest.erc1155_geo.regime;                                Actual = [string]$live.erc1155.regime }
)

$failures = @()
foreach ($c in $checks) {
    $ok = ($c.Expected -eq $c.Actual)
    [PSCustomObject]@{ Check = $c.Name; Match = $ok; Actual = $c.Actual }
    if (-not $ok) { $failures += "$($c.Name): expected '$($c.Expected)', got '$($c.Actual)'" }
}

if ($failures.Count -gt 0) {
    throw ("Readback assertion failed:`n - " + ($failures -join "`n - "))
}

Write-Host "ALL $($checks.Count) ON-CHAIN ASSERTIONS PASSED." -ForegroundColor Green
'@

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($ScriptPath, $scriptBody, $utf8NoBom)

& $ScriptPath