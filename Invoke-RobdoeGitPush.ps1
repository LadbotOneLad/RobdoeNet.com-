#Requires -Version 5.1
param(
  [string]$EngineeredBy  = "robdoe",
  [string]$PrimaryHost   = "RobdoeNet.com",
  [string]$CommitSummary = "Sovereign Matrix-Ledger & Satellite Witness Sync",
  [string]$TagPrefix     = "SEAL",
  [string[]]$Repos       = @(
    "C:\RobdoeNet.com",
    "C:\bitcoin-erc721",
    "C:\ERC721-", "C:\RobdoeNet.com-"
    ),
  [string]$SignerKeyPath = "$HOME\.ssh\id_robdoe_signer"
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'

function Get-Sha256Hex([string]$s) {
  $h = [System.Security.Cryptography.SHA256]::Create()
  try { return ([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))) -replace '-','').ToLowerInvariant() }
  finally { $h.Dispose() }
}

# Mirror Matrix-Ledger artifacts between C:\bitcoin-erc721 and C:\ERC721- before staging
$PriLed = "C:\bitcoin-erc721\Matrix-Ledger"; $ErcLed = "C:\ERC721-\Matrix-Ledger"
if ((Test-Path $PriLed) -and (Test-Path $ErcLed)) {
  Copy-Item -Path (Join-Path $PriLed '*') -Destination $ErcLed -Force -Recurse -ErrorAction SilentlyContinue
}

$IsoUtc  = [DateTime]::UtcNow.ToString("o")
$TagTime = [DateTime]::UtcNow.ToString("yyyyMMddTHHmmssZ")
$SyncRoot = Get-Sha256Hex "$PrimaryHost|$EngineeredBy|$CommitSummary|$IsoUtc"
$GitTag  = "${TagPrefix}_${PrimaryHost}_$TagTime"

$Results = [System.Collections.Generic.List[object]]::new()

foreach ($Repo in $Repos) {
  if (-not (Test-Path (Join-Path $Repo ".git"))) {
    $Results.Add([PSCustomObject]@{ Repository=$Repo; Branch="-"; Status="SKIPPED (No .git)"; Head="-"; Tag="-" })
    continue
  }

  Push-Location $Repo
  try {
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"

    # Ensure Git identity & SSH signing are active if signer key exists
    if (-not (& git config user.name 2>$null))  { & git config user.name $EngineeredBy | Out-Null }
    if (-not (& git config user.email 2>$null)) { & git config user.email "$EngineeredBy@$($PrimaryHost.ToLower())" | Out-Null }
    if (Test-Path $SignerKeyPath) {
      & git config gpg.format ssh | Out-Null
      & git config user.signingkey $SignerKeyPath | Out-Null
    }

    $branch = ((& git rev-parse --abbrev-ref HEAD 2>$null) -join '').Trim()
    if (-not $branch -or $branch -eq "HEAD") { $branch = "main" }

    & git add -A 2>&1 | Out-Null
    $dirty = (& git status --porcelain 2>$null)

    if ($dirty) {
      $msg = "[$PrimaryHost] $CommitSummary | Root: $SyncRoot | By: $EngineeredBy"
      if (Test-Path $SignerKeyPath) {
        & git commit -S -m $msg 2>&1 | Out-Null
      } else {
        & git commit -m $msg 2>&1 | Out-Null
      }
      $commitAction = "COMMITTED"
    } else {
      $commitAction = "CLEAN_TREE"
    }

    # Create annotated tag on current HEAD
    $tagMsg = "$PrimaryHost | $CommitSummary | Root256: $SyncRoot | UTC: $IsoUtc"
    & git tag -a $GitTag -m $tagMsg 2>&1 | Out-Null

    $headShort = ((& git rev-parse --short HEAD 2>$null) -join '').Trim()
    $remotes = @(& git remote 2>$null)

    if ($remotes -contains "origin") {
      # Rebase onto origin if remote branch exists to avoid non-fast-forward rejection
      $remoteHasBranch = (& git ls-remote --heads origin $branch 2>$null)
      if ($remoteHasBranch) {
        & git pull --rebase origin $branch 2>&1 | Out-Null
      }
      $pushOut = (& git push -u origin $branch --follow-tags 2>&1) -join ' '
      if ($LASTEXITCODE -eq 0) {
        $statusText = "$commitAction -> PUSHED (origin/$branch)"
      } else {
        $statusText = "$commitAction -> PUSH_WARN: $pushOut"
      }
    } else {
      $statusText = "$commitAction -> LOCAL_ONLY (No origin)"
    }

    $Results.Add([PSCustomObject]@{
      Repository = $Repo
      Branch     = $branch
      Status     = $statusText
      Head       = $headShort
      Tag        = $GitTag
    })

    $ErrorActionPreference = $prevEap
  } finally {
    Pop-Location
  }
}

Write-Host "=== ROBDOENET.COM // PROFESSIONAL GIT SEAL & PUSH ===" -ForegroundColor Green
Write-Host "Sync Root SHA-256 : $SyncRoot" -ForegroundColor Cyan
$Results | Format-Table Repository, Branch, Head, Tag, Status -AutoSize




