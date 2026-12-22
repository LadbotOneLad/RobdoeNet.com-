#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ==============================================================================
# RobdoeNet.Monolith (PS 5.1) — Offline Snapshot, Atmospheric QC & Repo Audit
# ==============================================================================

$script:RdUtf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-RdSha256Bytes {
    param([byte[]]$Bytes)
    if ($null -eq $Bytes) { $Bytes = [byte[]]@() }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([System.BitConverter]::ToString($sha.ComputeHash($Bytes)) -replace '-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-RdSha256LfText {
    param([string]$Text)
    if ($null -eq $Text) { $Text = '' }
    $lf = ($Text -replace "`r`n", "`n") -replace "`r", "`n"
    return Get-RdSha256Bytes -Bytes ([System.Text.Encoding]::UTF8.GetBytes($lf))
}

function Write-RdLfFile {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Content
    )
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $lf = ($Content -replace "`r`n", "`n") -replace "`r", "`n"
    if (-not $lf.EndsWith("`n")) { $lf += "`n" }
    [System.IO.File]::WriteAllText($Path, $lf, $script:RdUtf8NoBom)
}

function ConvertTo-RdCanonicalJson {
    param(
        [Parameter(Mandatory)][object]$InputObject,
        [int]$Depth = 8,
        [switch]$Compress
    )
    $raw = if ($Compress) {
        $InputObject | ConvertTo-Json -Depth $Depth -Compress
    } else {
        $InputObject | ConvertTo-Json -Depth $Depth
    }
    return (($raw -replace "`r`n", "`n") -replace "`r", "`n")
}

function Get-RdPropDouble {
    param([object]$Obj, [string[]]$Names)
    if ($null -eq $Obj) { return $null }
    foreach ($n in $Names) {
        $p = $Obj.PSObject.Properties[$n]
        if ($null -ne $p -and $null -ne $p.Value -and "$($p.Value)".Trim() -ne '') {
            [double]$v = 0
            if ([double]::TryParse("$($p.Value)", [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) {
                return $v
            }
        }
    }
    return $null
}

function Get-RdPropString {
    param([object]$Obj, [string[]]$Names)
    if ($null -eq $Obj) { return $null }
    foreach ($n in $Names) {
        $p = $Obj.PSObject.Properties[$n]
        if ($null -ne $p -and $null -ne $p.Value -and "$($p.Value)".Trim() -ne '') {
            return [string]$p.Value
        }
    }
    return $null
}

function Set-RdOracleExcludes {
    [CmdletBinding()]
    param(
        [string[]]$RepoPaths = @('C:\RobclawD'),
        [string]$ExcludesFile = '.oracle'
    )
    foreach ($repo in $RepoPaths) {
        if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
            Write-Warning "Skip (not a git repo): $repo"
            continue
        }
        & git -C $repo config core.excludesFile $ExcludesFile
        Write-Host "[OK] core.excludesFile=$ExcludesFile -> $repo" -ForegroundColor Green
    }
}

function Invoke-RdProfileAudit {
    [CmdletBinding()]
    param()
    $rows = foreach ($prop in ($PROFILE | Get-Member -MemberType NoteProperty)) {
        $p = $PROFILE.($prop.Name)
        $exists = [bool]$p -and (Test-Path -LiteralPath $p)
        $len = if ($exists) { (Get-Item -LiteralPath $p).Length } else { 0 }
        $hits = 0
        if ($exists) {
            $txt = [System.IO.File]::ReadAllText($p)
            if ($txt -match 'Invoke-RobdoeNetMaster72|MasterProfile\.ps1|New-OfflineSnapshotManifest') { $hits = 1 }
        }
        [PSCustomObject]@{
            Scope      = $prop.Name
            Exists     = $exists
            Bytes      = $len
            AutoSeal   = [bool]$hits
            Path       = $p
        }
    }
    $rows | Format-Table -AutoSize
}

function Invoke-RdRepoAudit {
    [CmdletBinding()]
    param(
        [string[]]$RepoPaths = @(
            'C:\RobclawD',
            'C:\Users\xyoai\BioMerkleOracle',
            'C:\RobclawD\robdoeHardHat'
        )
    )
    $report = foreach ($repo in $RepoPaths) {
        if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
            [PSCustomObject]@{ Repo = $repo; Status = 'MISSING_GIT'; Branch = '-'; Head = '-'; Dirty = -1; SolCount = 0; PkgCount = 0 }
            continue
        }
        $branch = (& git -C $repo rev-parse --abbrev-ref HEAD 2>$null).Trim()
        $head   = (& git -C $repo rev-parse HEAD 2>$null).Trim()
        $dirty  = @((& git -C $repo status --porcelain --untracked-files=normal 2>$null) | Where-Object { $_ }).Count
        $sols   = @(Get-ChildItem -LiteralPath $repo -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq '.sol' }).Count
        $pkgs   = @(Get-ChildItem -LiteralPath $repo -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'package.json' }).Count
        [PSCustomObject]@{
            Repo     = (Split-Path -Leaf $repo)
            Status   = 'OK'
            Branch   = $branch
            Head     = $head.Substring(0, [Math]::Min(12, $head.Length))
            Dirty    = $dirty
            SolCount = $sols
            PkgCount = $pkgs
        }
    }
    $report | Format-Table -AutoSize
}

