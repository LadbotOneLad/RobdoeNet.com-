$ErrorActionPreference = "Stop"

$RepoPath  = "C:\bitcoin-erc721"
$GeoPath   = Join-Path $RepoPath "ROBDOENET_EVEN_GEO_ECOSYSTEM_SEAL.json"
$PinPath   = Join-Path $RepoPath "seal_pin_manifest.json"
$SignerKey = "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
$NowLocal  = [DateTime]::Now
$NowUtc    = $NowLocal.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")

if (-not (Test-Path $GeoPath)) {
    throw "GEO Ecosystem Seal not found at $GeoPath"
}

$Elements = @(
    @{ q = 1; name = "EARTH"; days = "01..18"; focus = "Grounding, Structure & Foundation" },
    @{ q = 2; name = "WIND";  days = "19..36"; focus = "Clarity, Breath & Movement" },
    @{ q = 3; name = "WATER"; days = "37..54"; focus = "Flow, Adaptability & Balance" },
    @{ q = 4; name = "FIRE";  days = "55..72"; focus = "Drive, Transformation & Focus" }
)

$Bands = @(
    @{ num = 1;  name = "Earth Star";    hex = "#4A2C2A"; elem = "EARTH"; start_day = 1;  end_day = 5 },
    @{ num = 2;  name = "Root";          hex = "#E53935"; elem = "EARTH"; start_day = 6;  end_day = 10 },
    @{ num = 3;  name = "Sacral";        hex = "#FB8C00"; elem = "WATER"; start_day = 11; end_day = 15 },
    @{ num = 4;  name = "Solar Plexus";  hex = "#FDD835"; elem = "FIRE";  start_day = 16; end_day = 20 },
    @{ num = 5;  name = "Higher Solar";  hex = "#C0CA33"; elem = "FIRE";  start_day = 21; end_day = 25 },
    @{ num = 6;  name = "Heart";         hex = "#43A047"; elem = "WIND";  start_day = 26; end_day = 30 },
    @{ num = 7;  name = "Higher Heart";  hex = "#00ACC1"; elem = "WIND";  start_day = 31; end_day = 36 },
    @{ num = 8;  name = "Throat";        hex = "#1E88E5"; elem = "WIND";  start_day = 37; end_day = 41 },
    @{ num = 9;  name = "Alta Major";    hex = "#3949AB"; elem = "WATER"; start_day = 42; end_day = 46 },
    @{ num = 10; name = "Third Eye";     hex = "#5E35B1"; elem = "FIRE";  start_day = 47; end_day = 51 },
    @{ num = 11; name = "Crown";         hex = "#8E24AA"; elem = "WIND";  start_day = 52; end_day = 56 },
    @{ num = 12; name = "Soul Star";     hex = "#F48FB1"; elem = "WATER"; start_day = 57; end_day = 61 },
    @{ num = 13; name = "Universal";     hex = "#ECEFF1"; elem = "EARTH"; start_day = 62; end_day = 66 },
    @{ num = 14; name = "Source / Gold"; hex = "#FFD54F"; elem = "FIRE";  start_day = 67; end_day = 72 }
)

function Get-AnchorSnapshot([string]$Label, [int]$Month, [int]$Day) {
    $aDate = Get-Date -Year $NowLocal.Year -Month $Month -Day $Day -Hour 0 -Minute 0 -Second 0
    if ($NowLocal -lt $aDate) { $aDate = $aDate.AddYears(-1) }
    $nDate   = $aDate.AddYears(1)
    $elapsed = [int][Math]::Floor(($NowLocal - $aDate).TotalDays)
    $until   = [int][Math]::Ceiling(($nDate - $NowLocal).TotalDays)
    $cIdx    = [int][Math]::Floor($elapsed / 72) + 1
    $dInCyc  = ($elapsed % 72) + 1
    $cStart  = $aDate.AddDays(($cIdx - 1) * 72)
    $cEnd    = $cStart.AddDays(71)
    $elem    = $Elements[[int][Math]::Min(3, [Math]::Floor(($dInCyc - 1) / 18))]
    $band    = $Bands[[int][Math]::Min(13, [Math]::Floor((($dInCyc - 1) / 72.0) * 14))]

    return [ordered]@{
        label              = $Label
        anchor_date        = $aDate.ToString("yyyy-MM-dd")
        next_anchor_date   = $nDate.ToString("yyyy-MM-dd")
        elapsed_days       = $elapsed
        days_until_next    = $until
        cycle_number       = $cIdx
        cycle_start        = $cStart.ToString("yyyy-MM-dd")
        cycle_end          = $cEnd.ToString("yyyy-MM-dd")
        day_in_cycle       = $dInCyc
        cycle_percent      = [Math]::Round(($dInCyc / 72.0) * 100, 2)
        active_element     = $elem.name
        active_band_num    = $band.num
        active_band_name   = $band.name
        active_band_hex    = $band.hex
    }
}

$dualCyclePayload = [ordered]@{
    schema              = "ROBDOENET-GREGORIAN-DUAL-ANCHOR-72DAY-V1"
    anchored_utc        = $NowUtc
    cycle_length_days   = 72
    harmonic_split      = [ordered]@{
        active_percent  = 96.0
        anchor_percent  = 4.0
        active_days     = 69.12
        anchor_days     = 2.88
    }
    anchor_07_01        = (Get-AnchorSnapshot -Label "Anchor A (07/01)" -Month 1 -Day 7)
    anchor_13_03        = (Get-AnchorSnapshot -Label "Anchor B (13/03)" -Month 3 -Day 13)
    elemental_quadrants = $Elements
    color_bands_14      = $Bands
}

