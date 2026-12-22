#Requires -Version 5.1
param(
  [string]$EngineeredBy     = "robdoe",
  [string]$PrimaryHost      = "RobdoeNet.com",
  [string]$PrimaryRepo      = "C:\bitcoin-erc721",
  [string]$Erc721Repo       = "C:\ERC721-",
  [string]$SignerKeyPath    = "$HOME\.ssh\id_robdoe_signer",
  [double]$DriftBandArcMin  = 3.0,
  [double]$MicroArcSec      = 0.052,
  [double]$PrecessionArcSec = 50.2,
  [double]$QuartzHz         = 32768.0,
  [string]$NotaryPayload    = "7200_QUANTUM_TRUE_NORTH_THERMOSTAT_SEAL"
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'

$SelfHash = if ($PSCommandPath -and [System.IO.File]::Exists($PSCommandPath)) {
  (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant()
} else { "MEMORY_EXEC" }

function H256([string]$s){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}
function H512([string]$s){$h=[System.Security.Cryptography.SHA512]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}

# 1. The 7200-Quantum Ladder & Gregorian Macro-Thermostat Constants
$CircleArcMin       = 21600.0                           # 360 deg * 60 arcmin
$QuantumDivisor     = $CircleArcMin / $DriftBandArcMin  # 21600 / 3 = 7200
$SecondsPerDay      = 86400.0                           # 36 * 2400 = 86400
$DailySlipSec       = $SecondsPerDay / $QuantumDivisor  # 86400 / 7200 = 12.0s
$GregorianCycleDays = 146097.0                          # 400-year macro-thermostat
$GregorianYearDays  = $GregorianCycleDays / 400.0       # 365.2425 days/yr

$ArcSecToRad        = [Math]::PI / 648000.0
$DriftBandRad       = ($DriftBandArcMin * 60.0) * $ArcSecToRad
$MicroRad           = $MicroArcSec * $ArcSecToRad
$PrecessionRadSec   = ($PrecessionArcSec * $ArcSecToRad) / ($GregorianYearDays * $SecondsPerDay)

# 2. Evaluate Current Instant on the 7200-Ladder & Piezo-Quartz Lattice
$UtcNow             = [DateTime]::UtcNow
$IsoUtc             = $UtcNow.ToString("o")
$Tag                = $UtcNow.ToString("yyyyMMddTHHmmssZ")
$J2000Epoch         = [DateTime]::new(2000, 1, 1, 12, 0, 0, [DateTimeKind]::Utc)
$ElapsedSec         = ($UtcNow - $J2000Epoch).TotalSeconds

# Position within current 86,400s day -> mapped onto 7200 quanta (12s per quantum)
$SecOfDay           = $UtcNow.TimeOfDay.TotalSeconds
$CurrentQuantum7200 = [Math]::Floor($SecOfDay / $DailySlipSec)
$SubQuantumSlipSec  = [Math]::Round($SecOfDay % $DailySlipSec, 6)
$SubQuantumArcMin   = [Math]::Round(($SubQuantumSlipSec / $DailySlipSec) * $DriftBandArcMin, 6)
$RegimeState        = if ($SubQuantumArcMin -le $DriftBandArcMin) { "TRUE_NORTH_COHERENCE_BAND" } else { "PRECESSION_DRIFT" }

# Precession + 32.768 kHz Trigonal Quartz Phase Lock
$AccumulatedPrecess = $ElapsedSec * $PrecessionRadSec
$MicroSteps052      = [Math]::Floor($AccumulatedPrecess / $MicroRad)
$QuartzPhase        = (2.0 * [Math]::PI * $QuartzHz * ($ElapsedSec % 1.0)) % (2.0 * [Math]::PI)
$WovenPhase         = ($AccumulatedPrecess + $QuartzPhase) % (2.0 * [Math]::PI)

$Q0   = [Math]::Round([Math]::Cos($WovenPhase), 10)
$Q120 = [Math]::Round([Math]::Cos($WovenPhase + (2.0 * [Math]::PI / 3.0)), 10)
$Q240 = [Math]::Round([Math]::Cos($WovenPhase + (4.0 * [Math]::PI / 3.0)), 10)

# 3. ECDSA NIST P-384 Asymmetric Notary Seal
$Ecdsa = [System.Security.Cryptography.ECDsaCng]::new(384)
$Ecdsa.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha384
$PubKeyHex = ([BitConverter]::ToString($Ecdsa.Key.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)) -replace '-','').ToLowerInvariant()

$Canonical = "7200_THERMOSTAT_NOTARY|HOST=$PrimaryHost|BY=$EngineeredBy|SELF=$SelfHash|Q7200=$CurrentQuantum7200|SLIP_SEC=$SubQuantumSlipSec|ARC_MIN=$SubQuantumArcMin|MICRO_052=$MicroSteps052|PREC_502=$PrecessionArcSec|GREG_YR=$GregorianYearDays|Q=($Q0,$Q120,$Q240)|PAYLOAD=$NotaryPayload|UTC=$IsoUtc"
$Notary512 = H512 $Canonical
$Notary256 = H256 $Notary512

$SigBytes    = $Ecdsa.SignData([Text.Encoding]::UTF8.GetBytes($Notary512))
$EcdsaSigHex = ([BitConverter]::ToString($SigBytes) -replace '-','').ToLowerInvariant()
$Verified    = $Ecdsa.VerifyData([Text.Encoding]::UTF8.GetBytes($Notary512), $SigBytes)

# 4. Write Immutable Seal to Matrix-Ledger & OpenSSH Sign
$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed = Join-Path $Erc721Repo "Matrix-Ledger"
[void][System.IO.Directory]::CreateDirectory($PriLed); [void][System.IO.Directory]::CreateDirectory($ErcLed)
$SealFile = Join-Path $PriLed "NOTARY_7200_THERMOSTAT_$Tag.json"

$Record = [ordered]@{
  protocol            = "7200-QUANTUM-TRUE-NORTH-PIEZO-NOTARY"
  licensorEntity      = $PrimaryHost
  engineeredBy        = $EngineeredBy
  scriptSelfSha256    = $SelfHash
  timestampUtc        = $IsoUtc
  ladder7200          = @{
    driftBandArcMin     = $DriftBandArcMin
    quantumDivisor      = $QuantumDivisor
    dailySlipSec        = $DailySlipSec
    currentQuantumIndex = $CurrentQuantum7200
    subQuantumSlipSec   = $SubQuantumSlipSec
    subQuantumArcMin    = $SubQuantumArcMin
    thermostatState     = $RegimeState
    gregorianMacroYear  = $GregorianYearDays
  }
  piezoAstrometry     = @{
    microArcSec         = $MicroArcSec
    precessionArcSecYr  = $PrecessionArcSec
    quantizedMicroSteps = $MicroSteps052
    quartzHz            = $QuartzHz
    trigonalLattice     = @{ axis0 = $Q0; axis120 = $Q120; axis240 = $Q240 }
  }
  notaryPayload       = $NotaryPayload
  notarySha512        = $Notary512
  notarySha256        = $Notary256
  ecdsaCurve          = "NIST-P384"
  ecdsaPublicKey      = $PubKeyHex
  ecdsaSignature      = $EcdsaSigHex
  ecdsaVerified       = $Verified
}

$Record | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force

$SshSigned = $false
if ([System.IO.File]::Exists($SignerKeyPath)) {
  $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
  $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-7200-thermostat" $SealFile 2>&1
  $ErrorActionPreference = $p
  $SshSigned = [System.IO.File]::Exists("$SealFile.sig")
}

Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue

Write-Host "=== 7200-QUANTUM TRUE-NORTH THERMOSTAT & PIEZO NOTARY SEALED ===" -ForegroundColor Cyan
[PSCustomObject]@{
  LadderInvariant     = "3' True North = 1/7200 Circle = 12.0s / 86,400s Day"
  CurrentQuantum7200  = "$CurrentQuantum7200 / 7200 (Slip: ${SubQuantumSlipSec}s | ${SubQuantumArcMin}')"
  ThermostatRegime    = $RegimeState
  MacroThermostat     = "$GregorianYearDays days/yr (146,097 / 400) | Precession: ${PrecessionArcSec}`"/yr"
  PiezoMicroSteps052  = "$MicroSteps052 steps @ 0.052`" ($QuartzHz Hz)"
  NotarySha256        = $Notary256
  ECDSAP384Verified   = $Verified
  OpenSSHSigned       = $SshSigned
  NotaryCertificate   = $SealFile
} | Format-List
