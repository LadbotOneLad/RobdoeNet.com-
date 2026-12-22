#Requires -Version 5.1
param(
  [string]$EngineeredBy  = 'robdoe',
  [string]$PrimaryHost   = 'RobdoeNet.com',
  [string]$TargetDomain  = 'ERC721.com',
  [string]$WebPageAnchor = 'AiAgency101.pw',
  [string]$DomainAnchor  = 'aiagency101.pty',
  [string]$XyoResolution = 'aiagency101.xyo',
  [string]$Witness1      = 'robdoe.com',
  [string]$Witness2      = 'robdertdoe.pw',
  [string]$InstallDir    = 'C:\RobDoe',
  [string]$PrimaryRepo   = 'C:\bitcoin-erc721',
  [string]$Erc721Repo    = 'C:\ERC721-',
  [string]$GevDir        = 'C:\RobDoe\gods-eye-view',
  [string]$SignerKeyPath = "$HOME\.ssh\id_robdoe_signer",
  [int]$Cols             = 64,
  [int]$Rows             = 16,
  [int]$MaxIter          = 20
)

Add-Type -AssemblyName System.Numerics
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$SelfHash = if ($PSCommandPath -and ([System.IO.File]::Exists($PSCommandPath))) {
  (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant()
} else { 'MEMORY_EXEC' }

class AzatainCrypto {
  [System.Security.Cryptography.ECDsaCng]$Signer = [System.Security.Cryptography.ECDsaCng]::new(256)
  [string]$PubHex
  AzatainCrypto() {
    $this.Signer.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha256
    $this.PubHex = ([BitConverter]::ToString($this.Signer.Key.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)) -replace '-', '').ToLowerInvariant()
  }
  [string] Sha256([string]$s) {
    $h = [System.Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-', '').ToLowerInvariant() }
    finally { $h.Dispose() }
  }
  [string] Sha512([string]$s) {
    $h = [System.Security.Cryptography.SHA512]::Create()
    try { return ([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-', '').ToLowerInvariant() }
    finally { $h.Dispose() }
  }
  [string] Sign([string]$hex) {
    return ([BitConverter]::ToString($this.Signer.SignData([Text.Encoding]::UTF8.GetBytes($hex))) -replace '-', '').ToLowerInvariant()
  }
  [bool] Verify([string]$hex, [string]$sig) {
    $b = for ($i = 0; $i -lt $sig.Length; $i += 2) { [Convert]::ToByte($sig.Substring($i, 2), 16) }
    return $this.Signer.VerifyData([Text.Encoding]::UTF8.GetBytes($hex), [byte[]]$b)
  }
  [double] Float([string]$hex, [int]$o) {
    return ([Convert]::ToUInt32($hex.Substring($o, 8), 16) / [double][uint32]::MaxValue)
  }
}

$DocsDir = Join-Path $InstallDir 'docs'
$PriLed  = Join-Path $PrimaryRepo 'Matrix-Ledger'
$ErcLed  = Join-Path $Erc721Repo 'Matrix-Ledger'
[void][System.IO.Directory]::CreateDirectory($DocsDir)
[void][System.IO.Directory]::CreateDirectory($PriLed)
[void][System.IO.Directory]::CreateDirectory($ErcLed)

$EulaDoc = Join-Path $DocsDir 'ROBDOENET_AI_ENTITY_EULA.md'
Set-Content -LiteralPath $EulaDoc -Value "# $PrimaryHost EULA`r`nLicensor: $PrimaryHost ($EngineeredBy) | Anchor: $WebPageAnchor / $DomainAnchor ($XyoResolution)" -Encoding UTF8 -Force

$Prop    = [AzatainCrypto]::new()
$Iso     = [DateTime]::UtcNow.ToString('o')
$Tag     = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$Eula512 = $Prop.Sha512("ENTITY_EULA_LICENSE|HOST=$PrimaryHost|DOM=$TargetDomain|WEB=$WebPageAnchor|ANCHOR=$DomainAnchor|XYO=$XyoResolution|SELF=$SelfHash|DATE=$Iso")
$Eula256 = $Prop.Sha256($Eula512)
$Bal     = @{ TREASURY = 1000000.0; ($EngineeredBy.ToUpper()) = 5000.0; ZHA_BRIDGE = 250.0 }
$Chain   = [System.Collections.ArrayList]@(@{ Height = 0; Prev = ('0' * 64); BlockHash = $Eula256; eulaRootSha256 = $Eula256; scriptSelfSha256 = $SelfHash; webAnchor = $WebPageAnchor; xyoResolution = $XyoResolution; Quorum = 'LOCAL' })

function Invoke-SealBlock {
  $tip = $Chain[$Chain.Count - 1]
  $h   = $tip.Height + 1
  $meta = [ordered]@{ name = "$PrimaryHost #$h"; external_url = "https://$WebPageAnchor"; licensor = $PrimaryHost; xyo = $XyoResolution; eula256 = $Eula256; script256 = $SelfHash }
  $th  = $Prop.Sha256(($meta | ConvertTo-Json -Compress -Depth 5))
  $bh  = $Prop.Sha256("$h|$($tip.BlockHash)|$th|$Eula256")
  $sf  = Join-Path $PriLed "ENTITY_EULA_ERC721_BLOCK_${h}_$Tag.json"
  $blk = [ordered]@{ licensorEntity = $PrimaryHost; erc721Domain = $TargetDomain; webAnchor = $WebPageAnchor; xyoResolution = $XyoResolution; witnessDomains = @($Witness1, $Witness2); engineeredBy = $EngineeredBy; eulaRootSha512 = $Eula512; eulaRootSha256 = $Eula256; scriptSelfSha256 = $SelfHash; Height = $h; PrevHash = $tip.BlockHash; BlockHash = $bh; TokenHash = $th; ProposerSig = $Prop.Sign($bh); Quorum = 'LOCAL'; Metadata = $meta }
  $blk | ConvertTo-Json -Depth 7 | Out-File -FilePath $sf -Encoding UTF8 -Force
  $null = $Chain.Add($blk)

  if ([System.IO.File]::Exists($SignerKeyPath)) {
    $p = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n 'robdoenet-entity-eula-license' $sf 2>&1
    $ErrorActionPreference = $p
  }
  Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue

  $pj = Join-Path $GevDir 'public\robdoenet-oracle.json'
  if ([System.IO.File]::Exists($pj)) {
    $fd = Get-Content -LiteralPath $pj -Raw | ConvertFrom-Json
    $fd | Add-Member -NotePropertyName 'entityEulaLicense' -NotePropertyValue @{ entity = $PrimaryHost; webAnchor = $WebPageAnchor; root256 = $Eula256; script256 = $SelfHash; blockHash = $bh } -Force
    $fd | ConvertTo-Json -Depth 6 | Out-File -FilePath $pj -Encoding UTF8 -Force
  }
  return $blk
}

$Latest = Invoke-SealBlock
$GitTag = "ENTITY_EULA_ERC721_${PrimaryHost}_$Tag"
foreach ($Repo in @($PrimaryRepo, $Erc721Repo)) {
  if ([System.IO.Directory]::Exists($Repo)) {
    Copy-Item -LiteralPath $EulaDoc -Destination (Join-Path $Repo 'ROBDOENET_AI_ENTITY_EULA.md') -Force
    if ([System.IO.Directory]::Exists((Join-Path $Repo '.git'))) {
      Push-Location -LiteralPath $Repo
      try {
        $p = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        & git add -A 2>&1 | Out-Null
        & git commit -m "[$PrimaryHost] ERC-721 + EULA Block #$($Latest.Height) Root $Eula256" 2>&1 | Out-Null
        & git tag -a $GitTag -m "Anchor: $WebPageAnchor | Root256: $Eula256" 2>&1 | Out-Null
        if ((& git remote 2>$null) -contains 'origin') {
          $br = (& git rev-parse --abbrev-ref HEAD 2>$null).Trim()
          if (-not $br -or $br -eq 'HEAD') { $br = 'main' }
          & git push -u origin $br --follow-tags 2>&1 | Out-Null
        }
        $ErrorActionPreference = $p
      } finally { Pop-Location }
    }
  }
}

[PSCustomObject]@{ SavedScript = $PSCommandPath; ScriptSha256 = $SelfHash; Licensor = $PrimaryHost; Anchor = "$WebPageAnchor ($XyoResolution)"; EulaSha256 = $Eula256; Block1Hash = $Latest.BlockHash; GitTag = $GitTag } | Format-List

$Http = [System.Net.HttpListener]::new()
$Http.Prefixes.Add('http://localhost:8080/')
$Http.Start()
$UI = '<!doctype html><html><body style="font-family:monospace;background:#08090d;color:#e2e8f0;padding:20px">
<div id="lang-labels" style="margin:10px 0;padding:10px;border:1px solid #2d3748;background:#0d111a">
  <div><strong>Te Reo Māori (Ngāpuhi):</strong> Te Āhua Tōmua · Te Hinganga · Te Katinga o te Koromeke</div>
  <div><strong>Gamilaraay:</strong> Guwaay-dhuray · Garrang · Dhayn-gamil</div>
</div><h3>RobdoeNet.com Ledger</h3><pre id="out">Loading...</pre><script>async function load(){const d=await(await fetch("/state")).json();out.textContent=JSON.stringify(d,null,2);}setInterval(load,3000);load();</script></body></html>'
try {
  while ($Http.IsListening) {
    $ctx = $Http.GetContext(); $req = $ctx.Request; $res = $ctx.Response
    if ($req.Url.AbsolutePath -eq '/state') {
      $o = @{ Balances = $Bal; Tip = $Chain[$Chain.Count - 1] } | ConvertTo-Json -Depth 5
      $res.ContentType = 'application/json'
    } elseif ($req.Url.AbsolutePath -eq '/mine' -and $req.HttpMethod -eq 'POST') {
      $null = Invoke-SealBlock; $o = '{"ok":true}'; $res.ContentType = 'application/json'
    } else {
      $o = $UI; $res.ContentType = 'text/html'
    }
    $b = [Text.Encoding]::UTF8.GetBytes($o)
    $res.OutputStream.Write($b, 0, $b.Length)
    $res.Close()
  }
} finally { $Http.Stop(); $Http.Close() }
