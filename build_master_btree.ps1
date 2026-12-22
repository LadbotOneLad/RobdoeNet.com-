@'
# ==============================================================================
# ROBDOENET ENHANCED B-TREE (ORDER t=4) ROOTHASH, ON-CHAIN BINDING & PROOF (PS 5.1)
# ==============================================================================
$ErrorActionPreference = "Stop"

$RepoPath  = 'C:\bitcoin-erc721'
$RobPath   = 'C:\RobclawD'
$GeoPath   = Join-Path $RepoPath 'ROBDOENET_EVEN_GEO_ECOSYSTEM_SEAL.json'
$BTreeOut  = Join-Path $RepoPath 'ROBDOENET_MASTER_BTREE_ROOTHASH_SEAL.json'
$SignerKey = "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"

$Chains = @(
    @{ Id = "31337"; Rpc = "http://127.0.0.1:31337"; Engine = "0x2279B7A0a67DB372996a5FaB50D91eAA73d2eBe6" },
    @{ Id = "31334"; Rpc = "http://127.0.0.1:31334"; Engine = "0x959922bE3CAee4b8Cd9a407cc3ac1C251C2007B1" }
)

$sha = [System.Security.Cryptography.SHA256]::Create()

function Get-Sha256Hex([string]$Text) {
    $b = [System.Text.Encoding]::UTF8.GetBytes($Text)
    "0x" + (($sha.ComputeHash($b) | ForEach-Object { $_.ToString("x2") }) -join '')
}

function Get-FastFileSha256([string]$FilePath) {
    $stream = [System.IO.File]::OpenRead($FilePath)
    try {
        $hashBytes = $sha.ComputeHash($stream)
        return "0x" + (($hashBytes | ForEach-Object { $_.ToString("x2") }) -join '')
    } finally {
        $stream.Close()
    }
}

function Invoke-Rpc([string]$Url, [string]$Method, [string]$ParamsJson = "[]") {
    $payload = "{`"jsonrpc`":`"2.0`",`"method`":`"$Method`",`"params`":$ParamsJson,`"id`":1}"
    try {
        $res = Invoke-RestMethod -Uri $Url -Method Post -Body $payload -ContentType "application/json" -TimeoutSec 3 -ErrorAction Stop
        return $res.result
    } catch { return $null }
}

$entries = New-Object System.Collections.Generic.List[PSObject]

# ------------------------------------------------------------------------------
# 1. BIND LIVE ON-CHAIN CONSENSUS ROOTS INTO B-TREE LEAF KEYS
# ------------------------------------------------------------------------------
Write-Host "`n=== [1/4] BINDING LIVE CHAIN STATE ROOTS & DISK ARTIFACTS ===" -ForegroundColor Cyan
$liveChainSummary = @()

foreach ($c in $Chains) {
    $blk = Invoke-Rpc -Url $c.Rpc -Method "eth_getBlockByNumber" -Params '["latest",false]'
    if ($blk) {
        $bNum = [Convert]::ToInt64($blk.number, 16)
        $sRoot = $blk.stateRoot
        $bHash = $blk.hash
        $chainDigest = Get-Sha256Hex "CHAIN:$($c.Id)|BLK:$bNum|HASH:$bHash|STATEROOT:$sRoot|ENGINE:$($c.Engine)"

        $entries.Add([PSCustomObject]@{
            Key    = "_chain_consensus/chain_$($c.Id)/state_anchor"
            Sha256 = $chainDigest
            Size   = 0
        })
        $liveChainSummary += [PSCustomObject]@{
            chain_id     = $c.Id
            block_number = $bNum
            block_hash   = $bHash
            state_root   = $sRoot
            anchor_hash  = $chainDigest
        }
        Write-Host ("  [CHAIN {0}] Block #{1} | StateRoot: {2}" -f $c.Id, $bNum, $sRoot) -ForegroundColor Green
    } else {
        Write-Host ("  [CHAIN {0}] Offline (Skipping live consensus anchor)" -f $c.Id) -ForegroundColor Yellow
    }
}

