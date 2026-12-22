#Requires -Version 5.1
# C:\RobclawD Great Year Precession + Monthly Lunar Reset + Circadian-Bioelectric + Hydraulic Drip-Feed Seal
$ErrorActionPreference = 'Stop'

# 0. Environment, Foundry & Workspace Paths
$FoundryBin = Join-Path $env:USERPROFILE '.foundry\bin'
if ((Test-Path -LiteralPath $FoundryBin) -and ($env:Path -notlike "*$FoundryBin*")) {
    $env:Path = "$FoundryBin;$env:Path"
}

$RobclawDir  = 'C:\RobclawD'
$ChainDir    = 'C:\RobclawD\robdoenet_chain'
$TronGridDir = 'C:\Tron-grid'
$RpcUrl      = 'http://127.0.0.1:8545'
$AnvilKey    = '0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80'

$WitnessTxt  = Join-Path $ChainDir 'deployed_witness_address.txt'
$WitnessAddr = if (Test-Path -LiteralPath $WitnessTxt) { (Get-Content -LiteralPath $WitnessTxt -Raw).Trim() } else { '0xCf7Ed3AccA5a467e9e704C703E8D87F634fB0Fc9' }

$Utf8NoBom   = New-Object System.Text.UTF8Encoding($false)
$Sha         = [System.Security.Cryptography.SHA256]::Create()
function Get-H([string]$s) { ([BitConverter]::ToString($Sha.ComputeHash($Utf8NoBom.GetBytes($s))) -replace '-','').ToLowerInvariant() }

# 1. Great Year Precession, Foundational Seeds & Monthly Lunar Constants
$Seeds            = @(0.034, 0.052, 0.75, 0.15)
$ArcSecondsCircle = 1296000.0
$Seed052          = 0.052
$PrecessionRate   = 50.2
$GreatYearCycles  = 25920.0
$ObservedGreatYr  = [Math]::Round($ArcSecondsCircle / $PrecessionRate, 4)
$PrecessionDrift  = [Math]::Round($GreatYearCycles - $ObservedGreatYr, 4)
$LunarCycleDays   = 29.53059
$TwoPi            = 2.0 * [Math]::PI

# 2. Load Live Circadian-Bioelectric Bridge & Hydraulic Drip-Feed Telemetry
$CircadianFile = Join-Path $RobclawDir 'CIRCADIAN_BIOELECTRIC_BRIDGE_SEAL.json'
$PiezoFile     = Join-Path $TronGridDir 'telemetry\PIEZO_CYDIAN_DRIPFEED_LIVE.json'

$CircadianSeal = if (Test-Path -LiteralPath $CircadianFile) {
    '0x' + (Get-H ([System.IO.File]::ReadAllText($CircadianFile, $Utf8NoBom)))
} else {
    '0x4729a5e72fc46822c7c26c74a08018cf886fe3367017fffc5c9fa90008ee6e06'
}

$CurrentSoil = $Seeds[2]
$LineKpa     = 148.50
$OrderR      = 0.999969
if (Test-Path -LiteralPath $PiezoFile) {
    $pz = Get-Content -LiteralPath $PiezoFile -Raw | ConvertFrom-Json
    $CurrentSoil = [double]$pz.soil_moisture
    $LineKpa     = [double]$pz.line_pressure_kpa
    $OrderR      = [double]$pz.kuramoto_order_r
}

# 3. Compute Precession Carrier, Monthly Reset Phase & Irrigation Flow Coupling
$NowLocal      = Get-Date
$NowUtc        = $NowLocal.ToUniversalTime()
$DayFrac       = $NowUtc.DayOfYear + ($NowUtc.Hour / 24.0) + ($NowUtc.Minute / 1440.0)

$PrecessTheta  = $TwoPi * (($DayFrac / 365.2422) * ($PrecessionRate / $GreatYearCycles))
$BaseRatio     = ($ArcSecondsCircle / $GreatYearCycles) + $Seed052
$PrecessCarrier= [Math]::Round($BaseRatio * ($PrecessionRate / 50.0) * (1.0 + ($Seed052 * [Math]::Cos($PrecessTheta))), 6)
$ArcHarmonicHz = [Math]::Round(($ArcSecondsCircle / 1000.0) * $Seed052 * (1.0 + ($PrecessionRate / $GreatYearCycles)), 6)

# 29.53-Day Monthly Synodic Wave & Reset Gate
$LunarPhase    = ($DayFrac % $LunarCycleDays) / $LunarCycleDays
$LunarTheta    = $TwoPi * $LunarPhase
$IsMonthlyReset= ($LunarPhase -ge 0.96 -or $LunarPhase -le 0.04)
$CycleState    = if ($IsMonthlyReset) { 'MONTHLY_RESET_FLUSH' } else { 'HARMONIC_FLOW_BUILD' }

