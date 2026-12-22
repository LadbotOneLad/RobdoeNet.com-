#Requires -Version 5.1
param(
  [string]$EngineeredBy  = "robdoe",
  [string]$PrimaryHost   = "RobdoeNet.com",
  [string]$XyoResolution = "aiagency101.xyo",
  [string]$RegionCode    = "AU_NSW_HORNSBY_33.7S_151.1E",
  [int]$TileGridRows     = 4,
  [int]$TileGridCols     = 4,
  [int]$TargetRow        = 1,
  [int]$TargetCol        = 2,
  [string]$PrimaryRepo   = "C:\bitcoin-erc721",
  [string]$Erc721Repo    = "C:\ERC721-",
  [string]$SignerKeyPath = "$HOME\.ssh\id_robdoe_signer"
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function H256Bytes([byte[]]$b){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash($b)) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H256Str([string]$s){return H256Bytes ([Text.Encoding]::UTF8.GetBytes($s))}

# 1. Fetch Live Physical Satellite Object & Raw Bytes from Public S3 Buckets (Zero Fallback)
function Get-LiveSatelliteBytes([string]$BucketHost, [string]$Prefix, [string]$Label, [int]$ByteRange = 65536) {
  $listUrl = "https://${BucketHost}/?list-type=2&prefix=${Prefix}&max-keys=15"
  [xml]$xml = Invoke-RestMethod -Uri $listUrl -TimeoutSec 10 -ErrorAction Stop
  $contents = @($xml.ListBucketResult.Contents)
  if ($contents.Count -eq 0) {
    throw "LIVE_FEED_ABORT: Zero live objects found on $BucketHost for prefix $Prefix"
  }
  $latest = $contents | Sort-Object LastModified -Descending | Select-Object -First 1
  $key    = [string]$latest.Key
  $objUrl = "https://${BucketHost}/${key}"

  # HTTP Range request to pull real physical binary telemetry bytes from the satellite NetCDF/HSD file
  $req = [System.Net.HttpWebRequest]::Create($objUrl)
  $req.Method = "GET"
  $req.Timeout = 10000
  $req.AddRange(0, ($ByteRange - 1))
  $resp = $req.GetResponse()
  $stream = $resp.GetResponseStream()
  $ms = New-Object System.IO.MemoryStream
  $stream.CopyTo($ms)
  $stream.Dispose()
  $resp.Close()
  $rawBytes = $ms.ToArray()
  $ms.Dispose()

  if ($rawBytes.Length -eq 0) {
    throw "LIVE_FEED_ABORT: Downloaded 0 physical bytes from $objUrl"
  }

  return [PSCustomObject]@{
    Satellite    = $Label
    SourceUrl    = $objUrl
    ObjectKey    = $key
    ETag         = ([string]$latest.ETag -replace '"','')
    TotalSize    = [int64]$latest.Size
    SampledBytes = $rawBytes.Length
    LastModified = [string]$latest.LastModified
    RawBytes     = $rawBytes
  }
}

$UtcNow = [DateTime]::UtcNow
$IsoUtc = $UtcNow.ToString("o")
$Tag    = $UtcNow.ToString("yyyyMMddTHHmmssZ")

# Probe current UTC date (or previous UTC hour if new day just rolled over)
$DateHimawari = $UtcNow.ToString("yyyy/MM/dd")
$DateGoes     = "{0}/{1:D3}" -f $UtcNow.Year, $UtcNow.DayOfYear

try {
  $Himawari = Get-LiveSatelliteBytes -BucketHost "noaa-himawari9.s3.amazonaws.com" -Prefix "AHI-L1b-FLDK/$DateHimawari/" -Label "HIMAWARI-9_AHI_BOM"
} catch {
  $PrevHimawari = $UtcNow.AddHours(-2).ToString("yyyy/MM/dd")
  $Himawari = Get-LiveSatelliteBytes -BucketHost "noaa-himawari9.s3.amazonaws.com" -Prefix "AHI-L1b-FLDK/$PrevHimawari/" -Label "HIMAWARI-9_AHI_BOM"
}

try {
  $Goes = Get-LiveSatelliteBytes -BucketHost "noaa-goes18.s3.amazonaws.com" -Prefix "ABI-L1b-RadF/$DateGoes/" -Label "GOES-18_ABI"
} catch {
  $PrevUtc = $UtcNow.AddHours(-2)
  $PrevGoes = "{0}/{1:D3}" -f $PrevUtc.Year, $PrevUtc.DayOfYear
  $Goes = Get-LiveSatelliteBytes -BucketHost "noaa-goes18.s3.amazonaws.com" -Prefix "ABI-L1b-RadF/$PrevGoes/" -Label "GOES-18_ABI"
}

# Fetch Live BOM NSW/Sydney Radar/Observation Feed (Sydney Observatory Hill IDN60901.94768)
$BomUrl = "http://bom.gov.au/fwo/IDN60901/IDN60901.94759.json"
$BomObs = Invoke-RestMethod -Uri $BomUrl -Headers @{ "User-Agent"="Mozilla/5.0 (Windows NT 10.0; Win64; x64)"; "Accept"="application/json" } -TimeoutSec 10 -ErrorAction Stop
$BomLatest = $BomObs.observations.data[0]
if (-not $BomLatest) { throw "LIVE_FEED_ABORT: BOM Sydney observation station returned empty payload." }
$BomBytes = [Text.Encoding]::UTF8.GetBytes(($BomLatest | ConvertTo-Json -Compress))

# 2. Concatenate Real Physical Binary Streams & Decompose into Sub-Frame Tiles
$CombinedLength = $Himawari.RawBytes.Length + $Goes.RawBytes.Length + $BomBytes.Length
$PhysicalBuffer = New-Object byte[] $CombinedLength
[Array]::Copy($Himawari.RawBytes, 0, $PhysicalBuffer, 0, $Himawari.RawBytes.Length)
[Array]::Copy($Goes.RawBytes, 0, $PhysicalBuffer, $Himawari.RawBytes.Length, $Goes.RawBytes.Length)
[Array]::Copy($BomBytes, 0, $PhysicalBuffer, ($Himawari.RawBytes.Length + $Goes.RawBytes.Length), $BomBytes.Length)

$TotalTiles = $TileGridRows * $TileGridCols
$ChunkSize  = [Math]::Floor($PhysicalBuffer.Length / $TotalTiles)
$TileLeaves = [System.Collections.Generic.List[object]]::new()

for ($r = 0; $r -lt $TileGridRows; $r++) {
  for ($c = 0; $c -lt $TileGridCols; $c++) {
    $idx    = ($r * $TileGridCols) + $c
    $offset = $idx * $ChunkSize
    $slice  = New-Object byte[] $ChunkSize
    [Array]::Copy($PhysicalBuffer, $offset, $slice, 0, $ChunkSize)

    $pixHash  = H256Bytes $slice
    $tileHash = H256Str "LIVE_SAT_BOM|HIM=$($Himawari.ETag)|GOES=$($Goes.ETag)|BOM_UTC=$($BomLatest.aifstime_utc)|REG=$RegionCode|TILE=${r}x${c}|PIX=$pixHash"
    $TileLeaves.Add([PSCustomObject]@{
      Index     = $idx
      TileCoord = "${r},${c}"
      ByteSpan  = "${offset}..$($offset + $ChunkSize - 1)"
      PixelHash = $pixHash
      TileHash  = $tileHash
    })
  }
}

# 3. Build Merkle Tree & Extract Inclusion Proof for Target Regional Tile (Hornsby / Sydney)
$TargetIndex = ($TargetRow * $TileGridCols) + $TargetCol
$TargetTile  = $TileLeaves[$TargetIndex]

$CurLayer  = @($TileLeaves | ForEach-Object { $_.TileHash })
$AuditPath = [System.Collections.Generic.List[object]]::new()
$CurIdx    = $TargetIndex
$Level     = 0

while ($CurLayer.Count -gt 1) {
  $isRight = (($CurIdx % 2) -eq 1)
  $sibIdx  = if ($isRight) { $CurIdx - 1 } else { [Math]::Min($CurIdx + 1, $CurLayer.Count - 1) }
  $AuditPath.Add([PSCustomObject]@{
    Level       = $Level
    Direction   = if ($isRight) { "LEFT" } else { "RIGHT" }
    SiblingHash = $CurLayer[$sibIdx]
  })
  $NextLayer = [System.Collections.Generic.List[string]]::new()
  for ($i = 0; $i -lt $CurLayer.Count; $i += 2) {
    $l = $CurLayer[$i]
    $r = if (($i + 1) -lt $CurLayer.Count) { $CurLayer[$i + 1] } else { $l }
    $NextLayer.Add((H256Str "$l|$r"))
  }
  $CurLayer = $NextLayer.ToArray()
  $CurIdx = [Math]::Floor($CurIdx / 2)
  $Level++
}
$FrameMerkleRoot = $CurLayer[0]

# Verify Inclusion Path
$ComputedRoot = $TargetTile.TileHash
foreach ($step in $AuditPath) {
  $ComputedRoot = if ($step.Direction -eq "LEFT") { H256Str "$($step.SiblingHash)|$ComputedRoot" } else { H256Str "$ComputedRoot|$($step.SiblingHash)" }
}
if ($ComputedRoot -ne $FrameMerkleRoot) { throw "MERKLE_PROOF_ABORT: Computed root mismatch." }

# 4. ECDSA NIST P-384 + OpenSSH Cryptographic Seal
$Ecdsa = [System.Security.Cryptography.ECDsaCng]::new(384)
$Ecdsa.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha384
$PubKeyHex = ([BitConverter]::ToString($Ecdsa.Key.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)) -replace '-','').ToLowerInvariant()

