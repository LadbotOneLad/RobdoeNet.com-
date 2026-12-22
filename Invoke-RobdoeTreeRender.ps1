#Requires -Version 5.1
param(
  [string]$EngineeredBy    = "robdoe",
  [string]$PrimaryHost     = "RobdoeNet.com",
  [string]$XyoLedgerAnchor = "aiagency101.xyo",
  [string]$PrimaryRepo     = "C:\bitcoin-erc721",
  [string]$TargetRepo      = "C:\RobdoeNet.com-",
  [int]$MaxDepth           = 4
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'

function H256([string]$s){$h=[System.Security.Cryptography.SHA256]::Create();try{([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant()}finally{$h.Dispose()}}

$Lines = [System.Collections.Generic.List[string]]::new()

function Add-KernelBranch {
  param(
    [string]$Label,
    [object]$Node,
    [int]$Depth = 0
  )
  $indent = "  " * $Depth
  $rawStr = if ($null -eq $Node) { "NULL" } elseif ($Node -is [System.Collections.IDictionary] -or $Node -is [PSCustomObject]) { ($Node | ConvertTo-Json -Compress -Depth 3) } else { [string]$Node }
  $kStr   = if ($rawStr.Length -gt 72) { $rawStr.Substring(0, 69) + "..." } else { $rawStr }
  $tag    = (H256 "${Depth}|${Label}|${rawStr}").Substring(0, 12)

  $Lines.Add("${indent}[L${Depth}:${tag}] $Label ( $kStr )")

  if ($Depth -ge $MaxDepth -or $null -eq $Node) { return }

  if ($Node -is [System.Collections.IDictionary]) {
    foreach ($key in $Node.Keys) {
      Add-KernelBranch -Label ([string]$key) -Node $Node[$key] -Depth ($Depth + 1)
    }
  } elseif ($Node -is [PSCustomObject]) {
    foreach ($prop in $Node.PSObject.Properties) {
      Add-KernelBranch -Label $prop.Name -Node $prop.Value -Depth ($Depth + 1)
    }
  } elseif ($Node -is [System.Collections.IEnumerable] -and -not ($Node -is [string])) {
    $idx = 0
    foreach ($item in $Node) {
      if ($idx -ge 8) {
        $Lines.Add(("  " * ($Depth + 1)) + "... [$($Node.Count - 8) more nodes]")
        break
      }
      Add-KernelBranch -Label "[$idx]" -Node $item -Depth ($Depth + 1)
      $idx++
    }
  }
}

$PriLed = Join-Path $PrimaryRepo "Matrix-Ledger"
$LatestSeal = if (Test-Path $PriLed) {
  Get-ChildItem -Path $PriLed -Filter "*.json" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
} else { $null }

$TreeRoot = if ($LatestSeal) {
  Get-Content -LiteralPath $LatestSeal.FullName -Raw | ConvertFrom-Json
} else {
  [ordered]@{
    host       = $PrimaryHost
    anchor     = $XyoLedgerAnchor
    engineer   = $EngineeredBy
    location   = "Hornsby NSW (33.70S, 151.10E)"
    k1_ladder  = "7200 Quanta (3' / 12.0s)"
    k2_stars   = "Acrux (Crux) + Polaris"
    k3_chon72  = "52 Chakras + 18 Channels + 2 Polarity"
  }
}

$RootLabel = if ($LatestSeal) { $LatestSeal.Name } else { "ROBDOENET_SOVEREIGN_ROOT" }
Add-KernelBranch -Label $RootLabel -Node $TreeRoot -Depth 0

Write-Host "=== ROBDOENET.COM // DETERMINISTIC KERNEL MERKLE-AST TREE ===" -ForegroundColor Cyan
foreach ($line in $Lines) {
  if ($line -match '^\[L0:') { Write-Host $line -ForegroundColor Green }
  elseif ($line -match '^\s{2}\[L1:') { Write-Host $line -ForegroundColor Yellow }
  elseif ($line -match '^\s{4}\[L2:') { Write-Host $line -ForegroundColor Cyan }
  else { Write-Host $line -ForegroundColor Gray }
}

$OutDir = if (Test-Path $TargetRepo) { $TargetRepo } else { $SelfDir }
$TreeTxt = Join-Path $OutDir "KERNEL_AST_TREE.txt"
[System.IO.File]::WriteAllText($TreeTxt, ($Lines -join "`n"), [System.Text.UTF8Encoding]::new($false))
Write-Host "`nSaved AST tree snapshot to $TreeTxt" -ForegroundColor Green
