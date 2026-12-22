#Requires -Version 5.1
param(
  [string]$EngineeredBy  = "robdoe",
  [string]$PrimaryHost   = "RobdoeNet.com",
  [string]$PrimaryRepo   = "C:\bitcoin-erc721",
  [string]$Erc721Repo    = "C:\ERC721-",
  [string]$SignerKeyPath = "$HOME\.ssh\id_robdoe_signer",
  [int]$StrobePulses     = 16,
  [double]$Omega0        = 3.141592653589793,
  [double]$DampingGamma  = 0.01935,
  [double]$Dt            = 0.0625
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'

$SelfHash = if ($PSCommandPath -and ([System.IO.File]::Exists($PSCommandPath))) {
  (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant()
} else { "MEMORY_EXEC" }

function H256([string]$s){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H512([string]$s){$h=[System.Security.Cryptography.SHA512]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}

# 1. Pure Asymmetric ECDSA NIST P-384 Seal Authority
$Ecdsa = [System.Security.Cryptography.ECDsaCng]::new(384)
$Ecdsa.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha384
$PubKeyHex = ([BitConverter]::ToString($Ecdsa.Key.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)) -replace '-','').ToLowerInvariant()

# 2. 1935 Differential Analyzer + Stroboscopic Flash Sampler
$IsoUtc = [DateTime]::UtcNow.ToString("o")
$Tag    = [DateTime]::UtcNow.ToString("yyyyMMddTHHmmssZ")
$GenesisSeed = H512 "PHICS_STROBE_1935|HOST=$PrimaryHost|BY=$EngineeredBy|SELF=$SelfHash|W0=$Omega0|GAMMA=$DampingGamma|UTC=$IsoUtc"

$x = ([Convert]::ToUInt32($GenesisSeed.Substring(0, 8), 16) / [double][uint32]::MaxValue) * 2.0 - 1.0
$v = ([Convert]::ToUInt32($GenesisSeed.Substring(8, 8), 16) / [double][uint32]::MaxValue) * 2.0 - 1.0
$AccumulatorHash = $GenesisSeed

$StrobeFrames = [System.Collections.Generic.List[object]]::new()
for ($k = 1; $k -le $StrobePulses; $k++) {
  $t = $k * $Dt
  $accel = -($DampingGamma * $v) - (($Omega0 * $Omega0) * $x)
  $vNext = $v + ($accel * $Dt)
  $xNext = $x + ($vNext * $Dt)

  $phaseRad = [Math]::Atan2($vNext, ($Omega0 * $xNext))
  $energy   = 0.5 * (($vNext * $vNext) + (($Omega0 * $Omega0) * ($xNext * $xNext)))

  $framePayload = "K=$k|T=$([Math]::Round($t,6))|X=$([Math]::Round($xNext,10))|V=$([Math]::Round($vNext,10))|PHI=$([Math]::Round($phaseRad,10))|E=$([Math]::Round($energy,10))"
  $AccumulatorHash = H512 "$AccumulatorHash|$framePayload"

  $StrobeFrames.Add([PSCustomObject]@{
    Pulse       = $k
    TimeSec     = [Math]::Round($t, 4)
    PositionX   = [Math]::Round($xNext, 8)
    VelocityV   = [Math]::Round($vNext, 8)
    StrobeRad   = [Math]::Round($phaseRad, 8)
    Hamiltonian = [Math]::Round($energy, 8)
    FoldDigest  = $AccumulatorHash.Substring(0, 24)
  })
  $x = $xNext; $v = $vNext
}

# 3. Render 2D Stroboscopic Phase-Space Lissajous Wheel
$W = 56; $H = 17
$Grid = New-Object 'char[,]' $H, $W
for ($r = 0; $r -lt $H; $r++) {
  for ($c = 0; $c -lt $W; $c++) {
    if ($r -eq [Math]::Floor($H / 2) -and $c -eq [Math]::Floor($W / 2)) { $Grid[$r, $c] = '+' }
    elseif ($r -eq [Math]::Floor($H / 2)) { $Grid[$r, $c] = '-' }
    elseif ($c -eq [Math]::Floor($W / 2)) { $Grid[$r, $c] = '|' }
    else { $Grid[$r, $c] = ' ' }
  }
}
$MaxAmp = ($StrobeFrames | ForEach-Object { [Math]::Max([Math]::Abs($_.PositionX), [Math]::Abs($_.VelocityV / $Omega0)) } | Measure-Object -Maximum).Maximum
if ($MaxAmp -le 0) { $MaxAmp = 1.0 }
$Glyphs = @('1','2','3','4','5','6','7','8','9','A','B','C','D','E','F','@')
for ($i = 0; $i -lt $StrobeFrames.Count; $i++) {
  $f = $StrobeFrames[$i]
  $nx = $f.PositionX / ($MaxAmp * 1.1)
  $ny = ($f.VelocityV / $Omega0) / ($MaxAmp * 1.1)
  $col = [int][Math]::Round((($nx + 1.0) * 0.5) * ($W - 1))
  $row = [int][Math]::Round(((1.0 - $ny) * 0.5) * ($H - 1))
  $col = [Math]::Min($W - 1, [Math]::Max(0, $col))
  $row = [Math]::Min($H - 1, [Math]::Max(0, $row))
  $Grid[$row, $col] = $Glyphs[$i % $Glyphs.Count]
}
$WheelLines = for ($r = 0; $r -lt $H; $r++) {
  -join (0..($W - 1) | ForEach-Object { $Grid[$r, $_] })
}
$PhaseWheelAscii = ($WheelLines -join "`n")

# 4. Pure Cryptographic Sealing (SHA-512 -> SHA-256 -> ECDSA-P384 -> OpenSSH)
$FinalRoot512 = $AccumulatorHash
$FinalRoot256 = H256 $FinalRoot512
$SigBytes     = $Ecdsa.SignData([Text.Encoding]::UTF8.GetBytes($FinalRoot512))
$EcdsaSigHex  = ([BitConverter]::ToString($SigBytes) -replace '-','').ToLowerInvariant()
$Verified     = $Ecdsa.VerifyData([Text.Encoding]::UTF8.GetBytes($FinalRoot512), $SigBytes)

$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed = Join-Path $Erc721Repo "Matrix-Ledger"
[void][System.IO.Directory]::CreateDirectory($PriLed); [void][System.IO.Directory]::CreateDirectory($ErcLed)
$SealFile = Join-Path $PriLed "PHICS_STROBE_1935_SEAL_$Tag.json"

$SealRecord = [ordered]@{
  protocol         = "PHICS-STROBE-1935-CRYPTO-SEAL"
  eraMath          = "1935 Differential Analyzer + Stroboscopic Phase Flash + Church Primitive Recursion"
  licensorEntity   = $PrimaryHost
  engineeredBy     = $EngineeredBy
  scriptSelfSha256 = $SelfHash
  timestampUtc     = $IsoUtc
  constants        = @{ omega0 = $Omega0; dampingGamma = $DampingGamma; dt = $Dt; pulses = $StrobePulses }
  finalRootSha512  = $FinalRoot512
  finalRootSha256  = $FinalRoot256
  ecdsaCurve       = "NIST-P384"
  ecdsaPublicKey   = $PubKeyHex
  ecdsaSignature   = $EcdsaSigHex
  ecdsaVerified    = $Verified
  phaseWheelAscii  = $PhaseWheelAscii
  strobeTelemetry  = $StrobeFrames.ToArray()
}

$SealRecord | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force

$SshSigned = $false
if ([System.IO.File]::Exists($SignerKeyPath)) {
  $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
  $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-phics-strobe-1935" $SealFile 2>&1
  $ErrorActionPreference = $p
  $SshSigned = [System.IO.File]::Exists("$SealFile.sig")
}

Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue

# 5. Git Commit, Tag & Push Across Repositories
$GitTag = "PHICS_STROBE_1935_${PrimaryHost}_$Tag"
$GitSynced = @()
foreach ($Repo in @($PrimaryRepo, $Erc721Repo)) {
  if ([System.IO.Directory]::Exists((Join-Path $Repo ".git"))) {
    Push-Location $Repo
    try {
      $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
      & git add -A 2>&1 | Out-Null
      & git commit -m "[$PrimaryHost] PHICS Strobe 1935 Crypto Seal Root $FinalRoot256 by $EngineeredBy" 2>&1 | Out-Null
      & git tag -a $GitTag -m "PHICS-STROBE-1935 | ECDSA-P384 + OpenSSH | Root256: $FinalRoot256" 2>&1 | Out-Null
      $Remotes = & git remote 2>$null
      if ($Remotes -contains "origin") {
        $Branch = (& git rev-parse --abbrev-ref HEAD 2>$null).Trim()
        if (-not $Branch -or $Branch -eq "HEAD") { $Branch = "main" }
        & git push -u origin $Branch --follow-tags 2>&1 | Out-Null
        $GitSynced += "$Repo ($Branch -> origin)"
      } else {
        $GitSynced += "$Repo (local tag only)"
      }
      $ErrorActionPreference = $p
    } finally { Pop-Location }
  }
}

Write-Host "=== PHICS STROBE 1935 // PURE CRYPTOGRAPHIC SEAL ===" -ForegroundColor Cyan
$StrobeFrames | Format-Table Pulse, TimeSec, PositionX, VelocityV, StrobeRad, Hamiltonian, FoldDigest -AutoSize

Write-Host "--- STROBOSCOPIC PHASE-SPACE WHEEL (X vs V/w0 | Pulses 1..F,@) ---" -ForegroundColor Yellow
Write-Host $PhaseWheelAscii -ForegroundColor Green

[PSCustomObject]@{
  Protocol       = "PHICS-STROBE-1935"
  FinalRoot256   = $FinalRoot256
  FinalRoot512   = $FinalRoot512.Substring(0, 48) + "..."
  ECDSAP384Valid = $Verified
  OpenSSHSigned  = $SshSigned
  GitTag         = $GitTag
  GitSync        = ($GitSynced -join " | ")
  SealArtifact   = $SealFile
} | Format-List
