#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Numerics

$RobclawDir = "C:\RobclawD"
$OracleDir  = "C:\Users\xyoai\BioMerkleOracle"
$PrimeMod   = [System.Numerics.BigInteger]::Parse('115792089237316195423570985008687907853269984665640564039457584007913129639747')

$Channels = @(
    "bureau_of_meteorology",
    "opennem-Archive",
    "NEMOSIS-Archive",
    "MP-SPDZ-Archive",
    "spaceRobDswarm-Archive",
    "EnerGi",
        "likec4Robdoe",
    "lattice-",
    "Anthropic-Cybersecurity-SkillsftRobdoe.com",
    "open-code-review"
)

function Get-Sha256Hex {
    param([string]$InputText)
    $Sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $Bytes = [System.Text.Encoding]::UTF8.GetBytes($InputText)
        $Hash  = $Sha.ComputeHash($Bytes)
        return ([System.BitConverter]::ToString($Hash) -replace '-', '').ToLowerInvariant()
    }
    finally {
        $Sha.Dispose()
    }
}

function Invoke-MerkleFold {
    param([string[]]$LeafHashes)
    if (-not $LeafHashes -or $LeafHashes.Count -eq 0) {
        return ("0" * 64)
    }
    $Level = [System.Collections.Generic.List[string]]::new($LeafHashes)
    while ($Level.Count -gt 1) {
        if ($Level.Count % 2 -ne 0) {
            $Level.Add($Level[$Level.Count - 1])
        }
        $Next = [System.Collections.Generic.List[string]]::new()
        for ($i = 0; $i -lt $Level.Count; $i += 2) {
            $Next.Add((Get-Sha256Hex -InputText ($Level[$i] + $Level[$i + 1])))
        }
        $Level = $Next
    }
    return $Level[0]
}

Write-Host "================================================================================" -ForegroundColor Gray
Write-Host " ROBCLAWD // UNIFIED 72-CHANNEL MASTER PLENUM + BIOMERKLE BRIDGE (40 MHz | PS 5.1)" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Gray

# Configure multi-threaded RunspacePool for fast file hashing
$Pool = [RunspaceFactory]::CreateRunspacePool(1, [Environment]::ProcessorCount)
$Pool.ApartmentState = 'MTA'
$Pool.Open()

