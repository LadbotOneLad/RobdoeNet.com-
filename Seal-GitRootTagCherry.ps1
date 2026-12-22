#Requires -Version 5.1
param(
    [string]$RepoPath     = "C:\Users\xyoai\BioMerkleOracle",
    [string]$E14SealPath  = "$env:USERPROFILE\OneDrive\Documents\RobDoe\Oracle\E14_MerkleDagBTree_Seal.json",
    [string]$TagPrefix    = "e14-root-seal",
    [string]$CherryBranch = ""
)

$ErrorActionPreference = "Stop"

function Get-FileSha256([string]$LiteralPath) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs  = [System.IO.File]::Open($LiteralPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try { return ([BitConverter]::ToString($sha.ComputeHash($fs)) -replace '-', '').ToLower() }
    finally { $fs.Dispose(); $sha.Dispose() }
}

if (-not (Test-Path -LiteralPath $E14SealPath)) { throw "E14 seal file not found at: $E14SealPath" }

$e14Obj       = Get-Content -LiteralPath $E14SealPath -Raw | ConvertFrom-Json
$grandRoot    = $e14Obj.GrandUnifiedRoot
$bTreeRoot    = $e14Obj.BTreeRootHash
$dagTip       = $e14Obj.MerkleDagTip
$sealFileHash = Get-FileSha256 -LiteralPath $E14SealPath
$stamp        = Get-Date -Format "yyyyMMdd-HHmmss"

$repoSealJson = Join-Path $RepoPath "E14_GRAND_ROOT_SEAL.json"
$repoSealSha  = "$repoSealJson.sha256"

[PSCustomObject]@{
    AnchorType       = "GIT_ROOT_SEAL_CHERRY_ANCHOR"
    Timestamp        = (Get-Date).ToString("o")
    GrandUnifiedRoot = $grandRoot
    BTreeRootHash    = $bTreeRoot
    MerkleDagTip     = $dagTip
    SourceSealSha256 = $sealFileHash
} | ConvertTo-Json -Depth 6 | Out-File -FilePath $repoSealJson -Encoding UTF8

$anchorSha = Get-FileSha256 -LiteralPath $repoSealJson
"$anchorSha  E14_GRAND_ROOT_SEAL.json" | Out-File -FilePath $repoSealSha -Encoding ASCII

Push-Location $RepoPath
try {
    $origBranch = (git rev-parse --abbrev-ref HEAD).Trim()
    git add "E14_GRAND_ROOT_SEAL.json" "E14_GRAND_ROOT_SEAL.json.sha256"
    git commit -m "seal(e14-root): $grandRoot | sha256:$anchorSha" | Out-Null

    $commitHash = (git rev-parse HEAD).Trim()
    $tagName    = "$TagPrefix-$stamp-$($grandRoot.Substring(0, 12))"
    git tag -a $tagName -m "E14 Grand Unified Root: $grandRoot`nBTree Root: $bTreeRoot`nMerkle DAG Tip: $dagTip`nCommit: $commitHash"

    Write-Host "GIT ROOT SEAL & TAG ANCHORED | BRANCH: $origBranch | COMMIT: $commitHash | TAG: $tagName" -ForegroundColor Green
    Write-Host "GRAND ROOT HASH: $grandRoot" -ForegroundColor Magenta

    if (-not [string]::IsNullOrWhiteSpace($CherryBranch) -and $CherryBranch -ne $origBranch) {
        git checkout $CherryBranch | Out-Null
        git cherry-pick $commitHash | Out-Null
        $cherryCommit = (git rev-parse HEAD).Trim()
        git checkout $origBranch | Out-Null
        Write-Host "CHERRY-PICKED: $commitHash -> $CherryBranch ($cherryCommit)" -ForegroundColor Cyan
    }
} finally {
    Pop-Location
}
