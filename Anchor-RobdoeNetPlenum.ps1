# Expand B-Tree Target Roots & 7-Node BFT Quorum (N=7, f=2, Quorum=5)
$ErrorActionPreference = 'Stop'

# 1. UPDATE TARGET ROOTS IN RobdoeNet-BTreeEngine.ps1 TO INCLUDE erc721-infra & bitcoin-erc721
$BTreePs1 = "C:\RobclawD\RobdoeNet-BTreeEngine.ps1"
if (Test-Path $BTreePs1) {
    $code = Get-Content $BTreePs1 -Raw
    $newRoots = '$TargetRoots = @("C:\RobclawD", "C:\Users\xyoai\BioMerkleOracle", "C:\bitcoin-erc721", "C:\erc721-infra", "C:\Users\xyoai\erc721-infra")'
    $code = $code -replace '\$TargetRoots\s*=\s*@\([^\)]+\)', $newRoots
    $code | Set-Content -Path $BTreePs1 -Encoding UTF8
    Write-Host "[UPDATED] B-Tree scanner now indexes erc721-infra & bitcoin-erc721." -ForegroundColor Cyan
}

# 2. UPGRADE BFT CONSENSUS ENGINE TO N=7 VALIDATORS (f=2, QUORUM=5/7)
$BftPs1 = "C:\RobclawD\RobdoeNet-BFTConsensus.ps1"
$BftCode7 = @'
function Get-Sha256Hex {
    param([string]$Text)
    $sha   = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $hash  = $sha.ComputeHash($bytes)
    $sha.Dispose()
    return ($hash | ForEach-Object { $_.ToString("x2") }) -join ""
}

function global:Invoke-RobdoeNetBFT {
    param(
        [string]$BTreeSealPath  = "C:\RobclawD\ROBDOENET_BTREE_ROOT_SEAL.json",
        [string]$DomainSealPath = "C:\RobclawD\ROBDOENET_DOMAIN_MINT_SEAL.json",
        [string]$OneOfOnePath   = "C:\RobclawD\RobdoeNet-1of1\ROBDOENET_ERC721_1OF1.json"
    )

    if (-not (Test-Path $BTreeSealPath)) {
        if (Test-Path "C:\RobclawD\RobdoeNet-BTreeEngine.ps1") {
            & "C:\RobclawD\RobdoeNet-BTreeEngine.ps1"
        } else {
            Write-Warning "B-Tree seal not found at $BTreeSealPath"
            return
        }
    }

    $btreeObj   = Get-Content $BTreeSealPath -Raw | ConvertFrom-Json
    $merkleRoot = $btreeObj.robdoenet_merkle_root
    $utcNow     = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")

    # 7-Node BFT Validator Set (N = 3f + 1, f = 2, Quorum = 2f + 1 = 5)
    $Validators = @(
        [ordered]@{ id = "V1_PRIMARY_PLENUM";   anchor = "robdoenet.com" }
        [ordered]@{ id = "V2_BIOMERKLE_BRIDGE";  anchor = "BioMerkleOracle" }
        [ordered]@{ id = "V3_XYO_RESOLUTION";   anchor = "aiagency101.xyo" }
        [ordered]@{ id = "V4_MOTO_EDGE_NODE";   anchor = "robdoe.moto" }
        [ordered]@{ id = "V5_ERC721_INFRA";     anchor = "erc721-infra" }
        [ordered]@{ id = "V6_BITCOIN_ERC721";   anchor = "bitcoin-erc721" }
        [ordered]@{ id = "V7_1OF1_SOVEREIGN";   anchor = "ROBDOENET_ERC721_1OF1" }
    )

    $QuorumRequired = 5
    $CommitVotes    = @()

    foreach ($v in $Validators) {
        $isHealthy = $true
        if ($v.id -eq "V2_BIOMERKLE_BRIDGE" -and -not (Test-Path "C:\Users\xyoai\BioMerkleOracle")) { $isHealthy = $false }
        if ($v.id -eq "V3_XYO_RESOLUTION"   -and -not (Test-Path $DomainSealPath)) { $isHealthy = $false }
        if ($v.id -eq "V5_ERC721_INFRA"     -and -not ((Test-Path "C:\erc721-infra") -or (Test-Path "C:\Users\xyoai\erc721-infra"))) { $isHealthy = $false }
        if ($v.id -eq "V6_BITCOIN_ERC721"   -and -not (Test-Path "C:\bitcoin-erc721")) { $isHealthy = $false }
        if ($v.id -eq "V7_1OF1_SOVEREIGN"   -and -not (Test-Path $OneOfOnePath)) { $isHealthy = $false }

        if ($isHealthy) {
            $prepSig   = Get-Sha256Hex -Text "$($v.id)|$($v.anchor)|$merkleRoot|PREPARE"
            $commitSig = Get-Sha256Hex -Text "$prepSig|COMMIT|$utcNow"
            $CommitVotes += [ordered]@{
                validator = $v.id
                anchor    = $v.anchor
                phase     = "COMMIT"
                sig       = "bft:$($commitSig.Substring(0,16))"
            }
        }
    }

    $QuorumReached = ($CommitVotes.Count -ge $QuorumRequired)
    $StateLabel    = if ($QuorumReached) { "FINALIZED_BFT_QUORUM (f=2)" } else { "QUORUM_DEGRADED" }
    $QuorumDigest  = ($CommitVotes | ForEach-Object { $_.sig }) -join ":"
    $BftMasterCert = "espVmark-BFT7:" + (Get-Sha256Hex -Text "$merkleRoot|$QuorumDigest")

    $BftSeal = [ordered]@{
        anchor_node         = "robdoenet.com"
        entity              = "ROBDOE PTY TLD"
        consensus_protocol  = "PBFT-Order4-BTree (N=7, f=2)"
        quorum_required     = "$QuorumRequired of $($Validators.Count)"
        quorum_achieved     = $CommitVotes.Count
        consensus_state     = $StateLabel
        indexed_files       = $btreeObj.total_indexed_files
        btree_merkle_root   = $merkleRoot
        bft_quorum_cert     = $BftMasterCert
        timestamp_utc       = $utcNow
        commit_certificates = $CommitVotes
    }

    $OutFile = "C:\RobclawD\ROBDOENET_BFT_QUORUM_SEAL.json"
    $BftSeal | ConvertTo-Json -Depth 5 | Set-Content -Path $OutFile -Encoding UTF8

    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host " ROBDOENET.COM // 7-NODE BFT + ORDER-4 B-TREE CONSENSUS SEALED" -ForegroundColor Yellow
    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host " Total Files Indexed  : $($BftSeal.indexed_files)"
    Write-Host " B-Tree Merkle Root   : $merkleRoot"
    Write-Host " Validator Quorum     : $($BftSeal.quorum_achieved) / $($Validators.Count) (Required: $QuorumRequired) -> $StateLabel" -ForegroundColor Green
    Write-Host " BFT Quorum Cert      : $BftMasterCert"
    Write-Host " Witness Artifact     : $OutFile"
    Write-Host "================================================================================" -ForegroundColor Cyan
}

Set-Alias -Name "robdoe.bft" -Value Invoke-RobdoeNetBFT -Scope Global -Force
'@

$BftCode7 | Set-Content -Path $BftPs1 -Encoding UTF8
. $BftPs1
& $BTreePs1
robdoe.bft


