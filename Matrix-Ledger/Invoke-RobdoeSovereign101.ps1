#Requires -Version 5.1
param(
  [string]$EngineeredBy  = "robdoe",
  [string]$PrimaryHost   = "RobdoeNet.com",
  [string]$WebAnchor     = "AiAgency101.pw",
  [string]$XyoResolution = "aiagency101.xyo",
  [bool]$AutoMintDns     = $true,
  [string]$SelfDir       = "C:\RobdoeNet.com",
  [string]$PrimaryRepo   = "C:\bitcoin-erc721",
  [string]$Erc721Repo    = "C:\ERC721-",
  [string]$SignerKeyPath = "$HOME\.ssh\id_robdoe_signer",
  [int]$StartPort        = 8080,
  [int]$AutoIntervalSec  = 15
)
Add-Type -AssemblyName System.Numerics; Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# --- SELF-SAVING BOOTSTRAP (Strict-Mode Safe) ---
[void][System.IO.Directory]::CreateDirectory($SelfDir)
$SelfPath = Join-Path $SelfDir "Invoke-RobdoeSovereign101.ps1"
$SelfCode = $null
if ($PSCommandPath -and [System.IO.File]::Exists($PSCommandPath)) {
  $SelfCode = [System.IO.File]::ReadAllText($PSCommandPath)
} elseif ($MyInvocation.MyCommand.PSObject.Properties['Definition'] -and $MyInvocation.MyCommand.Definition) {
  $SelfCode = $MyInvocation.MyCommand.Definition
}
if (-not [string]::IsNullOrWhiteSpace($SelfCode)) {
  [System.IO.File]::WriteAllText($SelfPath, $SelfCode, [System.Text.UTF8Encoding]::new($false))
}
$SelfHash = if ([System.IO.File]::Exists($SelfPath)) {
  (Get-FileHash -LiteralPath $SelfPath -Algorithm SHA256).Hash.ToLowerInvariant()
} else { "MEMORY_EXEC" }
Write-Host "[SELF-SAVED] $SelfPath (SHA256: $($SelfHash.Substring(0,16))...)" -ForegroundColor DarkCyan

