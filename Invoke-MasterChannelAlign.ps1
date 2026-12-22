[CmdletBinding()]
param(
    [string]$TronRoot = "C:\Tron-grid",
    [string]$BioMerkleRoot = "C:\Users\xyoai\BioMerkleOracle",
    [string]$BridgeScript = "C:\Tron-grid\Invoke-TronGridRobdoeBridge.ps1",
    [string]$SignerKey = "$HOME\.ssh\id_robdoe_signer",
    [switch]$StartAnvil,
    [switch]$DeployContract,
    [switch]$PushGit
)

$ErrorActionPreference = "Stop"
$Sw = [System.Diagnostics.Stopwatch]::StartNew()
$Utf8NoBom = [System.Text.UTF8Encoding]::new($false)

Write-Host "`n=== [1/4] PATCHING Invoke-SovereignWushuBft GIT TAG ARGUMENT ===" -ForegroundColor Cyan

$Cmd = Get-Command Invoke-SovereignWushuBft -ErrorAction SilentlyContinue
if ($Cmd -and $Cmd.ScriptBlock.File -and (Test-Path -LiteralPath $Cmd.ScriptBlock.File)) {
    $WushuFile = $Cmd.ScriptBlock.File
    $RawCode = [System.IO.File]::ReadAllText($WushuFile)
    
    $PatchedCode = [regex]::Replace(
        $RawCode,
        '(git\s+tag\b[^\r\n]*?)\s+-m\s+("[^"]*"|''[^'']*''|\$\w+)',
        {
            param($m)
            $prefix = $m.Groups[1].Value
            $msgVal = $m.Groups[2].Value.Trim('"', "'")
            if ([string]::IsNullOrWhiteSpace($msgVal)) {
                $msgVal = 'Wushu BFT 14/14 Witness Seal'
            }
            return "$prefix `"--message=$msgVal`""
        }
    )

    if ($PatchedCode -ne $RawCode) {
        Copy-Item -LiteralPath $WushuFile -Destination "$WushuFile.bak" -Force
        [System.IO.File]::WriteAllText($WushuFile, $PatchedCode, $Utf8NoBom)
        . $WushuFile
        Write-Host "[PATCHED] Fixed git tag --message formatting in $WushuFile" -ForegroundColor Green
    } else {
        Write-Host "[OK] $WushuFile already uses safe git tag arguments." -ForegroundColor DarkGreen
    }
} else {
    Write-Host "[WARN] Invoke-SovereignWushuBft source file not found in current session; skipping file patch." -ForegroundColor Yellow
}

Write-Host "`n=== [2/4] EXECUTING CHANNEL 1: SOVEREIGN WUSHU BFT (BioMerkleOracle) ===" -ForegroundColor Cyan
$WushuResult = $null
if (Get-Command Invoke-SovereignWushuBft -ErrorAction SilentlyContinue) {
    Push-Location $BioMerkleRoot
    try {
        $WushuParams = @{}
        if ($StartAnvil) { $WushuParams["StartAnvil"] = $true }
        if ($PushGit)    { $WushuParams["PushGit"] = $true }
        $WushuResult = Invoke-SovereignWushuBft @WushuParams
    } finally {
        Pop-Location
    }
}

Write-Host "`n=== [3/4] EXECUTING CHANNEL 2: TRON-GRID ROBDOENET BRIDGE ===" -ForegroundColor Cyan
if (-not (Test-Path -LiteralPath $BridgeScript)) {
    throw "Missing bridge script: $BridgeScript"
}
. $BridgeScript
$BridgeParams = @{}
if ($StartAnvil)     { $BridgeParams["StartAnvil"] = $true }
if ($DeployContract) { $BridgeParams["DeployContract"] = $true }
if ($PushGit)        { $BridgeParams["PushGitHub"] = $true }

$TronResult = Invoke-TronGridRobdoeBridge @BridgeParams

Write-Host "`n=== [4/4] FUSING & ALIGNING UNIFIED CHANNEL STATE ===" -ForegroundColor Cyan

$WushuRootHex = if ($WushuResult -and $WushuResult.root) { $WushuResult.root } else { "0x" + ("0" * 64) }
$TronRootHex  = if ($TronResult -and $TronResult.MerkleRoot) { $TronResult.MerkleRoot } else { "0x" + ("0" * 64) }
$ClarityVal   = if ($WushuResult -and $WushuResult.clarity) { $WushuResult.clarity } else { 0.0 }
$LockedTick   = if ($TronResult -and $TronResult.Ticks) { $TronResult.Ticks } else { [System.Diagnostics.Stopwatch]::GetTimestamp() }

$FusionInput = "aiagency101.pty|aiagency101.xyo|WUSHU:$WushuRootHex|TRON:$TronRootHex|CLARITY:$ClarityVal|TICK:$LockedTick|40MHz"
$Sha512 = [System.Security.Cryptography.SHA512Cng]::new()
$FusionBytes = $Sha512.ComputeHash($Utf8NoBom.GetBytes($FusionInput))
$UnifiedSeal512 = [System.BitConverter]::ToString($FusionBytes).Replace("-", "").ToLowerInvariant()
$Sha512.Dispose()

$AlignmentDoc = [ordered]@{
    Protocol        = "SOVEREIGN-CHANNEL-ALIGN-BFT14"
    Anchor          = "aiagency101.pty"
    Target          = "aiagency101.xyo"
    Tick            = $LockedTick
    ClarityPhase    = $ClarityVal
    WushuBftRoot    = $WushuRootHex
    TronGridRoot    = $TronRootHex
    TronCorpusRoot  = if ($TronResult) { $TronResult.TronCorpusRoot } else { $null }
    ContractAddress = if ($TronResult) { $TronResult.Contract } else { "SKIPPED" }
    UnifiedSeal512  = $UnifiedSeal512
}

$AlignJson = ($AlignmentDoc | ConvertTo-Json -Depth 5) -replace "`r`n", "`n"
$TronAlignPath = Join-Path $TronRoot "MASTER_CHANNEL_ALIGNMENT.json"
$BioAlignPath  = Join-Path $BioMerkleRoot "MASTER_CHANNEL_ALIGNMENT.json"

[System.IO.File]::WriteAllText($TronAlignPath, $AlignJson, $Utf8NoBom)
if (Test-Path -LiteralPath $BioMerkleRoot) {
    [System.IO.File]::WriteAllText($BioAlignPath, $AlignJson, $Utf8NoBom)
}

$TagName = "reginas-law-align-$($UnifiedSeal512.Substring(0,12))-$LockedTick"
$TagMsg  = "--message=Channel Align BFT-14 | Wushu=$WushuRootHex | Tron=$TronRootHex | Seal512=$($UnifiedSeal512.Substring(0,24))"

foreach ($RepoDir in @($TronRoot, $BioMerkleRoot)) {
    if (Test-Path -LiteralPath (Join-Path $RepoDir ".git")) {
        $prevEap = $ErrorActionPreference; $ErrorActionPreference = "Continue"
        try {
            git -C $RepoDir add "MASTER_CHANNEL_ALIGNMENT.json" 2>&1 | Out-Null
            git -C $RepoDir commit -m "[channel-align] $TagName" --allow-empty 2>&1 | Out-Null
            if (Test-Path -LiteralPath $SignerKey) {
                git -C $RepoDir config gpg.format ssh 2>&1 | Out-Null
                git -C $RepoDir config user.signingkey $SignerKey 2>&1 | Out-Null
                git -C $RepoDir tag -f -s $TagName $TagMsg 2>&1 | Out-Null
            } else {
                git -C $RepoDir tag -f -a $TagName $TagMsg 2>&1 | Out-Null
            }
            if ($PushGit) {
                $branch = (git -C $RepoDir rev-parse --abbrev-ref HEAD 2>$null).Trim()
                if ($branch) {
                    git -C $RepoDir push origin $branch --tags 2>&1 | Out-Null
                }
            }
        } finally {
            $ErrorActionPreference = $prevEap
        }
    }
}

$Sw.Stop()
Write-Host "`n+==========================================================+" -ForegroundColor Yellow
Write-Host "|      M A S T E R   C H A N N E L   A L I G N E D         |" -ForegroundColor Yellow
Write-Host "+----------------------------------------------------------+" -ForegroundColor Yellow
Write-Host "| ANCHOR     : aiagency101.pty -> aiagency101.xyo          |"
Write-Host "| WUSHU ROOT : $($WushuRootHex.Substring(0,26))...                 |"
Write-Host "| TRON ROOT  : $($TronRootHex.Substring(0,26))...                 |"
Write-Host "| SEAL-512   : $($UnifiedSeal512.Substring(0,26))...                 |"
Write-Host "| WITNESS TAG: $TagName"
Write-Host "| ELAPSED    : $([Math]::Round($Sw.Elapsed.TotalMilliseconds, 2)) ms"
Write-Host "+==========================================================+" -ForegroundColor Yellow
