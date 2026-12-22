#Requires -Version 5.1
$ErrorActionPreference = 'Stop'

$RobclawDir  = 'C:\RobclawD'
$TronGridDir = 'C:\Tron-grid'
$CoreDir     = 'C:\RobDoe-Merkle-Core'
$ChainDir    = 'C:\RobclawD\robdoenet_chain'
$RpcUrl      = 'http://127.0.0.1:8545'
$NowLocal    = Get-Date

Write-Host "`n==============================================================================" -ForegroundColor Cyan
Write-Host (" ROBDOE PTY TLD :: UNIFIED SOVEREIGN STACK STATUS ({0} AEDT)" -f $NowLocal.ToString('yyyy-MM-dd HH:mm:ss')) -ForegroundColor White
Write-Host "==============================================================================`n" -ForegroundColor Cyan

# 1. Live Anvil EVM Contract Check
$TrophyTxt   = Join-Path $ChainDir 'deployed_trophy_address.txt'
$WitnessTxt  = Join-Path $ChainDir 'deployed_witness_address.txt'
$TrophyAddr  = if (Test-Path -LiteralPath $TrophyTxt)  { (Get-Content -LiteralPath $TrophyTxt -Raw).Trim() }  else { '0x5FbDB2315678afecb367f032d93F642f64180aa3' }
$WitnessAddr = if (Test-Path -LiteralPath $WitnessTxt) { (Get-Content -LiteralPath $WitnessTxt -Raw).Trim() } else { '0xCf7Ed3AccA5a467e9e704C703E8D87F634fB0Fc9' }

try {
    $SupBody  = '{"jsonrpc":"2.0","id":1,"method":"eth_call","params":[{"to":"' + $TrophyAddr + '","data":"0x18160ddd"},"latest"]}'
    $RpcResp  = Invoke-RestMethod -Uri $RpcUrl -Method Post -ContentType 'application/json' -Body $SupBody -TimeoutSec 2
    $CleanHex = ($RpcResp.result -replace '^0x','').Trim()
    $Supply   = if ($CleanHex.Length -gt 0) { [Convert]::ToInt64($CleanHex, 16) } else { 0 }
    Write-Host (" [ANVIL EVM     ] ONLINE  | Trophy Deeds: {0} | Witness: {1}" -f $Supply, $WitnessAddr) -ForegroundColor Green
} catch {
    Write-Host " [ANVIL EVM     ] OFFLINE | Local Cryptographic Seals Active" -ForegroundColor Yellow
}

# 2. Inspect All 13 Sealed JSON Layers
$Seals = @(
    @{ Name = 'Circadian Bridge   '; Path = Join-Path $RobclawDir 'CIRCADIAN_BIOELECTRIC_BRIDGE_SEAL.json' },
    @{ Name = 'Great Year 1296k   '; Path = Join-Path $RobclawDir 'GREAT_YEAR_PRECESSION_SEAL.json' },
    @{ Name = 'Fire-17 / Day-72   '; Path = Join-Path $RobclawDir 'FIRE17_DAY72_SHARED_PERCEPTION_SEAL.json' },
    @{ Name = 'Huiyin-Baihui Gate '; Path = Join-Path $RobclawDir 'HUIYIN_BAIHUI_FASCIAL_SEAL.json' },
    @{ Name = 'Menstrual Synchrony'; Path = Join-Path $RobclawDir 'MENSTRUAL_SYNCHRONY_BIOELECTRIC_SEAL.json' },
    @{ Name = 'External Shadow    '; Path = Join-Path $RobclawDir 'EXTERNAL_SHADOW_RIPPLE_SEAL.json' },
    @{ Name = 'Toroid 96-69 Loop  '; Path = Join-Path $RobclawDir 'HUIYIN_BAIHUI_9669_LOOP_SEAL.json' },
    @{ Name = 'Wushu Chaos Control'; Path = Join-Path $RobclawDir 'WUSHU_CHAOS_CONTROL_SEAL.json' },
    @{ Name = 'Byzantine BFT 14   '; Path = Join-Path $RobclawDir 'BYZANTINE_BFT_CONSENSUS_SEAL.json' },
    @{ Name = 'ZHA-TRON Rhythm    '; Path = Join-Path $RobclawDir 'ZHA_TRON_RHYTHM_CONSENSUS_SEAL.json' },
    @{ Name = '78-Tag Merkle/BTree'; Path = Join-Path $RobclawDir 'GITTAGS_78_MERKLE_BTREE_SEAL.json' },
    @{ Name = '72-Chakra Koru DAG '; Path = Join-Path $TronGridDir 'merkle_dag\CHAKRA72_CHON_SATOR_KORU_SEAL.json' },
    @{ Name = 'Domain Custody Reg '; Path = Join-Path $TronGridDir 'DOMAIN_CUSTODY_MINT_REGISTRY.json' }
)

Write-Host ""
foreach ($s in $Seals) {
    if (Test-Path -LiteralPath $s.Path) {
        $ts = (Get-Item -LiteralPath $s.Path).LastWriteTime.ToString('HH:mm:ss')
        Write-Host (" [SEALED] {0} | {1} | {2}" -f $s.Name, $ts, $s.Path) -ForegroundColor Cyan
    } else {
        Write-Host (" [MISS  ] {0} | Not found" -f $s.Name) -ForegroundColor DarkGray
    }
}

# 3. Git Repository Tag & Branch Summary
Write-Host ""
foreach ($Repo in @($RobclawDir, $TronGridDir, $CoreDir)) {
    if (Test-Path -LiteralPath (Join-Path $Repo '.git')) {
        Push-Location $Repo
        $branch = (git rev-parse --abbrev-ref HEAD 2>$null).Trim()
        $tCount = @(git tag).Count
        $latest = (git tag --sort=-creatordate 2>$null | Select-Object -First 1).Trim()
        Write-Host (" [GIT   ] {0,-20} | Branch: {1,-18} | Tags: {2,-4} | Latest: {3}" -f `
            (Split-Path $Repo -Leaf), $branch, $tCount, $latest) -ForegroundColor Gray
        Pop-Location
    }
}
Write-Host "`n==============================================================================" -ForegroundColor Cyan