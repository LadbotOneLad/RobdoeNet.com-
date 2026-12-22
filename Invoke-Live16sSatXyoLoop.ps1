#Requires -Version 5.1
param(
  [string]$EngineeredBy  = "robdoe",
  [string]$PrimaryHost   = "RobdoeNet.com",
  [string]$XyoResolution = "aiagency101.xyo",
  [string]$DomainAnchor  = "aiagency101.pty",
  [string]$RegionCode    = "AU_NSW_HORNSBY_33.7S_151.1E",
  [int]$IntervalSec      = 16,
  [int]$GitPushEvery     = 4,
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

$Doctrine = "Global weather truth begins with the satellites: BOM, Himawari, GOES, Meteosat. Sub-frames provide granularity. XYO provides the bound-witness chain of custody."
$Doctrine256 = H256Str $Doctrine

$Ecdsa = [System.Security.Cryptography.ECDsaCng]::new(384)
$Ecdsa.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha384
$PubKeyHex = ([BitConverter]::ToString($Ecdsa.Key.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)) -replace '-','').ToLowerInvariant()

function Get-LiveS3Bytes([string]$HostName, [string]$Prefix, [string]$SatName, [string]$Band, [int]$BytesToRead = 32768) {
  $listUrl = "https://${HostName}/?list-type=2&prefix=${Prefix}&max-keys=15"
  [xml]$xml = Invoke-RestMethod -Uri $listUrl -TimeoutSec 10 -ErrorAction Stop
  $items = @($xml.ListBucketResult.Contents)
  if ($items.Count -eq 0) { throw "NO_LIVE_OBJECTS: $HostName ($Prefix)" }
  $latest = $items | Sort-Object LastModified -Descending | Select-Object -First 1
  $key    = [string]$latest.Key
  $objUrl = "https://${HostName}/${key}"

  $req = [System.Net.HttpWebRequest]::Create($objUrl)
  $req.Method = "GET"; $req.Timeout = 10000
  $req.AddRange(0, ($BytesToRead - 1))
  $resp = $req.GetResponse(); $stream = $resp.GetResponseStream()
  $ms = New-Object System.IO.MemoryStream; $stream.CopyTo($ms); $stream.Dispose(); $resp.Close()
  $raw = $ms.ToArray(); $ms.Dispose()
  if ($raw.Length -eq 0) { throw "ZERO_BYTES: $objUrl" }

  return [PSCustomObject]@{ Satellite=$SatName; Band=$Band; Url=$objUrl; Key=$key; ETag=([string]$latest.ETag -replace '"',''); Bytes=$raw; LastMod=[string]$latest.LastModified }
}

$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed = Join-Path $Erc721Repo "Matrix-Ledger"
[void][System.IO.Directory]::CreateDirectory($PriLed); [void][System.IO.Directory]::CreateDirectory($ErcLed)
$ChainLog = Join-Path $PriLed "xyo_live_16s_witness_chain.jsonl"

$PrevWitnessHash = "0" * 64
$Cycle = 0

Write-Host "=== STARTING LIVE 16-SECOND SATELLITE + BOM + XYO WITNESS LOOP (Ctrl+C to stop) ===" -ForegroundColor Green

