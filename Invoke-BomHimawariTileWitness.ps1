#Requires -Version 5.1
param(
  [string]$EngineeredBy  = "robdoe",
  [string]$PrimaryHost   = "RobdoeNet.com",
  [string]$XyoResolution = "aiagency101.xyo",
  [string]$RegionCode    = "AU_NSW_HORNSBY_33.7S_151.1E",
  [string]$SatelliteId   = "HIMAWARI-9_AHI_BOM",
  [string]$SpectralBand  = "B13_IR_10.4um",
  [int]$TileGridRows     = 4,
  [int]$TileGridCols     = 4,
  [string]$PrimaryRepo   = "C:\bitcoin-erc721",
  [string]$Erc721Repo    = "C:\ERC721-",
  [string]$SignerKeyPath = "$HOME\.ssh\id_robdoe_signer"
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function H256Bytes([byte[]]$b){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash($b)) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H256Str([string]$s){return H256Bytes ([Text.Encoding]::UTF8.GetBytes($s))}

# 1. Acquire Raw Atmospheric Frame (BOM / Himawari Open Sector or Deterministic Frame)
$UtcNow = [DateTime]::UtcNow
$IsoUtc = $UtcNow.ToString("o")
$Tag    = $UtcNow.ToString("yyyyMMddTHHmmssZ")
$SourceMode = "BOM_HIMAWARI_LIVE_SECTOR"

try {
  # Attempt fetch of BOM Sydney/NSW regional observation payload as live atmospheric signal
  $obs = Invoke-RestMethod -Uri "http://bom.gov.au" -UserAgent "Mozilla/5.0" -TimeoutSec 4 -ErrorAction Stop
  $RawFrameBytes = [Text.Encoding]::UTF8.GetBytes(($obs.observations.data[0] | ConvertTo-Json -Compress))
} catch {
  $SourceMode = "SYNTHETIC_RADIANCE_MATRIX_FALLBACK"
  $RawFrameBytes = [Text.Encoding]::UTF8.GetBytes("FRAME|$SatelliteId|$SpectralBand|$RegionCode|$IsoUtc")
}

# 2. Decompose Frame into Spatial-Temporal Sub-Frames (Tiles) & Hash Each Leaf
$TotalTiles = $TileGridRows * $TileGridCols
$ChunkSize  = [Math]::Max(1, [Math]::Ceiling($RawFrameBytes.Length / $TotalTiles))
$TileLeaves = [System.Collections.Generic.List[object]]::new()

for ($r = 0; $r -lt $TileGridRows; $r++) {
  for ($c = 0; $c -lt $TileGridCols; $c++) {
    $idx = ($r * $TileGridCols) + $c
    $offset = [Math]::Min($idx * $ChunkSize, $RawFrameBytes.Length - 1)
    $len    = [Math]::Min($ChunkSize, $RawFrameBytes.Length - $offset)
    $slice  = New-Object byte[] $len
    [Array]::Copy($RawFrameBytes, $offset, $slice, 0, $len)

    $pixelHash = H256Bytes $slice
    $tileMeta  = "SAT=$SatelliteId|BAND=$SpectralBand|REG=$RegionCode|TILE=${r}x${c}|UTC=$IsoUtc|PIX=$pixelHash"
    $tileHash  = H256Str $tileMeta

    $TileLeaves.Add([PSCustomObject]@{
      TileCoord = "${r},${c}"
      ByteSpan  = "${offset}..$($offset + $len - 1)"
      PixelHash = $pixelHash
      TileHash  = $tileHash
    })
  }
}

# 3. Compute Frame Merkle Root Across All Atmospheric Sub-Frames
$Layer = @($TileLeaves | ForEach-Object { $_.TileHash })
while ($Layer.Count -gt 1) {
  $Next = [System.Collections.Generic.List[string]]::new()
  for ($i = 0; $i -lt $Layer.Count; $i += 2) {
    $left  = $Layer[$i]
    $right = if (($i + 1) -lt $Layer.Count) { $Layer[$i + 1] } else { $left }
    $Next.Add((H256Str "$left|$right"))
  }
  $Layer = $Next.ToArray()
}
$FrameMerkleRoot = $Layer[0]

# 4. Seal XYO Bound-Witness Atmospheric Proof
$BoundWitnessHash = H256Str "XYO_ATMOS_WITNESS|HOST=$PrimaryHost|XYO=$XyoResolution|SAT=$SatelliteId|BAND=$SpectralBand|REG=$RegionCode|ROOT=$FrameMerkleRoot|UTC=$IsoUtc"

$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed = Join-Path $Erc721Repo "Matrix-Ledger"
[void][System.IO.Directory]::CreateDirectory($PriLed); [void][System.IO.Directory]::CreateDirectory($ErcLed)
$SealFile = Join-Path $PriLed "XYO_ATMOS_TILE_WITNESS_$Tag.json"

$WitnessRecord = [ordered]@{
  protocol         = "XYO-ATMOSPHERIC-SUBFRAME-WITNESS"
  licensorEntity   = $PrimaryHost
  xyoResolution    = $XyoResolution
  engineeredBy     = $EngineeredBy
  timestampUtc     = $IsoUtc
  ingestionMode    = $SourceMode
  satellite        = $SatelliteId
  spectralBand     = $SpectralBand
  region           = $RegionCode
  gridDimensions   = "${TileGridRows}x${TileGridCols}"
  frameMerkleRoot  = $FrameMerkleRoot
  boundWitnessHash = $BoundWitnessHash
  subFrameTiles    = $TileLeaves.ToArray()
}

$WitnessRecord | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force

$SshSigned = $false
if ([System.IO.File]::Exists($SignerKeyPath)) {
  $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
  $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-xyo-atmos-witness" $SealFile 2>&1
  $ErrorActionPreference = $p
  $SshSigned = [System.IO.File]::Exists("$SealFile.sig")
}

Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue

Write-Host "=== XYO ATMOSPHERIC SUB-FRAME TILE WITNESS SEALED ===" -ForegroundColor Cyan
$TileLeaves | Format-Table TileCoord, ByteSpan, PixelHash, TileHash -AutoSize
[PSCustomObject]@{
  Satellite        = "$SatelliteId ($SpectralBand)"
  Region           = $RegionCode
  IngestionMode    = $SourceMode
  TileCount        = "$TotalTiles (${TileGridRows}x${TileGridCols})"
  FrameMerkleRoot  = $FrameMerkleRoot
  BoundWitnessHash = $BoundWitnessHash
  OpenSSHSigned    = $SshSigned
  LedgerArtifact   = $SealFile
} | Format-List
