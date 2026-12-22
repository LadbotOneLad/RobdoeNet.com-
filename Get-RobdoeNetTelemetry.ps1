# Save & load Get-RobdoeNetTelemetry in PowerShell 5.1 (Zero C#, StrictMode-safe)
$telemetryFn = @'
function Get-RobdoeNetTelemetry {
    [CmdletBinding()]
    param(
        [string]$RepoPath   = 'C:\bitcoin-erc721',
        [string]$RobPath    = 'C:\RobclawD',
        [string]$SyncScript = 'C:\RobclawD\Invoke-SovereignCapstoneSync.ps1',
        [switch]$InstallBootTask
    )

    $ErrorActionPreference = 'Continue'
    $bar = "=" * 78

    if ($InstallBootTask -and (Test-Path 'C:\RobclawD\Invoke-RobdoeNetDaemon.ps1')) {
        & 'C:\RobclawD\Invoke-RobdoeNetDaemon.ps1' -InstallTask
    }

    Write-Host $bar -ForegroundColor Cyan
    Write-Host " 1. ROBDOENET MULTI-TOKEN & BFT CONTRACT MATRIX (ERC-20 / 721 / 1155)" -ForegroundColor Cyan
    Write-Host $bar -ForegroundColor Cyan

    $contracts = @(Get-ChildItem -Path $RepoPath -Recurse -Include '*.sol','*.vy' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\\.git\\' })

    $erc20 = @(); $erc721 = @(); $erc1155 = @(); $bftCore = @()
    foreach ($c in $contracts) {
        $raw = Get-Content $c.FullName -Raw -ErrorAction SilentlyContinue
        if ($c.Name -match 'BFT|Oracle' -or $c.DirectoryName -match 'bft_trinity|vyper') {
            $bftCore += $c.Name
        } elseif ($raw -match '\bERC1155\b|IERC1155') {
            $erc1155 += $c.Name
        } elseif ($raw -match '\bERC721\b|IERC721|OneOfOne|1of1|NFT') {
            $erc721 += $c.Name
        } else {
            $erc20 += $c.Name
        }
    }

    Write-Host ("Total Smart Contracts : {0} (.sol/.vy)" -f $contracts.Count) -ForegroundColor White
    Write-Host ("  -> ERC-20 / Registry: {0} ({1})" -f $erc20.Count, ($(if ($erc20.Count -gt 0) { $erc20 -join ', ' } else { 'None' })))
    Write-Host ("  -> ERC-721 / 1-of-1 : {0} ({1})" -f $erc721.Count, ($(if ($erc721.Count -gt 0) { $erc721 -join ', ' } else { 'None' })))
    Write-Host ("  -> ERC-1155 / Vault : {0} ({1})" -f $erc1155.Count, ($(if ($erc1155.Count -gt 0) { $erc1155 -join ', ' } else { 'None' })))
    Write-Host ("  -> BFT / Oracles    : {0} ({1})" -f $bftCore.Count, ($(if ($bftCore.Count -gt 0) { $bftCore -join ', ' } else { 'None' })))

    $deployments = @(Get-ChildItem -Path $RepoPath -Filter 'deployment_*.json' -File -ErrorAction SilentlyContinue)
    if ($deployments.Count -gt 0) {
        Write-Host "`nActive Chain Deployment Manifests:" -ForegroundColor Yellow
        $deployments | ForEach-Object {
            $age = [math]::Round(((Get-Date) - $_.LastWriteTime).TotalHours, 1)
            Write-Host ("  [CHAIN] {0,-34} | Size: {1,6} B | Updated: {2}h ago" -f $_.Name, $_.Length, $age)
        }
    }

    Write-Host $bar -ForegroundColor Cyan
    Write-Host " 2. GEO SEAL & SHA1296000ARC / MERKLE MANIFEST HEALTH" -ForegroundColor Cyan
    Write-Host $bar -ForegroundColor Cyan

    $seals = @(Get-ChildItem -Path $RepoPath -Recurse -Filter '*SEAL*.json' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\\.git\\' })
    $verifiedCount = 0
    $sealTable = foreach ($s in $seals) {
        $scPath = "$($s.FullName).sha256"
        $status = 'MISSING'
        $prefix = 'UNSEALED'
        if (Test-Path $scPath) {
            $expected = ((Get-Content $scPath -Raw).Trim() -split '\s+')[0].ToLower()
            $actual   = (Get-FileHash -Path $s.FullName -Algorithm SHA256).Hash.ToLower()
            $prefix   = $actual.Substring(0, 16) + "..."
            if ($expected -eq $actual) { $status = 'VERIFIED'; $verifiedCount++ }
            else { $status = 'MISMATCH' }
        }
        [PSCustomObject]@{
            SealArtifact = $s.Name
            Bytes        = $s.Length
            Integrity    = $status
            DigestPrefix = $prefix
            Modified     = $s.LastWriteTime.ToString("yyyy-MM-dd HH:mm")
        }
    }
    Write-Host ("Seal Verification     : {0} / {1} Cryptographically Verified" -f $verifiedCount, $seals.Count) -ForegroundColor $(if ($verifiedCount -eq $seals.Count) { 'Green' } else { 'Yellow' })
    if ($sealTable) { $sealTable | Sort-Object SealArtifact | Format-Table -AutoSize }

    Write-Host $bar -ForegroundColor Cyan
    Write-Host " 3. MULTI-REPO REMOTES, KEYRING & LIVE DAEMON TELEMETRY" -ForegroundColor Cyan
    Write-Host $bar -ForegroundColor Cyan

    foreach ($rPath in @($RepoPath, $RobPath)) {
        if (Test-Path "$rPath\.git") {
            $rems = @(git -C $rPath remote)
            Write-Host ("Repo [{0,-15}]: {1} remote(s) -> {2}" -f (Split-Path $rPath -Leaf), $rems.Count, ($(if ($rems.Count -gt 0) { $rems -join ', ' } else { 'Local-Only' })))
            foreach ($r in $rems) {
                $url = (git -C $rPath remote get-url $r 2>$null)
                Write-Host ("    {0,-14} -> {1}" -f $r, $url)
            }
        }
    }

    # Check active daemon PowerShell processes & Scheduled Task
    $liveProcs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'Invoke-RobdoeNetDaemon|WitnessDaemon' })
    $task = Get-ScheduledTask -TaskName 'RobdoeNet-Geo-Sovereign-Daemon' -ErrorAction SilentlyContinue

    Write-Host ("Live Daemon Process   : {0} running (PIDs: {1})" -f $liveProcs.Count, ($(if ($liveProcs.Count -gt 0) { ($liveProcs.ProcessId -join ', ') } else { 'None' }))) -ForegroundColor $(if ($liveProcs.Count -gt 0) { 'Green' } else { 'Yellow' })
    Write-Host ("Boot Scheduled Task   : {0}" -f $(if ($task) { $task.State } else { 'Not Registered' }))

    $ledger = Join-Path $RobPath 'ROBDOENET_DAEMON_LEDGER.jsonl'
    if (Test-Path $ledger) {
        Write-Host "Latest Daemon Events  :" -ForegroundColor DarkCyan
        Get-Content $ledger -Tail 3 | ForEach-Object { Write-Host "  $_" -ForegroundColor Gray }
    }

    Write-Host $bar -ForegroundColor Cyan
}
'@

# Load into current session & append to $PROFILE if not already present
Invoke-Expression $telemetryFn
if ((Test-Path $PROFILE) -and ((Get-Content $PROFILE -Raw) -notmatch 'function Get-RobdoeNetTelemetry')) {
    Add-Content -Path $PROFILE -Value "`n$telemetryFn" -Encoding UTF8
    Write-Host "[OK] Saved Get-RobdoeNetTelemetry to $PROFILE" -ForegroundColor Green
}

# Run full telemetry dashboard now
Get-RobdoeNetTelemetry