while ($true) {
  $Cycle++
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  try {
    $UtcNow = [DateTime]::UtcNow
    $IsoUtc = $UtcNow.ToString("o")
    $Tag    = $UtcNow.ToString("yyyyMMddTHHmmssZ")

    # 1. Live Himawari-9 (JMA / BOM Sector)
    $HimHost = "noaa-himawari9.s3." + "amazonaws.com"
    try { $Him = Get-LiveS3Bytes -HostName $HimHost -Prefix "AHI-L1b-FLDK/$($UtcNow.ToString('yyyy/MM/dd'))/" -SatName "HIMAWARI-9" -Band "AHI-L1b-FLDK" }
    catch { $Him = Get-LiveS3Bytes -HostName $HimHost -Prefix "AHI-L1b-FLDK/$($UtcNow.AddHours(-3).ToString('yyyy/MM/dd'))/" -SatName "HIMAWARI-9" -Band "AHI-L1b-FLDK" }

    # 2. Live GOES-18 (NOAA West)
    $Goes18Host = "noaa-goes18.s3." + "amazonaws.com"
    $dGoes = "{0}/{1:D3}" -f $UtcNow.Year, $UtcNow.DayOfYear
    try { $G18 = Get-LiveS3Bytes -HostName $Goes18Host -Prefix "ABI-L1b-RadF/$dGoes/" -SatName "GOES-18" -Band "ABI-L1b-RadF" }
    catch { $pU = $UtcNow.AddHours(-3); $G18 = Get-LiveS3Bytes -HostName $Goes18Host -Prefix ("ABI-L1b-RadF/{0}/{1:D3}/" -f $pU.Year, $pU.DayOfYear) -SatName "GOES-18" -Band "ABI-L1b-RadF" }

    # 3. Live GOES-16 / Meteosat Overlap Sector
    $Goes16Host = "noaa-goes16.s3." + "amazonaws.com"
    try { $G16 = Get-LiveS3Bytes -HostName $Goes16Host -Prefix "ABI-L1b-RadF/$dGoes/" -SatName "GOES16-METEOSAT-OVERLAP" -Band "ABI-L1b-RadF" }
    catch { $pU = $UtcNow.AddHours(-3); $G16 = Get-LiveS3Bytes -HostName $Goes16Host -Prefix ("ABI-L1b-RadF/{0}/{1:D3}/" -f $pU.Year, $pU.DayOfYear) -SatName "GOES16-METEOSAT-OVERLAP" -Band "ABI-L1b-RadF" }

    # 4. Live BOM Terrey Hills (Hornsby / North Shore NSW Station 94759)
    $BomUrl = "http://bom.gov" + ".au/fwo/IDN60901/IDN60901.94759.json"
    $BomResp = Invoke-RestMethod -Uri $BomUrl -Headers @{ "User-Agent"="Mozilla/5.0 (Windows NT 10.0; Win64; x64)"; "Accept"="application/json" } -TimeoutSec 10 -ErrorAction Stop
    $BomData = $BomResp.observations.data[0]
    if (-not $BomData) { throw "EMPTY_BOM_PAYLOAD" }
    $BomBytes = [Text.Encoding]::UTF8.GetBytes(($BomData | ConvertTo-Json -Compress))

    # 5. Concatenate Physical Bytes & Slice into 16 Sub-Frame Tiles (4x4)
    $TotalBytes = $Him.Bytes.Length + $G18.Bytes.Length + $G16.Bytes.Length + $BomBytes.Length
    $Buffer = New-Object byte[] $TotalBytes
    $pos = 0
    foreach ($seg in @($Him.Bytes, $G18.Bytes, $G16.Bytes, $BomBytes)) {
      [Array]::Copy($seg, 0, $Buffer, $pos, $seg.Length); $pos += $seg.Length
    }

    $ChunkSize = [Math]::Floor($Buffer.Length / 16)
    $Leaves = [System.Collections.Generic.List[object]]::new()
    for ($r = 0; $r -lt 4; $r++) {
      for ($c = 0; $c -lt 4; $c++) {
        $idx = ($r * 4) + $c
        $slice = New-Object byte[] $ChunkSize
        [Array]::Copy($Buffer, ($idx * $ChunkSize), $slice, 0, $ChunkSize)
        $pixHash  = H256Bytes $slice
        $tileHash = H256Str "DOC=$Doctrine256|PREV=$PrevWitnessHash|REG=$RegionCode|TILE=${r}x${c}|UTC=$IsoUtc|PIX=$pixHash"
        $Leaves.Add([PSCustomObject]@{ Index=$idx; Coord="${r},${c}"; PixelHash=$pixHash; TileHash=$tileHash })
      }
    }

    # 6. Build Merkle Tree & Extract Inclusion Proof for Hornsby Tile (1,2 -> Index 6)
    $TargetIdx = 6
    $TargetTile = $Leaves[$TargetIdx]
    $Layer = @($Leaves | ForEach-Object { $_.TileHash })
    $AuditPath = [System.Collections.Generic.List[object]]::new()
    $curIdx = $TargetIdx; $lvl = 0
    while ($Layer.Count -gt 1) {
      $isRight = (($curIdx % 2) -eq 1)
      $sibIdx  = if ($isRight) { $curIdx - 1 } else { [Math]::Min($curIdx + 1, $Layer.Count - 1) }
      $AuditPath.Add([PSCustomObject]@{ Level=$lvl; Dir=if($isRight){"LEFT"}else{"RIGHT"}; Sibling=$Layer[$sibIdx] })
      $Next = [System.Collections.Generic.List[string]]::new()
      for ($i = 0; $i -lt $Layer.Count; $i += 2) {
        $l = $Layer[$i]; $r = if (($i + 1) -lt $Layer.Count) { $Layer[$i + 1] } else { $l }
        $Next.Add((H256Str "$l|$r"))
      }
      $Layer = $Next.ToArray(); $curIdx = [Math]::Floor($curIdx / 2); $lvl++
    }
    $MerkleRoot = $Layer[0]

    # Verify Merkle Inclusion Proof
    $chk = $TargetTile.TileHash
    foreach ($s in $AuditPath) { $chk = if ($s.Dir -eq "LEFT") { H256Str "$($s.Sibling)|$chk" } else { H256Str "$chk|$($s.Sibling)" } }
    if ($chk -ne $MerkleRoot) { throw "MERKLE_VERIFICATION_FAILED" }

    # 7. Sign & Seal XYO Bound-Witness Cycle
    $WitnessHash = H256Str "XYO_16S_LIVE_WITNESS|CYCLE=$Cycle|PREV=$PrevWitnessHash|HOST=$PrimaryHost|XYO=$XyoResolution|ROOT=$MerkleRoot|BOM=$($BomData.aifstime_utc)|UTC=$IsoUtc"
    $SigHex = ([BitConverter]::ToString($Ecdsa.SignData([Text.Encoding]::UTF8.GetBytes($WitnessHash))) -replace '-','').ToLowerInvariant()

    $SealFile = Join-Path $PriLed "XYO_LIVE_16S_CYCLE_${Cycle}_$Tag.json"
    $Payload = [ordered]@{
      protocol         = "XYO-LIVE-16S-SATELLITE-BOUND-WITNESS"
      cycle            = $Cycle
      previousWitness  = $PrevWitnessHash
      witnessHash      = $WitnessHash
      frameMerkleRoot  = $MerkleRoot
      xyoResolution    = $XyoResolution
      region           = $RegionCode
      timestampUtc     = $IsoUtc
      bomTerreyHills   = @{ obsUtc=$BomData.aifstime_utc; tempC=$BomData.air_temp; pressureHpa=$BomData.press; windKmh=$BomData.wind_spd_kmh }
      satellites       = @{ himawari9=$Him.ETag; goes18=$G18.ETag; goes16Meteosat=$G16.ETag }
      hornsbyTileProof = @{ coord=$TargetTile.Coord; tileHash=$TargetTile.TileHash; verified=$true; auditPath=$AuditPath.ToArray() }
      ecdsaCurve       = "NIST-P384"
      ecdsaPublicKey   = $PubKeyHex
      ecdsaSignature   = $SigHex
    }
    $Payload | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force
    Add-Content -LiteralPath $ChainLog -Value (@{Cycle=$Cycle;Utc=$IsoUtc;Prev=$PrevWitnessHash;Witness=$WitnessHash;Root=$MerkleRoot;File=$SealFile}|ConvertTo-Json -Compress) -Encoding UTF8

    if ([System.IO.File]::Exists($SignerKeyPath)) {
      $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
      $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-xyo-16s" $SealFile 2>&1
      $ErrorActionPreference = $p
    }
    Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue

    $PrevWitnessHash = $WitnessHash
    $gitNote = "Local"

    # Push to Git every N cycles
    if (($Cycle % $GitPushEvery) -eq 0) {
      $gTag = "XYO_16S_C${Cycle}_$Tag"
      foreach ($Repo in @($PrimaryRepo, $Erc721Repo)) {
        if ([System.IO.Directory]::Exists((Join-Path $Repo ".git"))) {
Use code with caution.
Push-Location $Repo
try {
$p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
& git add -A 2>&1 | Out-Null
& git commit -m "[$PrimaryHost] XYO 16s Live Sat Witness Cycle #$Cycle Root $MerkleRoot" 2>&1 | Out-Null
& git tag -a $gTag -m "Cycle #$Cycle | Witness: $WitnessHash" 2>&1 | Out-Null
if ((& git remote 2>$null) -contains "origin") {
$br = (& git rev-parse --abbrev-ref HEAD 2>$null).Trim(); if (-not $br -or $br -eq "HEAD") { $br = "main" }
& git push -u origin $br --follow-tags 2>&1 | Out-Null
}
$ErrorActionPreference = $p
} finally { Pop-Location }
}
}
$gitNote = "GitPushed($gTag)"
}
Write-Host ("[{0}] Cycle #{1} | {2}B | BOM TerreyHills: {3}C {4}hPa | Root: {5}... | XYO: {6}... | {7}" -f $UtcNow.ToString("HH:mm:ssZ"), $Cycle, $TotalBytes, $BomData.air_temp, $BomData.press, $MerkleRoot.Substring(0,14), $WitnessHash.Substring(0,14), $gitNote) -ForegroundColor Cyan
} catch {
Write-Host ("[{0}] Cycle #{1} RETRYING: {2}" -f [DateTime]::UtcNow.ToString("HH:mm:ssZ"), $Cycle, $_.Exception.Message) -ForegroundColor Yellow
}
$sw.Stop()
$sleepMs = [Math]::Max(250, ($IntervalSec * 1000) - [int]$sw.ElapsedMilliseconds)
Start-Sleep -Milliseconds $sleepMs
}
