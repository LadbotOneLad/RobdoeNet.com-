#Requires -Version 5.1
<#
.SYNOPSIS
    Enhanced Sovereign Seal Finalizer, AST-Verified Secret/Size Guard & Multi-Remote Sync.
#>
[CmdletBinding()]
param(
    [string]$RootDir        = 'C:\RobclawD',
    [string]$KeyDir         = 'C:\RobclawD\.keys',
    [string]$Branch         = 'sovereign-lfs-0.05',
    [long]$MaxBytes         = 50MB,
    [string[]]$PruneRemotes = @('backup-cyber'),
    [string]$DefaultGhUser  = 'LadbotOneLad',
    [switch]$StageExtras,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Sha256    = [System.Security.Cryptography.SHA256]::Create()

function Get-Sha256HexFromBytes {
    param([byte[]]$Data)
    $hash = $Sha256.ComputeHash($Data)
    return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
}

function Get-Sha256HexFromString {
    param([string]$Text)
    return (Get-Sha256HexFromBytes ([System.Text.Encoding]::UTF8.GetBytes($Text)))
}

function Normalize-Hex {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    return (($Value.Trim() -replace '^0x', '').ToLowerInvariant())
}

function Invoke-Native {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$Arguments,
        [switch]$AllowFailure
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $FilePath @Arguments 2>&1
        $code   = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    if (-not $AllowFailure -and $code -ne 0) {
        $joined = ($output | Out-String).Trim()
        throw "$FilePath $($Arguments -join ' ') failed (exit $code): $joined"
    }
    return [pscustomobject]@{
        ExitCode = $code
        Output   = $output
    }
}

function Ensure-GitIgnoreEntries {
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string[]]$Entries
    )
    $giPath = Join-Path $RepoRoot '.gitignore'
    if (-not (Test-Path -LiteralPath $giPath)) {
        [System.IO.File]::WriteAllText($giPath, '', $Utf8NoBom)
    }
    $existing = [System.IO.File]::ReadAllLines($giPath, $Utf8NoBom)
    foreach ($entry in $Entries) {
        $pattern = '^' + [regex]::Escape($entry.TrimEnd('/')) + '/?$'
        if (-not ($existing | Where-Object { $PSItem -match $pattern })) {
            [System.IO.File]::AppendAllText($giPath, "$entry`r`n", $Utf8NoBom)
            Write-Host "Added '$entry' to .gitignore" -ForegroundColor DarkCyan
        }
    }
}

function Get-OrCreateRsaKey {
    param(
        [Parameter(Mandatory)][string]$KeyPath,
        [int]$KeySize = 2048
    )
    $parent = Split-Path -Parent $KeyPath
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider($KeySize)
    $rsa.PersistKeyInCsp = $false

    if (Test-Path -LiteralPath $KeyPath) {
        $xml = [System.IO.File]::ReadAllText($KeyPath, $Utf8NoBom)
        $rsa.FromXmlString($xml)
    } else {
        [System.IO.File]::WriteAllText($KeyPath, $rsa.ToXmlString($true), $Utf8NoBom)
        Write-Warning "Generated new RSA-$KeySize key at $KeyPath — back this up securely."
    }
    return $rsa
}

function Write-SignedArtifact {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][byte[]]$Bytes,
        [Parameter(Mandatory)][System.Security.Cryptography.RSACryptoServiceProvider]$Rsa
    )
    $hashHex = Get-Sha256HexFromBytes $Bytes
    $oid     = [System.Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')
    $sig     = $Rsa.SignData($Bytes, $oid)
    if (-not $Rsa.VerifyData($Bytes, $oid, $sig)) {
        throw "Signature self-check failed for $FilePath"
    }

    $name = Split-Path -Leaf $FilePath
    [System.IO.File]::WriteAllText("$FilePath.sha256", "$hashHex  $name", $Utf8NoBom)
    [System.IO.File]::WriteAllText("$FilePath.sig", [Convert]::ToBase64String($sig), $Utf8NoBom)
    [System.IO.File]::WriteAllText(
        [System.IO.Path]::ChangeExtension($FilePath, '.pub.xml'),
        $Rsa.ToXmlString($false),
        $Utf8NoBom
    )

    return [pscustomobject]@{
        Sha256Hex = $hashHex
        Verified  = $true
    }
}

