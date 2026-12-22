#requires -Version 5.1
param(
  [string]$OutDir      = (Join-Path $PWD 'chon_ascii_oracle'),
  [string]$PrimaryHost = 'RobdoeNet.com',
  [int]$Frames         = 6,
  [int]$Cols           = 72,
  [int]$Rows           = 24,
  [double]$AccelX      = 0.14,
  [double]$AccelY      = -0.08,
  [double]$AccelZ      = 9.81,
  [double]$GyroZ       = 1.25,
  [int]$MaxIter        = 28
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Utf8Sha256Hex {
  param([Parameter(Mandatory)][string]$Text)
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    return ([System.BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLowerInvariant()
  }
  finally { $sha.Dispose() }
}

function Get-MerkleRootHex {
  param([string[]]$Hashes)
  if (-not $Hashes -or $Hashes.Count -eq 0) { return (Get-Utf8Sha256Hex -Text 'EMPTY_MERKLE_DAG') }
  $layer = @($Hashes)
  while ($layer.Count -gt 1) {
    $next = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $layer.Count; $i += 2) {
      $left  = $layer[$i]
      $right = if (($i + 1) -lt $layer.Count) { $layer[$i + 1] } else { $left }
      $next.Add((Get-Utf8Sha256Hex -Text ($left + ':' + $right)))
    }
    $layer = $next.ToArray()
  }
  return $layer[0]
}

function New-ResonanceSymbolFrame {
  param(
    [int]$Cols,
    [int]$Rows,
    [double]$Phase,
    [double]$ResonanceR,
    [string]$PrevHash,
    [int]$MaxIter
  )
  $glyphs   = @(' ', ' ', '.', ':', '-', '=', '+', '*', '#', '@')
  $seedByte = [Convert]::ToInt32($PrevHash.Substring(0, 2), 16)
  $seedMod  = ($seedByte / 255.0) * 0.14

  $cRe = -0.7269 + ($seedMod * [Math]::Cos($Phase))
  $cIm =  0.1889 + ($seedMod * [Math]::Sin($Phase * 1.15))

  $oAx = -0.22 * [Math]::Cos($Phase * 0.5)
  $oAy =  0.14 * [Math]::Sin($Phase * 0.5)
  $oBx =  0.22 * [Math]::Cos($Phase * 0.5)
  $oBy = -0.14 * [Math]::Sin($Phase * 0.5)

  $lines  = New-Object System.Collections.Generic.List[string]
  $aspect = 1.9

  for ($y = 0; $y -lt $Rows; $y++) {
    $sb = New-Object System.Text.StringBuilder
    $ny = (($y / [Math]::Max(1, ($Rows - 1))) * 2.0 - 1.0) * 1.15
    for ($x = 0; $x -lt $Cols; $x++) {
      $nx = (($x / [Math]::Max(1, ($Cols - 1))) * 2.0 - 1.0) * (1.15 * ($aspect / 1.5))

      $dxA = $nx - $oAx; $dyA = $ny - $oAy
      $dxB = $nx - $oBx; $dyB = $ny - $oBy
      $rA  = [Math]::Sqrt(($dxA * $dxA) + ($dyA * $dyA)) + 1e-6
      $rB  = [Math]::Sqrt(($dxB * $dxB) + ($dyB * $dyB)) + 1e-6
      $tA  = [Math]::Atan2($dyA, $dxA)
      $tB  = [Math]::Atan2($dyB, $dxB)

      $koori = [Math]::Sin(($tA * 3.0) + ([Math]::Log($rA + 0.08) * 6.5) - $Phase)
      $murri = [Math]::Cos(($tB * 2.0) - ([Math]::Log($rB + 0.05) * 5.2) + ($Phase * 1.25))

      $zx = $nx + ($koori * 0.09)
      $zy = $ny + ($murri * 0.09)
      $iter = 0
      while ((($zx * $zx) + ($zy * $zy) -lt 4.0) -and ($iter -lt $MaxIter)) {
        $tmp = ($zx * $zx) - ($zy * $zy) + $cRe
        $zy  = (2.0 * $zx * $zy) + $cIm
        $zx  = $tmp
        $iter++
      }
      $juliaNorm  = $iter / [double]$MaxIter
      $spiralEdge = [Math]::Abs(($koori * 0.5) + ($murri * 0.5))
      $ringMask   = [Math]::Abs([Math]::Sin((($rA + $rB) * 3.4) - ($Phase * 0.4)))

      $gain  = 0.85 + ($ResonanceR * 0.35)
      $raw   = (($juliaNorm * 0.46) + ($spiralEdge * 0.34) + ($ringMask * 0.20)) * $gain
      $score = if ($raw -lt 0.42) { 0.0 } else { [Math]::Min(0.999, ($raw - 0.42) / 0.58) }
      [void]$sb.Append($glyphs[[int][Math]::Floor($score * $glyphs.Count)])
    }
    $lines.Add($sb.ToString())
  }
  return ($lines -join "`n")
}

[void][System.IO.Directory]::CreateDirectory($OutDir)
$ledgerPath = Join-Path $OutDir 'chon_dag_ledger.jsonl'
$framesDir  = Join-Path $OutDir 'frames'
[void][System.IO.Directory]::CreateDirectory($framesDir)

$prevRoot = '0' * 64
if (Test-Path -LiteralPath $ledgerPath) {
  $lastLine = Get-Content -LiteralPath $ledgerPath -Tail 1
  if ($lastLine) {
    $prevObj = $lastLine | ConvertFrom-Json
    if ($prevObj.rootSha256) { $prevRoot = [string]$prevObj.rootSha256 }
  }
}

$accelMag    = [Math]::Sqrt(($AccelX * $AccelX) + ($AccelY * $AccelY) + ($AccelZ * $AccelZ))
$motionDelta = [Math]::Abs($accelMag - 9.80665) + ([Math]::Abs($GyroZ) * 0.25)
$tsUtc       = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')

$nodes      = New-Object System.Collections.Generic.List[object]
$leafHashes = New-Object System.Collections.Generic.List[string]
$parentHash = $prevRoot

for ($i = 0; $i -lt $Frames; $i++) {
  $phase  = ($i * 0.65) + ($motionDelta * 0.35)
  $theta1 = $phase
  $theta2 = $phase + (0.45 / (1.0 + ($i * 0.65)))
  $sumCos = [Math]::Cos($theta1) + [Math]::Cos($theta2)
  $sumSin = [Math]::Sin($theta1) + [Math]::Sin($theta2)
  $resR   = [Math]::Round(([Math]::Sqrt($sumCos * $sumCos + $sumSin * $sumSin) / 2.0), 5)

  $art = New-ResonanceSymbolFrame -Cols $Cols -Rows $Rows -Phase $phase -ResonanceR $resR -PrevHash $parentHash -MaxIter $MaxIter

  $sensorPayload = [PSCustomObject]@{
    frame      = $i
    tsUtc      = $tsUtc
    resonanceR = $resR
    accel_mps2 = [PSCustomObject]@{ x = $AccelX; y = $AccelY; z = $AccelZ; mag = [Math]::Round($accelMag, 5) }
    gyro_rad_s = [PSCustomObject]@{ z = $GyroZ }
  }
  $sensorJson = ($sensorPayload | ConvertTo-Json -Compress -Depth 4)
  $artHash    = Get-Utf8Sha256Hex -Text $art
  $sensorHash = Get-Utf8Sha256Hex -Text $sensorJson

  $dagPayload = "$i|$tsUtc|$parentHash|$prevRoot|$resR|$artHash|$sensorHash"
  $nodeHash   = Get-Utf8Sha256Hex -Text $dagPayload

  $frameFile = Join-Path $framesDir ("frame_{0:D3}_R{1}_{2}.txt" -f $i, ($resR.ToString('F3') -replace '\.',''), $nodeHash.Substring(0, 10))
  Set-Content -LiteralPath $frameFile -Value $art -Encoding UTF8

  $nodes.Add([PSCustomObject]@{
    frame      = $i
    resonanceR = $resR
    parentHash = $parentHash
    artHash    = $artHash
    sensorHash = $sensorHash
    nodeHash   = $nodeHash
    file       = Split-Path -Leaf $frameFile
  })
  $leafHashes.Add($nodeHash)
  $parentHash = $nodeHash
}

$merkleRoot = Get-MerkleRootHex -Hashes $leafHashes.ToArray()
$sealId     = "CHON_RESONANCE_${PrimaryHost}_$($tsUtc -replace '[-:]','')"

$ledgerEntry = [PSCustomObject]@{
  sealId      = $sealId
  primaryHost = $PrimaryHost
  tsUtc       = $tsUtc
  prevRoot    = $prevRoot
  rootSha256  = $merkleRoot
  tipNodeHash = $parentHash
  finalResR   = $nodes[$nodes.Count - 1].resonanceR
  frameCount  = $Frames
  leafHashes  = $leafHashes.ToArray()
  nodes       = $nodes.ToArray()
}
Add-Content -LiteralPath $ledgerPath -Value ($ledgerEntry | ConvertTo-Json -Compress -Depth 8) -Encoding UTF8

Write-Host "=== CHON RESONANCE DAG SEALED ==="
[PSCustomObject]@{
  SealId      = $sealId
  Host        = $PrimaryHost
  FinalResR   = $nodes[$nodes.Count - 1].resonanceR
  PrevRoot    = $prevRoot.Substring(0, 16) + '...'
  RootSha256  = $merkleRoot
  TipNodeHash = $parentHash
} | Format-List

Write-Host "--- Frame $($Frames - 1) Preview (R = $($nodes[$nodes.Count - 1].resonanceR)) ---"
Get-Content -LiteralPath (Join-Path $framesDir (Split-Path -Leaf ($nodes[$nodes.Count - 1].file)))