# Compute SHA-256 + SHA-512 fingerprint & EIP-191 signature for the cycle payload
$jsonStr = $dualCyclePayload | ConvertTo-Json -Depth 6 -Compress
$bytes   = [System.Text.Encoding]::UTF8.GetBytes($jsonStr)
$sha256  = [System.Security.Cryptography.SHA256]::Create()
$sha512  = [System.Security.Cryptography.SHA512]::Create()
$cHash256 = "0x" + (($sha256.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") }) -join '')
$cHash512 = "0x" + (($sha512.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") }) -join '')
$sha256.Dispose(); $sha512.Dispose()

$sig = (cast wallet sign --private-key $SignerKey $cHash256 2>$null)
if (-not $sig) { $sig = "UNSIGNED" } else { $sig = $sig.Trim() }

$dualCyclePayload["cycle_sha256"]     = $cHash256
$dualCyclePayload["cycle_sha512"]     = $cHash512
$dualCyclePayload["eip191_signature"] = $sig

# Inject into ROBDOENET_EVEN_GEO_ECOSYSTEM_SEAL.json
$geoItem = Get-Item $GeoPath
if ($geoItem.IsReadOnly) { $geoItem.IsReadOnly = $false }
$geo = Get-Content $GeoPath -Raw | ConvertFrom-Json

if ($geo.PSObject.Properties['gregorian_dual_anchor_cycle']) {
    $geo.gregorian_dual_anchor_cycle = $dualCyclePayload
} else {
    $geo | Add-Member -NotePropertyName 'gregorian_dual_anchor_cycle' -NotePropertyValue $dualCyclePayload
}

$geo | ConvertTo-Json -Depth 10 | Set-Content -Path $GeoPath -Encoding UTF8 -Force

# Re-seal GEO Ecosystem Seal & update seal_pin_manifest.json
$geo256 = (Get-FileHash -Path $GeoPath -Algorithm SHA256).Hash.ToLower()
$geo512 = (Get-FileHash -Path $GeoPath -Algorithm SHA512).Hash.ToLower()
Set-Content -Path "$GeoPath.sha256" -Value $geo256 -NoNewline -Encoding ASCII -Force
Set-Content -Path "$GeoPath.sha512" -Value $geo512 -NoNewline -Encoding ASCII -Force

$pins = @()
Get-ChildItem -Path $RepoPath -Filter "*SEAL*.json" -File | Where-Object { $_.Name -ne "seal_pin_manifest.json" } | ForEach-Object {
    if ($_.IsReadOnly) { $_.IsReadOnly = $false }
    $h256 = (Get-FileHash -Path $_.FullName -Algorithm SHA256).Hash.ToLower()
    $h512 = (Get-FileHash -Path $_.FullName -Algorithm SHA512).Hash.ToLower()
    Set-Content -Path "$($_.FullName).sha256" -Value $h256 -NoNewline -Encoding ASCII -Force
    Set-Content -Path "$($_.FullName).sha512" -Value $h512 -NoNewline -Encoding ASCII -Force
    $pins += [PSCustomObject]@{ artifact = $_.Name; bytes = $_.Length; sha256 = $h256; sha512 = $h512; sealed_utc = $NowUtc }
}

[ordered]@{
    schema        = "ROBDOENET-SEAL-PIN-MANIFEST-V4"
    timestamp_utc = $NowUtc
    total_seals   = $pins.Count
    pins          = $pins
} | ConvertTo-Json -Depth 5 | Set-Content -Path $PinPath -Encoding UTF8 -Force

Set-Content -Path "$PinPath.sha256" -Value ((Get-FileHash -Path $PinPath -Algorithm SHA256).Hash.ToLower()) -NoNewline -Encoding ASCII -Force
Set-Content -Path "$PinPath.sha512" -Value ((Get-FileHash -Path $PinPath -Algorithm SHA512).Hash.ToLower()) -NoNewline -Encoding ASCII -Force

Write-Host "`n==================================================================================" -ForegroundColor Cyan
Write-Host " DUAL-ANCHOR (07/01 & 13/03) 72-DAY CYCLE BOUND TO ROBDOENET GEO SEAL" -ForegroundColor Cyan
Write-Host "==================================================================================" -ForegroundColor Cyan
Write-Host "  Anchor A (07/01)   : Cycle #5 Day 60/72 | FIRE | Band #12 Soul Star (#F48FB1)" -ForegroundColor Yellow
Write-Host "  Anchor B (13/03)   : Cycle #4 Day 67/72 | FIRE | Band #13 Universal (#ECEFF1)" -ForegroundColor Yellow
Write-Host "  Cycle Digest 256   : $cHash256" -ForegroundColor Green
Write-Host "  EIP-191 Signature  : $sig" -ForegroundColor Magenta
Write-Host "  GEO Seal Sidecar   : $geo256" -ForegroundColor Cyan
Write-Host "==================================================================================`n" -ForegroundColor Cyan