# ------------------------------------------------------------------------------
# 2. FAST STREAMING HASH COLLECTION ACROSS REPOSITORIES
# ------------------------------------------------------------------------------
$excludeNames = @(
    'ROBDOENET_MASTER_BTREE_ROOTHASH_SEAL.json',
    'ROBDOENET_EVEN_GEO_ECOSYSTEM_SEAL.json'
)

foreach ($dir in @($RepoPath, $RobPath)) {
    if (Test-Path $dir) {
        Get-ChildItem -Path $dir -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object {
                $_.FullName -notmatch '\\(\.git|out|cache|node_modules)\\' -and
                $_.Name -notlike '*.sha256' -and
                ($excludeNames -notcontains $_.Name)
            } |
            ForEach-Object {
                try {
                    $fh = Get-FastFileSha256 $_.FullName
                    $rel = ($_.FullName -replace '^[A-Za-z]:\\', '') -replace '\\', '/'
                    $entries.Add([PSCustomObject]@{
                        Key    = $rel
                        Sha256 = $fh
                        Size   = $_.Length
                    })
                } catch {}
            }
    }
}

# ------------------------------------------------------------------------------
# 3. CONSTRUCT BALANCED B-TREE (ORDER t=4 -> MAX 7 KEYS / 8 CHILDREN)
# ------------------------------------------------------------------------------
Write-Host "`n=== [2/4] CONSTRUCTING BALANCED B-TREE (ORDER t=4) ===" -ForegroundColor Cyan
$sorted      = @($entries | Sort-Object Key)
$orderT      = 4
$maxKeys     = (2 * $orderT) - 1   # 7 keys per node
$maxChildren = 2 * $orderT         # 8 children per internal node
$bucketNodes = New-Object System.Collections.Generic.List[PSObject]

for ($i = 0; $i -lt $sorted.Count; $i += $maxKeys) {
    $end    = [math]::Min($i + $maxKeys - 1, $sorted.Count - 1)
    $slice  = @($sorted[$i..$end])
    $joined = ($slice | ForEach-Object { "$($_.Key)=$($_.Sha256)" }) -join '|'
    $nodeId = [math]::Floor($i / $maxKeys) + 1

    $bucketNodes.Add([PSCustomObject]@{
        node_id   = $nodeId
        key_count = $slice.Count
        first_key = $slice[0].Key
        last_key  = $slice[-1].Key
        node_hash = (Get-Sha256Hex "BTREE_NODE:$nodeId|$joined")
        keys      = $slice
    })
}

# Roll up internal B-Tree layers and preserve full layer audit trail
$internalLayers = New-Object System.Collections.Generic.List[PSObject]
$layer = @($bucketNodes | ForEach-Object { $_.node_hash })
$treeHeight = 1

while ($layer.Count -gt 1) {
    $nextLayer = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $layer.Count; $i += $maxChildren) {
        $end   = [math]::Min($i + $maxChildren - 1, $layer.Count - 1)
        $chunk = ($layer[$i..$end]) -join '|'
        $nextLayer.Add((Get-Sha256Hex "BTREE_INTERNAL:H$treeHeight|$chunk"))
    }
    $internalLayers.Add([PSCustomObject]@{
        height     = $treeHeight
        node_count = $nextLayer.Count
        hashes     = @($nextLayer)
    })
    $layer = @($nextLayer)
    $treeHeight++
}

$masterBTreeRootHash = if ($layer.Count -gt 0) { $layer[0] } else { "0x" + ("0" * 64) }
$nowUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")

# ------------------------------------------------------------------------------
# 4. EIP-191 CRYPTOGRAPHIC SIGNATURE & MULTI-SEAL PROPAGATION
# ------------------------------------------------------------------------------
Write-Host "`n=== [3/4] SIGNING B-TREE ROOTHASH & SEALING SIDECARS ===" -ForegroundColor Cyan
$eip191Sig = "UNSIGNED"
if (Get-Command "cast" -ErrorAction SilentlyContinue) {
    try {
        $eip191Sig = (cast wallet sign --private-key $SignerKey $masterBTreeRootHash 2>$null).Trim()
    } catch {}
}