function H256([string]$s){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H512([string]$s){$h=[System.Security.Cryptography.SHA512]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}

# --- DOMAIN MINTING & MULTI-CHAIN RPC SCANNER ---
$DomainWallets = @(
  [ordered]@{ Address = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018"; Type = "Self-custody wallet"; Role = "Primary Sovereign" }
  [ordered]@{ Address = "0xabf4e0A237E4632b1740fdBe118162aA33b4F5aD"; Type = "Self-custody wallet"; Role = "Secondary Vault" }
  [ordered]@{ Address = "0x1AE2AF702063d304F8EBAC2153c91D79c62E381c"; Type = "Custody Lite Wallet"; Role = "Operational Bridge" }
)

$RpcNetworks = @(
  @{ Name = "Local-31334";  Url = "http://127.0.0.1:31334";                Symbol = "ETH"; Timeout = 1 }
  @{ Name = "Local-31337";  Url = "http://127.0.0.1:31337";                Symbol = "ETH"; Timeout = 1 }
  @{ Name = "Eth-Mainnet";  Url = "https://publicnode.com";   Symbol = "ETH"; Timeout = 3 }
  @{ Name = "Polygon-PoS";  Url = "https://polygon-rpc.com";               Symbol = "POL"; Timeout = 3 }
)

function Convert-WeiHexToNative([string]$hexWei) {
  $clean = ($hexWei -replace '^0x','').Trim()
  if ([string]::IsNullOrEmpty($clean) -or $clean -eq '0') { return 0.0 }
  $wei = [bigint]::Parse("0" + $clean, [System.Globalization.NumberStyles]::HexNumber)
  $div = [bigint]::Pow([bigint]10, 12) # Leave 10^6 micro-units for exact decimal division
  $micro = [double]($wei / $div)
  return [Math]::Round(($micro / 1000000.0), 6)
}

function Get-MultiChainWalletState {
  $netHeads = @()
  foreach ($net in $RpcNetworks) {
    try {
      $bBlk = '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}'
      $rBlk = Invoke-RestMethod -Uri $net.Url -Method Post -ContentType 'application/json' -Body $bBlk -TimeoutSec $net.Timeout -ErrorAction Stop
      $blkNum = [Convert]::ToInt64(([string]$rBlk.result -replace '^0x',''), 16)
      $netHeads += [ordered]@{ Network=$net.Name; Url=$net.Url; Symbol=$net.Symbol; Online=$true; BlockNumber=$blkNum }
    } catch {
      $netHeads += [ordered]@{ Network=$net.Name; Url=$net.Url; Symbol=$net.Symbol; Online=$false; BlockNumber=$null }
    }
  }

  $walletTelemetry = @()
  foreach ($w in $DomainWallets) {
    $addr = $w.Address
    $balances = @()
    foreach ($nh in $netHeads) {
      if ($nh.Online) {
        try {
          $bBal = "{`"jsonrpc`":`"2.0`",`"method`":`"eth_getBalance`",`"params`":[`"$addr`",`"latest`"],`"id`":2}"
          $bNon = "{`"jsonrpc`":`"2.0`",`"method`":`"eth_getTransactionCount`",`"params`":[`"$addr`",`"latest`"],`"id`":3}"
          $rBal = Invoke-RestMethod -Uri $nh.Url -Method Post -ContentType 'application/json' -Body $bBal -TimeoutSec 2 -ErrorAction Stop
          $rNon = Invoke-RestMethod -Uri $nh.Url -Method Post -ContentType 'application/json' -Body $bNon -TimeoutSec 2 -ErrorAction Stop
          $val  = Convert-WeiHexToNative ([string]$rBal.result)
          $non  = [Convert]::ToInt64(([string]$rNon.result -replace '^0x',''), 16)
          $balances += [ordered]@{ Network=$nh.Network; Symbol=$nh.Symbol; Balance=$val; Nonce=$non; Status="LIVE" }
        } catch {
          $balances += [ordered]@{ Network=$nh.Network; Symbol=$nh.Symbol; Balance=$null; Nonce=$null; Status="RPC_ERR" }
        }
      } else {
        $balances += [ordered]@{ Network=$nh.Network; Symbol=$nh.Symbol; Balance=$null; Nonce=$null; Status="OFFLINE" }
      }
    }
    $walletTelemetry += [ordered]@{
      Address  = $addr
      Type     = $w.Type
      Role     = $w.Role
      Networks = $balances
    }
  }

  $rawDigest = "XYO-MINT|$XyoResolution|AUTO=$AutoMintDns|" + ($walletTelemetry | ConvertTo-Json -Compress -Depth 5)
  return [ordered]@{
    resolvesTo    = $XyoResolution
    autoMintDns   = $AutoMintDns
    walletRoot256 = (H256 $rawDigest)
    rpcHeads      = $netHeads
    wallets       = $walletTelemetry
  }
}

# --- PHICS-STROBE-1935 ENGINE ---
function Invoke-PhicsStrobe([string]$seed512) {
  $w0 = [Math]::PI; $gam = 0.01935; $dt = 0.0625
  $x = ([Convert]::ToUInt32($seed512.Substring(0,8),16)/[double][uint32]::MaxValue)*2.0-1.0
  $v = ([Convert]::ToUInt32($seed512.Substring(8,8),16)/[double][uint32]::MaxValue)*2.0-1.0
  $acc = $seed512; $pts = @(); $pulses = [Collections.Generic.List[object]]::new()

  for($k=1;$k -le 16;$k++){
    $tSec = [Math]::Round($k * $dt, 4)
    $a = -($gam*$v)-(($w0*$w0)*$x)
    $v += $a*$dt; $x += $v*$dt
    $yNorm = $v / $w0
    $strobeRad = [Math]::Round([Math]::Atan2($yNorm, $x), 8)
    $hamiltonian = [Math]::Round(0.5 * (($x * $x) + ($yNorm * $yNorm)), 8)
    $acc = H512 "$acc|$k|$([Math]::Round($x,8))|$([Math]::Round($v,8))|$strobeRad|$hamiltonian"

    $pulses.Add([PSCustomObject]@{
      Pulse=$k; TimeSec=$tSec; PositionX=[Math]::Round($x,8); VelocityV=[Math]::Round($v,8)
      StrobeRad=$strobeRad; Hamiltonian=$hamiltonian; FoldDigest=$acc.Substring(0,24)
    })
    $pts += @{ x=$x; y=$yNorm }
  }

  $W=56; $H=17; $G=New-Object 'char[,]' $H,$W
  $midR = 8; $midC = 28
  for($r=0;$r -lt $H;$r++){for($c=0;$c -lt $W;$c++){$G[$r,$c]=if($r -eq $midR -and $c -eq $midC){'+'}elseif($r -eq $midR){'-'}elseif($c -eq $midC){'|'}else{' '}}}
  $max = ($pts | ForEach-Object { [Math]::Max([Math]::Abs($_.x),[Math]::Abs($_.y)) } | Measure-Object -Maximum).Maximum; if($max -le 0){$max=1.0}
  $gl = @('1','2','3','4','5','6','7','8','9','A','B','C','D','E','F','@')
  for($i=0;$i -lt 16;$i++){
    $col = [Math]::Min($W-1,[Math]::Max(0,[int][Math]::Round(((($pts[$i].x/($max*1.1))+1.0)*0.5)*($W-1))))
    $row = [Math]::Min($H-1,[Math]::Max(0,[int][Math]::Round(((1.0-($pts[$i].y/($max*1.1)))*0.5)*($H-1))))
    $G[$row,$col] = $gl[$i]
  }
  $wheel = (0..($H-1) | ForEach-Object { $r=$_; -join (0..($W-1) | ForEach-Object { $G[$r,$_] }) }) -join "`n"
  $root256 = H256 $acc

  $ecdsaValid = $false
  $ecdsa = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP384)
  try {
    $payloadBytes = [Text.Encoding]::UTF8.GetBytes("PHICS-STROBE-1935|$root256|$acc")
    $sigBytes = $ecdsa.SignData($payloadBytes, [System.Security.Cryptography.HashAlgorithmName]::SHA384)
    $ecdsaValid = $ecdsa.VerifyData($payloadBytes, $sigBytes, [System.Security.Cryptography.HashAlgorithmName]::SHA384)
  } finally { $ecdsa.Dispose() }

  return [ordered]@{ protocol="PHICS-STROBE-1935"; root256=$root256; finalRoot512=$acc; ecdsaP384Valid=$ecdsaValid; pulses=$pulses.ToArray(); wheel=$wheel }
}

# --- ROOHASH LOOM GENERATOR ---
function Invoke-RooHashLoom {
  param([string]$Seed512,[double]$Yin,[double]$Yang,[int]$Height)
  $rows = 16; $cols = 48
  $glyphs = @(' ', '.', ':', '-', '=', '+', '*', '#', '%', '@')
  $warpBig = [bigint]::Parse("0" + $Seed512.Substring(0, 64), [System.Globalization.NumberStyles]::HexNumber)
  $weftBig = [bigint]::Parse("0" + $Seed512.Substring(64, 64), [System.Globalization.NumberStyles]::HexNumber)
  $primeMod = [bigint]::Parse("2147483647")

  $loomState = H256 "ROOHASH-LOOM-INIT|$Seed512|$Height"
  $fabricRows = [Collections.Generic.List[string]]::new()
  $activeThreads = 0

  for ($r = 0; $r -lt $rows; $r++) {
    $sb = [Text.StringBuilder]::new()
    $warpStep = [bigint]::ModPow(($warpBig + [bigint]($r + $Height)), [bigint]17, $primeMod)
    $weftStep = [bigint]::ModPow(($weftBig + [bigint](($r * 3) + 1)), [bigint]31, $primeMod)
    $shuttle  = ([int64]$warpStep) -bxor ([int64]$weftStep)

    for ($c = 0; $c -lt $cols; $c++) {
      $hexByte = [Convert]::ToInt32($loomState.Substring((($c * 2) % 62), 2), 16)
      $phase   = [Math]::Sin((($r + 1) * ($c + 1) * $Yin) / 3.14159) + [Math]::Cos((($c - $r) * $Yang) / 1.61803)
      $bitMix  = (($shuttle -shr ($c % 31)) -bxor $hexByte) -band 255
      $energy  = (($bitMix / 255.0) * 0.65) + ((($phase + 2.0) / 4.0) * 0.35)
      $gIdx    = [int][Math]::Floor([Math]::Min(0.999, [Math]::Max(0.0, $energy)) * $glyphs.Count)
      if ($gIdx -ge 5) { $activeThreads++ }
      [void]$sb.Append($glyphs[$gIdx])
    }
    $rowStr = $sb.ToString()
    $fabricRows.Add($rowStr)
    $loomState = H256 "$loomState|R$r|$shuttle|$rowStr"
  }

  $density = [Math]::Round(($activeThreads / [double]($rows * $cols)) * 100.0, 2)
  $tapestry = ($fabricRows -join "`n")
  $rooHash  = H256 "ROOHASH-FINAL|$loomState|$tapestry"

  return [ordered]@{
    rooHash256=$rooHash; warpResidue=($warpBig % $primeMod).ToString(); weftResidue=($weftBig % $primeMod).ToString()
    threadDensity=$density; dimensions="${cols}x${rows}"; tapestry=$tapestry
  }
}

function Get-XyoTelemetry {
  $satSrc = "LIVE_ISS_25544"; $swpcSrc = "LIVE_NOAA_SWPC"
  try {
    $iss = Invoke-RestMethod -Uri "https://wheretheiss.at" -TimeoutSec 4 -ErrorAction Stop
    $sat = @{ lat=[Math]::Round([double]$iss.latitude,5); lon=[Math]::Round([double]$iss.longitude,5); alt=[Math]::Round([double]$iss.altitude,2); vel=[Math]::Round([double]$iss.velocity,1) }
  } catch {
    $satSrc = "EPHEMERIS_FALLBACK"; $u = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $sat = @{ lat=[Math]::Round([Math]::Sin($u/5400.0)*51.64,5); lon=[Math]::Round((($u%5400)/5400.0)*360.0-180.0,5); alt=418.5; vel=27580.0 }
  }
  try {
    $kpRaw = Invoke-RestMethod -Uri "https://noaa.gov" -TimeoutSec 4 -ErrorAction Stop
    $kp = [double]$kpRaw[$kpRaw.Count - 1][1]
  } catch { $swpcSrc = "NOAA_FALLBACK"; $kp = 2.33 }
  return @{ satSource=$satSrc; swpcSource=$swpcSrc; sat=$sat; kp=$kp }
}

function Get-Entropoly([string]$seed) {
  $dh=H256 "ENTROPOLY-R1|$seed"; $g=@('#','@','%','*','+','=','-',':','.',' ')
  $st=-join(0..63|ForEach-Object{if(($_ % 3) -eq 0){'#'}elseif(($_ % 2) -eq 0){'+'}else{$g[[Convert]::ToInt32($dh.Substring(($_*2)%62,2),16)%10]}})
  $prev=-1.0; $cyc=0
  for($n=1;$n -le 16;$n++){
    $cyc=$n; $sh=H256 "$dh|$st"; $sb=[Text.StringBuilder]::new(); $surv=0
    for($i=0;$i -lt 64;$i++){$c=$st[$i];$mb=[Convert]::ToInt32($sh.Substring(($i*2)%62,2),16);if((($c -in @('#','@','+')) -or (($mb%4) -eq 0)) -and $c -ne '.'){[void]$sb.Append($c);$surv++}else{[void]$sb.Append('.')}}
    $loss=if($surv -eq 0){$st}else{$sb.ToString()}; $rb=[Text.StringBuilder]::new()
    for($i=0;$i -lt 64;$i++){$c=$loss[$i];if($c -eq '.'){$l=if($i -gt 0){$loss[$i-1]}else{'#'};$r=if($i -lt 63){$loss[$i+1]}else{'#'};if($l -eq '#' -and $r -eq '#'){[void]$rb.Append('+')}elseif($l -in @('#','+') -or $r -in @('#','+')){[void]$rb.Append(':')}else{[void]$rb.Append('.')}}else{[void]$rb.Append($c)}}
    $st=$rb.ToString(); $sig=H256 "$surv|$(H256 $loss)"; $cnt=@{}; foreach($ch in "$sig|$st".ToCharArray()){$cnt[$ch]=[int]$cnt[$ch]+1}
    $me=0.0; foreach($k in $cnt.Keys){$p=$cnt[$k]/129.0;$me-=$p*[Math]::Log($p,2.0)}; $me=[Math]::Round($me,6)
    if($me -eq $prev){break}; $prev=$me
  }
  return @{ Attractor=$st; MetaEntropy=$prev; Cycle=$cyc; Hash=(H256 "$dh|$prev|$st") }
}

function Render-ChonQubit([double]$qp,[string]$prev,[double]$yin,[double]$yang){
  $g=@(' ','.',':','-','=','+','*','#','%','@'); $phi=1.61803398875; $sm=([Convert]::ToInt32($prev.Substring(0,2),16)/255.0)*0.18
  $cR=-0.7269+($sm*[Math]::Cos($qp)*($yin+0.5)); $cI=0.1889+($sm*[Math]::Sin($qp*$phi)*($yang+0.5)); $out=[Collections.Generic.List[string]]::new()
  for($y=0;$y -lt 14;$y++){$sb=[Text.StringBuilder]::new();$ny=(($y/13.0)*2.0-1.0)*1.15;for($x=0;$x -lt 58;$x++){
    $nx=(($x/57.0)*2.0-1.0)*1.48;$rad=[Math]::Sqrt(($nx*$nx)+($ny*$ny))+1e-6;$th=[Math]::Atan2($ny,$nx)
    $koori=([Math]::Sin(($th*3.0)+([Math]::Log($rad+0.08)*6.5)-$qp)*0.65)+([Math]::Cos(($rad*9.0)-($qp*0.8))*0.35)
    $murri=([Math]::Cos(($th*2.0)-([Math]::Log($rad+0.05)*5.2)+($qp*1.25))*0.70)+([Math]::Sin(($rad*11.5)+$th)*0.30)
    $koru=([Math]::Sin($th-([Math]::Log($rad+0.04)*($phi*3.2))+($qp*0.5))*0.72)+([Math]::Exp(-[Math]::Pow(($rad-0.32),2)*28.0)*[Math]::Cos($th+$qp)*0.28)
    $piezo=([Math]::Cos(($nx*14.0)+$qp)+[Math]::Cos((($nx*0.5)+($ny*0.866))*14.0-$qp)+[Math]::Cos((($nx*0.5)-($ny*0.866))*14.0+$qp))/3.0
    $zx=$nx+($koori*0.05)+($koru*0.05)+($piezo*0.025);$zy=$ny+($murri*0.05)-($koru*0.05)+($piezo*0.025);$it=0
    while((($zx*$zx)+($zy*$zy) -le 4.0) -and ($it -lt 18)){$t=($zx*$zx)-($zy*$zy)+$cR;$zy=(2.0*$zx*$zy)+$cI;$zx=$t;$it++}
    $sc=(($it/18.0)*0.42)+([Math]::Abs(($koori*0.34)+($murri*0.33)+($koru*0.33))*0.43)+([Math]::Abs($piezo)*0.15)
    [void]$sb.Append($g[[int][Math]::Floor([Math]::Min(0.999,[Math]::Max(0.0,$sc))*10)])
  };$out.Add($sb.ToString())};return ($out -join "`n")
}

$PriLed=Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed=Join-Path $Erc721Repo "Matrix-Ledger"
[void][System.IO.Directory]::CreateDirectory($PriLed); [void][System.IO.Directory]::CreateDirectory($ErcLed)
$DagJsonl=Join-Path $PriLed "sovereign_dag_ledger.jsonl"

$Chain=[Collections.ArrayList]@(@{Height=0;PrevHash=('0'*64);BlockHash=(H256 "GENESIS|$SelfHash");Yin=0.5;Yang=0.5;Art='GENESIS'})
if([System.IO.File]::Exists($DagJsonl)){
  $lastLine = Get-Content -LiteralPath $DagJsonl -Tail 1 -ErrorAction SilentlyContinue
  if($lastLine){
    try {
      $prevTip = $lastLine | ConvertFrom-Json
      if($prevTip.PSObject.Properties['Artifact'] -and $prevTip.Artifact -and [System.IO.File]::Exists($prevTip.Artifact)){
        $loadedBlk = Get-Content -LiteralPath $prevTip.Artifact -Raw | ConvertFrom-Json
        if($loadedBlk.PSObject.Properties['Height'] -and $loadedBlk.PSObject.Properties['BlockHash']){
          $null = $Chain.Add($loadedBlk)
        }
      }
    } catch {}
  }
}

$script:AutoSeal = $false; $script:LastSeal = [DateTime]::UtcNow

function Invoke-MasterSeal([bool]$GitPush = $false) {
  $tip = $Chain[$Chain.Count - 1]
  $prevH = if($tip.PSObject.Properties['Height']){ [int]$tip.Height } else { 0 }
  $prevB = if($tip.PSObject.Properties['BlockHash']){ [string]$tip.BlockHash } else { ('0'*64) }
  $h = $prevH + 1; $ts = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')

  $domainMinting = Get-MultiChainWalletState
  $wRoot = $domainMinting.walletRoot256

  $xyo = Get-XyoTelemetry
  $yin = [Math]::Round([Math]::Min(0.95,[Math]::Max(0.05,($xyo.kp/9.0)*0.85)),4); $yang=[Math]::Round(1.0-$yin,4)
  $ent = Get-Entropoly "$prevB|$wRoot|$($xyo.sat.lat)|$($xyo.sat.lon)|$($xyo.kp)"
  $s512 = H512 "$PrimaryHost|$XyoResolution|$wRoot|$($ent.Hash)|$($xyo | ConvertTo-Json -Compress)"
  $strobe = Invoke-PhicsStrobe $s512
  $loom = Invoke-RooHashLoom -Seed512 $s512 -Yin $yin -Yang $yang -Height $h
  $qp = (2.0*[Math]::PI*0.32768*$h)+(($yin-$yang)*1.6180339)
  $art = Render-ChonQubit $qp $ent.Hash $yin $yang
  $bh = H256 "$h|$prevB|$wRoot|$s512|$($strobe.root256)|$($loom.rooHash256)|$ts"

  $tag = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
  $sf = Join-Path $PriLed "PHICS_STROBE_1935_SEAL_$tag.json"
  $sshSigned = $false
  $gTag = "PHICS_STROBE_1935_${PrimaryHost}_$tag"

  $blk = [ordered]@{
    Height=$h; PrevHash=$prevB; TsUtc=$ts; Host=$PrimaryHost; WebAnchor=$WebAnchor; SelfPath=$SelfPath; SelfSha256=$SelfHash
    DomainMinting=$domainMinting; BlockHash=$bh; Yin=$yin; Yang=$yang; XyoTelemetry=$xyo
    Entropoly=$ent; Strobe1935=$strobe; RooHashLoom=$loom; Art=$art; GitTag=$gTag
  }
  $blk | ConvertTo-Json -Depth 7 | Out-File -FilePath $sf -Encoding UTF8 -Force
  Add-Content -LiteralPath $DagJsonl -Value (@{Height=$h;TsUtc=$ts;ResolvesTo=$XyoResolution;WalletRoot256=$wRoot;BlockHash=$bh;Strobe256=$strobe.root256;RooHash256=$loom.rooHash256;Artifact=$sf}|ConvertTo-Json -Compress) -Encoding UTF8
  $null = $Chain.Add($blk); $script:LastSeal = [DateTime]::UtcNow

  if([System.IO.File]::Exists($SelfPath)){
    Copy-Item -LiteralPath $SelfPath -Destination (Join-Path $PriLed "Invoke-RobdoeSovereign101.ps1") -Force -ErrorAction SilentlyContinue
  }

  if([System.IO.File]::Exists($SignerKeyPath)){
    $p=$ErrorActionPreference;$ErrorActionPreference="Continue"
    $null=& ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-master-seal" $sf 2>&1
    if($LASTEXITCODE -eq 0){ $sshSigned = $true }
    $ErrorActionPreference=$p
  }
  Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue

  $syncStatus = @()
  if($GitPush){
    foreach($Repo in @($PrimaryRepo, $Erc721Repo)){
      if([System.IO.Directory]::Exists((Join-Path $Repo ".git"))){
        Push-Location $Repo
        try{
          $p=$ErrorActionPreference;$ErrorActionPreference="Continue"
          & git add -A 2>&1|Out-Null; & git commit -m "[$PrimaryHost] Seal #$h ($XyoResolution) Root $($strobe.root256)" 2>&1|Out-Null
          & git tag -a $gTag -m "Seal #$h | $XyoResolution | Root: $($strobe.root256)" 2>&1|Out-Null
          $br=(& git rev-parse --abbrev-ref HEAD 2>$null).Trim(); if(-not $br -or $br -eq "HEAD"){$br="main"}
          if((& git remote 2>$null) -contains "origin"){
            & git push -u origin $br --follow-tags 2>&1|Out-Null
            $syncStatus += "$Repo ($br -> origin)"
          } else { $syncStatus += "$Repo ($br local)" }
          $ErrorActionPreference=$p
        }finally{Pop-Location}
      }
    }
  } else { $syncStatus += "Local Ledger Only" }

  Write-Host "`n=== PHICS STROBE 1935 // MULTI-CHAIN SOVEREIGN SEAL #$h ===" -ForegroundColor Cyan
  ($strobe.pulses | Format-Table -AutoSize | Out-String).TrimEnd() | Write-Host -ForegroundColor White
  Write-Host "`n--- MULTI-CHAIN RPC & WALLET TELEMETRY ($XyoResolution) ---" -ForegroundColor Yellow
  foreach($w in $domainMinting.wallets){
    $liveStr = ($w.Networks | ForEach-Object { if($_.Status -eq 'LIVE'){ "$($_.Network): $($_.Balance) $($_.Symbol) (n=$($_.Nonce))" } else { "$($_.Network): OFF" } }) -join " | "
    Write-Host ("  {0} [{1}] -> {2}" -f $w.Address.Substring(0,10), $w.Type, $liveStr) -ForegroundColor Gray
  }
  Write-Host "`n--- STROBOSCOPIC PHASE-SPACE WHEEL (X vs V/w0 | Pulses 1..F,@) ---" -ForegroundColor Yellow
  Write-Host $strobe.wheel -ForegroundColor Green
  Write-Host @"

ResolvesTo     : $XyoResolution (AutoMintDNS: $AutoMintDns)
WalletRoot256  : $wRoot
FinalRoot256   : $($strobe.root256)
RooHash256     : $($loom.rooHash256) (Density: $($loom.threadDensity)%)
ECDSAP384Valid : $($strobe.ecdsaP384Valid) | OpenSSHSigned: $sshSigned
GitSync        : $($syncStatus -join ' | ')
"@ -ForegroundColor Gray

  return $blk
}

$null = Invoke-MasterSeal -GitPush $false

# --- AUTO-PORT FALLBACK LISTENER (8080..8099) ---
$Http = $null; $ListenPrefix = ""
for ($port = $StartPort; $port -le ($StartPort + 19); $port++) {
  $tryPrefix = "http://localhost:$port/"
  $listener = [Net.HttpListener]::new()
  $listener.Prefixes.Add($tryPrefix)
  try {
    $listener.Start()
    $Http = $listener
    $ListenPrefix = $tryPrefix
    break
  } catch { $listener.Close() }
}
if (-not $Http) { throw "No free port available between $StartPort and $($StartPort + 19)." }
Write-Host "`n=== MASTER SOVEREIGN COCKPIT LIVE AT $ListenPrefix ===" -ForegroundColor Green

$UI = @'
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>RobdoeNet Cockpit // aiagency101.xyo</title>
<style>
body{font-family:monospace;background:#06080d;color:#e2e8f0;max-width:1180px;margin:20px auto;padding:15px}
.box{border:1px solid #2d3748;background:#0f1420;padding:14px;margin-bottom:14px;border-radius:4px}
.g{color:#68d391}.b{color:#63b3ed}.y{color:#f6ad55}.p{color:#d6bcfa}.m{color:#718096}
button{background:#1a202c;color:#fff;border:1px solid #4a5568;padding:6px 12px;cursor:pointer;margin-right:4px}
pre.art{background:#030508;color:#68d391;padding:10px;overflow-x:auto;line-height:1.15;border:1px solid #1a202c}
pre.loom{background:#05040a;color:#d6bcfa;padding:10px;overflow-x:auto;line-height:1.15;border:1px solid #2d2342}
.grid{display:grid;grid-template-columns:1fr 1fr;gap:14px}
table{width:100%;border-collapse:collapse;margin-top:8px;font-size:12px}
th,td{border:1px solid #2d3748;padding:6px 8px;text-align:left}
th{background:#171e2e;color:#90cdf4}
</style>
</head>
<body>
<h2>ROBDOENET // MULTI-CHAIN RPC &times; DOMAIN MINTING &times; PHICS-1935 &times; ROOHASH LOOM</h2>
<div class="box">
Block #<b id="h">-</b> | Resolves To: <b class="g" id="res">-</b> (Auto-Mint DNS: <b class="y" id="am">-</b>) |
XYO Sat: <b class="g" id="sat">-</b> | NOAA Kp: <b class="y" id="kp">-</b><br><br>
<button onclick="mine(0)">Seal Local</button>
<button onclick="mine(1)">Seal + Git Push</button>
<button id="autoBtn" onclick="toggleAuto()">Auto-Seal (15s): OFF</button><br><br>
WalletRoot256: <code class="b" id="wr">-</code><br>
PHICS FinalRoot256: <code class="g" id="pr256">-</code> (ECDSA-P384: <b class="g" id="ec">-</b>)<br>
RooHash Loom Root: <code class="p" id="rh">-</code> (Thread Density: <b class="p" id="dens">-</b>%)<br>
Block SHA-256: <code class="b" id="bh">-</code>
<table>
  <thead>
    <tr><th>Wallet Address</th><th>Custody Tier</th><th>Local-31334</th><th>Local-31337</th><th>Eth-Mainnet</th><th>Polygon-PoS</th></tr>
  </thead>
  <tbody id="wtbody"></tbody>
</table>
</div>
<div class="box">
<b>RooHash Loom Tapestry (Warp &times; Weft Modular Lattice)</b>
<pre class="loom" id="loom"></pre>
</div>
<div class="grid">
<div class="box"><b>PHICS Strobe 1935 Phase Wheel</b><pre class="art" id="wheel"></pre></div>
<div class="box"><b>Piezo-Quartz ChoN-Qubit Field</b><pre class="art" id="art"></pre></div>
</div>
<pre class="box" id="out">Loading...</pre>
<script>
function fmtNet(n){
  if(!n||n.Status!=='LIVE')return '<span class="m">OFFLINE</span>';
  return '<span class="g">'+n.Balance+' '+n.Symbol+'</span> <span class="m">(n='+n.Nonce+')</span>';
}
async function load(){
  const r=await(await fetch('/api/tenet')).json(),d=r.Tip;
  h.innerText=d.Height;
  if(d.DomainMinting){
    res.innerText=d.DomainMinting.resolvesTo;
    am.innerText=d.DomainMinting.autoMintDns?'ON':'OFF';
    wr.innerText=d.DomainMinting.walletRoot256;
    wtbody.innerHTML=d.DomainMinting.wallets.map(w=>{
      const m={};(w.Networks||[]).forEach(x=>m[x.Network]=x);
      return '<tr><td><code>'+w.Address+'</code></td><td>'+w.Type+'</td><td>'+fmtNet(m['Local-31334'])+'</td><td>'+fmtNet(m['Local-31337'])+'</td><td>'+fmtNet(m['Eth-Mainnet'])+'</td><td>'+fmtNet(m['Polygon-PoS'])+'</td></tr>';
    }).join('');
  }
  sat.innerText=d.XyoTelemetry.satSource+' ('+d.XyoTelemetry.sat.lat+', '+d.XyoTelemetry.sat.lon+')';
  kp.innerText=d.XyoTelemetry.kp+' ('+d.XyoTelemetry.swpcSource+')';
  autoBtn.innerText='Auto-Seal (15s): '+(r.AutoSeal?'ON':'OFF');
  pr256.innerText=d.Strobe1935.root256; ec.innerText=d.Strobe1935.ecdsaP384Valid;
  bh.innerText=d.BlockHash;
  if(d.RooHashLoom){
    rh.innerText=d.RooHashLoom.rooHash256;
    dens.innerText=d.RooHashLoom.threadDensity;
    loom.innerText=d.RooHashLoom.tapestry;
  }
  wheel.innerText=d.Strobe1935.wheel;art.innerText=d.Art;
  const{Art,Strobe1935:{wheel:_w,pulses:_p,...sMeta},RooHashLoom:{tapestry:_t,...lMeta},...meta}=d;
  meta.Strobe1935=sMeta;meta.RooHashLoom=lMeta;
  out.innerText=JSON.stringify(meta,null,2);
}
async function mine(p){await fetch('/mine?push='+p,{method:'POST'});load();}
async function toggleAuto(){await fetch('/auto',{method:'POST'});load();}
setInterval(load,3000);load();
</script>
</body>
</html>
'@

try{
  while($Http.IsListening){
    $ar=$Http.BeginGetContext($null,$null)
    while(-not $ar.AsyncWaitHandle.WaitOne(500)){
      if($script:AutoSeal -and (([DateTime]::UtcNow - $script:LastSeal).TotalSeconds -ge $AutoIntervalSec)){
        $null=Invoke-MasterSeal -GitPush $false
      }
    }
    $ctx=$Http.EndGetContext($ar);$req=$ctx.Request;$res=$ctx.Response;$p=$req.Url.AbsolutePath
    if($p -eq '/api/tenet' -or $p -eq '/state'){$o=(@{AutoSeal=$script:AutoSeal;Tip=$Chain[$Chain.Count-1]}|ConvertTo-Json -Depth 7);$res.ContentType='application/json'}
    elseif($p -eq '/api/wallets'){$o=($Chain[$Chain.Count-1].DomainMinting|ConvertTo-Json -Depth 5);$res.ContentType='application/json'}
    elseif($p -eq '/api/xyo'){$o=($Chain[$Chain.Count-1].XyoTelemetry|ConvertTo-Json -Depth 4);$res.ContentType='application/json'}
    elseif($p -eq '/api/strobe'){$o=($Chain[$Chain.Count-1].Strobe1935|ConvertTo-Json -Depth 4);$res.ContentType='application/json'}
    elseif($p -eq '/api/loom'){$o=($Chain[$Chain.Count-1].RooHashLoom|ConvertTo-Json -Depth 4);$res.ContentType='application/json'}
    elseif($p -eq '/mine' -and $req.HttpMethod -eq 'POST'){$push=($req.QueryString['push'] -eq '1');$null=Invoke-MasterSeal -GitPush $push;$o='{"ok":true}';$res.ContentType='application/json'}
    elseif($p -eq '/auto' -and $req.HttpMethod -eq 'POST'){$script:AutoSeal=-not $script:AutoSeal;$o=(@{autoSeal=$script:AutoSeal}|ConvertTo-Json);$res.ContentType='application/json'}
    else{$o=$UI;$res.ContentType='text/html'}
    $b=[Text.Encoding]::UTF8.GetBytes($o);$res.OutputStream.Write($b,0,$b.Length);$res.Close()
  }
}finally{$Http.Stop();$Http.Close()}