# Piezo-Quartz & Hydraulic Drip-Feed Flow Modulation
$PiezoStrain   = [Math]::Abs([Math]::Cos($PrecessTheta) * $Seeds[2] + [Math]::Sin($LunarTheta) * $Seeds[3])
$PiezoVolts    = [Math]::Round($PiezoStrain * 18.0 * (1.0 + $Seed052), 4)
$FlowRateMlMin = if ($IsMonthlyReset) {
    [Math]::Round(24.0 * (1.0 + $Seed052), 2)
} elseif ($CurrentSoil -lt $Seeds[2]) {
    [Math]::Round(12.5 * $OrderR * (1.0 + $Seeds[0]), 2)
} else {
    [Math]::Round(4.2 * $OrderR, 2)
}
$NextSoil      = [Math]::Round([Math]::Min(1.0, ($CurrentSoil * (1.0 - $Seeds[0])) + ($Seeds[2] * $Seeds[0]) + ($FlowRateMlMin * 0.0005)), 4)
$RegulatedKpa  = [Math]::Round(142.0 + ($PiezoVolts * 1.25) - ($FlowRateMlMin * 0.25), 2)
$ValveMode     = if ($IsMonthlyReset) { 'MONTHLY_PURGE_SYNC' } elseif ($FlowRateMlMin -gt 8.0) { 'LAMINAR_DRIP_ACTIVE' } else { 'MICRO_TRICKLE_LOCK' }

# 4. 7-Chakra Precession + Irrigation Harmonic Octave Mapping
$Chakras = @(
    @{ Name = 'EARTH-GROUND-ROOT'; BaseHz = 395.3576; Color = 'DarkRed' },
    @{ Name = 'HRV-PARASYMPATH';   BaseHz = 416.3235; Color = 'Red' },
    @{ Name = 'SOLAR-IGNITION';    BaseHz = 527.1434; Color = 'Yellow' },
    @{ Name = 'HEART-COHERENCE';   BaseHz = 637.9634; Color = 'Green' },
    @{ Name = 'THROAT-BROADCAST';  BaseHz = 739.7979; Color = 'Cyan' },
    @{ Name = 'GAMMA-COGNITIVE';   BaseHz = 850.6178; Color = 'Blue' },
    @{ Name = 'ALPHA-THETA-FLOW';  BaseHz = 961.4378; Color = 'Magenta' }
)

Write-Host "`n==============================================================================" -ForegroundColor Cyan
Write-Host " ROBDOE PTY TLD :: GREAT YEAR PRECESSION + MONTHLY RESET + IRRIGATION FLOW" -ForegroundColor White
Write-Host (" LOCAL AEDT: {0} | CARRIER: {1:N6}Hz | LUNAR: {2:P1} [{3}]" -f $NowLocal.ToString('yyyy-MM-dd HH:mm:ss'), $PrecessCarrier, $LunarPhase, $CycleState) -ForegroundColor Gray
Write-Host "==============================================================================`n" -ForegroundColor Cyan

