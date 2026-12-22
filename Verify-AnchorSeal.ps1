[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$TargetPath,

    [string]$SealPath = "C:\RobclawD\ROBDOENET_ANCHOR_SEAL.json"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $TargetPath -PathType Leaf)) {
    throw "Target file not found: $TargetPath"
}

if (-not (Test-Path -LiteralPath $SealPath -PathType Leaf)) {
    throw "Seal JSON not found: $SealPath"
}

$seal = Get-Content -LiteralPath $SealPath -Raw | ConvertFrom-Json
$hexPattern = '^[0-9a-f]{64}$'
$plenumSeal = [string]$seal.plenum_seal_sha256
$bioSeal    = [string]$seal.biomerkle_seal_sha256

if ($plenumSeal -notmatch $hexPattern) {
    throw "Invalid plenum_seal_sha256 format in $SealPath"
}

$actualHash  = (Get-FileHash -LiteralPath $TargetPath -Algorithm SHA256).Hash.ToLowerInvariant()
$plenumMatch = ($actualHash -eq $plenumSeal.ToLowerInvariant())
$bioMatch    = if ([string]::IsNullOrWhiteSpace($bioSeal)) { $null } else { ($actualHash -eq $bioSeal.ToLowerInvariant()) }

[PSCustomObject]@{
    TargetFile     = (Resolve-Path -LiteralPath $TargetPath).Path
    SealFile       = (Resolve-Path -LiteralPath $SealPath).Path
    ActualSHA256   = $actualHash
    PlenumSHA256   = $plenumSeal.ToLowerInvariant()
    PlenumMatch    = $plenumMatch
    BioMerkleMatch = $bioMatch
    AnchorSig      = $seal.robdoenet_anchor_sig
} | Format-List

if (-not $plenumMatch) {
    Write-Warning "HASH MISMATCH: Target file does not match plenum_seal_sha256."
    exit 1
}

if ($bioMatch -eq $false) {
    Write-Warning "HASH MISMATCH: Target file does not match biomerkle_seal_sha256."
    exit 2
}

Write-Host "[OK] Target file matches ROBDOENET_ANCHOR_SEAL.json." -ForegroundColor Green
exit 0