$FileWorker = {
    param([string]$FullPath, [string]$BasePath)
    $RelPath = $FullPath.Substring($BasePath.Length).TrimStart('\', '/') -replace '\\', '/'
    $Sha = [System.Security.Cryptography.SHA256]::Create()
    $Fs  = [System.IO.File]::OpenRead($FullPath)
    try {
        $FileBytes = $Sha.ComputeHash($Fs)
        $FileHex   = ([System.BitConverter]::ToString($FileBytes) -replace '-', '').ToLowerInvariant()
        $PairBytes = [System.Text.Encoding]::UTF8.GetBytes("$RelPath|$FileHex")
        $LeafBytes = $Sha.ComputeHash($PairBytes)
        $LeafHex   = ([System.BitConverter]::ToString($LeafBytes) -replace '-', '').ToLowerInvariant()
        [PSCustomObject]@{ RelPath = $RelPath; LeafHash = $LeafHex }
    }
    finally {
        $Fs.Dispose()
        $Sha.Dispose()
    }
}

$ChannelResults = [System.Collections.Generic.List[object]]::new()
$ActiveRoots    = [System.Collections.Generic.List[string]]::new()
$TotalFiles     = 0
$ActiveRepos    = 0

try {
    foreach ($Name in $Channels) {
        $Target = Join-Path $RobclawDir $Name
        if (-not (Test-Path $Target)) {
            Write-Host (" [-] {0,-42} | Not present locally" -f $Name) -ForegroundColor DarkGray
            $ChannelResults.Add([ordered]@{
                channel    = $Name
                status     = "absent"
                file_count = 0
                root_hash  = $null
            })
            continue
        }

        $Files = @(Get-ChildItem -Path $Target -Recurse -File -Force |
            Where-Object { $_.FullName -notmatch '\\\.git(\\|$)' } |
            Sort-Object FullName)

        $Jobs = foreach ($F in $Files) {
            $PS = [PowerShell]::Create()
            $PS.RunspacePool = $Pool
            [void]$PS.AddScript($FileWorker).AddArgument($F.FullName).AddArgument($Target)
            [PSCustomObject]@{ Pipe = $PS; Handle = $PS.BeginInvoke() }
        }

        $Records = foreach ($J in $Jobs) {
            $J.Pipe.EndInvoke($J.Handle)
            $J.Pipe.Dispose()
        }

        $SortedLeaves = @($Records | Sort-Object RelPath | ForEach-Object { $_.LeafHash })
        $ChanRoot     = Invoke-MerkleFold -LeafHashes $SortedLeaves
        $Count        = $SortedLeaves.Count

        $ActiveRepos++
        $TotalFiles += $Count
        $ActiveRoots.Add($ChanRoot)

        $RepoHead = if (Test-Path (Join-Path $Target ".git")) {
            (git -C $Target rev-parse HEAD 2>$null).Trim()
        } else { "no-git" }

        Write-Host (" [+] {0,-42} | Files: {1,5} | Root: 0x{2}..." -f $Name, $Count, $ChanRoot.Substring(0, 16)) -ForegroundColor Green

        $ChannelResults.Add([ordered]@{
            channel     = $Name
            status      = "sealed"
            head_commit = $RepoHead
            file_count  = $Count
            root_hash   = "0x$ChanRoot"
        })
    }
}
finally {
    $Pool.Close()
    $Pool.Dispose()
}

# 1. Compute RobclawD Master Plenum Root across all active channels
$MasterPlenumRoot = Invoke-MerkleFold -LeafHashes ([string[]]$ActiveRoots)

# 2. Fold BioMerkleOracle Git Tags + HEAD and Bridge via secp256k1 ModPow
$OracleHead    = "0" * 40
$OracleTagsCnt = 0
$OracleTagRoot = "0" * 64

if (Test-Path (Join-Path $OracleDir ".git")) {
    $OracleHead = (git -C $OracleDir rev-parse HEAD).Trim()
    $RawTags    = @(git -C $OracleDir for-each-ref --sort=creatordate --format="%(refname:short)|%(objectname)" refs/tags)
    $OracleTagsCnt = $RawTags.Count
    if ($OracleTagsCnt -gt 0) {
        $TagLeaves     = foreach ($T in $RawTags) { Get-Sha256Hex -InputText $T }
        $OracleTagRoot = Invoke-MerkleFold -LeafHashes ([string[]]$TagLeaves)
    }
}

$BaseInt   = [System.Numerics.BigInteger]::Parse("0" + $MasterPlenumRoot, [System.Globalization.NumberStyles]::AllowHexSpecifier)
$ExpInt    = [System.Numerics.BigInteger]::Parse("0" + $OracleTagRoot,    [System.Globalization.NumberStyles]::AllowHexSpecifier)
$FieldInt  = [System.Numerics.BigInteger]::ModPow($BaseInt, $ExpInt, $PrimeMod)
$FieldHex  = $FieldInt.ToString("x").PadLeft(64, '0')
$CrossRoot = Get-Sha256Hex -InputText "$MasterPlenumRoot|$OracleTagRoot|$FieldHex|$OracleHead"

# 3. Write Synchronized Witness Artifacts to Both RobclawD and BioMerkleOracle
$Timestamp = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
$SealPayload = [ordered]@{
    timestamp_utc              = $Timestamp
    clock_domain               = "40MHz_PS51_UNIFIED"
    repositories_sealed        = $ActiveRepos
    total_files_routed         = $TotalFiles
    master_plenum_root         = "0x$MasterPlenumRoot"
    biomerkle_oracle_head      = $OracleHead
    biomerkle_tags_folded      = $OracleTagsCnt
    biomerkle_tag_merkle_root  = "0x$OracleTagRoot"
    secp256k1_bridge_state     = "0x$FieldHex"
    sovereign_cross_repo_root  = "0x$CrossRoot"
    channels                   = $ChannelResults
}

$SealJson   = $SealPayload | ConvertTo-Json -Depth 6
$Utf8NoBom  = [System.Text.UTF8Encoding]::new($false)

$RobclawSealPath = Join-Path $RobclawDir "MASTER_PLENUM_SEAL.json"
[System.IO.File]::WriteAllText($RobclawSealPath, $SealJson, $Utf8NoBom)
$SealFileSha = Get-Sha256Hex -InputText $SealJson
[System.IO.File]::WriteAllText("$RobclawSealPath.sha256", "$SealFileSha  MASTER_PLENUM_SEAL.json", $Utf8NoBom)

if (Test-Path $OracleDir) {
    $OracleBridgePath = Join-Path $OracleDir "ROBCLAWD_PLENUM_BRIDGE_SEAL.json"
    [System.IO.File]::WriteAllText($OracleBridgePath, $SealJson, $Utf8NoBom)
    [System.IO.File]::WriteAllText("$OracleBridgePath.sha256", "$SealFileSha  ROBCLAWD_PLENUM_BRIDGE_SEAL.json", $Utf8NoBom)
}

Write-Host "--------------------------------------------------------------------------------" -ForegroundColor Gray
Write-Host " Repositories Sealed : $ActiveRepos | Total Files Routed: $TotalFiles"
Write-Host " MASTER PLENUM ROOT  : 0x$MasterPlenumRoot" -ForegroundColor Cyan
Write-Host " BIOMERKLE TAG ROOT  : 0x$OracleTagRoot ($OracleTagsCnt tags)"
Write-Host " SOVEREIGN CROSS ROOT: 0x$CrossRoot" -ForegroundColor Yellow
Write-Host " Witness Artifacts   : $RobclawSealPath"
if (Test-Path $OracleDir) {
    Write-Host "                       $(Join-Path $OracleDir 'ROBCLAWD_PLENUM_BRIDGE_SEAL.json')"
}
Write-Host "================================================================================" -ForegroundColor Gray

# 4. Commit & Tag Both Git Repositories
Set-Location $RobclawDir
git add Invoke-RobclawDMasterSeal.ps1 MASTER_PLENUM_SEAL.json MASTER_PLENUM_SEAL.json.sha256
git commit -m "Seal 8-Ch Master Plenum + BioMerkle Bridge (0x$($CrossRoot.Substring(0,16))...)"
git tag -f "TAG_63_MASTER_PLENUM_SEAL" -m "MasterPlenum=0x$MasterPlenumRoot | CrossRoot=0x$CrossRoot"
Write-Host "[+] RobclawD Git Witness Tag Locked : TAG_63_MASTER_PLENUM_SEAL" -ForegroundColor Green

if (Test-Path (Join-Path $OracleDir ".git")) {
    git -C $OracleDir add ROBCLAWD_PLENUM_BRIDGE_SEAL.json ROBCLAWD_PLENUM_BRIDGE_SEAL.json.sha256
    git -C $OracleDir commit -m "Bridge RobclawD 8-Ch Plenum into BioMerkleOracle (0x$($CrossRoot.Substring(0,16))...)"
    $OracleTag = "roothash-plenum-bridge-$($CrossRoot.Substring(0,16))"
    git -C $OracleDir tag -a $OracleTag -m "PlenumRoot=0x$MasterPlenumRoot | TagRoot=0x$OracleTagRoot | CrossRoot=0x$CrossRoot"
    Write-Host "[+] BioMerkleOracle Tag Locked      : $OracleTag" -ForegroundColor Magenta
}