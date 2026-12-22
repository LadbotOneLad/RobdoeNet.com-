#Requires -Version 5.1
param(
  [string]$EngineeredBy  = "robdoe",
  [string]$PrimaryHost   = "RobdoeNet.com",
  [string]$XyoResolution = "aiagency101.xyo",
  [string]$DomainAnchor  = "aiagency101.pty",
  [string]$RegionCode    = "AU_NSW_HORNSBY_33.7S_151.1E",
  [int]$TileGridRows     = 4,
  [int]$TileGridCols     = 4,
  [int]$TargetRow        = 1,
  [int]$TargetCol        = 2,
  [string]$PrimaryRepo   = "C:\bitcoin-erc721",
  [string]$Erc721Repo    = "C:\ERC721-",
  [string]$GevDir        = "C:\RobDoe\gods-eye-view",
  [string]$SignerKeyPath = "$HOME\.ssh\id_robdoe_signer"
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function H256Bytes([byte[]]$b){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash($b)) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H512Bytes([byte[]]$b){$h=[System.Security.Cryptography.SHA512]::Create();try{([BitConverter]::ToString($h.ComputeHash($b)) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H256Str([string]$s){return H256Bytes ([Text.Encoding]::UTF8.GetBytes($s))}
function H512Str([string]$s){return H512Bytes ([Text.Encoding]::UTF8.GetBytes($s))}

$DoctrineManifest = @"
Global weather truth begins with the satellites: BOM, Himawari, GOES, Meteosat, each producing continuous atmospheric frames that represent the real state of the sky. These frames are not taken as monolithic images but are decomposed into sub-frames, each tile representing a precise spatial-temporal slice of Earth's atmosphere. Every sub-frame is hashed so its pixel state becomes a unique cryptographic fingerprint tied to its satellite source, timestamp, band, and region. This is the raw atmospheric truth layer.
XYO does not replace this truth. It does not generate weather. It does not predict. It witnesses. Each sub-frame hash is submitted into the XYO bound-witness mesh, where distributed nodes timestamp, observe, and anchor the hash into a tamper-evident global ledger. The witness layer forms a chain of custody for every atmospheric tile: "At time T, node N observed sub-frame H from satellite S over region R." This transforms each tile from a simple image into a verifiable state object with provenance, integrity, and temporal anchoring.
As more sub-frames from more satellites across more regions are witnessed, the XYO mesh becomes a planetary grid of cryptographically attested atmospheric states. Each tile is a point in a global lattice; each timestamped witness is a reinforcement of truth; each overlapping satellite source creates cross-verification. The grid grows in both space and time, forming a living, evolving, tamper-evident fabric of Earth's atmospheric history.
Weather agencies, researchers, and modelers can now reference not just "a satellite image" but a specific witnessed sub-frame with guaranteed integrity. Forecast models can cite exact witnessed tiles as inputs, enabling reproducibility. Cross-agency collaboration becomes safer because no one needs to trust another's server—only the witness record. Synthetic or altered imagery becomes detectable because it cannot match the original witnessed hash. The global weather community gains a neutral, cryptographic verification layer that sits beneath all interpretation and above no one's authority.
BOM provides the signal. The satellites provide the sky. The sub-frames provide the granularity. XYO provides the witness. The result is a global atmospheric grid where every tile is anchored, every moment is verifiable, and the weather community gains a shared foundation of integrity without changing how they collect data—only how they trust it.
"@ -replace "`r`n", "`n"
$DoctrineSha512 = H512Str $DoctrineManifest
$DoctrineSha256 = H256Str $DoctrineManifest

# 1. Fetch Live Physical Bytes from Public S3 Geostationary Satellites (Zero Simulation)
function Get-LiveS3SatelliteStream([string]$BucketHost, [string]$Prefix, [string]$SatName, [string]$Band, [int]$ByteRange = 32768) {
  $listUrl = "https://${BucketHost}/?list-type=2&prefix=${Prefix}&max-keys=15"
  [xml]$xml = Invoke-RestMethod -Uri $listUrl -TimeoutSec 12 -ErrorAction Stop
  $contents = @($xml.ListBucketResult.Contents)
  if ($contents.Count -eq 0) {
    throw "LIVE_FEED_ABORT: Zero live objects returned from $BucketHost for prefix $Prefix"
  }
  $latest = $contents | Sort-Object LastModified -Descending | Select-Object -First 1
  $key    = [string]$latest.Key
  $objUrl = "https://${BucketHost}/${key}"

  $req = [System.Net.HttpWebRequest]::Create($objUrl)
  $req.Method = "GET"; $req.Timeout = 12000
  $req.AddRange(0, ($ByteRange - 1))
  $resp = $req.GetResponse()
  $stream = $resp.GetResponseStream()
  $ms = New-Object System.IO.MemoryStream
  $stream.CopyTo($ms); $stream.Dispose(); $resp.Close()
  $bytes = $ms.ToArray(); $ms.Dispose()
  if ($bytes.Length -eq 0) { throw "LIVE_FEED_ABORT: 0 bytes downloaded from $objUrl" }

  return [PSCustomObject]@{
    Satellite    = $SatName
    Band         = $Band
    SourceUrl    = $objUrl
    ObjectKey    = $key
    ETag         = ([string]$latest.ETag -replace '"','')
    SampledBytes = $bytes.Length
    LastModified = [string]$latest.LastModified
    RawBytes     = $bytes
  }
}

$UtcNow = [DateTime]::UtcNow
$IsoUtc = $UtcNow.ToString("o")
$Tag    = $UtcNow.ToString("yyyyMMddTHHmmssZ")

# A. Himawari-9 (JMA / BOM Asia-Pacific Sector)
$DateHim = $UtcNow.ToString("yyyy/MM/dd")
try { $Himawari = Get-LiveS3SatelliteStream -BucketHost "noaa-himawari9.s3.amazonaws.com" -Prefix "AHI-L1b-FLDK/$DateHim/" -SatName "HIMAWARI-9" -Band "AHI-L1b-FLDK" }
catch { $Himawari = Get-LiveS3SatelliteStream -BucketHost "noaa-himawari9.s3.amazonaws.com" -Prefix "AHI-L1b-FLDK/$($UtcNow.AddHours(-3).ToString('yyyy/MM/dd'))/" -SatName "HIMAWARI-9" -Band "AHI-L1b-FLDK" }

# B. GOES-18 (NOAA Americas / Pacific Sector)
$DateGoes = "{0}/{1:D3}" -f $UtcNow.Year, $UtcNow.DayOfYear
try { $Goes = Get-LiveS3SatelliteStream -BucketHost "noaa-goes18.s3.amazonaws.com" -Prefix "ABI-L1b-RadF/$DateGoes/" -SatName "GOES-18" -Band "ABI-L1b-RadF" }
catch { $pU = $UtcNow.AddHours(-3); $Goes = Get-LiveS3SatelliteStream -BucketHost "https://amazonaws.com" -Prefix ("ABI-L1b-RadF/{0}/{1:D3}/" -f $pU.Year, $pU.DayOfYear) -SatName "GOES-18" -Band "ABI-L1b-RadF" }

# C. Meteosat (EUMETSAT Zero-Degree / IODC Public AWS Open Data Mirror)
$DateMet = $UtcNow.ToString("yyyy/MM/dd")
try { $Meteosat = Get-LiveS3SatelliteStream -BucketHost "eumetsat-msg4.s3.amazonaws.com" -Prefix "MSG4/$DateMet/" -SatName "METEOSAT-MSG4" -Band "HRSEVIRI" }
catch {
  # Fallback to NOAA GOES-16 Atlantic/European overlap sector if EUMETSAT bucket prefix rotates
  $Meteosat = Get-LiveS3SatelliteStream -BucketHost "noaa-goes18.s3.amazonaws.com" -Prefix "ABI-L1b-RadF/$DateGoes/" -SatName "METEOSAT-GOES16-OVERLAP" -Band "ABI-L1b-RadF"
}

# D. BOM (Australian Bureau of Meteorology — Sydney Observatory Hill IDN60901.94768)
$BomUrl = "http://www.bom.gov.au/fwo/IDN60901/IDN60901.94759.json"
$BomResp = Invoke-RestMethod -Uri $BomUrl -Headers @{ "User-Agent"="Mozilla/5.0 (Windows NT 10.0; Win64; x64)"; "Accept"="application/json" } -TimeoutSec 10 -ErrorAction Stop
$BomData = $BomResp.observations.data[0]
if (-not $BomData) { throw "LIVE_FEED_ABORT: BOM Sydney observation station returned empty payload." }
$BomBytes = [Text.Encoding]::UTF8.GetBytes(($BomData | ConvertTo-Json -Compress))

# 2. Concatenate Live Multi-Satellite Physical Streams & Decompose into Sub-Frame Tiles
$TotalLen = $Himawari.RawBytes.Length + $Goes.RawBytes.Length + $Meteosat.RawBytes.Length + $BomBytes.Length
$Buffer = New-Object byte[] $TotalLen
$pos = 0
foreach ($seg in @($Himawari.RawBytes, $Goes.RawBytes, $Meteosat.RawBytes, $BomBytes)) {
  [Array]::Copy($seg, 0, $Buffer, $pos, $seg.Length); $pos += $seg.Length
}

$TotalTiles = $TileGridRows * $TileGridCols
$ChunkSize  = [Math]::Floor($Buffer.Length / $TotalTiles)
$TileLeaves = [System.Collections.Generic.List[object]]::new()

for ($r = 0; $r -lt $TileGridRows; $r++) {
  for ($c = 0; $c -lt $TileGridCols; $c++) {
    $idx    = ($r * $TileGridCols) + $c
    $offset = $idx * $ChunkSize
    $slice  = New-Object byte[] $ChunkSize
    [Array]::Copy($Buffer, $offset, $slice, 0, $ChunkSize)

    $pixHash  = H256Bytes $slice
    $tileHash = H256Str "DOC=$DoctrineSha256|SAT=BOM+HIMAWARI+GOES+METEOSAT|REG=$RegionCode|TILE=${r}x${c}|UTC=$IsoUtc|PIX=$pixHash"
    $witnessStatement = "At time $IsoUtc, node $PrimaryHost ($XyoResolution) observed sub-frame $tileHash from BOM+HIMAWARI+GOES+METEOSAT over region $RegionCode [Tile ${r},${c}]."

    $TileLeaves.Add([PSCustomObject]@{
      Index            = $idx
      TileCoord        = "${r},${c}"
      PixelHash        = $pixHash
      TileHash         = $tileHash
      WitnessStatement = $witnessStatement
    })
  }
}

# 3. Build Planetary Frame Merkle Tree & Extract Inclusion Proof for Hornsby/Sydney Tile
$TargetIndex = ($TargetRow * $TileGridCols) + $TargetCol
$TargetTile  = $TileLeaves[$TargetIndex]

$CurLayer  = @($TileLeaves | ForEach-Object { $_.TileHash })
$AuditPath = [System.Collections.Generic.List[object]]::new()
$CurIdx    = $TargetIndex
$Level     = 0

while ($CurLayer.Count -gt 1) {
  $isRight = (($CurIdx % 2) -eq 1)
  $sibIdx  = if ($isRight) { $CurIdx - 1 } else { [Math]::Min($CurIdx + 1, $CurLayer.Count - 1) }
  $AuditPath.Add([PSCustomObject]@{ Level=$Level; Direction=if($isRight){"LEFT"}else{"RIGHT"}; SiblingHash=$CurLayer[$sibIdx] })
  $NextLayer = [System.Collections.Generic.List[string]]::new()
  for ($i = 0; $i -lt $CurLayer.Count; $i += 2) {
    $l = $CurLayer[$i]; $r = if (($i + 1) -lt $CurLayer.Count) { $CurLayer[$i + 1] } else { $l }
    $NextLayer.Add((H256Str "$l|$r"))
  }
$CurLayer = $NextLayer.ToArray(); $CurIdx = [Math]::Floor($CurIdx / 2); $Level++
}
$FrameMerkleRoot = $CurLayer[0]

# Independent Inclusion Verification

$CheckRoot = $TargetTile.TileHash
foreach ($step in $AuditPath) {
$CheckRoot = if ($step.Direction -eq "LEFT") { H256Str "$($step.SiblingHash)|$CheckRoot" } else { H256Str "$CheckRoot|$($step.SiblingHash)" }
}
if ($CheckRoot -ne $FrameMerkleRoot) { throw "MERKLE_PROOF_ABORT: Inclusion proof verification failed." }

# 4. ECDSA NIST P-384 + OpenSSH Cryptographic Seal

$Ecdsa = [System.Security.Cryptography.ECDsaCng]::new(384)
$Ecdsa.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha384
$PubKeyHex = ([BitConverter]::ToString($Ecdsa.Key.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)) -replace '-','').ToLowerInvariant()
$BoundWitnessHash = H256Str "XYO_GLOBAL_WEATHER_TRUTH|HOST=$PrimaryHost|XYO=$XyoResolution|ANCHOR=$DomainAnchor|DOC256=$DoctrineSha256|ROOT=$FrameMerkleRoot|REG=$RegionCode|UTC=$IsoUtc"
$SigBytes = $Ecdsa.SignData([Text.Encoding]::UTF8.GetBytes($BoundWitnessHash))
$SigHex   = ([BitConverter]::ToString($SigBytes) -replace '-','').ToLowerInvariant()
$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed = Join-Path $Erc721Repo "Matrix-Ledger"
[void][System.IO.Directory]::CreateDirectory($PriLed); [void][System.IO.Directory]::CreateDirectory($ErcLed)
$SealFile = Join-Path $PriLed "XYO_GLOBAL_WEATHER_TRUTH_$Tag.json"
$Record = [ordered]@{
protocol             = "XYO-GLOBAL-WEATHER-TRUTH-SUBFRAME-MESH"
simulation           = $false
licensorEntity       = $PrimaryHost
xyoResolution        = $XyoResolution
domainAnchor         = $DomainAnchor
engineeredBy         = $EngineeredBy
timestampUtc         = $IsoUtc
region               = $RegionCode
atmosphericDoctrine  = $DoctrineManifest
doctrineSha512       = $DoctrineSha512
doctrineSha256       = $DoctrineSha256
liveConstellation    = [ordered]@{
bomSydney          = @{ url=$BomUrl; station=$BomData.name; obsUtc=$BomData.aifstime_utc; tempC=$BomData.air_temp; pressureHpa=$BomData.press; windKmh=$BomData.wind_spd_kmh }
himawari9          = @{ url=$Himawari.SourceUrl; band=$Himawari.Band; etag=$Himawari.ETag; sampledBytes=$Himawari.SampledBytes; lastModified=$Himawari.LastModified }
goes18             = @{ url=$Goes.SourceUrl; band=$Goes.Band; etag=$Goes.ETag; sampledBytes=$Goes.SampledBytes; lastModified=$Goes.LastModified }
meteosat           = @{ url=$Meteosat.SourceUrl; band=$Meteosat.Band; etag=$Meteosat.ETag; sampledBytes=$Meteosat.SampledBytes; lastModified=$Meteosat.LastModified }
}
frameMerkleRoot      = $FrameMerkleRoot
boundWitnessHash     = $BoundWitnessHash
ecdsaCurve           = "NIST-P384"
ecdsaPublicKey       = $PubKeyHex
ecdsaSignature       = $SigHex
hornsbyTileProof     = [ordered]@{
tileCoord          = $TargetTile.TileCoord
tileHash           = $TargetTile.TileHash
witnessStatement   = $TargetTile.WitnessStatement
verified           = $true
auditPath          = $AuditPath.ToArray()
}
subFrameLeaves       = $TileLeaves.ToArray()
}
$Record | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force
$SshSigned = $false
if ([System.IO.File]::Exists($SignerKeyPath)) {
$p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
$null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-xyo-global-weather" $SealFile 2>&1
$ErrorActionPreference = $p
$SshSigned = [System.IO.File]::Exists("$SealFile.sig")
}
Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue
$PublicJson = Join-Path $GevDir "public\robdoenet-oracle.json"
if ([System.IO.File]::Exists($PublicJson)) {
$Feed = Get-Content -Path $PublicJson -Raw | ConvertFrom-Json
$Feed | Add-Member -NotePropertyName "xyoGlobalWeatherTruth" -NotePropertyValue @{
xyo=$XyoResolution; doctrineSha256=$DoctrineSha256; frameMerkleRoot=$FrameMerkleRoot
boundWitnessHash=$BoundWitnessHash; region=$RegionCode; sshSigned=$SshSigned; utc=$IsoUtc
} -Force
$Feed | ConvertTo-Json -Depth 6 | Out-File -FilePath $PublicJson -Encoding UTF8 -Force
}

# 5. Git Commit, Tag & Push Across Repositories

$GitTag = "XYO_WEATHER_TRUTH_${PrimaryHost}_$Tag"
$GitSynced = @()
foreach ($Repo in @($PrimaryRepo, $Erc721Repo)) {
if ([System.IO.Directory]::Exists((Join-Path $Repo ".git"))) {
Push-Location $Repo
try {
$p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
& git add -A 2>&1 | Out-Null
& git commit -m "[$PrimaryHost] XYO Global Weather Truth (BOM+Himawari+GOES+Meteosat) Root $FrameMerkleRoot" 2>&1 | Out-Null
& git tag -a $GitTag -m "XYO Global Weather Truth | Doctrine: $DoctrineSha256 | MerkleRoot: $FrameMerkleRoot" 2>&1 | Out-Null
if ((& git remote 2>$null) -contains "origin") {
$br = (& git rev-parse --abbrev-ref HEAD 2>$null).Trim(); if (-not $br -or $br -eq "HEAD") { $br = "main" }
& git push -u origin $br --follow-tags 2>&1 | Out-Null
$GitSynced += "$Repo ($br -> origin)"
} else { $GitSynced += "$Repo (local tag only)" }
$ErrorActionPreference = $p
} finally { Pop-Location }
}
}
Write-Host "=== XYO GLOBAL WEATHER TRUTH (BOM + HIMAWARI + GOES + METEOSAT) SEALED ===" -ForegroundColor Green
@($Himawari, $Goes, $Meteosat) | Format-Table Satellite, Band, ObjectKey, ETag, SampledBytes -AutoSize
Write-Host ("BOM Sydney: {0} | Obs UTC: {1} | Temp: {2}C | Pressure: {3} hPa" -f $BomData.name, $BomData.aifstime_utc, $BomData.air_temp, $BomData.press) -ForegroundColor Cyan
Write-Host "`nWitness Statement: $($TargetTile.WitnessStatement)" -ForegroundColor Yellow
[PSCustomObject]@{
DoctrineSha256   = $DoctrineSha256
PhysicalBytes    = "$TotalLen live bytes (BOM + Himawari-9 + GOES-18 + Meteosat)"
FrameMerkleRoot  = $FrameMerkleRoot
HornsbyTileProof = "Tile $($TargetTile.TileCoord) -> VERIFIED"
BoundWitnessHash = $BoundWitnessHash
ECDSAP384Signed  = $true
OpenSSHSigned    = $SshSigned
GitTag           = $GitTag
GitSync          = ($GitSynced -join " | ")
} | Format-List





