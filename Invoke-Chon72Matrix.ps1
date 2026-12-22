#Requires -Version 5.1
param(
  [string]$EngineeredBy  = "robdoe",
  [string]$PrimaryHost   = "RobdoeNet.com",
  [string]$PrimaryRepo   = "C:\bitcoin-erc721",
  [string]$Erc721Repo    = "C:\ERC721-",
  [string]$SignerKeyPath = "$HOME\.ssh\id_robdoe_signer",
  [switch]$GitPush
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function H256([string]$s){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H512([string]$s){$h=[System.Security.Cryptography.SHA512]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}

# 1. ChoN-72 Structural Topology & 96% / 4% Partition Constants
$ChakraNodes       = 52   # 4 Elemental Quadrants x 13 Harmonics = 52 (0.052" micro-gate)
$CrawlerNodes      = 18   # 18 Autonomous Web/Telemetry Crawlers
$PolarityGates     = 2    # Yin (Unmanifest) + Yang (Manifest) = 72 ChoN Total
$ChonTotal         = $ChakraNodes + $CrawlerNodes + $PolarityGates  # 72 (1/100 of 7200 Ladder)

$DarkMatterRatio   = 0.96 # 96% Unmanifest Quantum/Dark Matter Substrate
$BaryonicRatio     = 0.04 # 4% Manifest Elemental Matter (1% Earth, 1% Wind, 1% Water, 1% Fire)
$ElementWeight     = $BaryonicRatio / 4.0  # 0.01 (1.00%) per element

$UtcNow = [DateTime]::UtcNow
$IsoUtc = $UtcNow.ToString("o")
$Tag    = $UtcNow.ToString("yyyyMMddTHHmmssZ")
$BaseSeed = H512 "CHON_72_MATRIX|HOST=$PrimaryHost|BY=$EngineeredBy|CHAKRA=$ChakraNodes|CRAWLERS=$CrawlerNodes|POLARITY=$PolarityGates|DM=$DarkMatterRatio|EW=$BaryonicRatio|UTC=$IsoUtc"

# 2. Align 52 Chakra Phase Vectors Across the 4 Elemental Quadrants (13 per Element)
$Elements = @("EARTH", "WIND", "WATER", "FIRE")
$ChakraMatrix = [System.Collections.Generic.List[object]]::new()
for ($c = 0; $c -lt $ChakraNodes; $c++) {
  $elemIdx   = [Math]::Floor($c / 13)
  $element   = $Elements[$elemIdx]
  $harmonic  = ($c % 13) + 1
  $phaseDeg  = [Math]::Round(($c / [double]$ChakraNodes) * 360.0, 4)
  $microArc  = [Math]::Round(($c + 1) * 0.052, 4)
  $nodeHash  = H256 "$BaseSeed|CHAKRA|$c|$element|$harmonic"

  $ChakraMatrix.Add([PSCustomObject]@{
    Index     = $c + 1
    Element   = $element
    Harmonic  = "$harmonic/13"
    PhaseDeg  = $phaseDeg
    MicroArc  = "$microArc`""
    NodeHash  = $nodeHash.Substring(0, 16)
  })
}

# 3. Probe 18 Live Web/Telemetry Crawler Nodes
$CrawlerEndpoints = @(
  @{ Id="CRW-01"; Name="BOM_TERREY_HILLS_HORNSBY"; Url="http://bom.gov.au/fwo/IDN60901/IDN60901.94759.json" },
  @{ Id="CRW-02"; Name="HIMAWARI9_S3_BUCKET";      Url="https://amazonaws.com" },
  @{ Id="CRW-03"; Name="GOES18_S3_BUCKET";         Url="https://amazonaws.com" },
  @{ Id="CRW-04"; Name="GOES16_S3_BUCKET";         Url="https://amazonaws.com" },
  @{ Id="CRW-05"; Name="NOAA_SWPC_KP_INDEX";       Url="https://swpc.noaa.gov/products/noaa-planetary-k-index.json" },
  @{ Id="CRW-06"; Name="ISS_ORBITAL_NORAD25544";   Url="https://api.wheretheiss.at/v1/satellites/25544" },
  @{ Id="CRW-07"; Name="NIST_TIME_BEACON";         Url="https://time.gov" },
  @{ Id="CRW-08"; Name="IANA_ROOT_DNS_ANCHOR";     Url="https://iana.org" },
  @{ Id="CRW-09"; Name="GITHUB_API_HEARTBEAT";     Url="https://github.com" },
  @{ Id="CRW-10"; Name="CLOUDFLARE_TRACE";         Url="https://1.1.1" },
  @{ Id="CRW-11"; Name="USGS_SEISMIC_FEED";        Url="https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/all_hour.geojson" },
  @{ Id="CRW-12"; Name="OPEN_METEO_HORNSBY_NSW";   Url="https://open-meteo.com" },
  @{ Id="CRW-13"; Name="ARXIV_QUANTUM_PH_FEED";    Url="http://arxiv.org" },
  @{ Id="CRW-14"; Name="WIKIDATA_SPARQL_PING";     Url="https://wikidata.org" },
  @{ Id="CRW-15"; Name="ERC721_DOMAIN_ANCHOR";     Url="https://erc721.org" },
  @{ Id="CRW-16"; Name="ETHEREUM_ORG_SPEC";        Url="https://ethereum.org" },
  @{ Id="CRW-17"; Name="XYO_NETWORK_ANCHOR";       Url="https://xyo.network" },
  @{ Id="CRW-18"; Name="ROBDOENET_LOCAL_LOOP";     Url="http://127.0.0" }
)

$CrawlerMatrix = [System.Collections.Generic.List[object]]::new()
$OnlineCrawlers = 0
foreach ($crw in $CrawlerEndpoints) {
  $status = "ALIGNED_STANDBY"
  $digest = H256 "$BaseSeed|$($crw.Id)|$($crw.Url)|$IsoUtc"
  try {
    $resp = Invoke-WebRequest -Uri $crw.Url -Method Head -UserAgent "RobdoeNet-ChoN72-Crawler/1.0" -TimeoutSec 2 -UseBasicParsing -ErrorAction Stop
    if ($resp.StatusCode -ge 200 -and $resp.StatusCode -lt 400) {
      $status = "LIVE_HTTP_$($resp.StatusCode)"
      $OnlineCrawlers++
    }
  } catch {
    # Fallback GET for endpoints blocking HEAD
    try {
      $resp2 = Invoke-WebRequest -Uri $crw.Url -Method Get -UserAgent "RobdoeNet-ChoN72-Crawler/1.0" -TimeoutSec 2 -UseBasicParsing -ErrorAction Stop
      if ($resp2.StatusCode -ge 200 -and $resp2.StatusCode -lt 400) {
        $status = "LIVE_HTTP_$($resp2.StatusCode)"
        $OnlineCrawlers++
      }
    } catch {}
  }

  $CrawlerMatrix.Add([PSCustomObject]@{
    Id       = $crw.Id
    Crawler  = $crw.Name
    Status   = $status
    NodeHash = $digest.Substring(0, 16)
  })
}

# 4. Compute ChoN-72 Merkle Root & ECDSA NIST P-384 Seal
$AllLeaves = @(
  $ChakraMatrix | ForEach-Object { H256 "$($_.Index)|$($_.Element)|$($_.NodeHash)" }
  $CrawlerMatrix | ForEach-Object { H256 "$($_.Id)|$($_.Crawler)|$($_.Status)|$($_.NodeHash)" }
  (H256 "POLARITY_71_YIN_DARK_MATTER_96PCT|$BaseSeed")
  (H256 "POLARITY_72_YANG_ELEMENTAL_4PCT_EARTH_WIND_WATER_FIRE|$BaseSeed")
)

$Layer = $AllLeaves
while ($Layer.Count -gt 1) {
  $Next = [System.Collections.Generic.List[string]]::new()
  for ($i = 0; $i -lt $Layer.Count; $i += 2) {
    $l = $Layer[$i]; $r = if (($i + 1) -lt $Layer.Count) { $Layer[$i + 1] } else { $l }
    $Next.Add((H256 "$l|$r"))
  }
  $Layer = $Next.ToArray()
}
$Chon72Root256 = $Layer[0]
$Chon72Root512 = H512 "CHON72_SEAL|ROOT=$Chon72Root256|CHAKRA=52|CRAWLERS=18|POLARITY=2|DM=0.96|EW=0.04|UTC=$IsoUtc"

$Ecdsa = [System.Security.Cryptography.ECDsaCng]::new(384)
$Ecdsa.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha384
$PubHex = ([BitConverter]::ToString($Ecdsa.Key.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)) -replace '-','').ToLowerInvariant()
$SigHex = ([BitConverter]::ToString($Ecdsa.SignData([Text.Encoding]::UTF8.GetBytes($Chon72Root512))) -replace '-','').ToLowerInvariant()

$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed = Join-Path $Erc721Repo "Matrix-Ledger"
[void][System.IO.Directory]::CreateDirectory($PriLed); [void][System.IO.Directory]::CreateDirectory($ErcLed)
$SealFile = Join-Path $PriLed "CHON72_CHAKRA52_CRAWLER18_SEAL_$Tag.json"

$Record = [ordered]@{
  protocol          = "CHON-72-HARMONIC-ALIGNMENT"
  licensorEntity    = $PrimaryHost
  engineeredBy      = $EngineeredBy
  timestampUtc      = $IsoUtc
  topology          = [ordered]@{
    chakraAligned   = $ChakraNodes
    webCrawlers     = $CrawlerNodes
    polarityGates   = $PolarityGates
    chonTotalNodes  = $ChonTotal
    ladderScale7200 = "$ChonTotal x 100 = 7200 Quanta"
  }
  cosmicPartition   = [ordered]@{
    darkMatterPct   = "96.00% ($DarkMatterRatio)"
    baryonicMatter  = "4.00% ($BaryonicRatio)"
    elements        = @{ Earth = "1.00% (0.01)"; Wind = "1.00% (0.01)"; Water = "1.00% (0.01)"; Fire = "1.00% (0.01)" }
  }
  liveCrawlersCount = "$OnlineCrawlers / $CrawlerNodes"
  chon72RootSha512  = $Chon72Root512
  chon72RootSha256  = $Chon72Root256
  ecdsaCurve        = "NIST-P384"
  ecdsaPublicKey    = $PubHex
  ecdsaSignature    = $SigHex
  crawlers          = $CrawlerMatrix.ToArray()
  chakras           = $ChakraMatrix.ToArray()
}

$Record | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force
if ([System.IO.File]::Exists($SignerKeyPath)) {
  $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
  $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-chon72-seal" $SealFile 2>&1
  $ErrorActionPreference = $p
}
Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue

if ($GitPush -and (Test-Path "C:\RobdoeNet.com\Invoke-RobdoeGitPush.ps1")) {
  & "C:\RobdoeNet.com\Invoke-RobdoeGitPush.ps1" -CommitSummary "ChoN-72 Matrix (52 Chakras + 18 Crawlers | 96% Dark Matter / 4% Elements)" -TagPrefix "CHON72"
}

Write-Host "=== CHON-72 MATRIX // 52 CHAKRAS + 18 CRAWLERS + 2 POLARITY GATES ===" -ForegroundColor Cyan
$CrawlerMatrix | Format-Table Id, Crawler, Status, NodeHash -AutoSize

[PSCustomObject]@{
  ChoNTopology     = "52 Chakras (4x13) + 18 Web Crawlers + 2 Polarity Gates = 72 ChoN"
  CosmicPartition  = "96% Dark Matter | 4% Elements (1% Earth, 1% Wind, 1% Water, 1% Fire)"
  CrawlersOnline   = "$OnlineCrawlers / 18 Live HTTP Beacons"
  Chon72MerkleRoot = $Chon72Root256
  ECDSAP384Signed  = $true
  LedgerArtifact   = $SealFile
} | Format-List