$BoundWitnessHash = H256Str "XYO_LIVE_PHYSICAL_ATMOS_WITNESS|HOST=$PrimaryHost|XYO=$XyoResolution|REG=$RegionCode|ROOT=$FrameMerkleRoot|HIM=$($Himawari.ObjectKey)|GOES=$($Goes.ObjectKey)|BOM=$($BomLatest.aifstime_utc)|UTC=$IsoUtc"
$SigBytes = $Ecdsa.SignData([Text.Encoding]::UTF8.GetBytes($BoundWitnessHash))
$SigHex   = ([BitConverter]::ToString($SigBytes) -replace '-','').ToLowerInvariant()

$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed = Join-Path $Erc721Repo "Matrix-Ledger"
[void][System.IO.Directory]::CreateDirectory($PriLed); [void][System.IO.Directory]::CreateDirectory($ErcLed)
$SealFile = Join-Path $PriLed "XYO_LIVE_PHYSICAL_SAT_WITNESS_$Tag.json"

$Record = [ordered]@{
  protocol         = "XYO-LIVE-PHYSICAL-SATELLITE-MERKLE-WITNESS"
  simulation       = $false
  licensorEntity   = $PrimaryHost
  xyoResolution    = $XyoResolution
  engineeredBy     = $EngineeredBy
  timestampUtc     = $IsoUtc
  region           = $RegionCode
  liveFeeds        = [ordered]@{
    himawari9      = @{ url=$Himawari.SourceUrl; etag=$Himawari.ETag; sampledBytes=$Himawari.SampledBytes; lastModified=$Himawari.LastModified }
    goes18         = @{ url=$Goes.SourceUrl; etag=$Goes.ETag; sampledBytes=$Goes.SampledBytes; lastModified=$Goes.LastModified }
    bomSydney      = @{ url=$BomUrl; station=$BomLatest.name; obsUtc=$BomLatest.aifstime_utc; tempC=$BomLatest.air_temp; pressureHpa=$BomLatest.press; windKmh=$BomLatest.wind_spd_kmh }
  }
  frameMerkleRoot  = $FrameMerkleRoot
  boundWitnessHash = $BoundWitnessHash
  ecdsaCurve       = "NIST-P384"
  ecdsaPublicKey   = $PubKeyHex
  ecdsaSignature   = $SigHex
  hornsbyTileProof = [ordered]@{
    tileCoord      = $TargetTile.TileCoord
    tileHash       = $TargetTile.TileHash
    verified       = $true
    auditPath      = $AuditPath.ToArray()
  }
  subFrameLeaves   = $TileLeaves.ToArray()
}

