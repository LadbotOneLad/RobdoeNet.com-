#Requires -Version 5.1
$ErrorActionPreference = "Stop"

$ScriptPath = Join-Path (Get-Location).Path "Invoke-HutShield.ps1"
$Utf8NoBom  = New-Object System.Text.UTF8Encoding($false)

$ScriptBody = @'
#Requires -Version 5.1
$ErrorActionPreference = "Stop"

$RootDir    = (Get-Location).Path
$VaultPath  = Join-Path $RootDir "hut_vault.json"
$BackupVault= Join-Path $RootDir "hut_vault.bak.json"
$LedgerPath = Join-Path $RootDir "hut_ledger.jsonl"
$Utf8NoBom  = New-Object System.Text.UTF8Encoding($false)
$ArcEpoch   = "SHA1296000ARCs"
$ShieldMax  = 12690

function Get-Sha256([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        return ([System.BitConverter]::ToString($sha.ComputeHash($bytes))).Replace("-", "").ToLower()
    } finally {
        $sha.Dispose()
    }
}

$PiezoSectors = @(
    @{ Name = "LT_MVP_EDGE_SACK";      Force_N = 10464; Glyph = "[LT]" },
    @{ Name = "PIEZO_PHASE_ALPHA";     Force_N = 9800;  Glyph = " // " },
    @{ Name = "TUILAGI_HEAVY_TRUCK";   Force_N = 12690; Glyph = "[HT]" },
    @{ Name = "PIEZO_PHASE_BETA";      Force_N = 10200; Glyph = " \\ " },
    @{ Name = "TUISOVA_LOW_CG_DRIVE";  Force_N = 11893; Glyph = "[JT]" },
    @{ Name = "PIEZO_PHASE_GAMMA";     Force_N = 9950;  Glyph = " // " },
    @{ Name = "ALL_MADDEN_BLITZ_WALL"; Force_N = 11500; Glyph = "[99]" },
    @{ Name = "PIEZO_RESONANCE_LOCK";  Force_N = 12000; Glyph = " \\ " }
)

function Test-ValidVaultJson([string]$Path) {
    if (-not (Test-Path $Path)) { return $false }
    try {
        $obj = Get-Content $Path -Raw | ConvertFrom-Json
        return ($null -ne $obj -and $obj.chain_hash -match '^[0-9a-f]{64}$')
    } catch {
        return $false
    }
}

function Restore-HutState {
    if (Test-ValidVaultJson $VaultPath) {
        return (Get-Content $VaultPath -Raw | ConvertFrom-Json)
    }
    if (Test-ValidVaultJson $BackupVault) {
        Copy-Item -Path $BackupVault -Destination $VaultPath -Force
        return (Get-Content $VaultPath -Raw | ConvertFrom-Json)
    }
    return [pscustomobject]@{ tick = 0; chain_hash = ("0" * 64); status = "GENESIS"; shield_max = $ShieldMax }
}

function Save-HutState {
    param(
        [int]$Tick,
        [string]$ChainHash,
        [string]$Status,
        [string]$ArcTag,
        [string]$Route,
        [int]$Votes,
        [int]$Quorum
    )
    $Snapshot = [pscustomobject]@{
        timestamp  = (Get-Date).ToString("o")
        tick       = $Tick
        arc_tag    = $ArcTag
        route      = $Route
        bft_votes  = "$Votes/12"
        quorum_req = $Quorum
        chain_hash = $ChainHash
        status     = $Status
        shield_max = $ShieldMax
    }
    $json = $Snapshot | ConvertTo-Json -Compress
    $tmp  = "$VaultPath.tmp"
    [System.IO.File]::WriteAllText($tmp, $json, $Utf8NoBom)
    if (Test-ValidVaultJson $VaultPath) {
        Copy-Item -Path $VaultPath -Destination $BackupVault -Force
    }
    Move-Item -Path $tmp -Destination $VaultPath -Force
    [System.IO.File]::AppendAllText($LedgerPath, ($json + "`n"), $Utf8NoBom)
}