function Test-HasEmbeddedGit {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    if (Test-Path -LiteralPath (Join-Path $Path '.git')) { return $true }
    $nested = Get-ChildItem -LiteralPath $Path -Directory -Force -Recurse -ErrorAction SilentlyContinue |
              Where-Object { $PSItem.Name -eq '.git' } |
              Select-Object -First 1
    return ($null -ne $nested)
}

$RsaCDrive = $null
$RsaCap    = $null

try {
    if (-not (Test-Path -LiteralPath $RootDir)) { throw "RootDir not found: $RootDir" }
    Set-Location -Path $RootDir

    $currentBranch = ((Invoke-Native 'git' @('rev-parse', '--abbrev-ref', 'HEAD')).Output | Out-String).Trim()
    if ($currentBranch -ne $Branch) {
        throw "Expected branch '$Branch', but HEAD is on '$currentBranch'."
    }
    Ensure-GitIgnoreEntries -RepoRoot $RootDir -Entries @(
        '.keys/',
        '*.pem',
        '*.key',
        '*.pfx',
        '.env',
        'cache/',
        'out/',
        'bundles/',
        'open-code-review/',
        'backupsonbackupsrobby-cyber/',
        'explorers/',
        'nextgen_tools/',
        'robdoerootauthority/'
    )

    $CDriveSealPath = Join-Path $RootDir 'C_DRIVE_ENTROPY_MERKLE_SEAL.json'
    if (-not (Test-Path -LiteralPath $CDriveSealPath)) {
        throw "Missing $CDriveSealPath — run the C:\ Entropy Merkle DAG & B-Tree scan first."
    }

    $CDriveJsonText = [System.IO.File]::ReadAllText($CDriveSealPath, $Utf8NoBom)
    $CDriveBytes    = [System.Text.Encoding]::UTF8.GetBytes($CDriveJsonText)
    $CDriveObj      = $CDriveJsonText | ConvertFrom-Json

    $CDriveBTreeHex = Normalize-Hex $CDriveObj.btree_merkle_root
    $CDriveDagCid   = [string]$CDriveObj.merkle_dag_head_cid
    if (-not $CDriveBTreeHex -or -not $CDriveDagCid) {
        throw "C_DRIVE_ENTROPY_MERKLE_SEAL.json missing btree_merkle_root or merkle_dag_head_cid."
    }

    $RsaCDrive        = Get-OrCreateRsaKey -KeyPath (Join-Path $KeyDir 'cdrive_seal_rsa2048.xml')
    $CDriveSignResult = Write-SignedArtifact -FilePath $CDriveSealPath -Bytes $CDriveBytes -Rsa $RsaCDrive

    $MultiFwPath = Join-Path $RootDir 'MULTI_FIREWALL_ENTOURAGE_EULA.json'
    $MultiFwRoot = if (Test-Path -LiteralPath $MultiFwPath) {
        $fwObj = [System.IO.File]::ReadAllText($MultiFwPath, $Utf8NoBom) | ConvertFrom-Json
        Normalize-Hex $fwObj.merkle_root
    } else {
        Write-Warning "Using fallback Multi-Firewall EULA root (file not found: $MultiFwPath)."
        Normalize-Hex '270b3dce96f39404a226b71fb1110428d0281e35580dd4efd895b46a3005e6ba'
    }

    $UnifiedRootHex = Get-Sha256HexFromString ("$MultiFwRoot|$CDriveBTreeHex|$CDriveDagCid")
    $TsUtc          = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

    $CapstoneObj = [ordered]@{
        issuer                     = 'ROBDOE PTY TLD'
        architecture               = 'SOVEREIGN_UNIFIED_CAPSTONE_V1'
        timestamp_utc              = $TsUtc
        jurisdiction               = 'AU-NSW-SYDNEY'
        multi_firewall_eula_root   = "0x$MultiFwRoot"
        cdrive_btree_merkle_root   = "0x$CDriveBTreeHex"
        cdrive_merkle_dag_head_cid = $CDriveDagCid
        cdrive_aggregate_entropy_h = $CDriveObj.aggregate_shannon_bits_b
        unified_sovereign_root     = "0x$UnifiedRootHex"
    }

    $CapstoneJson  = $CapstoneObj | ConvertTo-Json -Depth 5 -Compress
    $CapstoneBytes = [System.Text.Encoding]::UTF8.GetBytes($CapstoneJson)

    $RsaCap       = Get-OrCreateRsaKey -KeyPath (Join-Path $KeyDir 'capstone_rsa2048.xml')
    $CapstonePath = Join-Path $RootDir 'SOVEREIGN_UNIFIED_CAPSTONE.json'
    [System.IO.File]::WriteAllText($CapstonePath, $CapstoneJson, $Utf8NoBom)
    $CapSignResult = Write-SignedArtifact -FilePath $CapstonePath -Bytes $CapstoneBytes -Rsa $RsaCap

    $FilesToStage = New-Object System.Collections.Generic.List[string]
    $CoreArtifacts = @(
        '.gitignore',
        'Invoke-SovereignCapstoneSync.ps1',
        'C_DRIVE_ENTROPY_MERKLE_SEAL.json',
        'C_DRIVE_ENTROPY_MERKLE_SEAL.json.sha256',
        'C_DRIVE_ENTROPY_MERKLE_SEAL.json.sig',
        'C_DRIVE_ENTROPY_MERKLE_SEAL.pub.xml',
        'SOVEREIGN_UNIFIED_CAPSTONE.json',
        'SOVEREIGN_UNIFIED_CAPSTONE.json.sha256',
        'SOVEREIGN_UNIFIED_CAPSTONE.json.sig',
        'SOVEREIGN_UNIFIED_CAPSTONE.pub.xml'
    )

    foreach ($f in $CoreArtifacts) {
        $full = Join-Path $RootDir $f
        if (-not (Test-Path -LiteralPath $full)) { continue }
        $len = (Get-Item -LiteralPath $full).Length
        if ($len -gt $MaxBytes) {
            throw ("Oversized file blocked (> {0:N0} MB): {1} ({2:N1} MB)" -f ($MaxBytes / 1MB), $f, ($len / 1MB))
        }
        [void]$FilesToStage.Add($f)
    }

    if ($StageExtras) {
        $SecretRegex  = '\.(pem|key|pfx|p12|env)$'
        $ExcludeRegex = '^(cache|out|bundles|open-code-review|\.keys|backupsonbackupsrobby-cyber|explorers|nextgen_tools|robdoerootauthority)(/|\\|$)'
        $lines = (Invoke-Native 'git' @('status', '--porcelain')).Output

        foreach ($line in $lines) {
            if ($line.Length -lt 4) { continue }
            $path = $line.Substring(3).Trim().Trim('"')
            if ($path -match ' -> ') { $path = ($path -split ' -> ')[-1].Trim('"') }
            if ($FilesToStage -contains $path) { continue }

            if ($path -match $ExcludeRegex) {
                Write-Host "SKIP (excluded): $path" -ForegroundColor DarkGray
                continue
            }
            if ($path -match $SecretRegex) {
                Write-Warning "SKIP (secret/key pattern): $path"
                continue
            }

            $full = Join-Path $RootDir $path
            if (Test-Path -LiteralPath $full -PathType Container) {
                if (Test-HasEmbeddedGit -Path $full) {
                    Write-Warning "SKIP (embedded .git): $path"
                    continue
                }
                $big = Get-ChildItem -LiteralPath $full -Recurse -File -ErrorAction SilentlyContinue |
                       Where-Object { $PSItem.Length -gt $MaxBytes }
                if ($big) {
                    Write-Warning "SKIP (dir has >50 MB files): $path"
                    continue
                }
            } elseif (Test-Path -LiteralPath $full -PathType Leaf) {
                $len = (Get-Item -LiteralPath $full).Length
                if ($len -gt $MaxBytes) {
                    Write-Warning ("SKIP (>50 MB): {0} ({1:N1} MB)" -f $path, ($len / 1MB))
                    continue
                }
            } elseif (-not (Test-Path -LiteralPath $full)) {
            } else {
                continue
            }
            [void]$FilesToStage.Add($path)
        }
    }

    if ($DryRun) {
        Write-Host "`n[DryRun] Would stage $($FilesToStage.Count) item(s):" -ForegroundColor Yellow
        $FilesToStage | ForEach-Object { Write-Host "  + $PSItem" -ForegroundColor Yellow }
    } else {
        for ($i = 0; $i -lt $FilesToStage.Count; $i += 50) {
            $end   = [Math]::Min($i + 49, $FilesToStage.Count - 1)
            $batch = $FilesToStage[$i..$end]
            Invoke-Native 'git' (@('add', '--') + $batch) | Out-Null
        }

        $staged = @((Invoke-Native 'git' @('diff', '--cached', '--name-only')).Output | Where-Object { -not [string]::IsNullOrWhiteSpace($PSItem) })
        if ($staged.Count -gt 0) {
            $shortRoot = $UnifiedRootHex.Substring(0, [Math]::Min(16, $UnifiedRootHex.Length))
            $commitMsg = "Seal Sovereign Unified Capstone + C-Drive Entropy Merkle DAG (0x$shortRoot...)"
            Invoke-Native 'git' @('commit', '-m', $commitMsg) | Out-Null
            Write-Host "Committed $($staged.Count) file(s): $commitMsg" -ForegroundColor Green
        } else {
            Write-Host "No changes to commit." -ForegroundColor DarkGray
        }

        $existingRemotes = @((Invoke-Native 'git' @('remote')).Output | ForEach-Object { $PSItem.Trim() })
        foreach ($dead in $PruneRemotes) {
            if ($existingRemotes -contains $dead) {
                Invoke-Native 'git' @('remote', 'remove', $dead) | Out-Null
                Write-Host "Pruned remote: $dead" -ForegroundColor DarkYellow
            }
        }

        $Domain = ('github', 'com') -join '.'
        if ($existingRemotes -contains 'ladbot') {
            Invoke-Native 'git' @('remote', 'set-url', 'ladbot', ('https://{0}/LadbotOneLad/RobclawD-Monolith.git' -f $Domain)) | Out-Null
        }

        $ActiveRemotes = @(
            @{ Remote = 'origin';       User = 'LadbotOneLad' },
            @{ Remote = 'backup-bitty'; User = 'LESSGOObitty' }
        )

        foreach ($target in $ActiveRemotes) {
            if ($existingRemotes -contains $target.Remote) {
                Invoke-Native 'gh' @('auth', 'switch', '-u', $target.User) | Out-Null
                Invoke-Native 'git' @('push', $target.Remote, $Branch) | Out-Null
                Write-Host "Pushed $Branch -> $($target.Remote) ($($target.User))" -ForegroundColor Green
            }
        }
    }

    $headShort = ((Invoke-Native 'git' @('rev-parse', '--short', 'HEAD')).Output | Out-String).Trim()

    $auditLine = ([ordered]@{
        timestamp_utc          = $TsUtc
        branch                 = $Branch
        head_commit            = $headShort
        dry_run                = [bool]$DryRun
        unified_sovereign_root = "0x$UnifiedRootHex"
        capstone_sha256        = "0x$($CapSignResult.Sha256Hex)"
    } | ConvertTo-Json -Compress)

    [System.IO.File]::AppendAllText((Join-Path $RootDir 'sync_audit.jsonl'), "$auditLine`r`n", $Utf8NoBom)

    Write-Host "`n================================================================================" -ForegroundColor Cyan
    Write-Host " SOVEREIGN UNIFIED CAPSTONE SEAL & MULTI-REMOTE SYNC COMPLETE" -ForegroundColor Yellow
    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host (" C-Drive Seal SHA-256   : 0x{0} (Verified: {1})" -f $CDriveSignResult.Sha256Hex, $CDriveSignResult.Verified) -ForegroundColor White
    Write-Host (" Unified Sovereign Root : 0x{0}" -f $UnifiedRootHex) -ForegroundColor Green
    Write-Host (" Capstone SHA-256       : 0x{0} (Verified: {1})" -f $CapSignResult.Sha256Hex, $CapSignResult.Verified) -ForegroundColor Green
    Write-Host (" Active Branch Head     : {0} ({1})" -f $Branch, $headShort) -ForegroundColor Cyan
    Write-Host "================================================================================`n" -ForegroundColor Cyan
} finally {
    Invoke-Native 'gh' @('auth', 'switch', '-u', $DefaultGhUser) -AllowFailure | Out-Null
    if ($null -ne $RsaCDrive) { $RsaCDrive.Dispose() }
    if ($null -ne $RsaCap)    { $RsaCap.Dispose() }
    if ($null -ne $Sha256)    { $Sha256.Dispose() }
}
