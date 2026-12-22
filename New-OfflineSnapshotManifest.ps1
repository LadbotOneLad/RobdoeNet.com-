#Requires -Version 5.1
[CmdletBinding()]
param(
    [string[]]$RepoPaths = @(
        'C:\RobclawD',
        'C:\Users\xyoai\BioMerkleOracle'
    ),
    [string[]]$SealFiles = @(
        'C:\RobclawD\MASTER_PLENUM_SEAL.json',
        'C:\Users\xyoai\BioMerkleOracle\ROBCLAWD_PLENUM_BRIDGE_SEAL.json'
    ),
    [string]$OutDir = 'C:\RobclawD\_snapshots',
    [switch]$NormalizeLfInPlace,
    [switch]$IncludeBundles
)

$ErrorActionPreference = 'Stop'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-Sha256HexFromBytes {
    param([Parameter(Mandatory)][byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $digest = $sha.ComputeHash($Bytes)
        return ([System.BitConverter]::ToString($digest) -replace '-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-Sha256HexFromStringLf {
    param([Parameter(Mandatory)][string]$Text)
    $lf = $Text -replace "`r`n", "`n"
    return Get-Sha256HexFromBytes -Bytes ([System.Text.Encoding]::UTF8.GetBytes($lf))
}

function Get-Sha256HexFromFile {
    param([Parameter(Mandatory)][string]$Path)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs = [System.IO.File]::OpenRead($Path)
    try {
        $digest = $sha.ComputeHash($fs)
        return ([System.BitConverter]::ToString($digest) -replace '-', '').ToLowerInvariant()
    } finally {
        $fs.Dispose()
        $sha.Dispose()
    }
}

function Invoke-GitCapture {
    param(
        [Parameter(Mandatory)][string]$RepoPath,
        [Parameter(Mandatory)][string[]]$GitArgs
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'git'
    $psi.Arguments = ('-C "{0}" ' -f $RepoPath) + ($GitArgs -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $proc = [System.Diagnostics.Process]::Start($psi)
    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()

    [PSCustomObject]@{
        ExitCode = $proc.ExitCode
        StdOut   = $stdout.Trim()
        StdErr   = $stderr.Trim()
    }
}

$repoEntries = New-Object System.Collections.Generic.List[object]

foreach ($repo in @($RepoPaths | Sort-Object -Unique)) {
    $fullRepo = [System.IO.Path]::GetFullPath($repo)
    $name = Split-Path -Path $fullRepo -Leaf
    $gitDir = Join-Path -Path $fullRepo -ChildPath '.git'

    if (-not (Test-Path -LiteralPath $fullRepo)) {
        $repoEntries.Add([PSCustomObject]@{ name = $name; path = $fullRepo; status = 'missing' })
        continue
    }
    if (-not (Test-Path -LiteralPath $gitDir)) {
        $repoEntries.Add([PSCustomObject]@{ name = $name; path = $fullRepo; status = 'not_a_git_repo' })
        continue
    }

    $head = Invoke-GitCapture -RepoPath $fullRepo -GitArgs @('rev-parse', 'HEAD')
    $branch = Invoke-GitCapture -RepoPath $fullRepo -GitArgs @('rev-parse', '--abbrev-ref', 'HEAD')
    $statusPorcelain = Invoke-GitCapture -RepoPath $fullRepo -GitArgs @('status', '--porcelain', '--untracked-files=normal')
    $refsRes = Invoke-GitCapture -RepoPath $fullRepo -GitArgs @('show-ref', '--dereference')

    $refs = @()
    if ($refsRes.ExitCode -eq 0 -and $refsRes.StdOut) {
        $refs = @($refsRes.StdOut -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Sort-Object -Unique)
    }
    $refsDigest = Get-Sha256HexFromStringLf -Text ($refs -join "`n")

    $dirtyLines = @()
    if ($statusPorcelain.StdOut) {
        $dirtyLines = @($statusPorcelain.StdOut -split "`n" | ForEach-Object { $_.TrimEnd("`r") } | Where-Object { $_ } | Sort-Object)
    }
    $dirtyDigest = Get-Sha256HexFromStringLf -Text ($dirtyLines -join "`n")

    $bundleInfo = $null
    if ($IncludeBundles) {
        $bundleDir = Join-Path -Path $OutDir -ChildPath 'bundles'
        New-Item -ItemType Directory -Path $bundleDir -Force | Out-Null
        $bundlePath = Join-Path -Path $bundleDir -ChildPath ("{0}.bundle" -f $name)
        $bundleRes = Invoke-GitCapture -RepoPath $fullRepo -GitArgs @('bundle', 'create', ('"{0}"' -f $bundlePath), '--all')
        if ($bundleRes.ExitCode -eq 0 -and (Test-Path -LiteralPath $bundlePath)) {
            $bundleInfo = [PSCustomObject]@{
                path       = $bundlePath
                sha256     = Get-Sha256HexFromFile -Path $bundlePath
                size_bytes = (Get-Item -LiteralPath $bundlePath).Length
            }
        } else {
            $bundleInfo = [PSCustomObject]@{ path = $bundlePath; error = $bundleRes.StdErr }
        }
    }

    $repoCoreCanonical = (@(
        "repo=$name",
        "head=$($head.StdOut)",
        "refs_sha256=$refsDigest",
        "dirty_count=$($dirtyLines.Count)",
        "dirty_sha256=$dirtyDigest",
        "bundle_sha256=$(if ($bundleInfo -and $bundleInfo.sha256) { $bundleInfo.sha256 } else { '' })"
    ) -join "`n")

    $repoEntries.Add([PSCustomObject]@{
        name         = $name
        path         = $fullRepo
        status       = 'ok'
        branch       = $branch.StdOut
        head_oid     = $head.StdOut
        refs_count   = $refs.Count
        refs_sha256  = $refsDigest
        dirty_count  = $dirtyLines.Count
        dirty_sha256 = $dirtyDigest
        bundle       = $bundleInfo
        repo_sha256  = Get-Sha256HexFromStringLf -Text $repoCoreCanonical
    })
}

$sealEntries = New-Object System.Collections.Generic.List[object]

foreach ($seal in @($SealFiles | Sort-Object -Unique)) {
    $fullSeal = [System.IO.Path]::GetFullPath($seal)
    if (-not (Test-Path -LiteralPath $fullSeal)) {
        $sealEntries.Add([PSCustomObject]@{ path = $fullSeal; status = 'missing' })
        continue
    }

    $rawBytes = [System.IO.File]::ReadAllBytes($fullSeal)
    $rawSha256 = Get-Sha256HexFromBytes -Bytes $rawBytes
    $text = [System.Text.Encoding]::UTF8.GetString($rawBytes)
    $hasCrlf = $text.Contains("`r`n")
    $lfText = $text -replace "`r`n", "`n"
    $lfSha256 = Get-Sha256HexFromStringLf -Text $lfText

    if ($NormalizeLfInPlace -and $hasCrlf) {
        [System.IO.File]::WriteAllText($fullSeal, $lfText, $Utf8NoBom)
        $rawBytes = [System.IO.File]::ReadAllBytes($fullSeal)
        $rawSha256 = Get-Sha256HexFromBytes -Bytes $rawBytes
        $hasCrlf = $false
    }

    $sealEntries.Add([PSCustomObject]@{
        path       = $fullSeal
        status     = 'ok'
        size_bytes = $rawBytes.Length
        has_crlf   = $hasCrlf
        raw_sha256 = $rawSha256
        lf_sha256  = $lfSha256
    })
}

$sortedRepos = @($repoEntries | Sort-Object -Property name, path)
$sortedSeals = @($sealEntries | Sort-Object -Property path)

$leafLines = New-Object System.Collections.Generic.List[string]
foreach ($r in $sortedRepos) { $leafLines.Add("repo:$($r.name):$($r.repo_sha256)") }
foreach ($s in $sortedSeals) {
    $digestForLeaf = if ($s.lf_sha256) { $s.lf_sha256 } else { 'missing' }
    $leafLines.Add("seal:$($s.path):$digestForLeaf")
}
$snapshotRootSha256 = Get-Sha256HexFromStringLf -Text ($leafLines -join "`n")

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$manifestObj = [ordered]@{
    schema_version       = 'robdoenet.snapshot.v1'
    deterministic_basis  = 'sorted repos (head_oid + refs_sha256 + dirty_sha256 + optional bundle_sha256) + sorted seals (lf_sha256)'
    snapshot_root_sha256 = $snapshotRootSha256
    repositories         = $sortedRepos
    seal_files           = $sortedSeals
}

$manifestJson = ($manifestObj | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"
$manifestJson += "`n"

$deterministicPath = Join-Path -Path $OutDir -ChildPath ("snapshot_{0}.json" -f $snapshotRootSha256.Substring(0, 16))
$latestPath = Join-Path -Path $OutDir -ChildPath 'LATEST_SNAPSHOT.json'

[System.IO.File]::WriteAllText($deterministicPath, $manifestJson, $Utf8NoBom)
[System.IO.File]::WriteAllText($latestPath, $manifestJson, $Utf8NoBom)

Write-Host "[+] snapshot_root_sha256: $snapshotRootSha256" -ForegroundColor Green
Write-Host "[+] Wrote: $deterministicPath" -ForegroundColor Cyan
Write-Host "[+] Updated: $latestPath" -ForegroundColor Cyan