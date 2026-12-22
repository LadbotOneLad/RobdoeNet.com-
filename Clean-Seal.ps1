#Requires -Version 5.1
$ErrorActionPreference = "Stop"

function Sha256Text([string]$t) {
    $h = [Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($t))) -replace '-','').ToLower() }
    finally { $h.Dispose() }
}

function Sha256File([string]$p) {
    $h = [Security.Cryptography.SHA256]::Create()
    $f = [IO.File]::Open($p, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try { ([BitConverter]::ToString($h.ComputeHash($f)) -replace '-','').ToLower() }
    finally { $f.Dispose(); $h.Dispose() }
}

$roots = @("C:\RobclawD", "C:\RobDoe-Merkle-Core", "C:\Users\xyoai\BioMerkleOracle", "C:\bitcoin-erc721")
$repo  = "C:\Users\xyoai\BioMerkleOracle"
$e14   = "$env:USERPROFILE\OneDrive\Documents\RobDoe\Oracle\E14_MerkleDagBTree_Seal.json"

$c31334 = Get-Content -LiteralPath "C:\bitcoin-erc721\deployment_chain_31334.json" -Raw | ConvertFrom-Json
$e14Obj = if (Test-Path -LiteralPath $e14) { Get-Content -LiteralPath $e14 -Raw | ConvertFrom-Json } else { $null }

$leaves = foreach ($dir in $roots) {
    if (Test-Path -LiteralPath $dir) {
        $tag = Split-Path $dir -Leaf
        Get-ChildItem -LiteralPath $dir -Recurse -File | Where-Object {
            $_.FullName -notmatch '\\\.git\\' -and $_.Name -notlike "SUPREME_CLEAN_SEAL*"
        } | Sort-Object FullName | ForEach-Object {
            $rel = $_.FullName.Substring($dir.Length).TrimStart('\') -replace '\\','/'
            "$tag/$rel`:$(Sha256File $_.FullName)"
        }
    }
}

$merkleRoot  = Sha256Text ($leaves -join "`n")
$e14Root     = if ($e14Obj) { $e14Obj.GrandUnifiedRoot } else { "NONE" }
$supremeRoot = Sha256Text "$merkleRoot|$($c31334.master_root)|$($c31334.global_root)|$e14Root"

$outJson = Join-Path $repo "SUPREME_CLEAN_SEAL.json"
[PSCustomObject]@{
    Timestamp        = (Get-Date).ToString("o")
    FileCount        = $leaves.Count
    WorkspaceRoot    = $merkleRoot
    EvmMasterRoot    = $c31334.master_root
    EvmGlobalRoot    = $c31334.global_root
    E14Root          = $e14Root
    SupremeCleanRoot = $supremeRoot
} | ConvertTo-Json | Out-File -FilePath $outJson -Encoding UTF8

$sidecar = Sha256File $outJson
"$sidecar  SUPREME_CLEAN_SEAL.json" | Out-File -FilePath "$outJson.sha256" -Encoding ASCII

Push-Location $repo
try {
    git add "SUPREME_CLEAN_SEAL.json" "SUPREME_CLEAN_SEAL.json.sha256"
    git commit -m "seal(clean): $supremeRoot" | Out-Null
    $commit = (git rev-parse --short HEAD).Trim()
    $tag    = "clean-seal-$(Get-Date -Format 'yyyyMMdd-HHmmss')-$($supremeRoot.Substring(0,8))"
    git tag -a $tag -m "SupremeCleanRoot: $supremeRoot"
    Write-Host "CLEAN SEAL LOCKED | Files: $($leaves.Count) | Commit: $commit | Tag: $tag" -ForegroundColor Green
    Write-Host "ROOT: $supremeRoot" -ForegroundColor Cyan
} finally {
    Pop-Location
}
