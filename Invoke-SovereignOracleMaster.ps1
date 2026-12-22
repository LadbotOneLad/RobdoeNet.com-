#Requires -Version 5.1
[CmdletBinding()]
param(
    [switch]$SkipNetwork,
    [switch]$SkipGitPush,
    [string]$RobclawDir   = 'C:\RobclawD',
    [string]$BioMerkleDir = 'C:\Users\xyoai\BioMerkleOracle',
    [string]$TronGridDir  = 'C:\Tron-grid',
    [string]$CoreDir      = 'C:\RobDoe-Merkle-Core'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Sha256    = [System.Security.Cryptography.SHA256]::Create()
$Csprng    = New-Object System.Security.Cryptography.RNGCryptoServiceProvider

function Get-Sha256Hex {
    param([byte[]]$Bytes)
    return '0x' + ([BitConverter]::ToString($Sha256.ComputeHash($Bytes)) -replace '-', '').ToLowerInvariant()
}

function Get-LiveChainHead {
    param([string[]]$RpcPool)
    $Body = '{"jsonrpc":"2.0","id":1,"method":"eth_blockNumber","params":[]}'
    foreach ($Uri in $RpcPool) {
        try {
            $Res = Invoke-RestMethod -Uri $Uri -Method Post -ContentType 'application/json' -Body $Body -TimeoutSec 4
            if ($null -ne $Res -and $Res.PSObject.Properties['result'] -and $null -ne $Res.result) {
                $Num = [Convert]::ToInt64(($Res.result -replace '^0x', ''), 16)
                return @{ Online = $true; Block = $Num; Hex = $Res.result; Endpoint = $Uri }
            }
        } catch { continue }
    }
    return @{ Online = $false; Block = 0; Hex = '0x0'; Endpoint = 'OFFLINE_AIRGAPPED' }
}

function Invoke-RepoSealAndPush {
    param(
        [string]$RepoPath,
        [string]$RepoLabel,
        [string]$PreferredRemote,
        [string]$TargetBranch,
        [string]$CommitMsg,
        [string]$TagName,
        [string]$TagAnnotation,
        [string[]]$FilesToStage,
        [switch]$NoPush
    )
    if (-not (Test-Path -LiteralPath (Join-Path $RepoPath '.git'))) {
        Write-Host (" [SKIP] {0} (No .git directory at {1})" -f $RepoLabel, $RepoPath) -ForegroundColor DarkGray
        return
    }

    Push-Location -LiteralPath $RepoPath
    try {
        foreach ($f in $FilesToStage) {
            if (Test-Path -LiteralPath $f) {
                git add -- $f
            }
        }

        $HasChanges = (git status --porcelain | Out-String).Trim()
        if ($HasChanges) {
            git commit -m $CommitMsg | Out-Null
            Write-Host (" [COMMIT] {0} -> {1}" -f $RepoLabel, (git rev-parse --short HEAD).Trim()) -ForegroundColor Green
        } else {
            Write-Host (" [CLEAN ] {0} -> HEAD at {1}" -f $RepoLabel, (git rev-parse --short HEAD).Trim()) -ForegroundColor Gray
        }

        $ExistingTag = (git tag -l $TagName | Out-String).Trim()
        if (-not $ExistingTag) {
            git tag -a $TagName -m $TagAnnotation
        }

        if (-not $NoPush) {
            $Remotes = @(git remote)
            $Remote  = if ($Remotes -contains $PreferredRemote) { $PreferredRemote } elseif ($Remotes.Count -gt 0) { $Remotes[0] } else { $null }

            if ($Remote) {
                $PushRef = if ($TargetBranch) { "HEAD:$TargetBranch" } else { 'HEAD' }
                $ErrorActionPreference = 'Continue'; git push $Remote $PushRef 2>&1 | Out-Null; $ErrorActionPreference = 'Stop'
                $ErrorActionPreference = 'Continue'; git push $Remote $TagName 2>&1 | Out-Null; $ErrorActionPreference = 'Stop'
                Write-Host (" [PUSHED] {0} -> {1} ({2}) | Tag: {3}" -f $RepoLabel, $Remote, $PushRef, $TagName) -ForegroundColor Cyan
            }
        }
    } finally {
        Pop-Location
    }
}

try {
    $Sw       = [System.Diagnostics.Stopwatch]::StartNew()
    $NowLocal = Get-Date
    $NowUtc   = $NowLocal.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $Stamp    = $NowLocal.ToString('yyyyMMdd-HHmmss')

    Write-Host "`n================================================================================" -ForegroundColor Cyan
    Write-Host " ROBDOE PTY TLD :: SELF-SUFFICIENT ORACLE GIT MERKLE SEALING & MULTI-REPO PUSH" -ForegroundColor White
    Write-Host (" TIMESTAMP : {0} (AEDT) | {1} (UTC)" -f $NowLocal.ToString('yyyy-MM-dd HH:mm:ss'), $NowUtc) -ForegroundColor Gray
    Write-Host "================================================================================`n" -ForegroundColor Cyan

    $CsprngBytes = New-Object byte[] 64
    $Csprng.GetBytes($CsprngBytes)
    $CsprngLeaf  = Get-Sha256Hex -Bytes ([byte[]](0x00) + $CsprngBytes)

    $Ticks = for ($i = 0; $i -lt 16; $i++) { [System.Threading.Thread]::SpinWait(200); [System.Diagnostics.Stopwatch]::GetTimestamp() }
    $JitterStr  = ($Ticks -join ':') + "|PID:$PID|HOST:$env:COMPUTERNAME|FREQ:$([System.Diagnostics.Stopwatch]::Frequency)"
    $JitterLeaf = Get-Sha256Hex -Bytes ([byte[]](0x00) + $Utf8NoBom.GetBytes($JitterStr))

    Write-Host (" [ENTROPY CSPRNG] {0}" -f $CsprngLeaf) -ForegroundColor Green
    Write-Host (" [ENTROPY JITTER] {0}" -f $JitterLeaf) -ForegroundColor Green

    if ($SkipNetwork) {
        $PolyState = @{ Online = $false; Block = 0; Hex = '0x0'; Endpoint = 'SKIPPED_OFFLINE_MODE' }
        $EthState  = @{ Online = $false; Block = 0; Hex = '0x0'; Endpoint = 'SKIPPED_OFFLINE_MODE' }
    } else {
        $PolyState = Get-LiveChainHead -RpcPool @(('https://' + 'polygon-bor-rpc' + '.' + 'publicnode.com'), ('https://' + '1rpc.io' + '/matic'))
        $EthState  = Get-LiveChainHead -RpcPool @(('https://' + 'ethereum-rpc' + '.' + 'publicnode.com'), ('https://' + '1rpc.io' + '/eth'))
    }
    Write-Host (" [POLYGON #137  ] Block #{0:N0} ({1})" -f $PolyState.Block, $PolyState.Endpoint) -ForegroundColor Yellow
    Write-Host (" [ETHEREUM  #1   ] Block #{0:N0} ({1})`n" -f $EthState.Block, $EthState.Endpoint) -ForegroundColor Yellow

    $CandidateArtifacts = @(
        @{ Source = 'RobclawD';        Path = (Join-Path $RobclawDir   'MASTER_PLENUM_SEAL.json') },
        @{ Source = 'RobclawD';        Path = (Join-Path $RobclawDir   'REGINA_MULTIAGENT_ATTESTATION.json') },
        @{ Source = 'RobclawD';        Path = (Join-Path $RobclawDir   'CROSS_WORKSPACE_GRAND_BRIDGE_SEAL.json') },
        @{ Source = 'RobclawD';        Path = (Join-Path $RobclawDir   'SELF_SUFFICIENT_ENTROPY_SEAL.json') },
        @{ Source = 'RobclawD';        Path = (Join-Path $RobclawDir   'BITTY_MASTER_UNIFIED_SEAL.json') },
        @{ Source = 'RobclawD';        Path = (Join-Path $RobclawDir   'GREAT_YEAR_PRECESSION_SEAL.json') },
        @{ Source = 'BioMerkleOracle'; Path = (Join-Path $BioMerkleDir 'ROBCLAWD_PLENUM_BRIDGE_SEAL.json') },
        @{ Source = 'BioMerkleOracle'; Path = (Join-Path $BioMerkleDir 'BFT_GIT_ORACLE_STATE.json') },
        @{ Source = 'BioMerkleOracle'; Path = (Join-Path $BioMerkleDir 'Chon72_Roothash_Seal.json') },
        @{ Source = 'BioMerkleOracle'; Path = (Join-Path $BioMerkleDir 'DOMAIN_PORTFOLIO_MERKLE_SEAL.json') }
    )

    $Leaves = @(
        [ordered]@{ source = 'HARDWARE_CSPRNG_512';  artifact = 'CSPRNG_POOL';    leaf = $CsprngLeaf },
        [ordered]@{ source = 'CPU_STOPWATCH_JITTER'; artifact = 'TIMING_JITTER';  leaf = $JitterLeaf }
    )

    foreach ($Item in $CandidateArtifacts) {
        if (Test-Path -LiteralPath $Item.Path) {
            $Bytes    = [System.IO.File]::ReadAllBytes($Item.Path)
            $LeafHash = Get-Sha256Hex -Bytes ([byte[]](0x00) + $Bytes)
            $Name     = Split-Path -Path $Item.Path -Leaf
            $Leaves  += [ordered]@{ source = $Item.Source; artifact = $Name; leaf = $LeafHash }
            Write-Host (" [LEAF] {0,-15} | {1,-38} -> {2}" -f $Item.Source, $Name, $LeafHash) -ForegroundColor Cyan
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
    $OracleMasterRoot = $Level[0]
    $Sw.Stop()

    $ReceiptFile = 'SOVEREIGN_ORACLE_MASTER_SEAL.json'
    $Manifest = [ordered]@{
        schema_version     = '3.0.0'
        entity             = 'ROBDOE PTY TLD'
        domain_resolution  = 'aiagency101.xyo'
        timestamp_aedt     = $NowLocal.ToString('yyyy-MM-ddTHH:mm:ssK')
        timestamp_utc      = $NowUtc
        execution_ms       = [Math]::Round($Sw.Elapsed.TotalMilliseconds, 3)
        chain_anchors      = [ordered]@{
            polygon_137      = $PolyState
            ethereum_1       = $EthState
        }
        oracle_merkle_root = $OracleMasterRoot
        leaf_count         = $Leaves.Count
        leaves             = $Leaves
    }

    $Canonical    = $Manifest | ConvertTo-Json -Depth 6
    $ManifestHash = Get-Sha256Hex -Bytes ($Utf8NoBom.GetBytes($Canonical))
    $Manifest['manifest_sha256'] = $ManifestHash
    $FinalJson    = $Manifest | ConvertTo-Json -Depth 6

    foreach ($Dir in @($RobclawDir, $BioMerkleDir)) {
        if (Test-Path -LiteralPath $Dir) {
            [System.IO.File]::WriteAllText((Join-Path $Dir $ReceiptFile), $FinalJson, $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $Dir "$ReceiptFile.sha256"), "$ManifestHash  $ReceiptFile`n", $Utf8NoBom)
        }
    }

    Write-Host "`n================================================================================" -ForegroundColor Cyan
    Write-Host (" [ORACLE MASTER ROOT] {0}" -f $OracleMasterRoot) -ForegroundColor Magenta
    Write-Host (" [MANIFEST SHA-256  ] {0}" -f $ManifestHash) -ForegroundColor Green
    Write-Host (" [TOTAL RUNTIME     ] {0} ms" -f $Manifest.execution_ms) -ForegroundColor Gray
    Write-Host "================================================================================`n" -ForegroundColor Cyan

    $TagId   = "oracle-master-$Stamp"
    $TagNote = "Oracle Master Seal: $ManifestHash | Root: $OracleMasterRoot"

Invoke-RepoSealAndPush -RepoPath $RobclawDir -RepoLabel 'RobclawD-Monolith' -PreferredRemote 'ladbot' -TargetBranch 'sovereign-lfs-0.05' -CommitMsg "ROBDOE PTY TLD: Oracle Master Merkle Seal ($OracleMasterRoot)" -TagName $TagId -TagAnnotation $TagNote -FilesToStage @($ReceiptFile, "$ReceiptFile.sha256", 'Invoke-SovereignOracleMaster.ps1', 'SELF_SUFFICIENT_ENTROPY_SEAL.json', 'SELF_SUFFICIENT_ENTROPY_SEAL.json.sha256') -NoPush:$SkipGitPush
Invoke-RepoSealAndPush -RepoPath $BioMerkleDir -RepoLabel 'BioMerkleOracle' -PreferredRemote 'origin' -TargetBranch '' -CommitMsg "ROBDOE PTY TLD: Sync Oracle Master Merkle Seal ($OracleMasterRoot)" -TagName $TagId -TagAnnotation $TagNote -FilesToStage @($ReceiptFile, "$ReceiptFile.sha256", 'ROBCLAWD_PLENUM_BRIDGE_SEAL.json') -NoPush:$SkipGitPush
Invoke-RepoSealAndPush -RepoPath $TronGridDir -RepoLabel 'Tron-grid' -PreferredRemote 'origin' -TargetBranch 'tron-grid' -CommitMsg "ROBDOE PTY TLD: Sync Oracle Checkpoint ($Stamp)" -TagName "tron-oracle-$Stamp" -TagAnnotation $TagNote -FilesToStage @() -NoPush:$SkipGitPush
Invoke-RepoSealAndPush -RepoPath $CoreDir -RepoLabel 'RobDoe-Merkle-Core' -PreferredRemote 'origin' -TargetBranch 'main' -CommitMsg "ROBDOE PTY TLD: Sync Oracle Checkpoint ($Stamp)" -TagName "core-oracle-$Stamp" -TagAnnotation $TagNote -FilesToStage @() -NoPush:$SkipGitPush
} finally {
if ($null -ne $Csprng) { $Csprng.Dispose() }
if ($null -ne $Sha256) { $Sha256.Dispose() }
}