function New-RdSnapshotManifest {
    [CmdletBinding()]
    param(
        [string[]]$RepoPaths = @(
            'C:\RobclawD',
            'C:\Users\xyoai\BioMerkleOracle'
        ),
        [string[]]$SealFiles = @(
            'C:\RobclawD\MASTER_PLENUM_SEAL.json',
            'C:\Users\xyoai\BioMerkleOracle\ROBCLAWD_PLENUM_BRIDGE_SEAL.json',
            'C:\RobclawD\_derived\atmospheric\LATEST_DERIVED_BATCH.json'
        ),
        [string]$OutPath = 'C:\RobclawD\_snapshots\LATEST_SNAPSHOT.json',
        [switch]$NormalizeLfInPlace
    )

    $sealEntries = New-Object System.Collections.ArrayList
    foreach ($sf in ($SealFiles | Sort-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $sf)) {
            [void]$sealEntries.Add([ordered]@{ path = $sf; status = 'missing'; has_crlf = $null; lf_sha256 = $null })
            continue
        }
        $raw = [System.IO.File]::ReadAllText($sf)
        $hasCrlf = $raw.Contains("`r`n")
        if ($NormalizeLfInPlace -and $hasCrlf) {
            Write-RdLfFile -Path $sf -Content $raw
            $raw = [System.IO.File]::ReadAllText($sf)
            $hasCrlf = $false
        }
        $lfHash = Get-RdSha256LfText -Text $raw
        [void]$sealEntries.Add([ordered]@{
            path      = $sf
            status    = 'ok'
            has_crlf  = $hasCrlf
            lf_sha256 = $lfHash
        })
    }

    $repoEntries = New-Object System.Collections.ArrayList
    foreach ($repo in ($RepoPaths | Sort-Object -Unique)) {
        if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) { continue }
        $name   = Split-Path -Leaf $repo
        $branch = (& git -C $repo rev-parse --abbrev-ref HEAD 2>$null).Trim()
        $head   = (& git -C $repo rev-parse HEAD 2>$null).Trim()
        $statusLines = @((& git -C $repo status --porcelain --untracked-files=normal 2>$null) | Where-Object { $_ })
        $dirty  = $statusLines.Count
        $refsRaw = (& git -C $repo show-ref --heads --tags 2>$null) -join "`n"
        $refsHash = Get-RdSha256LfText -Text $refsRaw
        $payload  = "$name|$branch|$head|$dirty|$refsHash|" + (($statusLines | Sort-Object) -join ';')
        $repoHash = Get-RdSha256LfText -Text $payload

        [void]$repoEntries.Add([ordered]@{
            name        = $name
            path        = $repo
            branch      = $branch
            head_oid    = $head
            dirty_count = $dirty
            refs_sha256 = $refsHash
            repo_sha256 = $repoHash
        })
    }

    $rootBasis = (
        ($repoEntries | ForEach-Object { "$($_.name):$($_.head_oid):$($_.dirty_count):$($_.repo_sha256)" }) +
        ($sealEntries | ForEach-Object { "$($_.path):$($_.status):$($_.lf_sha256)" })
    ) -join "`n"
    $rootHash = Get-RdSha256LfText -Text $rootBasis

    $manifest = [ordered]@{
        schema_version        = 'robdoenet.snapshot.v1'
        generated_utc         = [DateTime]::UtcNow.ToString('o')
        snapshot_root_sha256  = $rootHash
        repositories          = @($repoEntries)
        seal_files            = @($sealEntries)
    }

    $json = ConvertTo-RdCanonicalJson -InputObject $manifest -Depth 8
    Write-RdLfFile -Path $OutPath -Content $json
    Write-Host "[OK] Snapshot written: $OutPath ($rootHash)" -ForegroundColor Cyan
    return $manifest
}

