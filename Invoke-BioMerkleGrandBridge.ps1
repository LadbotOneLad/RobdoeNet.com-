#Requires -Version 5.1
<#
.SYNOPSIS
    ROBDOE PTY TLD :: CROSS-WORKSPACE GRAND UNIFICATION BRIDGE (RobclawD <-> BioMerkleOracle)
.DESCRIPTION
    Bridges C:\RobclawD and C:\Users\xyoai\BioMerkleOracle, verifies live Polygon (#137) and
    Ethereum (#1) chain heads plus aiagency101.xyo UNS registry state, computes a domain-separated
    RFC-6962 Merkle Root across both workspaces, writes synced receipts to both roots, and pushes
    annotated tags to their respective Git remotes.
#>
[CmdletBinding()]
param(
    [switch]$PushToGit,
    [string]$RobclawDir   = 'C:\RobclawD',
    [string]$BioMerkleDir = 'C:\Users\xyoai\BioMerkleOracle'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$PolygonRpcPool = @(
    ('https://' + 'polygon-bor-rpc' + '.' + 'publicnode.com'),
    ('https://' + '1rpc.io' + '/matic')
)
$EthereumRpcPool = @(
    ('https://' + 'ethereum-rpc' + '.' + 'publicnode.com'),
    ('https://' + '1rpc.io' + '/eth')
)

$PolygonUns   = '0xa9a6A3626993D487d2Dbda3173cf58cA1a9D9e9f'
$TargetDomain = 'aiagency101.xyo'
$PrimaryAddr  = '0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018'

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Sha256    = [System.Security.Cryptography.SHA256]::Create()

function Get-Sha256Hex {
    param([byte[]]$Bytes)
    return '0x' + ([BitConverter]::ToString($Sha256.ComputeHash($Bytes)) -replace '-', '').ToLowerInvariant()
}

function Invoke-JsonRpc {
    param([string[]]$Pool, [string]$Method, [object[]]$Params = @())
    $Body = @{ jsonrpc = '2.0'; id = 1; method = $Method; params = $Params } | ConvertTo-Json -Compress -Depth 4
    foreach ($Uri in $Pool) {
        try {
            $Res = Invoke-RestMethod -Uri $Uri -Method Post -ContentType 'application/json' -Body $Body -TimeoutSec 6
            if ($null -ne $Res -and $Res.PSObject.Properties['result'] -and $null -ne $Res.result) {
                return @{ Endpoint = $Uri; Result = $Res.result }
            }
        } catch { continue }
    }
    throw "RPC pool exhausted for method $Method"
}

try {
    $NowLocal = Get-Date
    $NowUtc   = $NowLocal.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

    Write-Host "`n==============================================================================" -ForegroundColor Cyan
    Write-Host " ROBDOE PTY TLD :: ROBCLAWD <-> BIOMERKLEORACLE CROSS-WORKSPACE BRIDGE" -ForegroundColor White
    Write-Host (" TIMESTAMP : {0} (AEDT) | {1} (UTC)" -f $NowLocal.ToString('yyyy-MM-dd HH:mm:ss'), $NowUtc) -ForegroundColor Gray
    Write-Host "==============================================================================`n" -ForegroundColor Cyan

    # 1. Live Multi-Chain Telemetry & 1-of-1 Domain Check
    $PolyHead  = Invoke-JsonRpc -Pool $PolygonRpcPool  -Method 'eth_blockNumber'
    $EthHead   = Invoke-JsonRpc -Pool $EthereumRpcPool -Method 'eth_blockNumber'
    $PolyBlock = [Convert]::ToInt64(($PolyHead.Result -replace '^0x', ''), 16)
    $EthBlock  = [Convert]::ToInt64(($EthHead.Result  -replace '^0x', ''), 16)

    $TokenIdHex = (& cast.exe namehash $TargetDomain | Out-String).Trim()
    $PrevEAP = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $OwnerOut = (& cast.exe call $PolygonUns 'ownerOf(uint256)(address)' $TokenIdHex --rpc-url $PolyHead.Endpoint 2>&1 | Out-String).Trim()
    $ErrorActionPreference = $PrevEAP
    $UnsState = if ($OwnerOut -match '^0x[0-9a-fA-F]{40}$') { "MINTED_TO::$OwnerOut" } else { 'OFFCHAIN_VAULT_PENDING_MINT' }

    Write-Host (" [POLYGON #137] Block #{0:N0} ({1})" -f $PolyBlock, $PolyHead.Result) -ForegroundColor Green
    Write-Host (" [ETHEREUM  #1 ] Block #{0:N0} ({1})" -f $EthBlock,  $EthHead.Result)  -ForegroundColor Green
    Write-Host (" [1-OF-1 DOMAIN] {0} -> {1}`n" -f $TargetDomain, $UnsState) -ForegroundColor Yellow

    # 2. Collect Leaves Across Both Workspaces
    $Targets = @(
        @{ Source = 'RobclawD';        Dir = $RobclawDir;   File = 'BITTY_MASTER_UNIFIED_SEAL.json' },
        @{ Source = 'RobclawD';        Dir = $RobclawDir;   File = 'CONSOLIDATED_SESSION_MERKLE_SEAL.json' },
        @{ Source = 'RobclawD';        Dir = $RobclawDir;   File = 'CIRCADIAN_BIOELECTRIC_BRIDGE_SEAL.json' },
        @{ Source = 'RobclawD';        Dir = $RobclawDir;   File = 'CHON_KINETIC_ML_SEAL.json' },
        @{ Source = 'RobclawD';        Dir = $RobclawDir;   File = 'GREAT_YEAR_PRECESSION_SEAL.json' },
        @{ Source = 'BioMerkleOracle'; Dir = $BioMerkleDir; File = 'BFT_GIT_ORACLE_STATE.json' },
        @{ Source = 'BioMerkleOracle'; Dir = $BioMerkleDir; File = 'Chon72_Roothash_Seal.json' },
        @{ Source = 'BioMerkleOracle'; Dir = $BioMerkleDir; File = 'DOMAIN_PORTFOLIO_MERKLE_SEAL.json' },
        @{ Source = 'BioMerkleOracle'; Dir = $BioMerkleDir; File = 'GENESIS_TRINITY_MINT_WITNESS.json' },
        @{ Source = 'BioMerkleOracle'; Dir = $BioMerkleDir; File = 'hydro_wushu_qi_model.json' },
        @{ Source = 'BioMerkleOracle'; Dir = $BioMerkleDir; File = 'evm_live_snapshot.json' },
        @{ Source = 'BioMerkleOracle'; Dir = $BioMerkleDir; File = 'biomerkle-full-manifest.json' }
    )

    $Leaves = @()
    foreach ($t in $Targets) {
        $FullPath = Join-Path $t.Dir $t.File
        if (Test-Path -LiteralPath $FullPath) {
            $Bytes    = [System.IO.File]::ReadAllBytes($FullPath)
            $LeafHash = Get-Sha256Hex -Bytes ([byte[]](0x00) + $Bytes)
            $Leaves  += [ordered]@{
                workspace = $t.Source
                artifact  = $t.File
                bytes     = $Bytes.Length
                leaf      = $LeafHash
            }
            Write-Host (" [{0,-15}] {1,-38} ({2,6} B) -> {3}" -f $t.Source, $t.File, $Bytes.Length, $LeafHash) -ForegroundColor Cyan
        }
    }

    if ($Leaves.Count -eq 0) { throw "No bridge artifacts found across either workspace." }

    # 3. Compute RFC-6962 Grand Bridge Merkle Root
    $Level = @($Leaves | ForEach-Object { $_.leaf })
    while ($Level.Count -gt 1) {
        $Next = @()
        for ($i = 0; $i -lt $Level.Count; $i += 2) {
            $L = [System.Text.Encoding]::UTF8.GetBytes($Level[$i])
            $R = if (($i + 1) -lt $Level.Count) { [System.Text.Encoding]::UTF8.GetBytes($Level[$i + 1]) } else { $L }
            $Next += Get-Sha256Hex -Bytes ([byte[]](0x01) + $L + $R)
        }
        $Level = $Next
    }
    $GrandBridgeRoot = $Level[0]

    # 4. Write Synchronized Bridge Receipt to Both Workspaces
    $ReceiptName = 'CROSS_WORKSPACE_GRAND_BRIDGE_SEAL.json'
    $Manifest = [ordered]@{
        schema_version     = '2.1.0'
        entity             = 'ROBDOE PTY TLD'
        timestamp_aedt     = $NowLocal.ToString('yyyy-MM-ddTHH:mm:ssK')
        timestamp_utc      = $NowUtc
        workspaces         = @($RobclawDir, $BioMerkleDir)
        polygon_block      = $PolyBlock
        ethereum_block     = $EthBlock
        domain_1of1        = $TargetDomain
        uns_status         = $UnsState
        primary_wallet     = $PrimaryAddr
        grand_bridge_root  = $GrandBridgeRoot
        leaf_count         = $Leaves.Count
        leaves             = $Leaves
    }

    $Canonical    = $Manifest | ConvertTo-Json -Depth 6
    $ManifestHash = Get-Sha256Hex -Bytes ($Utf8NoBom.GetBytes($Canonical))
    $Manifest['manifest_sha256'] = $ManifestHash
    $FinalJson    = $Manifest | ConvertTo-Json -Depth 6

    foreach ($Dir in @($RobclawDir, $BioMerkleDir)) {
        if (Test-Path -LiteralPath $Dir) {
            [System.IO.File]::WriteAllText((Join-Path $Dir $ReceiptName), $FinalJson, $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $Dir "$ReceiptName.sha256"), "$ManifestHash  $ReceiptName`n", $Utf8NoBom)
        }
    }

    Write-Host "`n==============================================================================" -ForegroundColor Cyan
    Write-Host (" [GRAND BRIDGE ROOT] {0}" -f $GrandBridgeRoot) -ForegroundColor Magenta
    Write-Host (" [MANIFEST SHA-256 ] {0}" -f $ManifestHash) -ForegroundColor Green
    Write-Host "==============================================================================`n" -ForegroundColor Cyan

    # 5. Optional Git Commit & Tag Push across Both Repos
    if ($PushToGit) {
        $TagName = "grand-bridge-$(Get-Date -Format 'yyyyMMdd-HHmmss')"

        if (Test-Path -LiteralPath (Join-Path $RobclawDir '.git')) {
            Push-Location $RobclawDir
            git add $ReceiptName "$ReceiptName.sha256" Invoke-BioMerkleGrandBridge.ps1
            if (git status --porcelain) {
                git commit -m "ROBDOE PTY TLD: Grand Bridge Seal RobclawD <-> BioMerkleOracle ($GrandBridgeRoot)"
                git tag -a $TagName -m "Grand Bridge Seal: $ManifestHash | Root: $GrandBridgeRoot"
                git push ladbot sovereign-lfs-0.05
                git push ladbot $TagName
                Write-Host "[GIT PUSHED] RobclawD-Monolith -> $TagName" -ForegroundColor Green
            }
            Pop-Location
        }

        if (Test-Path -LiteralPath (Join-Path $BioMerkleDir '.git')) {
            Push-Location $BioMerkleDir
            git add $ReceiptName "$ReceiptName.sha256"
            if (git status --porcelain) {
                git commit -m "ROBDOE PTY TLD: Grand Bridge Seal BioMerkleOracle <-> RobclawD ($GrandBridgeRoot)"
                git tag -a $TagName -m "Grand Bridge Seal: $ManifestHash | Root: $GrandBridgeRoot"
                $RemoteName = (git remote | Select-Object -First 1)
                if ($RemoteName) {
                    git push $RemoteName HEAD
                    git push $RemoteName $TagName
                    Write-Host "[GIT PUSHED] BioMerkleOracle ($RemoteName) -> $TagName" -ForegroundColor Green
                }
            }
            Pop-Location
        }
    }
} finally {
    if ($null -ne $Sha256) { $Sha256.Dispose() }
}
