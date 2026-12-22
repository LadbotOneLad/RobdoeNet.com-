#Requires -Version 5.1
param(
  [string]$EngineeredBy    = "robdoe",
  [string]$PrimaryHost     = "RobdoeNet.com",
  [string]$XyoLedgerAnchor = "aiagency101.xyo",
  [string]$RegionCode      = "AU_NSW_HORNSBY_33.7S_151.1E",
  [double]$ObserverLatDeg  = -33.7000,
  [double]$ObserverLonDeg  = 151.1000,
  [int]$DutyIntervalMin    = 15,
  [switch]$DaemonLoop,
  [switch]$InstallTask,
  [string[]]$Repos         = @(
    "C:\RobdoeNet.com-",
    "C:\bitcoin-erc721",
    "C:\ERC721-"
  ),
  [string]$SignerKeyPath   = "$HOME\.ssh\id_robdoe_signer"
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function H256([string]$s){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H512([string]$s){$h=[System.Security.Cryptography.SHA512]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}

$SelfHash = if ($PSCommandPath -and [System.IO.File]::Exists($PSCommandPath)) {
  (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant()
} else { "MEMORY_EXEC" }

# Optional: Register Autonomous Windows Scheduled Task (Every $DutyIntervalMin Minutes)
if ($InstallTask) {
  $taskName = "RobdoeNet-AssistantDuty"
  $action   = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
  $trigger  = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes $DutyIntervalMin)
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
  Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
  Write-Host "[DUTY INSTALLED] Scheduled Task '$taskName' registered (Runs every $DutyIntervalMin mins)." -ForegroundColor Green
}

function Invoke-SingleDutyCycle {
  $UtcNow = [DateTime]::UtcNow
  $IsoUtc = $UtcNow.ToString("o")
  $Tag    = $UtcNow.ToString("yyyyMMddTHHmmssZ")
  $J2000  = [DateTime]::new(2000, 1, 1, 12, 0, 0, [DateTimeKind]::Utc)
  $ElapsedSec = ($UtcNow - $J2000).TotalSeconds
  $DaysJ2000  = $ElapsedSec / 86400.0

  # Kernel 1: 7200-Quantum True-North Thermostat & 0.052"/50.2" Piezo-Quartz Lattice
  $SecOfDay    = $UtcNow.TimeOfDay.TotalSeconds
  $Quantum7200 = [Math]::Floor($SecOfDay / 12.0)
  $SlipSec     = [Math]::Round($SecOfDay % 12.0, 6)
  $ArcSecToRad = [Math]::PI / 648000.0
  $PrecessRad  = $ElapsedSec * ((50.2 * $ArcSecToRad) / (365.2425 * 86400.0))
  $MicroSteps  = [Math]::Floor($PrecessRad / (0.052 * $ArcSecToRad))
  $QuartzPhase = ($PrecessRad + (2.0 * [Math]::PI * 32768.0 * ($ElapsedSec % 1.0))) % (2.0 * [Math]::PI)
  $Q0 = [Math]::Round([Math]::Cos($QuartzPhase), 8)
  $Q1 = [Math]::Round([Math]::Cos($QuartzPhase + (2.0 * [Math]::PI / 3.0)), 8)
  $Q2 = [Math]::Round([Math]::Cos($QuartzPhase + (4.0 * [Math]::PI / 3.0)), 8)
  $K1_Hash = H256 "K1_7200_PIEZO|Q=$Quantum7200|SLIP=$SlipSec|STEPS=$MicroSteps|TRI=($Q0,$Q1,$Q2)|UTC=$IsoUtc"

  # Kernel 2: Bipolar Celestial Anchor (Crux + Polaris @ Hornsby NSW)
  $GmstDeg = (280.46061837 + (360.98564736629 * $DaysJ2000)) % 360.0; if ($GmstDeg -lt 0) { $GmstDeg += 360.0 }
  $LstDeg  = ($GmstDeg + $ObserverLonDeg) % 360.0; if ($LstDeg -lt 0) { $LstDeg += 360.0 }
  $D2R = [Math]::PI / 180.0; $R2D = 180.0 / [Math]::PI; $LatR = $ObserverLatDeg * $D2R

  function Get-StarAltAz([double]$Ra, [double]$Dec) {
    $ha = ($LstDeg - $Ra) % 360.0; if ($ha -lt 0) { $ha += 360.0 }
    $sinA = ([Math]::Sin($Dec*$D2R)*[Math]::Sin($LatR)) + ([Math]::Cos($Dec*$D2R)*[Math]::Cos($LatR)*[Math]::Cos($ha*$D2R))
    $altR = [Math]::Asin([Math]::Max(-1.0, [Math]::Min(1.0, $sinA)))
    $cosZ = ([Math]::Sin($Dec*$D2R) - ([Math]::Sin($altR)*[Math]::Sin($LatR))) / ([Math]::Cos($altR)*[Math]::Cos($LatR))
    $azD  = ([Math]::Acos([Math]::Max(-1.0, [Math]::Min(1.0, $cosZ)))) * $R2D
    if ([Math]::Sin($ha*$D2R) -gt 0) { $azD = 360.0 - $azD }
    return @{ Alt=[Math]::Round($altR*$R2D, 5); Az=[Math]::Round($azD, 5); Ha=[Math]::Round($ha, 5) }
  }
  $Crux    = Get-StarAltAz -Ra 186.64958 -Dec -63.09906
  $Polaris = Get-StarAltAz -Ra 37.95456  -Dec 89.26411
  $K2_Hash = H256 "K2_CELESTIAL|LST=$([Math]::Round($LstDeg,6))|CRUX=($($Crux.Alt),$($Crux.Az))|POLARIS=($($Polaris.Alt),$($Polaris.Ha))|UTC=$IsoUtc"

  # Kernel 3: Entropoly-R1 Fixed-Entropy Attractor
  $E_Seed = H256 "K3_ENTROPOLY|$K1_Hash|$K2_Hash|$SelfHash"
  $Glyphs = @('#','@','%','*','+','=','-',':','.',' ')
  $State  = -join (0..63 | ForEach-Object { if (($_ % 3) -eq 0) { '#' } elseif (($_ % 2) -eq 0) { '+' } else { $Glyphs[[Convert]::ToInt32($E_Seed.Substring(($_*2)%62,2),16)%10] } })
  $PrevH  = -1.0; $AttrCycle = 0
  for ($n = 1; $n -le 16; $n++) {
    $AttrCycle = $n; $sh = H256 "$E_Seed|$State"; $sb = [Text.StringBuilder]::new(); $surv = 0
    for ($i = 0; $i -lt 64; $i++) { $c = $State[$i]; $mb = [Convert]::ToInt32($sh.Substring(($i*2)%62,2),16); if ((($c -in @('#','@','+')) -or (($mb%4) -eq 0)) -and $c -ne '.') { [void]$sb.Append($c); $surv++ } else { [void]$sb.Append('.') } }
    $loss = if ($surv -eq 0) { $State } else { $sb.ToString() }; $rb = [Text.StringBuilder]::new()
    for ($i = 0; $i -lt 64; $i++) { $c = $loss[$i]; if ($c -eq '.') { $l = if($i -gt 0){$loss[$i-1]}else{'#'}; $r = if($i -lt 63){$loss[$i+1]}else{'#'}; if($l -eq '#' -and $r -eq '#'){[void]$rb.Append('+')}elseif($l -in @('#','+') -or $r -in @('#','+')){[void]$rb.Append(':')}else{[void]$rb.Append('.')} } else { [void]$rb.Append($c) } }
    $State = $rb.ToString(); $sig = H256 "$surv|$(H256 $loss)"; $cnt = @{}; foreach ($ch in "$sig|$State".ToCharArray()) { $cnt[$ch] = [int]$cnt[$ch] + 1 }
    $me = 0.0; foreach ($k in $cnt.Keys) { $p = $cnt[$k]/129.0; $me -= $p * [Math]::Log($p, 2.0) }; $me = [Math]::Round($me, 6)
    if ($me -eq $PrevH) { break }; $PrevH = $me
  }
  $K3_Hash = H256 "K3_ATTRACTOR|$AttrCycle|$PrevH|$State"

  # Kernel 4: Deterministic 72-Channel ChoN Matrix (52 Chakras + 18 Channels + 2 Polarity)
  $Elements = @("EARTH", "WIND", "WATER", "FIRE")
  $ChannelLeaves = [System.Collections.Generic.List[string]]::new()
  for ($c = 0; $c -lt 52; $c++) {
    $el = $Elements[[Math]::Floor($c / 13)]
    $ChannelLeaves.Add((H256 "CH_CHAKRA_$($c+1)|$el|H=$(($c%13)+1)/13|$K1_Hash|$K3_Hash"))
  }
  for ($w = 1; $w -le 18; $w++) {
    $ChannelLeaves.Add((H256 "CH_CHANNEL_$w|HOST=$PrimaryHost|XYO=$XyoLedgerAnchor|$K2_Hash|$K3_Hash"))
  }
  $ChannelLeaves.Add((H256 "CH_71_YIN_DARK_MATTER_96PCT|$K1_Hash|$K2_Hash|$K3_Hash"))
  $ChannelLeaves.Add((H256 "CH_72_YANG_ELEMENTS_4PCT_EW_WF|$K1_Hash|$K2_Hash|$K3_Hash"))

  $Layer = $ChannelLeaves.ToArray()
  while ($Layer.Count -gt 1) {
    $Next = [System.Collections.Generic.List[string]]::new()
    for ($i = 0; $i -lt $Layer.Count; $i += 2) {
      $l = $Layer[$i]; $r = if (($i + 1) -lt $Layer.Count) { $Layer[$i + 1] } else { $l }
      $Next.Add((H256 "$l|$r"))
    }
    $Layer = $Next.ToArray()
  }
  $Kernel72Root256 = $Layer[0]
  $Kernel72Root512 = H512 "ASSISTANT_DUTY_KERNEL72|ROOT256=$Kernel72Root256|K1=$K1_Hash|K2=$K2_Hash|K3=$K3_Hash|UTC=$IsoUtc"

  # ECDSA P-384 + OpenSSH Seal
  $Ecdsa = [System.Security.Cryptography.ECDsaCng]::new(384); $Ecdsa.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha384
  $PubHex = ([BitConverter]::ToString($Ecdsa.Key.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)) -replace '-','').ToLowerInvariant()
  $SigHex = ([BitConverter]::ToString($Ecdsa.SignData([Text.Encoding]::UTF8.GetBytes($Kernel72Root512))) -replace '-','').ToLowerInvariant()

  $PriLed = "C:\bitcoin-erc721\Matrix-Ledger"
  [void][System.IO.Directory]::CreateDirectory($PriLed)
  $SealFile = Join-Path $PriLed "ASSISTANT_DUTY_KERNEL72_$Tag.json"

  $SealRecord = [ordered]@{
    protocol           = "ROBDOENET-AUTONOMOUS-ASSISTANT-DUTY-72"
    selfSufficient     = $true
    licensorEntity     = $PrimaryHost
    xyoLedgerAnchor    = $XyoLedgerAnchor
    engineeredBy       = $EngineeredBy
    scriptSelfSha256   = $SelfHash
    timestampUtc       = $IsoUtc
    region             = $RegionCode
    kernels            = [ordered]@{
      k1_thermostat7200  = @{ quantum=$Quantum7200; slipSec=$SlipSec; microSteps052=$MicroSteps; trigonalQuartz=@($Q0,$Q1,$Q2); hash=$K1_Hash }
      k2_bipolarCelestial= @{ lstDeg=[Math]::Round($LstDeg,6); crux=$Crux; polaris=$Polaris; hash=$K2_Hash }
      k3_entropolyR1     = @{ cycle=$AttrCycle; metaEntropy=$PrevH; attractor=$State; hash=$K3_Hash }
      k4_chon72Channels  = @{ totalChannels=72; chakras=52; channels=18; polarityGates=2; darkMatter=0.96; elements=0.04; merkleRoot=$Kernel72Root256 }
    }
    masterRootSha512   = $Kernel72Root512
    masterRootSha256   = $Kernel72Root256
    ecdsaCurve         = "NIST-P384"
    ecdsaPublicKey     = $PubHex
    ecdsaSignature     = $SigHex
  }

  $SealRecord | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force
  if ([System.IO.File]::Exists($SignerKeyPath)) {
    $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-assistant-duty" $SealFile 2>&1
    $ErrorActionPreference = $p
  }

  # Sync Scripts & Matrix-Ledger + Clean Git Commit, Tag & Push
  if (Test-Path "C:\RobdoeNet.com-") {
    Copy-Item -Path "C:\RobdoeNet.com\*.ps1" -Destination "C:\RobdoeNet.com-" -Force -ErrorAction SilentlyContinue
  }

  $GitTag = "DUTY72_${PrimaryHost}_$Tag"
$GitIgnoreRules = ".tmpn*.bakn.binn.DS_StorenThumbs.dbn__pycache__/n"
foreach ($Repo in $Repos) {
if (-not (Test-Path $Repo)) { continue }
$destLed = Join-Path $Repo "Matrix-Ledger"
[void][System.IO.Directory]::CreateDirectory($destLed)
if ($destLed -ne $PriLed) { Copy-Item -Path (Join-Path $PriLed '*') -Destination $destLed -Force -Recurse -ErrorAction SilentlyContinue }
if (Test-Path (Join-Path $Repo ".git")) {
Push-Location $Repo
try {
$prevEap = $ErrorActionPreference; $ErrorActionPreference = "Continue"
Get-ChildItem -Path $Repo -Include .tmp,.bak,Thumbs.db,.DS_Store -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
$giPath = Join-Path $Repo ".gitignore"
if (-not (Test-Path $giPath)) { [System.IO.File]::WriteAllText($giPath, $GitIgnoreRules, [System.Text.UTF8Encoding]::new($false)) }
if (-not (& git config user.name 2>$null))  { & git config user.name $EngineeredBy | Out-Null }
if (-not (& git config user.email 2>$null)) { & git config user.email "$EngineeredBy@$($PrimaryHost.ToLower())" | Out-Null }
if (Test-Path $SignerKeyPath) { & git config gpg.format ssh | Out-Null; & git config user.signingkey $SignerKeyPath | Out-Null }
$br = ((& git rev-parse --abbrev-ref HEAD 2>$null) -join '').Trim(); if (-not $br -or $br -eq "HEAD") { $br = "main" }
& git add -A 2>&1 | Out-Null
if (& git status --porcelain 2>$null) {
$msg = "[$PrimaryHost] Assistant Duty Kernel72 Seal | Root: $Kernel72Root256"
if (Test-Path $SignerKeyPath) { & git commit -S -m $msg 2>&1 | Out-Null } else { & git commit -m $msg 2>&1 | Out-Null }
}
& git tag -a $GitTag -m "Duty72 Root: $Kernel72Root256 | UTC: $IsoUtc" 2>&1 | Out-Null
if ((@(& git remote 2>$null)) -contains "origin") {
if (& git ls-remote --heads origin $br 2>$null) { & git pull --rebase origin $br 2>&1 | Out-Null }
& git push -u origin $br --follow-tags 2>&1 | Out-Null
}
$ErrorActionPreference = $prevEap
} finally { Pop-Location }
}
}
Write-Host ("[{0}] ASSISTANT DUTY SEALED & PUSHED | Q7200: {1} | CruxAlt: {2} | Root256: {3}..." -f $UtcNow.ToString("HH:mm:ssZ"), $Quantum7200, $Crux.Alt, $Kernel72Root256.Substring(0,16)) -ForegroundColor Cyan
}
if ($DaemonLoop) {
Write-Host "=== ROBDOENET ASSISTANT DUTY DAEMON ACTIVE (Every $DutyIntervalMin mins | Ctrl+C to stop) ===" -ForegroundColor Green
while ($true) {
Invoke-SingleDutyCycle
Start-Sleep -Seconds ($DutyIntervalMin * 60)
}
} else {
Invoke-SingleDutyCycle
}

