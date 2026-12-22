#Requires -Version 5.1
param(
    [string[]]$Workspaces = @(
        "C:\RobclawD",
        "C:\RobDoe-Merkle-Core",
        "C:\Users\xyoai\BioMerkleOracle",
        "C:\bitcoin-erc721"
    ),
    [string]$RepoPath    = "C:\Users\xyoai\BioMerkleOracle",
    [string]$E14SealPath = "$env:USERPROFILE\OneDrive\Documents\RobDoe\Oracle\E14_MerkleDagBTree_Seal.json",
    [int]$BTreeOrder     = 4
)

$ErrorActionPreference = "Stop"

function Get-TextSha256([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))) -replace '-', '').ToLower() }
    finally { $sha.Dispose() }
}

function Get-FileSha256([string]$LiteralPath) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs  = [System.IO.File]::Open($LiteralPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try { return ([BitConverter]::ToString($sha.ComputeHash($fs)) -replace '-', '').ToLower() }
    finally { $fs.Dispose(); $sha.Dispose() }
}

function Build-BTree([array]$SortedItems, [int]$Order = 4) {
    if (-not $SortedItems -or $SortedItems.Count -eq 0) { return $null }
    if ($SortedItems.Count -le ($Order - 1)) {
        $sig = ($SortedItems | ForEach-Object { "$($_.Key):$($_.Hash)" }) -join "|"
        return [PSCustomObject]@{ NodeHash = (Get-TextSha256 "LEAF::$sig"); IsLeaf = $true; Keys = @($SortedItems); Children = @() }
    }
    $step = [math]::Ceiling($SortedItems.Count / $Order); $pivots = @(); $children = @(); $idx = 0
    while ($idx -lt $SortedItems.Count) {
        $end = [math]::Min($idx + $step - 1, $SortedItems.Count)
        $slice = $SortedItems[$idx..($end - 1)]
        if ($slice.Count -gt 0) { $children += (Build-BTree $slice $Order) }
        if ($end -lt $SortedItems.Count) { $pivots += $SortedItems[$end] }
        $idx = $end + 1
    }
    $pSig = ($pivots | ForEach-Object { "$($_.Key):$($_.Hash)" }) -join "|"
    $cSig = ($children | ForEach-Object { $_.NodeHash }) -join "|"
    return [PSCustomObject]@{ NodeHash = (Get-TextSha256 "NODE::$pSig::$cSig"); IsLeaf = $false; Keys = @($pivots); Children = @($children) }
}

# 1. Read EVM & E14 Roots
$c31334 = Get-Content -LiteralPath "C:\bitcoin-erc721\deployment_chain_31334.json" -Raw | ConvertFrom-Json
$c31337 = Get-Content -LiteralPath "C:\bitcoin-erc721\deployment_chain_31337.json" -Raw | ConvertFrom-Json
$e14    = if (Test-Path -LiteralPath $E14SealPath) { Get-Content -LiteralPath $E14SealPath -Raw | ConvertFrom-Json } else { $null }

# 2. Build 4-Workspace Merkle-DAG & B-Tree
$dagNodes = [ordered]@{}
$allItems = @()
$prevTip  = "0" * 64

