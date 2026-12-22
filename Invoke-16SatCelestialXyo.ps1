#Requires -Version 5.1
param(
  [string]$EngineeredBy    = "robdoe",
  [string]$PrimaryHost     = "RobdoeNet.com",
  [string]$XyoLedgerAnchor = "aiagency101.xyo",
  [string]$RegionCode      = "AU_NSW_HORNSBY_33.7S_151.1E",
  [double]$ObserverLatDeg  = -33.7000,
  [double]$ObserverLonDeg  = 151.1000,
  [string]$PrimaryRepo     = "C:\bitcoin-erc721",
  [string]$Erc721Repo      = "C:\ERC721-",
  [string]$SignerKeyPath   = "$HOME\.ssh\id_robdoe_signer",
  [switch]$GitPush
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function H256Bytes([byte[]]$b){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash($b)) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H512Bytes([byte[]]$b){$h=[System.Security.Cryptography.SHA512]::Create();try{([BitConverter]::ToString($h.ComputeHash($b)) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H256Str([string]$s){return H256Bytes ([Text.Encoding]::UTF8.GetBytes($s))}
function H512Str([string]$s){return H512Bytes ([Text.Encoding]::UTF8.GetBytes($s))}

# 1. Compute Live Bipolar Celestial Anchor: Crux (Southern Cross) + Polaris (North Pole Star)
$UtcNow     = [DateTime]::UtcNow
$IsoUtc     = $UtcNow.ToString("o")
$Tag        = $UtcNow.ToString("yyyyMMddTHHmmssZ")
$J2000Epoch = [DateTime]::new(2000, 1, 1, 12, 0, 0, [DateTimeKind]::Utc)
$DaysJ2000  = ($UtcNow - $J2000Epoch).TotalDays

# Greenwich Mean Sidereal Time (GMST) & Local Sidereal Time (LST) at Hornsby NSW (151.10E)
$GmstDeg = (280.46061837 + (360.98564736629 * $DaysJ2000)) % 360.0
if ($GmstDeg -lt 0) { $GmstDeg += 360.0 }
$LstDeg  = ($GmstDeg + $ObserverLonDeg) % 360.0
if ($LstDeg -lt 0) { $LstDeg += 360.0 }

$Deg2Rad = [Math]::PI / 180.0
$Rad2Deg = 180.0 / [Math]::PI
$LatRad  = $ObserverLatDeg * $Deg2Rad

function Get-CelestialHorizontal([string]$StarName, [double]$RaDeg, [double]$DecDeg) {
  $haDeg = ($LstDeg - $RaDeg) % 360.0
  if ($haDeg -lt 0) { $haDeg += 360.0 }
  $haRad  = $haDeg * $Deg2Rad
  $decRad = $DecDeg * $Deg2Rad

  $sinAlt = ([Math]::Sin($decRad) * [Math]::Sin($LatRad)) + ([Math]::Cos($decRad) * [Math]::Cos($LatRad) * [Math]::Cos($haRad))
  $altRad = [Math]::Asin([Math]::Max(-1.0, [Math]::Min(1.0, $sinAlt)))

  $cosAz = ([Math]::Sin($decRad) - ([Math]::Sin($altRad) * [Math]::Sin($LatRad))) / ([Math]::Cos($altRad) * [Math]::Cos($LatRad))
  $azRad = [Math]::Acos([Math]::Max(-1.0, [Math]::Min(1.0, $cosAz)))
  $azDeg = $azRad * $Rad2Deg
  if ([Math]::Sin($haRad) -gt 0) { $azDeg = 360.0 - $azDeg }

  return [PSCustomObject]@{
    Star        = $StarName
    RaDeg       = [Math]::Round($RaDeg, 5)
    DecDeg      = [Math]::Round($DecDeg, 5)
    HourAngleDeg= [Math]::Round($haDeg, 5)
    AltitudeDeg = [Math]::Round($altRad * $Rad2Deg, 5)
    AzimuthDeg  = [Math]::Round($azDeg, 5)
  }
}

# Acrux (Alpha Crucis — Foot of the Southern Cross) & Polaris (Alpha Ursae Minoris)
$CruxAnchor    = Get-CelestialHorizontal -StarName "CRUX_ACRUX_ALPHA_CRUCIS" -RaDeg 186.64958 -DecDeg -63.09906
$PolarisAnchor = Get-CelestialHorizontal -StarName "POLARIS_ALPHA_URSAE_MINORIS" -RaDeg 37.95456 -DecDeg 89.26411

$CelestialAxisPayload = "BIPOLAR_CELESTIAL_ANCHOR|LST=$([Math]::Round($LstDeg,6))|CRUX_ALT=$($CruxAnchor.AltitudeDeg)|CRUX_AZ=$($CruxAnchor.AzimuthDeg)|CRUX_HA=$($CruxAnchor.HourAngleDeg)|POLARIS_HA=$($PolarisAnchor.HourAngleDeg)|POLARIS_ALT=$($PolarisAnchor.AltitudeDeg)|UTC=$IsoUtc"
$CelestialAnchorHash  = H256Str $CelestialAxisPayload

# 2. Poll 16 Live Geostationary & Polar-Orbiting Satellite Channels (Zero Simulation)
function Get-S3ChannelSlice([string]$BucketHost, [string]$Prefix, [string]$SatLabel, [int]$ByteRange = 8192) {
  $listUrl = "https://${BucketHost}/?list-type=2&prefix=${Prefix}&max-keys=15"
  [xml]$xml = Invoke-RestMethod -Uri $listUrl -TimeoutSec 12 -ErrorAction Stop
  $items = if ($xml.ListBucketResult.PSObject.Properties["Contents"]) { @($xml.ListBucketResult.Contents) } else { @() }
  if ($items.Count -eq 0) { throw "SAT_ABORT: Zero live objects on $BucketHost ($Prefix)" }
  $latest = $items | Sort-Object LastModified -Descending | Select-Object -First 1
  $objUrl = "https://${BucketHost}/$($latest.Key)"

  $req = [System.Net.HttpWebRequest]::Create($objUrl)
  $req.Method = "GET"; $req.Timeout = 12000; $req.AddRange(0, ($ByteRange - 1))
  $resp = $req.GetResponse(); $st = $resp.GetResponseStream()
  $ms = New-Object System.IO.MemoryStream; $st.CopyTo($ms); $st.Dispose(); $resp.Close()
  $raw = $ms.ToArray(); $ms.Dispose()
  if ($raw.Length -eq 0) { throw "SAT_ABORT: 0 physical bytes from $objUrl" }

  return [PSCustomObject]@{
    Satellite = $SatLabel
    ObjectKey = [string]$latest.Key
    ETag      = ([string]$latest.ETag -replace '"','')
    Bytes     = $raw.Length
    PixHash   = (H256Bytes $raw)
  }
}

$HimHost  = "noaa-himawari9.s3." + "amazonaws.com"
$G18Host  = "noaa-goes18.s3." + "amazonaws.com"
$G16Host  = "noaa-goes16.s3." + "amazonaws.com"
$JpssHost = "noaa-nesdis-n20-pds.s3." + "amazonaws.com"
$SnppHost = "noaa-nesdis-snpp-pds.s3." + "amazonaws.com"
$N21Host  = "noaa-nesdis-n21-pds.s3." + "amazonaws.com"

$dSlash = $UtcNow.ToString("yyyy/MM/dd"); $dSlashPrev = $UtcNow.AddHours(-12).ToString("yyyy/MM/dd")
$dJday = "{0}/{1:D3}" -f $UtcNow.Year, $UtcNow.DayOfYear
$pU = $UtcNow.AddHours(-12); $dJdayPrev = "{0}/{1:D3}" -f $pU.Year, $pU.DayOfYear

$SatSpecs = @(
  @{ Id="SAT-01"; Name="HIMAWARI-9_AHI_FLDK";       Host=$HimHost;  P1="AHI-L1b-FLDK/$dSlash/";       P2="AHI-L1b-FLDK/$dSlashPrev/" },
  @{ Id="SAT-02"; Name="HIMAWARI-9_AHI_JAPAN";      Host=$HimHost;  P1="AHI-L1b-Japan/$dSlash/";      P2="AHI-L1b-Japan/$dSlashPrev/" },
  @{ Id="SAT-03"; Name="HIMAWARI-9_AHI_TARGET";     Host=$HimHost;  P1="AHI-L1b-Target/$dSlash/";     P2="AHI-L1b-Target/$dSlashPrev/" },
  @{ Id="SAT-04"; Name="GOES-18_ABI_RADF";          Host=$G18Host;  P1="ABI-L1b-RadF/$dJday/";        P2="ABI-L1b-RadF/$dJdayPrev/" },
  @{ Id="SAT-05"; Name="GOES-18_ABI_RADC";          Host=$G18Host;  P1="ABI-L1b-RadC/$dJday/";        P2="ABI-L1b-RadC/$dJdayPrev/" },
  @{ Id="SAT-06"; Name="GOES-18_ABI_RADM";          Host=$G18Host;  P1="ABI-L1b-RadM/$dJday/";        P2="ABI-L1b-RadM/$dJdayPrev/" },
  @{ Id="SAT-07"; Name="GOES-18_GLM_LCFA";          Host=$G18Host;  P1="GLM-L2-LCFA/$dJday/";         P2="GLM-L2-LCFA/$dJdayPrev/" },
  @{ Id="SAT-08"; Name="GOES-16_ABI_RADF";          Host=$G16Host;  P1="ABI-L1b-RadF/$dJday/";        P2="ABI-L1b-RadF/$dJdayPrev/" },
  @{ Id="SAT-09"; Name="GOES-16_ABI_RADC";          Host=$G16Host;  P1="ABI-L1b-RadC/$dJday/";        P2="ABI-L1b-RadC/$dJdayPrev/" },
  @{ Id="SAT-10"; Name="GOES-16_ABI_RADM";          Host=$G16Host;  P1="ABI-L1b-RadM/$dJday/";        P2="ABI-L1b-RadM/$dJdayPrev/" },
  @{ Id="SAT-11"; Name="GOES-16_GLM_LCFA";          Host=$G16Host;  P1="GLM-L2-LCFA/$dJday/";         P2="GLM-L2-LCFA/$dJdayPrev/" },
  @{ Id="SAT-12"; Name="NOAA-20_VIIRS_SDR";         Host=$JpssHost; P1="VIIRS-M15-SDR/$dSlash/";      P2="VIIRS-M15-SDR/$dSlashPrev/" },
  @{ Id="SAT-13"; Name="NOAA-20_ATMS_SDR";          Host=$JpssHost; P1="ATMS-SDR/$dSlash/";           P2="ATMS-SDR/$dSlashPrev/" },
  @{ Id="SAT-14"; Name="SUOMI-NPP_VIIRS_SDR";       Host=$SnppHost; P1="VIIRS-M15-SDR/$dSlash/";      P2="VIIRS-M15-SDR/$dSlashPrev/" },
  @{ Id="SAT-15"; Name="NOAA-21_VIIRS_SDR";         Host=$N21Host;  P1="VIIRS-M15-SDR/$dSlash/";      P2="VIIRS-M15-SDR/$dSlashPrev/" }
)

$SatLeaves = [System.Collections.Generic.List[object]]::new()
$TotalSatBytes = 0

for ($i = 0; $i -lt $SatSpecs.Count; $i++) {
  $sp = $SatSpecs[$i]
  try { $res = Get-S3ChannelSlice -BucketHost $sp.Host -Prefix $sp.P1 -SatLabel $sp.Name }
  catch { $res = Get-S3ChannelSlice -BucketHost $sp.Host -Prefix $sp.P2 -SatLabel $sp.Name }

  $TotalSatBytes += $res.Bytes
  $r = [Math]::Floor($i / 4); $c = $i % 4
  $leafHash = H256Str "XYO_LEDGER=$XyoLedgerAnchor|CELESTIAL=$CelestialAnchorHash|SAT=$($sp.Name)|ETAG=$($res.ETag)|PIX=$($res.PixHash)|TILE=${r}x${c}|UTC=$IsoUtc"

  $SatLeaves.Add([PSCustomObject]@{
    Index     = $i
    SlotId    = $sp.Id
    TileCoord = "${r},${c}"
    Satellite = $sp.Name
    ETag      = $res.ETag
    Bytes     = $res.Bytes
    PixHash   = $res.PixHash
    LeafHash  = $leafHash
  })
}

# Slot 16 (Index 15 -> Tile 3,3): Live ISS Orbital Telemetry (NORAD 25544)
$IssUrl = "https://api.wheretheiss" + ".at/v1/satellites/25544"
$IssResp = Invoke-RestMethod -Uri $IssUrl -TimeoutSec 10 -ErrorAction Stop
$IssBytes = [Text.Encoding]::UTF8.GetBytes(($IssResp | ConvertTo-Json -Compress))
$TotalSatBytes += $IssBytes.Length
$IssPixHash = H256Bytes $IssBytes
$IssLeafHash = H256Str "XYO_LEDGER=$XyoLedgerAnchor|CELESTIAL=$CelestialAnchorHash|SAT=ISS_ZARYA_25544|LAT=$($IssResp.latitude)|LON=$($IssResp.longitude)|PIX=$IssPixHash|TILE=3x3|UTC=$IsoUtc"

$SatLeaves.Add([PSCustomObject]@{
  Index     = 15
  SlotId    = "SAT-16"
  TileCoord = "3,3"
  Satellite = "ISS_ZARYA_25544"
  ETag      = [string]$IssResp.timestamp
  Bytes     = $IssBytes.Length
  PixHash   = $IssPixHash
  LeafHash  = $IssLeafHash
})

# 3. Build 16-Satellite Binary Merkle Tree & Verify Hornsby Target Leaf (Index 6 -> Tile 1,2)
$TargetIdx = 6; $TargetLeaf = $SatLeaves[$TargetIdx]
$Layer = @($SatLeaves | ForEach-Object { $_.LeafHash })
$AuditPath = [System.Collections.Generic.List[object]]::new()
$curIdx = $TargetIdx; $lvl = 0

while ($Layer.Count -gt 1) {
  $isRight = (($curIdx % 2) -eq 1)
  $sibIdx  = if ($isRight) { $curIdx - 1 } else { [Math]::Min($curIdx + 1, $Layer.Count - 1) }
  $AuditPath.Add([PSCustomObject]@{ Level=$lvl; Dir=if($isRight){"LEFT"}else{"RIGHT"}; Sibling=$Layer[$sibIdx] })
  $Next = [System.Collections.Generic.List[string]]::new()
  for ($i = 0; $i -lt $Layer.Count; $i += 2) {
    $l = $Layer[$i]; $r = if (($i + 1) -lt $Layer.Count) { $Layer[$i + 1] } else { $l }
Use code with caution.
$Next.Add((H256Str "$l|$r"))
}
$Layer = $Next.ToArray(); $curIdx = [Math]::Floor($curIdx / 2); $lvl++
}
$ConstellationMerkleRoot = $Layer[0]
$chk = $TargetLeaf.LeafHash
foreach ($s in $AuditPath) { $chk = if ($s.Dir -eq "LEFT") { H256Str "$($s.Sibling)|$chk" } else { H256Str "$chk|$($s.Sibling)" } }
if ($chk -ne $ConstellationMerkleRoot) { throw "MERKLE_PROOF_ABORT: 16-Satellite root mismatch." }

# 4. Bake aiagency101.xyo Bound-Witness Ledger + ECDSA NIST P-384 + OpenSSH Seal

$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed = Join-Path $Erc721Repo "Matrix-Ledger"
[void][System.IO.Directory]::CreateDirectory($PriLed); [void][System.IO.Directory]::CreateDirectory($ErcLed)
$XyoBakedLedgerFile = Join-Path $PriLed "aiagency101.xyo.ledger.jsonl"
$PrevBakedHash = "0" * 64
if ([System.IO.File]::Exists($XyoBakedLedgerFile)) {
$lastEntry = Get-Content -LiteralPath $XyoBakedLedgerFile -Tail 1 -ErrorAction SilentlyContinue
if ($lastEntry) { $PrevBakedHash = ($lastEntry | ConvertFrom-Json).boundWitness256 }
}
$BoundWitness512 = H512Str "AIAGENCY101_XYO_CELESTIAL_LEDGER|PREV=$PrevBakedHash|HOST=$PrimaryHost|XYO=$XyoLedgerAnchor|CELESTIAL=$CelestialAnchorHash|ROOT=$ConstellationMerkleRoot|REG=$RegionCode|UTC=$IsoUtc"
$BoundWitness256 = H256Str $BoundWitness512
$Ecdsa = [System.Security.Cryptography.ECDsaCng]::new(384); $Ecdsa.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha384
$PubHex = ([BitConverter]::ToString($Ecdsa.Key.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)) -replace '-','').ToLowerInvariant()
$SigHex = ([BitConverter]::ToString($Ecdsa.SignData([Text.Encoding]::UTF8.GetBytes($BoundWitness512))) -replace '-','').ToLowerInvariant()
$SealFile = Join-Path $PriLed "XYO_16SAT_CRUX_POLARIS_SEAL_$Tag.json"
$SealObj = [ordered]@{
protocol             = "XYO-16-SATELLITE-CRUX-POLARIS-CELESTIAL-WITNESS"
simulation           = $false
licensorEntity       = $PrimaryHost
xyoBakedLedger       = $XyoLedgerAnchor
engineeredBy         = $EngineeredBy
timestampUtc         = $IsoUtc
region               = $RegionCode
previousLedgerRoot   = $PrevBakedHash
celestialAnchor      = [ordered]@{
observerLatDeg     = $ObserverLatDeg
observerLonDeg     = $ObserverLonDeg
localSiderealDeg   = [Math]::Round($LstDeg, 6)
southernCrossCrux  = $CruxAnchor
northStarPolaris   = $PolarisAnchor
celestialAxisHash  = $CelestialAnchorHash
}
constellationStats   = @{ activeSatellites = 16; totalPhysicalBytes = $TotalSatBytes; merkleRoot = $ConstellationMerkleRoot }
boundWitness512      = $BoundWitness512
boundWitness256      = $BoundWitness256
ecdsaCurve           = "NIST-P384"
ecdsaPublicKey       = $PubHex
ecdsaSignature       = $SigHex
hornsbyInclusionProof= @{ slot=$TargetLeaf.SlotId; coord=$TargetLeaf.TileCoord; satellite=$TargetLeaf.Satellite; verified=$true; auditPath=$AuditPath.ToArray() }
satelliteLeaves      = $SatLeaves.ToArray()
}
$SealObj | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force
Add-Content -LiteralPath $XyoBakedLedgerFile -Value (@{ utc=$IsoUtc; xyo=$XyoLedgerAnchor; lstDeg=[Math]::Round($LstDeg,4); cruxAlt=$CruxAnchor.AltitudeDeg; polarisHa=$PolarisAnchor.HourAngleDeg; prev=$PrevBakedHash; merkleRoot=$ConstellationMerkleRoot; boundWitness256=$BoundWitness256; artifact=$SealFile } | ConvertTo-Json -Compress) -Encoding UTF8
$SshSigned = $false
if ([System.IO.File]::Exists($SignerKeyPath)) {
$p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
$null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-16sat-celestial-xyo" $SealFile 2>&1
$ErrorActionPreference = $p; $SshSigned = [System.IO.File]::Exists("$SealFile.sig")
}
Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue
if ($GitPush -and (Test-Path "C:\RobdoeNet.com\Invoke-RobdoeGitPush.ps1")) {
& "C:\RobdoeNet.com\Invoke-RobdoeGitPush.ps1" -CommitSummary "16-Satellite Constellation + Southern Cross & Polaris Celestial Anchor + aiagency101.xyo Ledger" -TagPrefix "CRUXPOLARIS16"
}
Write-Host "=== 16-SATELLITE CONSTELLATION + SOUTHERN CROSS & POLARIS + AIAGENCY101.XYO SEALED ===" -ForegroundColor Green
@($CruxAnchor, $PolarisAnchor) | Format-Table Star, RaDeg, DecDeg, HourAngleDeg, AltitudeDeg, AzimuthDeg -AutoSize
$SatLeaves | Format-Table SlotId, TileCoord, Satellite, Bytes, PixHash -AutoSize
[PSCustomObject]@{
BakedXyoLedger     = "$XyoLedgerAnchor ($XyoBakedLedgerFile)"
LocalSiderealTime  = "$([Math]::Round($LstDeg, 5)) deg @ Hornsby NSW ($ObserverLatDeg, $ObserverLonDeg)"
SouthernCrossCrux  = "Alt: $($CruxAnchor.AltitudeDeg) deg | Az: $($CruxAnchor.AzimuthDeg) deg | HA: $($CruxAnchor.HourAngleDeg) deg"
NorthStarPolaris   = "Alt: $($PolarisAnchor.AltitudeDeg) deg | Az: $($PolarisAnchor.AzimuthDeg) deg | HA: $($PolarisAnchor.HourAngleDeg) deg"
ActiveSatellites   = "16 / 16 Live Orbital Feeds ($TotalSatBytes physical bytes)"
ConstellationRoot  = $ConstellationMerkleRoot
BoundWitnessSha256 = $BoundWitness256
OpenSSHSigned      = $SshSigned
SealArtifact       = $SealFile
} | Format-List