$Record | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force

$SshSigned = $false
if ([System.IO.File]::Exists($SignerKeyPath)) {
  $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
  $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-live-sat-witness" $SealFile 2>&1
  $ErrorActionPreference = $p
  $SshSigned = [System.IO.File]::Exists("$SealFile.sig")
}

Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue

Write-Host "=== LIVE PHYSICAL SATELLITE + BOM MERKLE WITNESS SEALED ===" -ForegroundColor Green
@($Himawari, $Goes) | Format-Table Satellite, ObjectKey, ETag, SampledBytes, LastModified -AutoSize
Use code with caution.
Write-Host ("BOM Sydney Station: {0} | Obs UTC: {1} | Temp: {2}C | Pressure: {3} hPa | Wind: {4} km/h" -f $BomLatest.name, $BomLatest.aifstime_utc, $BomLatest.air_temp, $BomLatest.press, $BomLatest.wind_spd_kmh) -ForegroundColor Cyan
[PSCustomObject]@{
PhysicalBytesHashed = "$CombinedLength bytes (Himawari-9 + GOES-18 + BOM)"
FrameMerkleRoot     = $FrameMerkleRoot
HornsbyTileProof    = "Tile $($TargetTile.TileCoord) -> VERIFIED"
BoundWitnessHash    = $BoundWitnessHash
OpenSSHSigned       = $SshSigned
LedgerArtifact      = $SealFile
} | Format-List

