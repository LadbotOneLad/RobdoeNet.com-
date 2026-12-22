#Requires -Version 5.1
<#
.SYNOPSIS
    ROBDOE PTY TLD :: SELF-SUFFICIENT HARDWARE & LOCAL ENTROPY SEALING ENGINE
.DESCRIPTION
    Generates cryptographic entropy locally using Windows CSPRNG (RNGCryptoServiceProvider),
    high-resolution Stopwatch CPU ticks, process memory metrics, and local workspace state
    with zero external network dependencies. Computes an RFC-6962 domain-separated SHA-256
    Merkle Root and writes an immutable JSON + SHA-256 seal receipt.
#>
[CmdletBinding()]
param(
    [switch]$PushToGit,
    [string]$WorkspaceDir = 'C:\RobclawD',
    [string]$GitRemote    = 'ladbot',
    [string]$GitBranch    = 'sovereign-lfs-0.05'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Sha256    = [System.Security.Cryptography.SHA256]::Create()
$Csprng    = New-Object System.Security.Cryptography.RNGCryptoServiceProvider

function Get-Sha256Hex {
    param([byte[]]$Bytes)
    return '0x' + ([BitConverter]::ToString($Sha256.ComputeHash($Bytes)) -replace '-', '').ToLowerInvariant()
}

try {
    if (-not (Test-Path -LiteralPath $WorkspaceDir)) {
        throw "Workspace directory not found: $WorkspaceDir"
    }
    Set-Location -LiteralPath $WorkspaceDir

    $Sw       = [System.Diagnostics.Stopwatch]::StartNew()
    $NowLocal = Get-Date
    $NowUtc   = $NowLocal.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')

    Write-Host "`n==============================================================================" -ForegroundColor Cyan
    Write-Host " ROBDOE PTY TLD :: SELF-SUFFICIENT HARDWARE & LOCAL ENTROPY SEAL (OFFLINE)" -ForegroundColor White
    Write-Host (" TIMESTAMP : {0} (AEDT) | {1} (UTC)" -f $NowLocal.ToString('yyyy-MM-dd HH:mm:ss'), $NowUtc) -ForegroundColor Gray
    Write-Host "==============================================================================`n" -ForegroundColor Cyan

    # 1. Harvest 512-bit Hardware CSPRNG Entropy Pool
    $RawEntropyBytes = New-Object byte[] 64
    $Csprng.GetBytes($RawEntropyBytes)
    $CsprngPoolHex   = Get-Sha256Hex -Bytes ([byte[]](0x00) + $RawEntropyBytes)

    # 2. Harvest High-Resolution CPU Stopwatch & System Timing Jitter
    $TickSamples = @()
    for ($i = 0; $i -lt 16; $i++) {
        [System.Threading.Thread]::SpinWait(250)
        $TickSamples += [System.Diagnostics.Stopwatch]::GetTimestamp()
    }
    $JitterPayload = ($TickSamples -join ':') + "|PID:$PID|WS:$((Get-Process -Id $PID).WorkingSet64)|FREQ:$([System.Diagnostics.Stopwatch]::Frequency)"
    $SystemJitterHex = Get-Sha256Hex -Bytes ([byte[]](0x00) + $Utf8NoBom.GetBytes($JitterPayload))

    # 3. Compute Shannon Entropy of the 64-Byte CSPRNG Sample (Max = 8.0000 bits/byte)
    $FreqMap = @{}
    foreach ($b in $RawEntropyBytes) {
        if ($FreqMap.ContainsKey($b)) { $FreqMap[$b]++ } else { $FreqMap[$b] = 1 }
    }
    $ShannonBits = 0.0
    foreach ($count in $FreqMap.Values) {
        $p = $count / 64.0
        $ShannonBits -= $p * ([Math]::Log($p) / [Math]::Log(2.0))
    }
    $ShannonBits = [Math]::Round($ShannonBits, 6)

    Write-Host (" [CSPRNG 512-BIT ] {0}" -f $CsprngPoolHex) -ForegroundColor Green
    Write-Host (" [CPU JITTER POOL] {0}" -f $SystemJitterHex) -ForegroundColor Cyan
    Write-Host (" [SHANNON DENSITY] {0:N6} bits/byte (64-byte sample)" -f $ShannonBits) -ForegroundColor Yellow

    # 4. Anchor Local Workspace Seals into RFC-6962 Entropy Merkle Tree
    $LocalAnchors = @(
        'CROSS_WORKSPACE_GRAND_BRIDGE_SEAL.json',
        'BITTY_MASTER_UNIFIED_SEAL.json',
        'CONSOLIDATED_SESSION_MERKLE_SEAL.json',
        'GREAT_YEAR_PRECESSION_SEAL.json'
    )

    $Leaves = @(
        [ordered]@{ source = 'HARDWARE_CSPRNG_512';   leaf = $CsprngPoolHex },
        [ordered]@{ source = 'CPU_STOPWATCH_JITTER';  leaf = $SystemJitterHex }
    )

    foreach ($File in $LocalAnchors) {
        $FullPath = Join-Path $WorkspaceDir $File
        if (Test-Path -LiteralPath $FullPath) {
            $FileBytes = [System.IO.File]::ReadAllBytes($FullPath)
            $LeafHash  = Get-Sha256Hex -Bytes ([byte[]](0x00) + $FileBytes)
            $Leaves   += [ordered]@{ source = $File; leaf = $LeafHash }
        }
    }

    $Level = @($Leaves | ForEach-Object { $_.leaf })
    while ($Level.Count -gt 1) {
        $Next = @()
        for ($i = 0; $i -lt $Level.Count; $i += 2) {
            $L = $Utf8NoBom.GetBytes($Level[$i])
            $R = if (($i + 1) -lt $Level.Count) { $Utf8NoBom.GetBytes($Level[$i + 1]) } else { $L }
            $Next += Get-Sha256Hex -Bytes ([byte[]](0x01) + $L + $R)
        }
        $Level = $Next
    }
    $EntropyMerkleRoot = $Level[0]
    $Sw.Stop()

    # 5. Write Self-Sufficient Entropy Seal JSON + SHA-256
    $OutFile = 'SELF_SUFFICIENT_ENTROPY_SEAL.json'
    $Manifest = [ordered]@{
        schema_version      = '1.0.0'
        mode                = 'OFFLINE_SELF_SUFFICIENT_CSPRNG'
        entity              = 'ROBDOE PTY TLD'
        timestamp_aedt      = $NowLocal.ToString('yyyy-MM-ddTHH:mm:ssK')
        timestamp_utc       = $NowUtc
        execution_ms        = [Math]::Round($Sw.Elapsed.TotalMilliseconds, 3)
        entropy_metrics     = [ordered]@{
            csprng_bits         = 512
            shannon_bits_per_B  = $ShannonBits
            stopwatch_freq_hz   = [System.Diagnostics.Stopwatch]::Frequency
            csprng_leaf         = $CsprngPoolHex
            jitter_leaf         = $SystemJitterHex
        }
        merkle_tree         = [ordered]@{
            algorithm           = 'SHA-256-RFC6962-DOMAIN-SEPARATED'
            leaf_count          = $Leaves.Count
            root                = $EntropyMerkleRoot
            leaves              = $Leaves
        }
    }

    $CanonicalJson = $Manifest | ConvertTo-Json -Depth 5
    $ManifestHash  = Get-Sha256Hex -Bytes ($Utf8NoBom.GetBytes($CanonicalJson))
    $Manifest['manifest_sha256'] = $ManifestHash

    $FinalJson = $Manifest | ConvertTo-Json -Depth 5
    [System.IO.File]::WriteAllText((Join-Path $WorkspaceDir $OutFile), $FinalJson, $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $WorkspaceDir "$OutFile.sha256"), "$ManifestHash  $OutFile`n", $Utf8NoBom)

    Write-Host "`n==============================================================================" -ForegroundColor Cyan
    Write-Host (" [ENTROPY MERKLE ROOT] {0}" -f $EntropyMerkleRoot) -ForegroundColor Magenta
    Write-Host (" [MANIFEST SHA-256    ] {0}" -f $ManifestHash) -ForegroundColor Green
    Write-Host (" [EXECUTION LATENCY   ] {0} ms (100% Air-Gapped Local)" -f $Manifest.execution_ms) -ForegroundColor Gray
    Write-Host "==============================================================================`n" -ForegroundColor Cyan

    if ($PushToGit) {
        $TagName = "self-entropy-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        git add $OutFile "$OutFile.sha256" Invoke-SelfSufficientEntropySeal.ps1
        if (git status --porcelain) {
            git commit -m "ROBDOE PTY TLD: Self-Sufficient CSPRNG Entropy Seal ($EntropyMerkleRoot)"
            git tag -a $TagName -m "Self-Sufficient Entropy Seal: $ManifestHash"
            git push $GitRemote $GitBranch
            git push $GitRemote $TagName
            Write-Host "[GIT PUSHED] $GitRemote/$GitBranch -> Tag: $TagName" -ForegroundColor Green
        }
    }
} finally {
    if ($null -ne $Csprng) { $Csprng.Dispose() }
    if ($null -ne $Sha256) { $Sha256.Dispose() }
}
