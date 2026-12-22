@'
$ErrorActionPreference = "Continue"
$RepoPath  = 'C:\bitcoin-erc721'
$RobPath   = 'C:\RobclawD'
$GeoPath   = Join-Path $RepoPath 'ROBDOENET_EVEN_GEO_ECOSYSTEM_SEAL.json'
$BTreeOut  = Join-Path $RepoPath 'ROBDOENET_MASTER_BTREE_ROOTHASH_SEAL.json'
$PinOut    = Join-Path $RepoPath 'seal_pin_manifest.json'
$SignerKey = "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"

$sha256 = [System.Security.Cryptography.SHA256]::Create()
$sha512 = [System.Security.Cryptography.SHA512]::Create()

function Get-DualStringHash([string]$Text) {
    $b = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $h256 = "0x" + (($sha256.ComputeHash($b) | ForEach-Object { $_.ToString("x2") }) -join '')
    $h512 = "0x" + (($sha512.ComputeHash($b) | ForEach-Object { $_.ToString("x2") }) -join '')
    return @{ Sha256 = $h256; Sha512 = $h512 }
}

function Get-DualFileHash([string]$FilePath) {
    $bytes = [System.IO.File]::ReadAllBytes($FilePath)
    $h256 = "0x" + (($sha256.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") }) -join '')
    $h512 = "0x" + (($sha512.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") }) -join '')
    return @{ Sha256 = $h256; Sha512 = $h512 }
}

# 1. Unlock any Read-Only JSON seals so writes never fail
Get-ChildItem -Path $RepoPath -Filter "*.json" -File | ForEach-Object {
    if ($_.IsReadOnly) { $_.IsReadOnly = $false }
}

# 2. Bind All 4 Live Chains (31337, 31334, 8545, 8485)
$entries = New-Object System.Collections.Generic.List[PSObject]
$chainAnchors = @()
$chainList = @(
    @{ Id = "31337"; Rpc = "http://127.0.0.1:31337" },
    @{ Id = "31334"; Rpc = "http://127.0.0.1:31334" },
    @{ Id = "8545";  Rpc = "http://127.0.0.1:8545" },
    @{ Id = "8485";  Rpc = "http://127.0.0.1:8485" }
)
foreach ($c in $chainList) {
    try {
        $res = Invoke-RestMethod -Uri $c.Rpc -Method Post -Body '{"jsonrpc":"2.0","method":"eth_getBlockByNumber","params":["latest",false],"id":1}' -ContentType "application/json" -TimeoutSec 2
        if ($res.result) {
            $bNum = [Convert]::ToInt64($res.result.number, 16)
            $dh = Get-DualStringHash "CHAIN:$($c.Id)|BLK:$bNum|HASH:$($res.result.hash)|STATEROOT:$($res.result.stateRoot)"
            $entries.Add([PSCustomObject]@{ Key = "_chain_consensus/chain_$($c.Id)"; Sha256 = $dh.Sha256; Sha512 = $dh.Sha512 })
            $chainAnchors += [PSCustomObject]@{ chain_id = $c.Id; block = $bNum; hash = $res.result.hash; state_root = $res.result.stateRoot; anchor_sha256 = $dh.Sha256; anchor_sha512 = $dh.Sha512 }
        }
    } catch {}
}

# 3. Dual-Hash All Repo Files Safely
$skip = @('ROBDOENET_MASTER_BTREE_ROOTHASH_SEAL.json', 'ROBDOENET_EVEN_GEO_ECOSYSTEM_SEAL.json', 'seal_pin_manifest.json')
foreach ($dir in @($RepoPath, $RobPath)) {
    if (Test-Path $dir) {
        Get-ChildItem -Path $dir -Recurse -File | Where-Object {
            $_.FullName -notmatch '\\(\.git|out|cache|node_modules)\\' -and
            $_.Name -notlike '*.sha256' -and
            $_.Name -notlike '*.sha512' -and
            ($skip -notcontains $_.Name)
        } | ForEach-Object {
            try {
                $fh = Get-DualFileHash $_.FullName
                $rel = ($_.FullName -replace '^[A-Za-z]:\\', '') -replace '\\', '/'
                $entries.Add([PSCustomObject]@{ Key = $rel; Sha256 = $fh.Sha256; Sha512 = $fh.Sha512 })
            } catch {}
        }
    }
}

# 4. Dual Order t=4 B-Tree Rollup (SHA-256 + SHA-512)
$sorted = @($entries | Sort-Object Key)
$buckets = New-Object System.Collections.Generic.List[PSObject]

for ($i = 0; $i -lt $sorted.Count; $i += 7) {
    $end = [math]::Min($i + 6, $sorted.Count - 1)
    $slice = @($sorted[$i..$end])
    $joined256 = ($slice | ForEach-Object { "$($_.Key)=$($_.Sha256)" }) -join '|'
    $joined512 = ($slice | ForEach-Object { "$($_.Key)=$($_.Sha512)" }) -join '|'
    $id = [math]::Floor($i / 7) + 1

    $buckets.Add([PSCustomObject]@{
        node_id       = $id
        key_count     = $slice.Count
        first_key     = $slice[0].Key
        last_key      = $slice[-1].Key
        node_hash_256 = (Get-DualStringHash "BTREE256_NODE:$id|$joined256").Sha256
        node_hash_512 = (Get-DualStringHash "BTREE512_NODE:$id|$joined512").Sha512
    })
}

[string[]]$layer256 = @($buckets | ForEach-Object { $_.node_hash_256 })
[string[]]$layer512 = @($buckets | ForEach-Object { $_.node_hash_512 })
$height = 1

while ($layer256.Count -gt 1) {
    $next256 = New-Object System.Collections.Generic.List[string]
    $next512 = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $layer256.Count; $i += 8) {
        $end = [math]::Min($i + 7, $layer256.Count - 1)
        $next256.Add((Get-DualStringHash "BTREE256_INTERNAL:H$height|$(($layer256[$i..$end]) -join '|')").Sha256)
        $next512.Add((Get-DualStringHash "BTREE512_INTERNAL:H$height|$(($layer512[$i..$end]) -join '|')").Sha512)
    }
    [string[]]$layer256 = @($next256)
    [string[]]$layer512 = @($next512)
    $height++
}

$masterRoot256 = if ($layer256.Count -gt 0) { $layer256[0] } else { "0x" + ("0" * 64) }
$masterRoot512 = if ($layer512.Count -gt 0) { $layer512[0] } else { "0x" + ("0" * 128) }
$compositeSeal = (Get-DualStringHash "$masterRoot256|$masterRoot512").Sha256

$sig = "UNSIGNED"
if (Get-Command "cast" -ErrorAction SilentlyContinue) {
    $rawSig = (cast wallet sign --private-key $SignerKey $compositeSeal 2>$null)
    if ($rawSig) { $sig = $rawSig.Trim() }
}
$nowUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")

# 5. Write Master B-Tree Seal + Bind into GEO Ecosystem Seal
[ordered]@{
    schema              = "ROBDOENET-MASTER-BTREE-DUAL-HASH-V3"
    timestamp_utc       = $nowUtc
    btree_roothash_256  = $masterRoot256
    btree_roothash_512  = $masterRoot512
    composite_dual_seal = $compositeSeal
    eip191_signature    = $sig
    order_t             = 4
    total_indexed_keys  = $sorted.Count
    leaf_bucket_nodes   = $buckets.Count
    tree_height         = $height
    chain_anchors       = $chainAnchors
    nodes               = @($buckets)
} | ConvertTo-Json -Depth 6 | Set-Content -Path $BTreeOut -Encoding UTF8 -Force

if (Test-Path $GeoPath) {
    $geo = Get-Content $GeoPath -Raw | ConvertFrom-Json
    $ref = [PSCustomObject]@{
        schema             = "ROBDOENET-MASTER-BTREE-DUAL-HASH-V3"
        btree_roothash_256 = $masterRoot256
        btree_roothash_512 = $masterRoot512
        composite_seal_256 = $compositeSeal
        eip191_signature   = $sig
        order_t            = 4
        total_indexed_keys = $sorted.Count
        leaf_bucket_nodes  = $buckets.Count
        tree_height        = $height
        sealed_utc         = $nowUtc
    }
    if ($geo.PSObject.Properties['master_btree_rollup']) { $geo.master_btree_rollup = $ref }
    else { $geo | Add-Member -NotePropertyName 'master_btree_rollup' -NotePropertyValue $ref }
    $geo | ConvertTo-Json -Depth 10 | Set-Content -Path $GeoPath -Encoding UTF8 -Force
}

# 6. Write Both .sha256 and .sha512 Sidecars for All *seal*.json Artifacts
$pins = @()
Get-ChildItem -Path $RepoPath -Recurse -Filter '*seal*.json' -File | Where-Object {
    $_.FullName -notmatch '\\\.git\\' -and $_.Name -ne 'seal_pin_manifest.json'
} | ForEach-Object {
    if ($_.IsReadOnly) { $_.IsReadOnly = $false }
    $h256 = (Get-FileHash -Path $_.FullName -Algorithm SHA256).Hash.ToLower()
    $h512 = (Get-FileHash -Path $_.FullName -Algorithm SHA512).Hash.ToLower()
    Set-Content -Path "$($_.FullName).sha256" -Value $h256 -NoNewline -Encoding ASCII -Force
    Set-Content -Path "$($_.FullName).sha512" -Value $h512 -NoNewline -Encoding ASCII -Force
    $pins += [PSCustomObject]@{ artifact = $_.Name; bytes = $_.Length; sha256 = $h256; sha512 = $h512; sealed_utc = $nowUtc }
}

[ordered]@{
    schema         = "ROBDOENET-DUAL-SEAL-PIN-MANIFEST-V3"
    timestamp_utc  = $nowUtc
    total_seals    = $pins.Count
    btree_root_256 = $masterRoot256
    btree_root_512 = $masterRoot512
    composite_seal = $compositeSeal
    pins           = $pins
} | ConvertTo-Json -Depth 5 | Set-Content -Path $PinOut -Encoding UTF8 -Force

Set-Content -Path "$PinOut.sha256" -Value ((Get-FileHash -Path $PinOut -Algorithm SHA256).Hash.ToLower()) -NoNewline -Encoding ASCII -Force
Set-Content -Path "$PinOut.sha512" -Value ((Get-FileHash -Path $PinOut -Algorithm SHA512).Hash.ToLower()) -NoNewline -Encoding ASCII -Force

$sha256.Dispose()
$sha512.Dispose()

Write-Host "`n==================================================================================" -ForegroundColor Cyan
Write-Host " ROBDOENET DUAL-HASH (SHA-256 + SHA-512) B-TREE ROLLUP COMPLETE" -ForegroundColor Cyan
Write-Host "==================================================================================" -ForegroundColor Cyan
Write-Host ("  Indexed Artifacts   : {0} files + {1} live chains | Order t=4 | Height={2}" -f $sorted.Count, $chainAnchors.Count, $height) -ForegroundColor White
Write-Host ("  B-Tree Root SHA-256 : {0}" -f $masterRoot256) -ForegroundColor Green
Write-Host ("  B-Tree Root SHA-512 : {0}" -f $masterRoot512) -ForegroundColor Yellow
Write-Host ("  Composite Dual Seal : {0}" -f $compositeSeal) -ForegroundColor Cyan
Write-Host ("  EIP-191 Signature   : {0}" -f $sig) -ForegroundColor Magenta
Write-Host ("  Sidecars Generated  : {0} artifacts sealed with BOTH .sha256 & .sha512" -f $pins.Count) -ForegroundColor White
Write-Host "==================================================================================`n" -ForegroundColor Cyan
'@ | Set-Content -Path ".\build_master_btree_v3.ps1" -Encoding UTF8; .\build_master_btree_v3.ps1