foreach ($ws in $Workspaces) {
    if (-not (Test-Path -LiteralPath $ws)) { continue }
    $wsTag = Split-Path $ws -Leaf
    $files = Get-ChildItem -LiteralPath $ws -Recurse -File | Where-Object {
        $_.FullName -notmatch '\\\.git\\' -and $_.Name -notlike "QUAD_WORKSPACE_EVM_E14_SEAL*"
    } | Sort-Object FullName

    foreach ($f in $files) {
        $rel      = $f.FullName.Substring($ws.Length).TrimStart('\') -replace '\\', '/'
        $key      = "$wsTag/$rel"
        $fileHash = Get-FileSha256 -LiteralPath $f.FullName
        $parents  = @($prevTip)
        if ($key -match '\.(sig|sha256)$') {
            $baseKey = $key -replace '\.(sig|sha256)$', ''
            if ($dagNodes.Contains($baseKey)) { $parents += $dagNodes[$baseKey].DagNodeId }
        }
        $dagId = Get-TextSha256 "$key::$fileHash::$($parents -join ',')"
        $obj   = [PSCustomObject]@{ Key = $key; Workspace = $wsTag; SizeBytes = $f.Length; Hash = $fileHash; Parents = $parents; DagNodeId = $dagId }
        $dagNodes[$key] = $obj
        $allItems += $obj
        $prevTip = $dagId
    }
}

$sortedItems = $allItems | Sort-Object Key
$bTreeRoot   = Build-BTree -SortedItems $sortedItems -Order $BTreeOrder
$e14RootStr  = if ($e14) { $e14.GrandUnifiedRoot } else { "NONE" }
$supremeRoot = Get-TextSha256 "QUAD_EVM_E14::$($bTreeRoot.NodeHash)::$prevTip::$($c31334.master_root)::$($c31334.global_root)::$e14RootStr"

$outJson = Join-Path $RepoPath "QUAD_WORKSPACE_EVM_E14_SEAL.json"
$outSha  = "$outJson.sha256"

[PSCustomObject]@{
    Engine               = "QUAD-WORKSPACE-EVM-E14-DAG-BTREE"
    Timestamp            = (Get-Date).ToString("o")
    Workspaces           = $Workspaces
    TotalIndexedFiles    = $sortedItems.Count
    EvmMasterRoot        = $c31334.master_root
    Evm31334GlobalRoot   = $c31334.global_root
    Evm31334Archive      = $c31334.contracts.SovereignFullArchive
    Evm31337Archive      = $c31337.contracts.SovereignFullArchive
    E14GrandUnifiedRoot  = $e14RootStr
    BTreeRootHash        = $bTreeRoot.NodeHash
    MerkleDagTip         = $prevTip
    SupremeUnifiedRoot   = $supremeRoot
    BTreeIndex           = $bTreeRoot
} | ConvertTo-Json -Depth 16 | Out-File -FilePath $outJson -Encoding UTF8

$sealSha = Get-FileSha256 -LiteralPath $outJson
"$sealSha  QUAD_WORKSPACE_EVM_E14_SEAL.json" | Out-File -FilePath $outSha -Encoding ASCII

# 3. Commit & Tag in BioMerkleOracle
Push-Location $RepoPath
try {
    git add "QUAD_WORKSPACE_EVM_E14_SEAL.json" "QUAD_WORKSPACE_EVM_E14_SEAL.json.sha256"
    git commit -m "seal(quad-evm-e14): $supremeRoot | files:$($sortedItems.Count)" | Out-Null
    $commitHash = (git rev-parse HEAD).Trim()
    $tagName    = "quad-evm-e14-$(Get-Date -Format 'yyyyMMdd-HHmmss')-$($supremeRoot.Substring(0, 12))"
    git tag -a $tagName -m "Supreme Unified Root: $supremeRoot`nEVM Master Root: $($c31334.master_root)`nE14 Root: $e14RootStr`nCommit: $commitHash"

    Write-Host "================================================================================" -ForegroundColor DarkCyan
    Write-Host "  QUAD-WORKSPACE + EVM (31334/31337) + E14 SEAL COMPLETE" -ForegroundColor Cyan
    Write-Host "  TOTAL INDEXED FILES  : $($sortedItems.Count)" -ForegroundColor Green
    Write-Host "  SUPREME UNIFIED ROOT : $supremeRoot" -ForegroundColor Magenta
    Write-Host "  GIT COMMIT           : $commitHash" -ForegroundColor Yellow
    Write-Host "  ANNOTATED TAG        : $tagName" -ForegroundColor Green
    Write-Host "================================================================================" -ForegroundColor DarkCyan
} finally {
    Pop-Location
}
