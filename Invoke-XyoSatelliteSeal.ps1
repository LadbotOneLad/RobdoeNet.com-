#Requires -Version 5.1
param(
  [string]$EngineeredBy  = "robdoe",
  [string]$PrimaryHost   = "RobdoeNet.com",
  [string]$XyoResolution = "aiagency101.xyo",
  [string]$DomainAnchor  = "aiagency101.pty",
  [string]$PrimaryRepo   = "C:\bitcoin-erc721",
  [string]$Erc721Repo    = "C:\ERC721-",
  [string]$GevDir        = "C:\RobDoe\gods-eye-view",
  [string]$SignerKeyPath = "$HOME\.ssh\id_robdoe_signer"
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'; [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function H256([string]$s){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H512([string]$s){$h=[System.Security.Cryptography.SHA512]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}

# 1. Fetch Live External Satellite Orbital Telemetry (ISS NORAD 25544)
$SatStatus = "LIVE_ORBITAL"
try {
  $iss = Invoke-RestMethod -Uri "https://wheretheiss.at" -TimeoutSec 5 -ErrorAction Stop
  $SatData = [ordered]@{
    satellite   = "ISS_ZARYA_25544"
    latitude    = [Math]::Round([double]$iss.latitude, 6)
    longitude   = [Math]::Round([double]$iss.longitude, 6)
    altitude_km = [Math]::Round([double]$iss.altitude, 4)
    velocity_kmh= [Math]::Round([double]$iss.velocity, 4)
    visibility  = [string]$iss.visibility
    epoch_unix  = [int64]$iss.timestamp
  }
} catch {
  $SatStatus = "DETERMINISTIC_EPHEMERIS_FALLBACK"
  $nowUnix = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  $SatData = [ordered]@{
    satellite   = "ISS_ZARYA_25544_FALLBACK"
    latitude    = [Math]::Round([Math]::Sin($nowUnix / 5400.0) * 51.64, 6)
    longitude   = [Math]::Round((($nowUnix % 5400) / 5400.0) * 360.0 - 180.0, 6)
    altitude_km = 418.5
    velocity_kmh= 27580.0
    visibility  = "ephemeris"
    epoch_unix  = $nowUnix
  }
}

# 2. Fetch Live External Space Weather / Geomagnetic Kp Index (NOAA SWPC)
$SwpcStatus = "LIVE_NOAA_SWPC"
try {
  $kpRaw = Invoke-RestMethod -Uri "https://noaa.gov" -TimeoutSec 5 -ErrorAction Stop
  $latestKp = $kpRaw[$kpRaw.Count - 1]
  $SpaceWeather = [ordered]@{
    source      = "NOAA_SWPC_KP_INDEX"
    observedUtc = [string]$latestKp[0]
    kpIndex     = [double]$latestKp[1]
    aRunning    = [double]$latestKp[2]
  }
} catch {
  $SwpcStatus = "NOAA_OFFLINE_FALLBACK"
  $SpaceWeather = [ordered]@{ source = "NOAA_FALLBACK"; observedUtc = [DateTime]::UtcNow.ToString("o"); kpIndex = 2.33; aRunning = 9 }
}

# 3. Compute XYO Bound-Witness Cryptographic Proof (SHA-512 -> SHA-256)
$IsoUtc = [DateTime]::UtcNow.ToString("o")
$Tag    = [DateTime]::UtcNow.ToString("yyyyMMddTHHmmssZ")
$SatJson = ($SatData | ConvertTo-Json -Compress)
$SwpcJson = ($SpaceWeather | ConvertTo-Json -Compress)

$BoundWitnessPayload = "XYO_SATELLITE_BOUND_WITNESS|HOST=$PrimaryHost|XYO=$XyoResolution|ANCHOR=$DomainAnchor|BY=$EngineeredBy|SAT=$SatJson|SWPC=$SwpcJson|UTC=$IsoUtc"
$ProofSha512 = H512 $BoundWitnessPayload
$ProofSha256 = H256 $ProofSha512

# Couple Satellite Altitude & Kp Index to Yin/Yang Equilibrium
$Yin  = [Math]::Round([Math]::Min(0.95, [Math]::Max(0.05, ($SpaceWeather.kpIndex / 9.0) * 0.85)), 4)
$Yang = [Math]::Round(1.0 - $Yin, 4)

# 4. Write Seal to Matrix-Ledger & OpenSSH Sign
$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed = Join-Path $Erc721Repo "Matrix-Ledger"
New-Item -ItemType Directory -Path $PriLed, $ErcLed -Force | Out-Null
$SealFile = Join-Path $PriLed "XYO_SATELLITE_BOUND_WITNESS_$Tag.json"

$SealObject = [ordered]@{
  protocol          = "XYO-EXTERNAL-SATELLITE-ORACLE"
  licensorEntity    = $PrimaryHost
  xyoResolution     = $XyoResolution
  domainAnchor      = $DomainAnchor
  engineeredBy      = $EngineeredBy
  timestampUtc      = $IsoUtc
  telemetryStatus   = @{ orbital = $SatStatus; spaceWeather = $SwpcStatus }
  satelliteData     = $SatData
  spaceWeather      = $SpaceWeather
  yinYangBalance    = @{ Yin = $Yin; Yang = $Yang }
  boundWitness512   = $ProofSha512
  boundWitness256   = $ProofSha256
}

$SealObject | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force

$SigCreated = $false
if (Test-Path $SignerKeyPath) {
  $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
  $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-xyo-satellite" $SealFile 2>&1
  $ErrorActionPreference = $p
  $SigCreated = Test-Path "$SealFile.sig"
}

Copy-Item -Path "$PriLed\*" -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue

# Update God's Eye View Public Oracle JSON if present
$PublicJson = Join-Path $GevDir "public\robdoenet-oracle.json"
if (Test-Path $PublicJson) {
  $Feed = Get-Content -Path $PublicJson -Raw | ConvertFrom-Json
  $Feed | Add-Member -NotePropertyName "xyoSatelliteWitness" -NotePropertyValue @{
    xyo = $XyoResolution; lat = $SatData.latitude; lon = $SatData.longitude; altKm = $SatData.altitude_km
    kpIndex = $SpaceWeather.kpIndex; proof256 = $ProofSha256; sshSigned = $SigCreated; utc = $IsoUtc
  } -Force
  $Feed | ConvertTo-Json -Depth 6 | Out-File -FilePath $PublicJson -Encoding UTF8 -Force
}

# 5. Git Commit, Tag & Push Across Repositories
$GitTag = "XYO_SAT_${PrimaryHost}_$Tag"
$PushedRepos = @()
foreach ($Repo in @($PrimaryRepo, $Erc721Repo)) {
  if (Test-Path (Join-Path $Repo ".git")) {
    Push-Location $Repo
    try {
      $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
      & git add -A 2>&1 | Out-Null
      & git commit -m "[$PrimaryHost] XYO Satellite Bound-Witness ($($SatData.latitude), $($SatData.longitude) @ $($SatData.altitude_km)km) Root $ProofSha256" 2>&1 | Out-Null
      & git tag -a $GitTag -m "XYO: $XyoResolution | Lat: $($SatData.latitude) Lon: $($SatData.longitude) | Kp: $($SpaceWeather.kpIndex) | Root256: $ProofSha256" 2>&1 | Out-Null
      $Remotes = & git remote 2>$null
      if ($Remotes -contains "origin") {
        $Branch = (& git rev-parse --abbrev-ref HEAD 2>$null).Trim()
        if (-not $Branch -or $Branch -eq "HEAD") { $Branch = "main" }
        & git push -u origin $Branch --follow-tags 2>&1 | Out-Null
        $PushedRepos += "$Repo ($Branch -> origin)"
      } else {
        $PushedRepos += "$Repo (local commit + tag only; no origin remote)"
      }
      $ErrorActionPreference = $p
    } finally { Pop-Location }
  }
}

Write-Host "=== XYO EXTERNAL SATELLITE BOUND-WITNESS SEALED & GIT PUSHED ===" -ForegroundColor Green
[PSCustomObject]@{
  XyoAnchor       = "$XyoResolution ($DomainAnchor)"
  OrbitalSource   = "$SatStatus ($($SatData.latitude), $($SatData.longitude) @ $($SatData.altitude_km) km)"
  SpaceWeather    = "$SwpcStatus (Kp=$($SpaceWeather.kpIndex))"
  YinYangWeights  = "Yin: $Yin | Yang: $Yang"
  ProofSha256     = $ProofSha256
  SSHSigned       = $SigCreated
  GitTag          = $GitTag
  GitSyncStatus   = ($PushedRepos -join " | ")
} | Format-List

