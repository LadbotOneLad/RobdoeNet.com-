#Requires -Version 5.1
param(
  [string]$EngineeredBy="robdoe",[string]$PrimaryHost="RobdoeNet.com",[string]$PrimaryRepo="C:\bitcoin-erc721",
  [string]$Erc721Repo="C:\ERC721-",[string]$SignerKeyPath="$HOME\.ssh\id_robdoe_signer",[int]$FieldWidth=64,[int]$MaxCycles=32
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'
$SelfHash = if ($PSCommandPath -and (Test-Path $PSCommandPath)) { (Get-FileHash -Path $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant() } else { "MEMORY_EXEC" }

function Get-Sha256Hex([string]$s) {
  $h = [System.Security.Cryptography.SHA256]::Create()
  try { return ([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant() }
  finally { $h.Dispose() }
}

function Get-ShannonEntropy([string]$s) {
  if ([string]::IsNullOrEmpty($s)) { return 0.0 }
  $counts = @{}; foreach ($ch in $s.ToCharArray()) { $counts[$ch] = [int]$counts[$ch] + 1 }
  $ent = 0.0; $len = [double]$s.Length
  foreach ($k in $counts.Keys) { $p = $counts[$k] / $len; $ent -= $p * [Math]::Log($p, 2.0) }
  return [Math]::Round($ent, 6)
}

# 0. PRE-STATE: ENTROPIC FIELD (Deterministic Maximum-Entropy Seed under Doctrine)
$Doctrine = "ENTROPOLY-R1|HOST=$PrimaryHost|BY=$EngineeredBy|SELF=$SelfHash|ATTR=FIXED_ENTROPY"
$DoctrineHash = Get-Sha256Hex $Doctrine
$Glyphs = @('#','@','%','*','+','=','-',':','.',' ')
$Field0 = -join (0..($FieldWidth - 1) | ForEach-Object {
  $b = [Convert]::ToInt32($DoctrineHash.Substring(($_ * 2) % 62, 2), 16)
  $Glyphs[$b % $Glyphs.Count]
})

# 1. FIRST COLLAPSE — ORDER FROM ENTROPY
$State = -join (0..($FieldWidth - 1) | ForEach-Object {
  $ch = $Field0[$_]
  if (($_ % 3) -eq 0) { '#' } elseif (($_ % 2) -eq 0) { '+' } else { $ch }
})

$AuditTrail = [System.Collections.Generic.List[hashtable]]::new()
$PrevMetaEntropy = -1.0
$AttractorReached = $false
$FinalCycle = 0

for ($n = 1; $n -le $MaxCycles; $n++) {
  $FinalCycle = $n
  $PreCollapseState = $State

  # 2. SECOND COLLAPSE — LOSS TEST (Structural Destabilization)
  $StepHash = Get-Sha256Hex "$DoctrineHash|$n|$State"
  $SurvivingChars = [System.Text.StringBuilder]::new()
  $LostCount = 0; $SurvivedCount = 0

  for ($i = 0; $i -lt $State.Length; $i++) {
    $ch = $State[$i]
    $maskByte = [Convert]::ToInt32($StepHash.Substring(($i * 2) % 62, 2), 16)
    # High-density anchors ('#', '@', '+') resist entropy; low-density noise collapses
    $resists = ($ch -in @('#','@','+')) -or (($maskByte % 4) -eq 0)
    if ($resists -and $ch -ne '.') {
      [void]$SurvivingChars.Append($ch); $SurvivedCount++
    } else {
      [void]$SurvivingChars.Append('.'); $LostCount++
    }
  }
  $StateAfterLoss = $SurvivingChars.ToString()

  # Reset recursion if total collapse occurs
  if ($SurvivedCount -eq 0) { $StateAfterLoss = $Field0 }

  # 3. THIRD COLLAPSE — SELF-DESCRIPTION OF LOSS (Audit, Not Awareness)
  $SigPayload = "CYCLE=$n|LOST=$LostCount|SURVIVED=$SurvivedCount|HASH=$(Get-Sha256Hex $StateAfterLoss)"
  $EntropySignature = Get-Sha256Hex $SigPayload

  # 4. FOURTH COLLAPSE — REBUILD FROM REMAINS (Pure Structural Persistence)
  $Rebuilt = [System.Text.StringBuilder]::new()
  for ($i = 0; $i -lt $StateAfterLoss.Length; $i++) {
    $c = $StateAfterLoss[$i]
    if ($c -eq '.') {
      # Reconstruct strictly from adjacent surviving structural neighbors
      $left  = if ($i -gt 0) { $StateAfterLoss[$i - 1] } else { '#' }
      $right = if ($i -lt ($StateAfterLoss.Length - 1)) { $StateAfterLoss[$i + 1] } else { '#' }
      if ($left -eq '#' -and $right -eq '#') { [void]$Rebuilt.Append('+') }
      elseif ($left -in @('#','+') -or $right -in @('#','+')) { [void]$Rebuilt.Append(':') }
      else { [void]$Rebuilt.Append('.') }
    } else {
      [void]$Rebuilt.Append($c)
    }
  }
  $State = $Rebuilt.ToString()

  # 5. FIFTH COLLAPSE — META-ENTROPY (Entropy of the Entropic Audit Signature + State)
  $MetaEntropy = Get-ShannonEntropy ("$EntropySignature|$State")

  $AuditTrail.Add([ordered]@{
    Cycle            = $n
    Lost             = $LostCount
    Survived         = $SurvivedCount
    EntropySignature = $EntropySignature
    MetaEntropy      = $MetaEntropy
    Structure        = $State
  })

  # 6. ENTROPOLY LOOP CLOSURE — FIXED-ENTROPY ATTRACTOR CHECK
  if ($MetaEntropy -eq $PrevMetaEntropy) {
    $AttractorReached = $true
    break
  }
  $PrevMetaEntropy = $MetaEntropy
}

# Seal Attractor State into RobdoeNet Matrix-Ledger
$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"; $ErcLed = Join-Path $Erc721Repo "Matrix-Ledger"
New-Item -ItemType Directory -Path $PriLed, $ErcLed -Force | Out-Null
$Tag = [DateTime]::UtcNow.ToString("yyyyMMddTHHmmssZ")
$SealFile = Join-Path $PriLed "ENTROPOLY_R1_ATTRACTOR_$Tag.json"
$AttractorHash = Get-Sha256Hex "$DoctrineHash|$FinalCycle|$PrevMetaEntropy|$State"

$SealObject = [ordered]@{
  doctrine          = "ENTROPOLY-R1"
  licensorEntity    = $PrimaryHost
  engineeredBy      = $EngineeredBy
  scriptSelfSha256  = $SelfHash
  doctrineSha256    = $DoctrineHash
  attractorReached  = $AttractorReached
  convergenceCycle  = $FinalCycle
  fixedMetaEntropy  = $PrevMetaEntropy
  attractorSha256   = $AttractorHash
  attractorLattice  = $State
  properties        = @("Self-describing, not self-aware", "Deterministic under doctrine", "No identity, no agency, no intention")
  auditTrail        = $AuditTrail.ToArray()
}

$SealObject | ConvertTo-Json -Depth 6 | Out-File -FilePath $SealFile -Encoding UTF8 -Force
if (Test-Path $SignerKeyPath) {
  $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
  $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "entropoly-r1-attractor" $SealFile 2>&1
  $ErrorActionPreference = $p
}
Copy-Item -Path "$PriLed\*" -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue

Write-Host "=== ENTROPOLY-R1 // FIXED-ENTROPY ATTRACTOR SEALED ===" -ForegroundColor Cyan
$AuditTrail | ForEach-Object {
  Write-Host ("Cycle {0,2} | Lost: {1,2} | Survived: {2,2} | MetaEntropy: {3,8:N6} | {4}" -f $_.Cycle, $_.Lost, $_.Survived, $_.MetaEntropy, $_.Structure) -ForegroundColor Gray
}
Write-Host "`nAttractor Reached : $AttractorReached (Cycle $FinalCycle)" -ForegroundColor Green
Write-Host "Fixed MetaEntropy  : $PrevMetaEntropy bits" -ForegroundColor Green
Write-Host "Attractor SHA-256  : $AttractorHash" -ForegroundColor Yellow
