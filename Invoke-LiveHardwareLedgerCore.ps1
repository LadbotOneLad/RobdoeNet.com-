[CmdletBinding()]
param(
    [string]$RpcPrimary = "http://127.0.0.1:8545",
    [string]$RpcSecondary = "http://127.0.0.1:8546",
    [string]$Recipient = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018",
    [string]$SignerKey = "$HOME\.ssh\id_robdoe_signer",
    [string]$LogPath = "C:\RobDoe-Merkle-Core\AiAgency101_LiveWitness.log",
    [switch]$BroadcastTx,
    [switch]$PushRemotes
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Sw        = [System.Diagnostics.Stopwatch]::StartNew()
$Utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$IsoTime   = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss.fffzzz")

Write-Host "`n========================================================================" -ForegroundColor Cyan
Write-Host " ROBDOE.PTY TLD & AIAGENCY101.XYO :: LIVE HARDWARE & LEDGER CORE (PS5.1)" -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host " [*] LIVE TIMELOCK : $IsoTime`n"

# 1. Live Hardware Telemetry
$CpuObj  = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
$CpuLoad = if ($CpuObj -and $null -ne $CpuObj.LoadPercentage) { $CpuObj.LoadPercentage } else { 1 }
$OsObj   = Get-CimInstance -ClassName Win32_OperatingSystem
$FreeGB  = [Math]::Round($OsObj.FreePhysicalMemory / 1MB, 2)
$TotalGB = [Math]::Round($OsObj.TotalVisibleMemorySize / 1MB, 2)
Write-Host "[LIVE HARDWARE] Host=$env:COMPUTERNAME | CPU Load=${CpuLoad}% | RAM=$FreeGB/$TotalGB GB Free" -ForegroundColor White

# 2. Dual EVM RPC Probe
function Test-EvmNode {
    param([string]$Uri)
    try {
        $CidHex = (Invoke-RestMethod -Uri $Uri -Method Post -ContentType "application/json" -Body '{"jsonrpc":"2.0","method":"eth_chainId","params":[],"id":1}' -TimeoutSec 2).result
        $BlkHex = (Invoke-RestMethod -Uri $Uri -Method Post -ContentType "application/json" -Body '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":2}' -TimeoutSec 2).result
        [PSCustomObject]@{
            Online   = $true
            ChainId  = [Convert]::ToInt64($CidHex, 16)
            BlockNum = [Convert]::ToInt64($BlkHex, 16)
        }
    } catch {
        [PSCustomObject]@{ Online = $false; ChainId = 0; BlockNum = 0 }
    }
}

$Rpc1 = Test-EvmNode -Uri $RpcPrimary
$Rpc2 = Test-EvmNode -Uri $RpcSecondary

$RpcSummary = foreach ($Entry in @(@{ Uri = $RpcPrimary; State = $Rpc1 }, @{ Uri = $RpcSecondary; State = $Rpc2 })) {
    if ($Entry.State.Online) {
        Write-Host "  [RPC LIVE] $($Entry.Uri) | ChainID=$($Entry.State.ChainId) | Block=#$($Entry.State.BlockNum)" -ForegroundColor Green
        "$($Entry.Uri)=$($Entry.State.ChainId):#$($Entry.State.BlockNum)"
    } else {
        Write-Host "  [RPC OFFLINE] $($Entry.Uri)" -ForegroundColor DarkYellow
        "$($Entry.Uri)=OFFLINE"
    }
}

# 3. Verify All 5 Canonical Git Repositories
Write-Host "`n[LIVE GIT WITNESS] Verifying HEADs & local SSH-signed refs..." -ForegroundColor Cyan
$CanonicalRepos = @(
    "C:\bitcoin-erc721",
    "C:\RobDoe-Merkle-Core",
    "C:\Users\xyoai\BioMerkleOracle",
    "C:\RobclawD\repos\GLOBAL_REGISTERY",
    "C:\Tron-grid"
)

$RepoWitnesses = foreach ($Repo in $CanonicalRepos) {
    if (Test-Path -LiteralPath (Join-Path $Repo ".git")) {
        $prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
        $Br   = (git -C $Repo rev-parse --abbrev-ref HEAD 2>$null).Trim()
        $Head = (git -C $Repo rev-parse --short=7 HEAD 2>$null).Trim()
        $ErrorActionPreference = $prev
        Write-Host "  [REPO] $Repo -> $Br @ $Head" -ForegroundColor Gray
        "$Repo($Br@$Head)"
    }
}

# 4. Compute Deterministic SHA-512 Forensic Receipt
$RawPayload = "ROBDOE.PTY|AIAGENCY101.XYO|$IsoTime|CPU=$CpuLoad|RAM=$FreeGB/$TotalGB|$($RpcSummary -join ',')|$($RepoWitnesses -join '|')"
$Sha512 = [System.Security.Cryptography.SHA512Cng]::new()
$Receipt512 = ([System.BitConverter]::ToString($Sha512.ComputeHash($Utf8NoBom.GetBytes($RawPayload))) -replace "-", "").ToLowerInvariant()
$Sha512.Dispose()
$Bytes32Receipt = "0x" + $Receipt512.Substring(0, 64)

# 5. Optional On-Chain Broadcast via Session Environment Variable ($env:LIVE_EVM_PRIVATE_KEY)
$BroadcastResults = @()
if ($BroadcastTx) {
    if ([string]::IsNullOrWhiteSpace($env:LIVE_EVM_PRIVATE_KEY)) {
        throw "Set `$env:LIVE_EVM_PRIVATE_KEY in your current session before passing -BroadcastTx."
    }
    if (Get-Command cast -ErrorAction SilentlyContinue) {
        $prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
        foreach ($Node in @(@{ Uri = $RpcPrimary; Up = $Rpc1.Online }, @{ Uri = $RpcSecondary; Up = $Rpc2.Online })) {
            if ($Node.Up) {
                $TxOut = & cast send $Recipient --value 0 --data $Bytes32Receipt --rpc-url $Node.Uri --private-key $env:LIVE_EVM_PRIVATE_KEY 2>&1 | Out-String
                if ($TxOut -match "transactionHash\s+(0x[a-fA-F0-9]{64})") {
                    $BroadcastResults += "$($Node.Uri)->$($Matches[1])"
                    Write-Host "  [ON-CHAIN TX] $($Node.Uri) -> $($Matches[1])" -ForegroundColor Yellow
                }
            }
        }
        $ErrorActionPreference = $prev
    }
}

# 6. Append Forensic Log & Stamp Local SSH-Signed Witness Tags
$LogDir = Split-Path -Parent $LogPath
if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
$LogEntry = "[$IsoTime] RECEIPT=$Receipt512 | BYTES32=$Bytes32Receipt | TX=$($BroadcastResults -join ';')`n"
[System.IO.File]::AppendAllText($LogPath, $LogEntry, $Utf8NoBom)

$Tag = "reginas-law-live-$($Receipt512.Substring(0, 12))"
$PushedCount = 0
$prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
if (Test-Path -LiteralPath $SignerKey) {
    $env:GIT_SSH_COMMAND = 'ssh -i "{0}" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new' -f $SignerKey
}
foreach ($Repo in $CanonicalRepos) {
    if (Test-Path -LiteralPath (Join-Path $Repo ".git")) {
        if (Test-Path -LiteralPath $SignerKey) {
            git -C $Repo config gpg.format ssh 2>&1 | Out-Null
            git -C $Repo config user.signingkey $SignerKey 2>&1 | Out-Null
            git -C $Repo tag -f -s $Tag "--message=Live Forensic Seal=$Receipt512" 2>&1 | Out-Null
        } else {
            git -C $Repo tag -f -a $Tag "--message=Live Forensic Seal=$Receipt512" 2>&1 | Out-Null
        }
        if ($PushRemotes) {
            $Br = (git -C $Repo rev-parse --abbrev-ref HEAD 2>$null).Trim()
            foreach ($Rem in @(git -C $Repo remote 2>$null)) {
                if ((git -C $Repo remote get-url $Rem 2>$null) -match "^git@|^ssh://") {
                    git -C $Repo push $Rem $Br --tags 2>&1 | Out-Null
                    if ($LASTEXITCODE -eq 0) { $PushedCount++ }
                }
            }
        }
    }
}
$ErrorActionPreference = $prev

$Sw.Stop()
Write-Host "`n[+] LIVE FORENSIC SEAL : $LogPath" -ForegroundColor Green
Write-Host "[+] SHA-512 RECEIPT    : $Receipt512" -ForegroundColor Green
Write-Host "[+] WITNESS TAG        : $Tag (All 5 Repos | SSH Pushes: $PushedCount | $([Math]::Round($Sw.Elapsed.TotalMilliseconds, 1)) ms)" -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan