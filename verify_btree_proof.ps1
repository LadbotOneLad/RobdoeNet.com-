@'
# ==============================================================================
# ROBDOENET ULTRA-FAST B-TREE (ORDER t=4) ROOTHASH, SECP256K1 & PROOFS (PS 5.1)
# ==============================================================================
$ErrorActionPreference = "Stop"
$swTotal = [System.Diagnostics.Stopwatch]::StartNew()
Add-Type -AssemblyName System.Numerics

$RepoPath  = 'C:\bitcoin-erc721'
$RobPath   = 'C:\RobclawD'
$GeoPath   = Join-Path $RepoPath 'ROBDOENET_EVEN_GEO_ECOSYSTEM_SEAL.json'
$BTreeOut  = Join-Path $RepoPath 'ROBDOENET_MASTER_BTREE_ROOTHASH_SEAL.json'
$SignerKey = "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
$MaxFullHashBytes = 2097152 # 2 MB full stream SHA-256; larger binaries anchor exact size+mtime

$Chains = @(
    @{ Id = "31337"; Rpc = "http://127.0.0.1:31337"; Engine = "0x2279B7A0a67DB372996a5FaB50D91eAA73d2eBe6" },
    @{ Id = "31334"; Rpc = "http://127.0.0.1:31334"; Engine = "0x959922bE3CAee4b8Cd9a407cc3ac1C251C2007B1" },
    @{ Id = "8545";  Rpc = "http://127.0.0.1:8545";  Engine = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018" },
    @{ Id = "8485";  Rpc = "http://127.0.0.1:8485";  Engine = "0xeab510b0203cf21ae6029e95d7a4475b604a5783" }
)

$sha = [System.Security.Cryptography.SHA256]::Create()

# ==============================================================================
# 1. PURE MATH & CRYPTOGRAPHIC PRIMITIVES
# ==============================================================================
function Convert-BytesToHex([byte[]]$Bytes) {
    "0x" + [System.BitConverter]::ToString($Bytes).Replace("-", "").ToLowerInvariant()
}

function Convert-HexToBytes([string]$Hex) {
    $clean = $Hex -replace '^0x', ''
    if ($clean.Length % 2 -ne 0) { $clean = "0" + $clean }
    $bytes = New-Object byte[] ($clean.Length / 2)
    for ($i = 0; $i -lt $clean.Length; $i += 2) {
        $bytes[$i / 2] = [Convert]::ToByte($clean.Substring($i, 2), 16)
    }
    return ,$bytes
}

function Get-Sha256Bytes([byte[]]$Data) {
    return ,$sha.ComputeHash($Data)
}

function Get-Sha256Hex([string]$Text) {
    $b = [System.Text.Encoding]::UTF8.GetBytes($Text)
    Convert-BytesToHex ($sha.ComputeHash($b))
}

function Get-FastFileSha256([string]$FilePath, [long]$FileLen, [long]$MtimeTicks) {
    if ($FileLen -gt $MaxFullHashBytes) {
        return Get-Sha256Hex "BINARY_ANCHOR:$FilePath|$FileLen|$MtimeTicks"
    }
    $bytes = [System.IO.File]::ReadAllBytes($FilePath)
    return Convert-BytesToHex ($sha.ComputeHash($bytes))
}

function Convert-HexToBigInt([string]$Hex) {
    [bigint]::Parse("00" + ($Hex -replace '^0x', ''), [System.Globalization.NumberStyles]::HexNumber)
}

function Convert-BigIntToHex32([bigint]$Val) {
    $hex = $Val.ToString("x")
    if ($hex.Length -gt 64) { $hex = $hex.Substring($hex.Length - 64) }
    return $hex.PadLeft(64, '0')
}

function Get-HammingWeight([bigint]$Value) {
    $bits = 0; $temp = $Value
    while ($temp -gt [bigint]::Zero) { $temp = $temp -band ($temp - [bigint]::One); $bits++ }
    return $bits
}

function Get-ShannonEntropy([string]$InputText) {
    if ([string]::IsNullOrEmpty($InputText)) { return 0.0 }
    $freq = @{}
    foreach ($ch in $InputText.ToCharArray()) { $freq[$ch] = ([int]$freq[$ch]) + 1 }
    $len = [double]$InputText.Length; $entropy = 0.0
    foreach ($count in $freq.Values) {
        $p = [double]$count / $len
        $entropy -= $p * [Math]::Log($p, 2.0)
    }
    return [Math]::Round($entropy, 6)
}

# ==============================================================================
# 2. PURE MATH ECDSA SECP256K1 ENGINE (RFC 6979 + EIP-2 LOW-S)
# ==============================================================================
$SecpP  = Convert-HexToBigInt "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F"
$SecpN  = Convert-HexToBigInt "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141"
$SecpGx = Convert-HexToBigInt "79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798"
$SecpGy = Convert-HexToBigInt "483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8"
$SecpHalfN = $SecpN / [bigint]2

function Get-ModPositive([bigint]$A, [bigint]$M) { $r = $A % $M; if ($r -lt [bigint]::Zero) { $r += $M }; return $r }
function Get-ModInverse([bigint]$A, [bigint]$M) {
    $a0 = Get-ModPositive $A $M; $t = [bigint]::Zero; $newT = [bigint]::One; $r = $M; $newR = $a0
    while ($newR -ne [bigint]::Zero) {
        $q = $r / $newR
        $tmpT = $t - ($q * $newT); $t = $newT; $newT = $tmpT
        $tmpR = $r - ($q * $newR); $r = $newR; $newR = $tmpR
    }
    return Get-ModPositive $t $M
}
function Invoke-EcPointDouble([bigint[]]$Pt) {
    if ($null -eq $Pt -or $Pt[1] -eq [bigint]::Zero) { return $null }
    $x = $Pt[0]; $y = $Pt[1]
    $lam = Get-ModPositive ((Get-ModPositive ([bigint]3 * $x * $x) $SecpP) * (Get-ModInverse ([bigint]2 * $y) $SecpP)) $SecpP
    $x3  = Get-ModPositive (($lam * $lam) - ([bigint]2 * $x)) $SecpP
    $y3  = Get-ModPositive (($lam * ($x - $x3)) - $y) $SecpP
    return ,@($x3, $y3)
}
function Invoke-EcPointAdd([bigint[]]$P1, [bigint[]]$P2) {
    if ($null -eq $P1) { return $P2 }; if ($null -eq $P2) { return $P1 }
    $x1 = $P1[0]; $y1 = $P1[1]; $x2 = $P2[0]; $y2 = $P2[1]
    if ($x1 -eq $x2) { if ($y1 -eq $y2) { return Invoke-EcPointDouble $P1 }; return $null }
    $lam = Get-ModPositive ((Get-ModPositive ($y2 - $y1) $SecpP) * (Get-ModInverse ($x2 - $x1) $SecpP)) $SecpP
    $x3  = Get-ModPositive (($lam * $lam) - $x1 - $x2) $SecpP
    $y3  = Get-ModPositive (($lam * ($x1 - $x3)) - $y1) $SecpP
    return ,@($x3, $y3)
}
function Invoke-EcScalarMult([bigint]$K, [bigint[]]$Pt) {
    $res = $null; $addend = $Pt; $scalar = Get-ModPositive $K $SecpN
    while ($scalar -gt [bigint]::Zero) {
        if (($scalar -band [bigint]::One) -eq [bigint]::One) { $res = Invoke-EcPointAdd $res $addend }
        $addend = Invoke-EcPointDouble $addend; $scalar = $scalar -shr 1
    }
    return ,$res
}
function Get-Rfc6979DeterministicK([byte[]]$PrivKeyBytes, [byte[]]$Hash32) {
    $v = New-Object byte[] 32; for ($i=0; $i -lt 32; $i++) { $v[$i] = 0x01 }
    $k = New-Object byte[] 32
    $hmac = New-Object System.Security.Cryptography.HMACSHA256
    try {
        $hmac.Key = $k; $k = $hmac.ComputeHash($v + [byte[]]@(0x00) + $PrivKeyBytes + $Hash32)
        $hmac.Key = $k; $v = $hmac.ComputeHash($v)
        $hmac.Key = $k; $k = $hmac.ComputeHash($v + [byte[]]@(0x01) + $PrivKeyBytes + $Hash32)
        $hmac.Key = $k; $v = $hmac.ComputeHash($v)
        while ($true) {
            $v = $hmac.ComputeHash($v)
            $cand = Convert-HexToBigInt (Convert-BytesToHex $v)
            if ($cand -ge [bigint]::One -and $cand -lt $SecpN) { return $cand }
            $k = $hmac.ComputeHash($v + [byte[]]@(0x00)); $hmac.Key = $k; $v = $hmac.ComputeHash($v)
        }
    } finally { $hmac.Dispose() }
}
function Invoke-PureSecp256k1Sign([string]$PrivKeyHex, [string]$MsgDigestHex) {
    $privBytes = Convert-HexToBytes $PrivKeyHex
    $msgBytes  = Convert-HexToBytes $MsgDigestHex
    $prefix    = [System.Text.Encoding]::UTF8.GetBytes("`x19Robdoenet Signed Root:`n32")
    $zBytes    = Get-Sha256Bytes ($prefix + $msgBytes)

    $d = Convert-HexToBigInt $PrivKeyHex
    $z = Convert-HexToBigInt (Convert-BytesToHex $zBytes)
    $k = Get-Rfc6979DeterministicK $privBytes $zBytes

    $R = Invoke-EcScalarMult $k @($SecpGx, $SecpGy)
    $r = Get-ModPositive $R[0] $SecpN
    $recId = [int]($R[1] % [bigint]2)

    $kInv = Get-ModInverse $k $SecpN
    $s = Get-ModPositive ($kInv * ($z + ($r * $d))) $SecpN
    if ($s -gt $SecpHalfN) { $s = $SecpN - $s; $recId = $recId -bxor 1 }
    $vByte = (27 + $recId).ToString("x2")
    return "0x" + (Convert-BigIntToHex32 $r) + (Convert-BigIntToHex32 $s) + $vByte
}

function Invoke-FastRpc([string]$Url, [string]$Method, [string]$ParamsJson = "[]", [int]$TimeoutMs = 200) {
    try {
        $req = [System.Net.HttpWebRequest]::Create($Url)
        $req.Method = "POST"; $req.ContentType = "application/json"
        $req.Timeout = $TimeoutMs; $req.ReadWriteTimeout = $TimeoutMs; $req.Proxy = $null
        $payloadBytes = [System.Text.Encoding]::UTF8.GetBytes("{`"jsonrpc`":`"2.0`",`"method`":`"$Method`",`"params`":$ParamsJson,`"id`":1}")
        $req.ContentLength = $payloadBytes.Length
        $reqStream = $req.GetRequestStream(); $reqStream.Write($payloadBytes, 0, $payloadBytes.Length); $reqStream.Close()
        $resp = $req.GetResponse()
        $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
        $jsonText = $reader.ReadToEnd(); $reader.Close(); $resp.Close()
        return ($jsonText | ConvertFrom-Json).result
    } catch { return $null }
}

# ==============================================================================
# 3. BIND LIVE ON-CHAIN CONSENSUS ROOTS
# ==============================================================================
$swPhase = [System.Diagnostics.Stopwatch]::StartNew()
Write-Host "`n=== [1/4] BINDING LIVE CHAIN STATE ROOTS ===" -ForegroundColor Cyan
$entryMap = New-Object 'System.Collections.Generic.Dictionary[string, object[]]' ([System.StringComparer]::Ordinal)
$liveChainSummary = @()
$mod256 = [bigint]::Pow([bigint]2, 256)
$chainStateAccumulator = [bigint]::Zero

foreach ($c in $Chains) {
    $blk = Invoke-FastRpc -Url $c.Rpc -Method "eth_getBlockByNumber" -Params '["latest",false]' -TimeoutMs 200
    if ($blk) {
        $bNum = [Convert]::ToInt64($blk.number, 16)
        $sRoot = $blk.stateRoot; $bHash = $blk.hash
        $chainDigest = Get-Sha256Hex "CHAIN:$($c.Id)|BLK:$bNum|HASH:$bHash|STATEROOT:$sRoot|ENGINE:$($c.Engine)"
        $chainStateAccumulator = ($chainStateAccumulator + (Convert-HexToBigInt $sRoot)) % $mod256

        $k = "_chain_consensus/chain_$($c.Id)/state_anchor"
        $entryMap[$k] = @($chainDigest, [int64]0)
        $liveChainSummary += [PSCustomObject]@{ chain_id = $c.Id; block_number = $bNum; block_hash = $bHash; state_root = $sRoot; anchor_hash = $chainDigest }
        Write-Host ("  [CHAIN {0,-5}] Block #{1} | StateRoot: {2}" -f $c.Id, $bNum, $sRoot) -ForegroundColor Green
    } else {
        Write-Host ("  [CHAIN {0,-5}] Offline" -f $c.Id) -ForegroundColor Yellow
    }
}
Write-Host ("  -> Chains completed in {0} ms" -f $swPhase.ElapsedMilliseconds) -ForegroundColor DarkGray

# ==============================================================================
# 4. ZERO-FREEZE BFS DISK CRAWLER (SKIPS REPARSE POINTS & >2MB BLOBS)
# ==============================================================================
$swPhase.Restart()
Write-Host "`n=== [2/4] FAST BFS DISK SCAN & STREAMING SHA-256 ===" -ForegroundColor Cyan

$skipDirs = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
foreach ($d in @(
    '.git', 'out', 'cache', 'node_modules', '.venv', 'venv', 'target', 'dist', 'build', '__pycache__',
    'chaindata', 'anvil', 'data', 'logs', 'tmp', 'temp', 'lib', 'vendor', 'site-packages',
    'backupsonbackupsrobby-cyber', 'repos', 'robdoenet_chain', 'EnerGi', 'likec4Robdoe', 'nextgen_tools'
)) {
    [void]$skipDirs.Add($d)
}

$skipExts = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
foreach ($e in @('.sha256', '.ldb', '.sst', '.wal', '.log', '.sqlite', '.sqlite3', '.db', '.zip', '.tar', '.gz', '.7z', '.exe', '.dll', '.iso', '.bin', '.parquet', '.csv', '.pkl', '.pt', '.safetensors', '.onnx')) {
    [void]$skipExts.Add($e)
}

$excludeFiles = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
[void]$excludeFiles.Add('ROBDOENET_MASTER_BTREE_ROOTHASH_SEAL.json')
[void]$excludeFiles.Add('ROBDOENET_EVEN_GEO_ECOSYSTEM_SEAL.json')

[decimal]$totalBytesExact = 0d
$dirQueue = New-Object 'System.Collections.Generic.Queue[string]'
foreach ($root in @($RepoPath, $RobPath)) { if (Test-Path $root) { $dirQueue.Enqueue($root) } }

while ($dirQueue.Count -gt 0) {
    $currDir = $dirQueue.Dequeue()
    $di = New-Object System.IO.DirectoryInfo($currDir)
    # Skip NTFS junctions/symlinks so circular links never hang
    if (($di.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }

    try {
        foreach ($sub in $di.EnumerateDirectories()) {
            if (-not $skipDirs.Contains($sub.Name) -and (($sub.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0)) {
                $dirQueue.Enqueue($sub.FullName)
            }
        }
        foreach ($fi in $di.EnumerateFiles()) {
            if ($skipExts.Contains($fi.Extension) -or $excludeFiles.Contains($fi.Name)) { continue }
            if (($fi.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            try {
                $len = $fi.Length
                $fh  = Get-FastFileSha256 -FilePath $fi.FullName -FileLen $len -MtimeTicks $fi.LastWriteTimeUtc.Ticks
                $rel = ($fi.FullName.Substring(3)).Replace('\', '/')
                $totalBytesExact += [decimal]$len
                $entryMap[$rel] = @($fh, $len)
            } catch {}
        }
    } catch {}
}

$sortedKeys = New-Object string[] $entryMap.Count
$entryMap.Keys.CopyTo($sortedKeys, 0)
[System.Array]::Sort($sortedKeys, [System.StringComparer]::Ordinal)

$sorted = New-Object PSObject[] $sortedKeys.Length
for ($i = 0; $i -lt $sortedKeys.Length; $i++) {
    $k = $sortedKeys[$i]
    $v = $entryMap[$k]
    $sorted[$i] = [PSCustomObject]@{ Key = $k; Sha256 = $v[0]; Size = $v[1] }
}
Write-Host ("  -> Indexed {0} items in {1} ms" -f $sorted.Length, $swPhase.ElapsedMilliseconds) -ForegroundColor DarkGray

# ==============================================================================
# 5. CONSTRUCT BALANCED B-TREE (ORDER t=4) & PURE MATH PROOFS
# ==============================================================================
$swPhase.Restart()
Write-Host "`n=== [3/4] CONSTRUCTING BALANCED B-TREE (ORDER t=4) & MATH PROOFS ===" -ForegroundColor Cyan
$orderT      = 4
$maxKeys     = (2 * $orderT) - 1   # 7
$maxChildren = 2 * $orderT         # 8
$bucketNodes = New-Object System.Collections.Generic.List[PSObject]
$sb          = New-Object System.Text.StringBuilder

for ($i = 0; $i -lt $sorted.Length; $i += $maxKeys) {
    $end    = [Math]::Min($i + $maxKeys - 1, $sorted.Length - 1)
    $count  = $end - $i + 1
    $slice  = New-Object PSObject[] $count
    [void]$sb.Clear()

    for ($k = 0; $k -lt $count; $k++) {
        $item = $sorted[$i + $k]
        $slice[$k] = $item
        if ($k -gt 0) { [void]$sb.Append('|') }
        [void]$sb.Append($item.Key).Append('=').Append($item.Sha256)
    }

    $nodeId = [int]([Math]::Floor($i / $maxKeys)) + 1
    $bucketNodes.Add([PSCustomObject]@{
        node_id   = $nodeId
        key_count = $count
        first_key = $slice[0].Key
        last_key  = $slice[$count - 1].Key
        node_hash = (Get-Sha256Hex ("BTREE_NODE:$nodeId|" + $sb.ToString()))
        keys      = $slice
    })
}

$internalLayers = New-Object System.Collections.Generic.List[PSObject]
[string[]]$layer = New-Object string[] $bucketNodes.Count
for ($i = 0; $i -lt $bucketNodes.Count; $i++) { $layer[$i] = $bucketNodes[$i].node_hash }
$treeHeight = 1

while ($layer.Length -gt 1) {
    $nextCount = [int][Math]::Ceiling($layer.Length / [double]$maxChildren)
    $nextLayer = New-Object string[] $nextCount
    $idx = 0
    for ($i = 0; $i -lt $layer.Length; $i += $maxChildren) {
        $end = [Math]::Min($i + $maxChildren - 1, $layer.Length - 1)
        [void]$sb.Clear()
        for ($j = $i; $j -le $end; $j++) {
            if ($j -gt $i) { [void]$sb.Append('|') }
            [void]$sb.Append($layer[$j])
        }
        $nextLayer[$idx++] = Get-Sha256Hex ("BTREE_INTERNAL:H$treeHeight|" + $sb.ToString())
    }
    $internalLayers.Add([PSCustomObject]@{ height = $treeHeight; node_count = $nextLayer.Length; hashes = $nextLayer })
    $layer = $nextLayer
    $treeHeight++
}

$masterBTreeRootHash = if ($layer.Length -gt 0) { $layer[0] } else { "0x" + ("0" * 64) }
$nowUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")

# Pure Math Structural & Entropy Metrics
$rootBigInt         = Convert-HexToBigInt $masterBTreeRootHash
$consensusBoundInt  = ($rootBigInt + $chainStateAccumulator) % $mod256
$consensusBoundHex  = "0x" + $consensusBoundInt.ToString("x64")
$rootHammingWeight  = Get-HammingWeight $rootBigInt
$rootBitDensityPct  = [Math]::Round(($rootHammingWeight / 256.0) * 100.0, 2)

$leafCapacityTotal  = $bucketNodes.Count * $maxKeys
$leafFillFactorPct  = if ($leafCapacityTotal -gt 0) { [Math]::Round(($sorted.Length / [double]$leafCapacityTotal) * 100.0, 2) } else { 0.0 }
$theoreticalMinH    = if ($sorted.Length -gt 1) { [int][Math]::Ceiling([Math]::Log($sorted.Length, $maxChildren)) } else { 1 }
$totalSizeMB        = [Math]::Round($totalBytesExact / 1048576d, 4)

[void]$sb.Clear()
foreach ($bn in $bucketNodes) { [void]$sb.Append($bn.node_hash.Substring(2)) }
$hexShannonEntropy = Get-ShannonEntropy $sb.ToString()

$mathProofMetrics = [ordered]@{
    modular_consensus_binding_256 = $consensusBoundHex
    roothash_hamming_weight_bits  = $rootHammingWeight
    roothash_bit_density_pct      = $rootBitDensityPct
    leaf_capacity_slots           = $leafCapacityTotal
    leaf_fill_factor_pct          = $leafFillFactorPct
    theoretical_min_height        = $theoreticalMinH
    actual_tree_height            = $treeHeight
    leaf_hash_shannon_entropy     = $hexShannonEntropy
    total_payload_bytes           = [int64]$totalBytesExact
    total_payload_mb              = $totalSizeMB
}
Write-Host ("  -> B-Tree built in {0} ms" -f $swPhase.ElapsedMilliseconds) -ForegroundColor DarkGray

# ==============================================================================
# 6. SECP256K1 SIGNATURE & JSON SEAL SERIALIZATION
# ==============================================================================
$swPhase.Restart()
Write-Host "`n=== [4/4] SIGNING SECP256K1 & WRITING SEALS ===" -ForegroundColor Cyan
$secpSig = Invoke-PureSecp256k1Sign -PrivKeyHex $SignerKey -MsgDigestHex $masterBTreeRootHash
$sigMode = "PURE-PS5.1-SECP256K1-RFC6979"

$btreeManifest = [ordered]@{
    schema              = "ROBDOENET-MASTER-BTREE-ROOTHASH-V3"
    timestamp_utc       = $nowUtc
    btree_roothash      = $masterBTreeRootHash
    signature_engine    = $sigMode
    secp256k1_signature = $secpSig
    btree_order_t       = $orderT
    max_keys_per_node   = $maxKeys
    max_children        = $maxChildren
    total_indexed_keys  = $sorted.Length
    leaf_bucket_nodes   = $bucketNodes.Count
    tree_height         = $treeHeight
    pure_math_metrics   = $mathProofMetrics
    live_chain_anchors  = $liveChainSummary
    internal_layers     = @($internalLayers)
    nodes               = @($bucketNodes)
}

[System.IO.File]::WriteAllText($BTreeOut, ($btreeManifest | ConvertTo-Json -Depth 8 -Compress), [System.Text.Encoding]::UTF8)
$btSha = (Get-FastFileSha256 -FilePath $BTreeOut -FileLen 0 -MtimeTicks 0).Substring(2)
[System.IO.File]::WriteAllText("$BTreeOut.sha256", $btSha, [System.Text.Encoding]::ASCII)

$newGeoSha = "N/A"
if (Test-Path $GeoPath) {
    $geo = [System.IO.File]::ReadAllText($GeoPath) | ConvertFrom-Json
    $geoBtRef = [PSCustomObject]@{
        schema              = "ROBDOENET-MASTER-BTREE-ROOTHASH-V3"
        btree_roothash      = $masterBTreeRootHash
        consensus_bind_256  = $consensusBoundHex
        signature_engine    = $sigMode
        secp256k1_signature = $secpSig
        order_t             = $orderT
        total_indexed_keys  = $sorted.Length
        leaf_bucket_nodes   = $bucketNodes.Count
        leaf_fill_pct       = $leafFillFactorPct
        tree_height         = $treeHeight
        live_chains_bound   = $liveChainSummary.Count
        sealed_utc          = $nowUtc
    }
    if ($geo.PSObject.Properties['master_btree_rollup']) { $geo.master_btree_rollup = $geoBtRef }
    else { $geo | Add-Member -NotePropertyName 'master_btree_rollup' -NotePropertyValue $geoBtRef }
    [System.IO.File]::WriteAllText($GeoPath, ($geo | ConvertTo-Json -Depth 10 -Compress), [System.Text.Encoding]::UTF8)

    foreach ($sFile in [System.IO.Directory]::EnumerateFiles($RepoPath, '*SEAL*.json', [System.IO.SearchOption]::AllDirectories)) {
        if ($sFile -notmatch '\\\.git\\') {
            $h = (Get-FastFileSha256 -FilePath $sFile -FileLen 0 -MtimeTicks 0).Substring(2)
            [System.IO.File]::WriteAllText("$sFile.sha256", $h, [System.Text.Encoding]::ASCII)
        }
    }
    $newGeoSha = (Get-FastFileSha256 -FilePath $GeoPath -FileLen 0 -MtimeTicks 0).Substring(2)
}

$sha.Dispose()
$swTotal.Stop()

Write-Host "`n==================================================================================" -ForegroundColor Cyan
Write-Host (" ROBDOENET UNIFIED B-TREE (ORDER t=4) ROOTHASH V3 COMPLETE ({0} ms TOTAL)" -f $swTotal.ElapsedMilliseconds) -ForegroundColor Cyan
Write-Host "==================================================================================" -ForegroundColor Cyan
Write-Host ("  Total Indexed Keys   : {0} keys ({1} MB)" -f $sorted.Length, $totalSizeMB) -ForegroundColor White
Write-Host ("  B-Tree Structure     : Order t={0} | {1} Leaf Buckets ({2}% fill) | Height={3} (Min={4})" -f $orderT, $bucketNodes.Count, $leafFillFactorPct, $treeHeight, $theoreticalMinH) -ForegroundColor Yellow
Write-Host ("  B-Tree Roothash      : {0}" -f $masterBTreeRootHash) -ForegroundColor Green
Write-Host ("  256-Bit Mod Binding  : {0}" -f $consensusBoundHex) -ForegroundColor Green
Write-Host ("  Crypto Entropy/Bits  : Hamming={0}/256 ({1}%) | Leaf Hex Entropy={2}/4.000000 bits" -f $rootHammingWeight, $rootBitDensityPct, $hexShannonEntropy) -ForegroundColor DarkCyan
Write-Host ("  Secp256k1 Signature  : {0}..." -f $secpSig.Substring(0, 42)) -ForegroundColor Magenta
Write-Host ("  Master Seal Sidecar  : ROBDOENET_MASTER_BTREE_ROOTHASH_SEAL.json.sha256 ({0}...)" -f $btSha.Substring(0,16)) -ForegroundColor Gray
if ($newGeoSha -ne "N/A") {
    Write-Host ("  GEO Master Sidecar   : ROBDOENET_EVEN_GEO_ECOSYSTEM_SEAL.json.sha256 ({0}...)" -f $newGeoSha.Substring(0,16)) -ForegroundColor Cyan
}
Write-Host "==================================================================================`n" -ForegroundColor Cyan
'@ | Set-Content -Path "C:\bitcoin-erc721\build_master_btree.ps1" -Encoding UTF8; .\build_master_btree.ps1; .\verify_btree_proof.ps1 -TargetPath "C:\bitcoin-erc721\build_master_btree.ps1"

