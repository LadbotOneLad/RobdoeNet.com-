#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InputDir,
    [string]$OutDir = 'C:\RobclawD\_derived\atmospheric',
    [string]$StationOrGridId = 'BOM-LOCAL-GRID',
    [string]$AlgorithmVersion = 'atm-derive-v1.0.2',
    [string]$ValidationNote = 'none (local BOM/sensor truth only)'
)

$ErrorActionPreference = 'Stop'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-PropDouble {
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

function Get-PropString {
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

function Get-Sha256HexBytes {
    param([byte[]]$Bytes)
    if ($null -eq $Bytes) { $Bytes = [byte[]]@() }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return ([System.BitConverter]::ToString($sha.ComputeHash($Bytes)) -replace '-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-Sha256HexLfText {
    param([string]$Text)
    if ($null -eq $Text) { $Text = '' }
    $lf = ($Text -replace "`r`n", "`n") -replace "`r", "`n"
    return Get-Sha256HexBytes -Bytes ([System.Text.Encoding]::UTF8.GetBytes($lf))
}

function Get-DewPointC {
    param([double]$TempC, [double]$RhPct)
    $a = 17.625; $b = 243.04
    $rhClamped = [Math]::Max(1.0, [Math]::Min(100.0, $RhPct))
    $gamma = ([Math]::Log($rhClamped / 100.0)) + (($a * $TempC) / ($b + $TempC))
    return [Math]::Round((($b * $gamma) / ($a - $gamma)), 2)
}

if (-not (Test-Path -LiteralPath $InputDir)) { throw "InputDir not found: $InputDir" }
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$obsFiles = @(Get-ChildItem -LiteralPath $InputDir -File -Include '*.json', '*.csv' | Sort-Object FullName)
if ($obsFiles.Count -eq 0) { throw "No .json or .csv observation files found in $InputDir" }

$records = New-Object System.Collections.Generic.List[string]
$prevHash = '0' * 64
$qcPass = 0; $qcWarn = 0

foreach ($file in $obsFiles) {
    $rawBytes = [System.IO.File]::ReadAllBytes($file.FullName)
    $inputSha = Get-Sha256HexBytes -Bytes $rawBytes
    $tempC = $null; $rhPct = $null; $pressureHpa = $null; $obsUtc = $null
    $qcFlags = New-Object System.Collections.Generic.List[string]

    if ($rawBytes.Length -eq 0) {
        $qcFlags.Add('EMPTY_FILE')
    } elseif ($file.Extension -ieq '.json') {
        try {
            $obj = ([System.Text.Encoding]::UTF8.GetString($rawBytes)) | ConvertFrom-Json
            $tempC       = Get-PropDouble $obj @('temperature_c', 'air_temp_c', 'temp_c')
            $rhPct       = Get-PropDouble $obj @('relative_humidity_pct', 'rh_pct', 'humidity_pct')
            $pressureHpa = Get-PropDouble $obj @('pressure_hpa', 'msl_hpa', 'press_hpa')
            $obsUtc      = Get-PropString $obj @('observed_utc', 'utc', 'timestamp_utc')
        } catch {
            $qcFlags.Add('INVALID_JSON')
        }
    } else {
        try {
            $row = Import-Csv -LiteralPath $file.FullName | Select-Object -First 1
            if ($row) {
                $tempC       = Get-PropDouble $row @('temperature_c', 'air_temp_c', 'temp_c')
                $rhPct       = Get-PropDouble $row @('relative_humidity_pct', 'rh_pct', 'humidity_pct')
                $pressureHpa = Get-PropDouble $row @('pressure_hpa', 'msl_hpa', 'press_hpa')
                $obsUtc      = Get-PropString $row @('observed_utc', 'utc', 'timestamp_utc')
            }
        } catch {
            $qcFlags.Add('INVALID_CSV')
        }
    }

    $dewPointC = $null; $spreadC = $null
    if ($null -ne $tempC -and $null -ne $rhPct) {
        if ($rhPct -lt 0 -or $rhPct -gt 100) { $qcFlags.Add('RH_OUT_OF_RANGE') }
        if ($tempC -lt -80 -or $tempC -gt 60) { $qcFlags.Add('TEMP_OUT_OF_RANGE') }
        $dewPointC = Get-DewPointC -TempC $tempC -RhPct $rhPct
        $spreadC = [Math]::Round(($tempC - $dewPointC), 2)
    } else { $qcFlags.Add('MISSING_THERMO_PAIR') }

    if ($null -ne $pressureHpa -and ($pressureHpa -lt 850 -or $pressureHpa -gt 1085)) { $qcFlags.Add('PRESSURE_OUT_OF_RANGE') }
    $qcStatus = if ($qcFlags.Count -eq 0) { $qcPass++; 'PASS' } else { $qcWarn++; 'WARN' }

    $payloadObj = [ordered]@{
        schema             = 'robdoenet.atm.derived.v1'
        source_authority   = 'BOM_AND_LOCAL_SENSORS'
        grid_id            = $StationOrGridId
        algorithm_version  = $AlgorithmVersion
        observed_utc       = $obsUtc
        input_artifact     = [ordered]@{ path = $file.FullName; sha256 = $inputSha; bytes = $rawBytes.Length }
        derived_metrics    = [ordered]@{
            dew_point_c     = $dewPointC
            dew_spread_c    = $spreadC
            pressure_hpa    = $pressureHpa
            saturation_risk = if ($null -ne $spreadC -and $spreadC -le 2.0) { 'HIGH' } elseif ($null -ne $spreadC -and $spreadC -le 5.0) { 'MODERATE' } else { 'LOW' }
        }
        qc                 = [ordered]@{ status = $qcStatus; flags = @($qcFlags) }
        attestation_layer  = [ordered]@{ mode = $ValidationNote }
        prev_record_sha256 = $prevHash
    }

    $lineJson = ($payloadObj | ConvertTo-Json -Compress -Depth 6) -replace "`r`n", "`n"
    $recordHash = Get-Sha256HexLfText -Text $lineJson
    $records.Add('{"record_sha256":"' + $recordHash + '",' + $lineJson.Substring(1))
    $prevHash = $recordHash
}

$jsonlPath = Join-Path -Path $OutDir -ChildPath ("derived_{0}.jsonl" -f $prevHash.Substring(0, 16))
$jsonlContent = (($records -join "`n") + "`n")
[System.IO.File]::WriteAllText($jsonlPath, $jsonlContent, $Utf8NoBom)

$summaryObj = [ordered]@{
    schema_version    = 'robdoenet.atm.batch.v1'
    grid_id           = $StationOrGridId
    algorithm_version = $AlgorithmVersion
    record_count      = $records.Count
    qc_pass           = $qcPass
    qc_warn           = $qcWarn
    chain_head_sha256 = $prevHash
    jsonl_artifact    = $jsonlPath
    jsonl_sha256      = Get-Sha256HexLfText -Text $jsonlContent
}
$summaryJson = (($summaryObj | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n"
$summaryPath = Join-Path -Path $OutDir -ChildPath 'LATEST_DERIVED_BATCH.json'
[System.IO.File]::WriteAllText($summaryPath, $summaryJson, $Utf8NoBom)

Write-Host "[+] Derived JSONL : $jsonlPath" -ForegroundColor Green
Write-Host "[+] Chain Head    : $prevHash" -ForegroundColor Cyan
Write-Host "[+] QC Pass/Warn  : $qcPass / $qcWarn" -ForegroundColor Yellow