function Test-RdSnapshotManifest {
    [CmdletBinding()]
    param([string]$ManifestPath = 'C:\RobclawD\_snapshots\LATEST_SNAPSHOT.json')

    if (-not (Test-Path -LiteralPath $ManifestPath)) { throw "Manifest not found: $ManifestPath" }
    $snap = [System.IO.File]::ReadAllText($ManifestPath) | ConvertFrom-Json
    $failures = 0

    foreach ($s in @($snap.seal_files)) {
        if ($s.status -eq 'missing') { continue }
        if (-not (Test-Path -LiteralPath $s.path)) {
            Write-Warning "[FAIL] Missing seal: $($s.path)"
            $failures++
            continue
        }
        $raw = [System.IO.File]::ReadAllText($s.path)
        $hasCrlf = $raw.Contains("`r`n")
        $liveHash = Get-RdSha256LfText -Text $raw
        if ($hasCrlf -or ($liveHash -ne $s.lf_sha256)) {
            Write-Warning "[FAIL] Seal drift: $($s.path) (CRLF=$hasCrlf)"
            $failures++
        } else {
            Write-Host "[PASS] Seal LF: $($s.path)" -ForegroundColor Green
        }
    }

    foreach ($r in @($snap.repositories)) {
        $liveHead = (& git -C $r.path rev-parse HEAD 2>$null).Trim()
        $liveDirty = @((& git -C $r.path status --porcelain --untracked-files=normal 2>$null) | Where-Object { $_ }).Count
        if ($liveHead -ne $r.head_oid -or $liveDirty -ne [int]$r.dirty_count) {
            Write-Warning "[FAIL] Repo drift: $($r.name) (HEAD live=$liveHead snap=$($r.head_oid) | dirty live=$liveDirty snap=$($r.dirty_count))"
            $failures++
        } else {
            Write-Host "[PASS] Repo: $($r.name) ($liveDirty dirty)" -ForegroundColor Green
        }
    }

    if ($failures -gt 0) { throw "Snapshot verification failed with $failures failure(s)." }
    Write-Host "[OK] Snapshot verified: $($snap.snapshot_root_sha256)" -ForegroundColor Cyan
}