function Select-GauntletRoute {
    param([int]$Tick, [int]$Incoming_N, [string]$PrevHash)
    $TotalNodes = 12
    $Quorum     = 8 # > 2/3 BFT threshold
    $Votes      = 0
    for ($n = 0; $n -lt $TotalNodes; $n++) {
        $digest = Get-Sha256 "$PrevHash|$Tick|$n|$Incoming_N"
        if ([Convert]::ToInt32($digest.Substring(0, 2), 16) % 5 -ne 0) { $Votes++ }
    }
    $HasQuorum = ($Votes -ge $Quorum)

    if (-not $HasQuorum -or $Incoming_N -gt [int]($ShieldMax * 1.35)) {
        return [pscustomobject]@{ Route = "VAULT_REBUILD"; Votes = $Votes; Quorum = $Quorum; Factor = 0.50 }
    }
    if ($Incoming_N -gt $ShieldMax) {
        return [pscustomobject]@{ Route = "SPLIT_SHUNT";   Votes = $Votes; Quorum = $Quorum; Factor = 0.75 }
    }
    return [pscustomobject]@{ Route = "DIRECT_LOCK";   Votes = $Votes; Quorum = $Quorum; Factor = 1.00 }
}

function Show-HutFrame {
    param([int]$Step, [string]$ChainHash, [string]$Banner)
    $Count = $PiezoSectors.Count
    $Rot = for ($i = 0; $i -lt $Count; $i++) { $PiezoSectors[($i + $Step) % $Count] }

    Clear-Host
    Write-Host "======================================================================" -ForegroundColor Green
    Write-Host "  DIAMOND HUT // BFT GAUNTLET HEART ($ArcEpoch)                       " -ForegroundColor Green
    Write-Host "  Tick: #$Step | Chain: $($ChainHash.Substring(0,16))... | Vault: OK " -ForegroundColor Green
    Write-Host "  $Banner" -ForegroundColor Green
    Write-Host "======================================================================" -ForegroundColor Green
    Write-Host ("  " + (($Rot | ForEach-Object { $_.Glyph }) -join " ")) -ForegroundColor Green
}

function Invoke-HutGauntlet {
    param([int]$Ticks = 12)
    $Saved     = Restore-HutState
    $StartTick = [int]$Saved.tick
    $PrevHash  = [string]$Saved.chain_hash

    for ($i = 1; $i -le $Ticks; $i++) {
        $Tick          = $StartTick + $i
        $Lead          = $PiezoSectors[$Tick % $PiezoSectors.Count]
        $IncomingHit_N = switch ($i) { 6 { 18500 } 9 { 14200 } default { 8200 } }
        $ArcTag        = "$ArcEpoch`:T$Tick"
        $Decision      = Select-GauntletRoute -Tick $Tick -Incoming_N $IncomingHit_N -PrevHash $PrevHash

        $Status = switch ($Decision.Route) {
            "VAULT_REBUILD" { "REBUILT_FROM_VAULT" }
            "SPLIT_SHUNT"   { "SHUNT_LOCKED" }
            default         { "SHIELD_LOCKED" }
        }

        $PrevHash = Get-Sha256 "$PrevHash|$ArcTag|$($Decision.Route)|$($Decision.Votes)|$($Lead.Name)|$IncomingHit_N"
        Save-HutState -Tick $Tick -ChainHash $PrevHash -Status $Status -ArcTag $ArcTag -Route $Decision.Route -Votes $Decision.Votes -Quorum $Decision.Quorum
        Show-HutFrame -Step $Tick -ChainHash $PrevHash -Banner "Route: $($Decision.Route) | BFT: $($Decision.Votes)/12 | Hit: $IncomingHit_N N"
        Start-Sleep -Milliseconds 250
    }
    Write-Host "[HUT SECURED] Vault: $VaultPath | Backup: $BackupVault | Ledger: $LedgerPath" -ForegroundColor Green
}

Invoke-HutGauntlet -Ticks 12
'@

[System.IO.File]::WriteAllText($ScriptPath, $ScriptBody, $Utf8NoBom)
. $ScriptPath