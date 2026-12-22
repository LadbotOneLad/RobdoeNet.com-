$ErrorActionPreference = 'Stop'

function Get-Sha256Hex {
    param([string]$Text)
    $sha   = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $hash  = $sha.ComputeHash($bytes)
    $sha.Dispose()
    return ($hash | ForEach-Object { $_.ToString("x2") }) -join ""
}

function global:Invoke-RobdoeNetDeltaCydian {
    param(
        [double]$LongitudeDeg = 150.59,
        [double]$LatitudeDeg  = -35.15
    )

    $nowLocal = Get-Date
    $nowUtc   = $nowLocal.ToUniversalTime()
    $utcIso   = $nowUtc.ToString("yyyy-MM-ddTHH:mm:ss.fffZ")

    # 1. GREGORIAN SOLAR CYCLE CALCULATIONS
    $year         = $nowUtc.Year
    $isLeap       = [DateTime]::IsLeapYear($year)
    $daysInYear   = if ($isLeap) { 366.0 } else { 365.0 }
    $dayOfYear    = $nowUtc.DayOfYear + ($nowUtc.TimeOfDay.TotalSeconds / 86400.0)
    $gregProgress = [Math]::Round(($dayOfYear / $daysInYear) * 100.0, 6)
    $solarArc7200 = [Math]::Floor(($nowUtc.TimeOfDay.TotalSeconds / 86400.0) * 7200.0)

    # 2. JULIAN DAY & SIDEREAL ("CYDIAN") CYCLE ALIGNMENT (IAU 2006)
    # J2000.0 Epoch = 2000-01-01 12:00:00 UTC (JD 2451545.0)
    $j2000      = [DateTime]::SpecifyKind([DateTime]"2000-01-01T12:00:00", [DateTimeKind]::Utc)
    $daysSinceJ = ($nowUtc - $j2000).TotalDays
    $julianDate = 2451545.0 + $daysSinceJ

    # Greenwich Mean Sidereal Time (GMST) & Local Sidereal Time (LST) at Sussex Inlet (150.59 E)
    $gmstDeg       = (280.46061837 + (360.98564736629 * $daysSinceJ)) % 360.0
    if ($gmstDeg -lt 0) { $gmstDeg += 360.0 }
    $lstDeg        = ($gmstDeg + $LongitudeDeg) % 360.0
    if ($lstDeg -lt 0) { $lstDeg += 360.0 }
    $lstHours      = $lstDeg / 15.0
    $siderealPhase = ($lstDeg * [Math]::PI) / 180.0

    # 3. DELTA-BAND HARMONIC OSCILLATOR MATRIX (0.5 Hz - 4.0 Hz)
    $tSecs      = $nowUtc.TimeOfDay.TotalSeconds
    $deltaBands = @(0.5, 1.0, 1.5, 2.5, 4.0)
    $waveMatrix = @(
        foreach ($hz in $deltaBands) {
            $omega    = 2.0 * [Math]::PI * $hz
            $theta    = ($omega * $tSecs) + $siderealPhase
            $ampReal  = [Math]::Round([Math]::Cos($theta), 6)
            $ampImag  = [Math]::Round([Math]::Sin($theta), 6)
            $periodMs = [Math]::Round((1000.0 / $hz), 2)
            [ordered]@{
                Band_Hz   = "{0:N1} Hz" -f $hz
                Period_ms = "$periodMs ms"
                Cos_Real  = $ampReal
                Sin_Imag  = $ampImag
                Coherence = [Math]::Round(([Math]::Abs($ampReal) + [Math]::Abs($ampImag)) / 1.41421356, 4)
            }
        }
    )

    $SealPayload = [ordered]@{
        anchor_node        = "robdoenet.com"
        authority_domain   = "robdoe.com"
        entity             = "ROBDOE PTY TLD"
        sector_coordinates = "Sussex Inlet NSW ($LatitudeDeg, $LongitudeDeg)"
        timestamp_utc      = $utcIso
        gregorian_cycle    = [ordered]@{
            year             = $year
            leap_year        = $isLeap
            day_of_year      = [Math]::Round($dayOfYear, 4)
            year_progress_pct = $gregProgress
            solar_arc_7200   = "$solarArc7200 / 7200"
        }
        sidereal_cydian_cycle = [ordered]@{
            julian_date       = [Math]::Round($julianDate, 6)
            gmst_degrees      = [Math]::Round($gmstDeg, 4)
            local_sidereal_deg = [Math]::Round($lstDeg, 4)
            local_sidereal_hr = [Math]::Round($lstHours, 4)
        }
        delta_oscillator_matrix = $waveMatrix
    }

    $Canonical = $SealPayload | ConvertTo-Json -Depth 5 -Compress
    $StateHash = Get-Sha256Hex -Text $Canonical
    $SealPayload["delta_cydian_sig"] = "espVmark-DELTA:" + $StateHash

    $OutFile = "C:\RobclawD\ROBDOENET_DELTA_CYDIAN_SEAL.json"
    $FinalJson = $SealPayload | ConvertTo-Json -Depth 5
    $FinalJson | Set-Content -Path $OutFile -Encoding UTF8

    if (Test-Path "C:\Users\xyoai\BioMerkleOracle") {
        $FinalJson | Set-Content -Path "C:\Users\xyoai\BioMerkleOracle\ROBDOENET_DELTA_CYDIAN_SEAL.json" -Encoding UTF8
    }

    $LedgerFile = "C:\RobclawD\Matrix-Ledger\MATRIX_JURY_LOGS.json"
    if (Test-Path (Split-Path -Parent $LedgerFile)) {
        $logLine = ([ordered]@{ time = $utcIso; event = "DELTA_CYDIAN_SEALED"; jd = [Math]::Round($julianDate, 4); lst_deg = [Math]::Round($lstDeg, 2); sig = $StateHash } | ConvertTo-Json -Compress)
        Add-Content -Path $LedgerFile -Value $logLine -Encoding UTF8
    }

    $esc = [char]27
    Write-Host "$esc[38;5;39m================================================================================$esc[0m"
    Write-Host "$esc[38;5;226m ROBDOENET.COM // DELTA-BAND (0.5-4Hz) + SIDEREAL/GREGORIAN ENGINE LOCKED$esc[0m"
    Write-Host "$esc[38;5;39m================================================================================$esc[0m"
    Write-Host " Gregorian Cycle    : Year $year | Day $([Math]::Round($dayOfYear, 2))/$daysInYear ($gregProgress%) | Arc: $solarArc7200/7200"
    Write-Host " Sidereal (Cydian)  : JD $([Math]::Round($julianDate, 5)) | GMST: $([Math]::Round($gmstDeg, 2)) deg | Local ($LongitudeDeg E): $([Math]::Round($lstDeg, 2)) deg"
    Write-Host " Delta Engine Seal  : espVmark-DELTA:$($StateHash.Substring(0,24))..." -ForegroundColor Green
    Write-Host " Locked & Mirrored  : $OutFile"
    Write-Host "$esc[38;5;39m--------------------------------------------------------------------------------$esc[0m"
    $waveMatrix | ForEach-Object { [PSCustomObject]$_ } | Format-Table -AutoSize
    Write-Host "$esc[38;5;39m================================================================================$esc[0m"
}

Set-Alias -Name "robdoe.delta"  -Value Invoke-RobdoeNetDeltaCydian -Scope Global -Force
Set-Alias -Name "robdoe.cydian" -Value Invoke-RobdoeNetDeltaCydian -Scope Global -Force