function New-RdAtmosphericBatch {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$InputDir,
        [string]$OutDir = 'C:\RobclawD\_derived\atmospheric',
        [string]$StationOrGridId = 'BOM-LOCAL-GRID',
        [string]$AlgorithmVersion = 'atm-derive-v1.1.0',
        [string[]]$ExcludeNames = @('*.merkle.json', 'bot.py', 'doctrine.*'),
        [string]$AttestationMode = 'local-bom-sensor-truth-only'
    )

    if (-not (Test-Path -LiteralPath $InputDir)) { throw "InputDir not found: $InputDir" }
    $obsFiles = @(Get-ChildItem -LiteralPath $InputDir -File -Include '*.json', '*.csv' | Sort-Object FullName)
    if ($obsFiles.Count -eq 0) { throw "No .json or .csv files in $InputDir" }

    $records = New-Object System.Collections.Generic.List[string]
    $prevHash = '0' * 64
    $qcPass = 0; $qcWarn = 0; $qcSkip = 0

    foreach ($file in $obsFiles) {
        $rawBytes = [System.IO.File]::ReadAllBytes($file.FullName)
        $inputSha = Get-RdSha256Bytes -Bytes $rawBytes

        $isExcluded = $false
        foreach ($pat in $ExcludeNames) {
            if ($file.Name -like $pat) { $isExcluded = $true; break }
        }

        $qcFlags = New-Object System.Collections.Generic.List[string]
        $tempC = $null; $rhPct = $null; $pressureHpa = $null; $obsUtc = $null
        $dewPointC = $null; $spreadC = $null

        if ($isExcluded) {
            $qcFlags.Add('EXCLUDED_NON_OBS')
            $qcSkip++
            $qcStatus = 'SKIP'
        } elseif ($rawBytes.Length -eq 0) {
            $qcFlags.Add('EMPTY_FILE')
            $qcFlags.Add('MISSING_THERMO_PAIR')
            $qcWarn++
            $qcStatus = 'WARN'
        } else {
            if ($file.Extension -ieq '.json') {
                try {
                    $obj = ([System.Text.Encoding]::UTF8.GetString($rawBytes)) | ConvertFrom-Json
                    $tempC       = Get-RdPropDouble $obj @('temperature_c', 'air_temp_c', 'temp_c')
                    $rhPct       = Get-RdPropDouble $obj @('relative_humidity_pct', 'rh_pct', 'humidity_pct')
                    $pressureHpa = Get-RdPropDouble $obj @('pressure_hpa', 'msl_hpa', 'press_hpa')
                    $obsUtc      = Get-RdPropString $obj @('observed_utc', 'utc', 'timestamp_utc')
                } catch { $qcFlags.Add('INVALID_JSON') }
            } else {
                try {
                    $row = Import-Csv -LiteralPath $file.FullName -WarningAction SilentlyContinue | Select-Object -First 1
                    if ($row) {
                        $tempC       = Get-RdPropDouble $row @('temperature_c', 'air_temp_c', 'temp_c')
                        $rhPct       = Get-RdPropDouble $row @('relative_humidity_pct', 'rh_pct', 'humidity_pct')
                        $pressureHpa = Get-RdPropDouble $row @('pressure_hpa', 'msl_hpa', 'press_hpa')
                        $obsUtc      = Get-RdPropString $row @('observed_utc', 'utc', 'timestamp_utc')
                    }
                } catch { $qcFlags.Add('INVALID_CSV') }
            }

            if ($null -ne $tempC -and $null -ne $rhPct) {
                if ($rhPct -lt 0 -or $rhPct -gt 100) { $qcFlags.Add('RH_OUT_OF_RANGE') }
                if ($tempC -lt -80 -or $tempC -gt 60) { $qcFlags.Add('TEMP_OUT_OF_RANGE') }
                $a = 17.625; $b = 243.04
                $rhClamped = [Math]::Max(1.0, [Math]::Min(100.0, $rhPct))
                $gamma = ([Math]::Log($rhClamped / 100.0)) + (($a * $tempC) / ($b + $tempC))
                $dewPointC = [Math]::Round((($b * $gamma) / ($a - $gamma)), 2)
                $spreadC = [Math]::Round(($tempC - $dewPointC), 2)
            } else { $qcFlags.Add('MISSING_THERMO_PAIR') }

            if ($null -ne $pressureHpa -and ($pressureHpa -lt 850 -or $pressureHpa -gt 1085)) {
                $qcFlags.Add('PRESSURE_OUT_OF_RANGE')
            }
            $qcStatus = if ($qcFlags.Count -eq 0) { $qcPass++; 'PASS' } else { $qcWarn++; 'WARN' }
        }

        $payload = [ordered]@{
            schema             = 'robdoenet.atm.derived.v1'
            source_authority   = 'BOM_AND_LOCAL_SENSORS'
            grid_id            = $StationOrGridId
            algorithm_version  = $AlgorithmVersion
            observed_utc       = $obsUtc
            input_artifact     = [ordered]@{ path = $file.FullName; sha256 = $inputSha; bytes = $rawBytes.Length }
            derived_metrics    = [ordered]@{ dew_point_c = $dewPointC; dew_spread_c = $spreadC; pressure_hpa = $pressureHpa }
            qc                 = [ordered]@{ status = $qcStatus; flags = @($qcFlags) }
            attestation_layer  = [ordered]@{ mode = $AttestationMode }
            prev_record_sha256 = $prevHash
        }
        $lineJson = ConvertTo-RdCanonicalJson -InputObject $payload -Depth 6 -Compress
        $recHash  = Get-RdSha256LfText -Text $lineJson
        $records.Add('{"record_sha256":"' + $recHash + '",' + $lineJson.Substring(1))
        $prevHash = $recHash
    }

    $jsonlPath    = Join-Path $OutDir ("derived_{0}.jsonl" -f $prevHash.Substring(0, 16))
    $jsonlContent = ($records -join "`n") + "`n"
    Write-RdLfFile -Path $jsonlPath -Content $jsonlContent

    $summary = [ordered]@{
        schema_version    = 'robdoenet.atm.batch.v1'
        grid_id           = $StationOrGridId
        algorithm_version = $AlgorithmVersion
        record_count      = $records.Count
        qc_pass           = $qcPass
        qc_warn           = $qcWarn
        qc_skip           = $qcSkip
        chain_head_sha256 = $prevHash
        jsonl_artifact    = $jsonlPath
        jsonl_sha256      = Get-RdSha256LfText -Text $jsonlContent
    }
    $summaryPath = Join-Path $OutDir 'LATEST_DERIVED_BATCH.json'
    Write-RdLfFile -Path $summaryPath -Content (ConvertTo-RdCanonicalJson -InputObject $summary -Depth 6)

    Write-Host "[+] Derived JSONL : $jsonlPath (PASS=$qcPass WARN=$qcWarn SKIP=$qcSkip)" -ForegroundColor Green
    return $summary
}