$OctaveNodes = @()
foreach ($c in $Chakras) {
    $wovenHz = [Math]::Round($c.BaseHz + ($PrecessCarrier * $Seed052), 6)
    $lockPct = [Math]::Round(100.0 - ([Math]::Abs($PrecessCarrier - $BaseRatio) * $Seed052), 4)
    $OctaveNodes += [ordered]@{
        band         = $c.Name
        base_hz      = $c.BaseHz
        woven_hz     = $wovenHz
        precess_lock = $lockPct
    }
    Write-Host (" [WOVEN-FLOW] {0,-18} | {1,10:N4}Hz <-> {2,10:N4}Hz | LOCK: {3:N4}%" -f `
        $c.Name, $c.BaseHz, $wovenHz, $lockPct) -ForegroundColor $c.Color
}

# 5. Seal Unified Precession-Irrigation JSON & Anchor on RobDoeWitness
$UtcNow      = $NowUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
$PrecessRoot = '0x' + (Get-H "1296000|0.052|50.2|25920|$PrecessCarrier|$ArcHarmonicHz|$LunarPhase")
$PlumbRoot   = '0x' + (Get-H "FLOW:$FlowRateMlMin|KPA:$RegulatedKpa|SOIL:$NextSoil|VALVE:$ValveMode")
$MasterSeal  = '0x' + (Get-H "ROBDOE-PTY-TLD|PRECESS-FLOW|$UtcNow|$PrecessRoot|$PlumbRoot|$CircadianSeal")

$WitnessTx = 'LOCAL_SEALED'
try {
    $PrevEAP = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $wOut    = (& cast.exe send $WitnessAddr 'recordWitness(bytes32,bytes32,bytes32)' $PrecessRoot $MasterSeal $PlumbRoot --rpc-url $RpcUrl --private-key $AnvilKey --json 2>&1 | Out-String)
    $ErrorActionPreference = $PrevEAP
    if ($wOut -match '"transactionHash"') {
        $WitnessTx = ($wOut | ConvertFrom-Json).transactionHash
    }
} catch {
    $WitnessTx = 'ANVIL_OFFLINE'
}

$Payload = [ordered]@{
    authority            = 'ROBDOE PTY TLD'
    domain_anchor        = 'precession-flow.tron-grid.pty'
    timestamp_utc        = $UtcNow
    arc_seconds_circle   = $ArcSecondsCircle
    foundational_seed    = $Seed052
    precession_arcsec_yr = $PrecessionRate
    platonic_great_year  = $GreatYearCycles
    observed_great_year  = $ObservedGreatYr
    precession_delta_yr  = $PrecessionDrift
    base_ratio_hz        = $BaseRatio
    precess_carrier_hz   = $PrecessCarrier
    arc_harmonic_hz      = $ArcHarmonicHz
    lunar_cycle_phase    = [Math]::Round($LunarPhase, 6)
    cycle_mode           = $CycleState
    irrigation_flow      = [ordered]@{
        piezo_volts        = $PiezoVolts
        line_pressure_kpa  = $RegulatedKpa
        flow_rate_ml_min   = $FlowRateMlMin
        soil_moisture      = $NextSoil
        valve_mode         = $ValveMode
    }
    circadian_seal_ref   = $CircadianSeal
    precession_root      = $PrecessRoot
    plumbing_root        = $PlumbRoot
    master_seal          = $MasterSeal
    witness_tx           = $WitnessTx
    octave_nodes         = $OctaveNodes
}

$JsonRaw  = $Payload | ConvertTo-Json -Depth 5
$JsonSha  = '0x' + (Get-H $JsonRaw)
$OutRob   = Join-Path $RobclawDir 'GREAT_YEAR_PRECESSION_SEAL.json'
$OutGrid  = Join-Path $TronGridDir 'telemetry\GREAT_YEAR_PRECESSION_SEAL.json'

[System.IO.File]::WriteAllText($OutRob, $JsonRaw, $Utf8NoBom)
[System.IO.File]::WriteAllText("$OutRob.sha256", "$JsonSha  GREAT_YEAR_PRECESSION_SEAL.json`n", $Utf8NoBom)
if (Test-Path -LiteralPath (Split-Path $OutGrid -Parent)) {
    [System.IO.File]::WriteAllText($OutGrid, $JsonRaw, $Utf8NoBom)
}

Write-Host "`n==============================================================================" -ForegroundColor Cyan
Write-Host (" [IRRIGATION FLOW] {0:N2} mL/min @ {1:N2} kPa | Soil: {2:P1} [{3}]" -f $FlowRateMlMin, $RegulatedKpa, $NextSoil, $ValveMode) -ForegroundColor Green
Write-Host (" [PRECESS CARRIER] {0:N6} Hz | ARC HARMONIC: {1:N6} Hz" -f $PrecessCarrier, $ArcHarmonicHz) -ForegroundColor Yellow
Write-Host (" [MASTER SEAL    ] {0}" -f $MasterSeal) -ForegroundColor White
Write-Host (" [WITNESS TX     ] {0}" -f $WitnessTx) -ForegroundColor Magenta
Write-Host "==============================================================================" -ForegroundColor Cyan

# 6. Commit & Push Seal to RobclawD-Monolith (ladbot remote)
if (Test-Path -LiteralPath (Join-Path $RobclawDir '.git')) {
    Push-Location $RobclawDir
    $UtcTag  = $NowUtc.ToString('yyyyMMdd-HHmmss')
    $TagName = "precession-flow-$UtcTag"
    git add GREAT_YEAR_PRECESSION_SEAL.json GREAT_YEAR_PRECESSION_SEAL.json.sha256
    if (git status --porcelain) {
        git commit -m "ROBDOE PTY TLD: Seal Great Year Precession + Monthly Reset + Irrigation Flow ($UtcTag)"
        git tag -a $TagName -m "Great Year Precession & Flow seal ($UtcTag) | Master: $MasterSeal"
        git push ladbot sovereign-lfs-0.05
        git push ladbot $TagName
        Write-Host "[PUSHED] RobclawD-Monolith -> sovereign-lfs-0.05 + tag $TagName" -ForegroundColor Green
    }
    Pop-Location
}
$Sha.Dispose()