$btreeManifest = [ordered]@{
    schema              = "ROBDOENET-MASTER-BTREE-ROOTHASH-V2"
    timestamp_utc       = $nowUtc
    btree_roothash      = $masterBTreeRootHash
    eip191_signature    = $eip191Sig
    btree_order_t       = $orderT
    max_keys_per_node   = $maxKeys
    max_children        = $maxChildren
    total_indexed_keys  = $sorted.Count
    leaf_bucket_nodes   = $bucketNodes.Count
    tree_height         = $treeHeight
    live_chain_anchors  = $liveChainSummary
    internal_layers     = $internalLayers
    nodes               = $bucketNodes
}

$btreeManifest | ConvertTo-Json -Depth 8 | Set-Content -Path $BTreeOut -Encoding UTF8
$btSha = (Get-FileHash -Path $BTreeOut -Algorithm SHA256).Hash.ToLower()
Set-Content -Path "$BTreeOut.sha256" -Value $btSha -NoNewline -Encoding ASCII

$newGeoSha = "N/A"
if (Test-Path $GeoPath) {
    $geo = Get-Content $GeoPath -Raw | ConvertFrom-Json
    $geoBtRef = [PSCustomObject]@{
        schema             = "ROBDOENET-MASTER-BTREE-ROOTHASH-V2"
        btree_roothash     = $masterBTreeRootHash
        eip191_signature   = $eip191Sig
        order_t            = $orderT
        total_indexed_keys = $sorted.Count
        leaf_bucket_nodes  = $bucketNodes.Count
        tree_height        = $treeHeight
        live_chains_bound  = $liveChainSummary.Count
        sealed_utc         = $nowUtc
    }
    if ($geo.PSObject.Properties['master_btree_rollup']) {
        $geo.master_btree_rollup = $geoBtRef
    } else {
        $geo | Add-Member -NotePropertyName 'master_btree_rollup' -NotePropertyValue $geoBtRef
    }
    $geo | ConvertTo-Json -Depth 10 | Set-Content -Path $GeoPath -Encoding UTF8

    # Re-seal all *SEAL*.json sidecars cleanly
    $allSeals = @(Get-ChildItem -Path $RepoPath -Recurse -Filter '*SEAL*.json' -File | Where-Object { $_.FullName -notmatch '\\\.git\\' })
    foreach ($s in $allSeals) {
        $h = (Get-FileHash -Path $s.FullName -Algorithm SHA256).Hash.ToLower()
        Set-Content -Path "$($s.FullName).sha256" -Value $h -NoNewline -Encoding ASCII
    }
    $newGeoSha = (Get-FileHash -Path $GeoPath -Algorithm SHA256).Hash.ToLower()
}

$sha.Dispose()

Write-Host "`n==================================================================================" -ForegroundColor Cyan
Write-Host " ROBDOENET UNIFIED B-TREE (ORDER t=4) ROOTHASH ROLLUP V2 COMPLETE" -ForegroundColor Cyan
Write-Host "==================================================================================" -ForegroundColor Cyan
Write-Host ("  Total Indexed Keys   : {0} artifacts + {1} live chain state anchors" -f $sorted.Count, $liveChainSummary.Count) -ForegroundColor White
Write-Host ("  B-Tree Structure     : Order t={0} | {1} Leaf Buckets | {2} Internal Layers | Height={3}" -f $orderT, $bucketNodes.Count, $internalLayers.Count, $treeHeight) -ForegroundColor Yellow
Write-Host ("  B-Tree Roothash      : {0}" -f $masterBTreeRootHash) -ForegroundColor Green
Write-Host ("  EIP-191 Signature    : {0}..." -f $eip191Sig.Substring(0, [math]::Min(42, $eip191Sig.Length))) -ForegroundColor Magenta
Write-Host ("  Master Seal Sidecar  : ROBDOENET_MASTER_BTREE_ROOTHASH_SEAL.json.sha256 ({0}...)" -f $btSha.Substring(0,16)) -ForegroundColor Gray
if ($newGeoSha -ne "N/A") {
    Write-Host ("  GEO Master Sidecar   : ROBDOENET_EVEN_GEO_ECOSYSTEM_SEAL.json.sha256 ({0}...)" -f $newGeoSha.Substring(0,16)) -ForegroundColor Cyan
}
Write-Host "==================================================================================`n" -ForegroundColor Cyan
'@ | Set-Content -Path ".\build_master_btree.ps1" -Encoding UTF8; .\build_master_btree.ps1
