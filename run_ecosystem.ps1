# ==============================================================================
# ALL-IN-ONE ECOSYSTEM BOOT, DEPLOY & VERIFY SCRIPT (PowerShell 5.1)
# ==============================================================================
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$AnvilKey        = "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
$LocalChains     = @{
    "31334" = "http://127.0.0.1:31334"
    "31337" = "http://127.0.0.1:31337"
}
$RemoteNodeUrl   = "http://34.68.218.70:8545" # Update port if your GCP node uses a different port
$EtherscanApiKey = $env:ETHERSCAN_API_KEY       # Set $env:ETHERSCAN_API_KEY="YOUR_KEY" before running

function Invoke-EthRpc {
    param(
        [string]$RpcUrl,
        [string]$Method,
        [string[]]$Params = @()
    )
    $paramJson = if ($Params.Count -gt 0) {
        ($Params | ForEach-Object { "`"$_`"" }) -join ","
    } else { "" }
    $payload = "{`"jsonrpc`":`"2.0`",`"method`":`"$Method`",`"params`":[$paramJson],`"id`":1}"

    try {
        $res = Invoke-RestMethod -Uri $RpcUrl -Method Post -Body $payload -ContentType "application/json" -TimeoutSec 5 -ErrorAction Stop
        if ($res.error) { return $null }
        return $res.result
    }
    catch {
        return $null
    }
}

# ------------------------------------------------------------------------------
# STEP 1: RESET & START PERSISTENT ANVIL NODES
# ------------------------------------------------------------------------------
Write-Host "`n=== [1/4] STARTING LOCAL ANVIL CHAINS (31334 & 31337) ===" -ForegroundColor Cyan
Get-Process -Name "anvil" -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Seconds 1

Start-Process -FilePath "anvil" -ArgumentList "--chain-id 31334 --port 31334 --state ./anvil_31334_state.json" -WindowStyle Minimized
Start-Process -FilePath "anvil" -ArgumentList "--chain-id 31337 --port 31337 --state ./anvil_31337_state.json" -WindowStyle Minimized
Start-Sleep -Seconds 2

foreach ($cid in $LocalChains.Keys) {
    $blk = Invoke-EthRpc -RpcUrl $LocalChains[$cid] -Method "eth_blockNumber"
    if ($null -ne $blk) {
        Write-Host "  [OK] Chain $cid LIVE at Block #$([Convert]::ToInt64($blk, 16))" -ForegroundColor Green
    } else {
        Write-Host "  [FAIL] Chain $cid failed to start." -ForegroundColor Red
    }
}

# ------------------------------------------------------------------------------
# STEP 2: AUTO-DISCOVER & BROADCAST FOUNDRY SCRIPTS (<path>:<ContractName>)
# ------------------------------------------------------------------------------
Write-Host "`n=== [2/4] DEPLOYING CONTRACTS VIA FORGE SCRIPT ===" -ForegroundColor Cyan
$scriptFiles = Get-ChildItem -Path .\script -Filter "*.s.sol" -Recurse -ErrorAction SilentlyContinue

if (-not $scriptFiles) {
    Write-Host "  [WARN] No *.s.sol files found in .\script\" -ForegroundColor Yellow
} else {
    foreach ($file in $scriptFiles) {
        $relPath = $file.FullName.Replace((Get-Location).Path + "\", "").Replace("\", "/")
        $matches = Select-String -Path $file.FullName -Pattern "contract\s+(\w+)\s+is\s+Script"
        
        foreach ($m in $matches) {
            $contractName = $m.Matches.Groups[1].Value
            $target = "${relPath}:${contractName}"

            foreach ($cid in $LocalChains.Keys) {
                $rpc = $LocalChains[$cid]
                Write-Host "  -> Broadcasting $target to Chain $cid ($rpc)..." -ForegroundColor White
                & forge script $target --rpc-url $rpc --private-key $AnvilKey --broadcast
            }
        }
    }
}

# ------------------------------------------------------------------------------
# STEP 3: VERIFY DEPLOYED BYTECODE FROM MANIFESTS
# ------------------------------------------------------------------------------
Write-Host "`n=== [3/4] VERIFYING CONTRACT BYTECODE ON CHAIN ===" -ForegroundColor Cyan
$manifests = Get-ChildItem -Filter "deployment_*.json"

foreach ($file in $manifests) {
    if ($file.Name -match "(\d+)\.json$") {
        $targetChain = $Matches[1]
        $rpcUrl = $LocalChains[$targetChain]
        $rawJson = Get-Content -Path $file.FullName -Raw
        $addresses = [regex]::Matches($rawJson, "0x[a-fA-F0-9]{40}") | ForEach-Object { $_.Value } | Select-Object -Unique

        Write-Host "`nManifest: $($file.Name) (Chain $targetChain)" -ForegroundColor White
        foreach ($addr in $addresses) {
            $code = Invoke-EthRpc -RpcUrl $rpcUrl -Method "eth_getCode" -Params @($addr, "latest")
            if ($null -eq $code) {
                Write-Host "  -> $addr : RPC ERROR" -ForegroundColor Red
            } elseif ($code -eq "0x" -or $code -eq "0x0") {
                Write-Host "  -> $addr : NO CODE ON CHAIN" -ForegroundColor Yellow
            } else {
                $bytes = ($code.Length - 2) / 2
                Write-Host "  -> $addr : DEPLOYED ($bytes bytes)" -ForegroundColor Green
            }
        }
    }
}

# ------------------------------------------------------------------------------
# STEP 4: REMOTE NODE & ETHERSCAN V2 API CHECK
# ------------------------------------------------------------------------------
Write-Host "`n=== [4/4] EXTERNAL ENDPOINT CHECKS ===" -ForegroundColor Cyan
$remoteBlk = Invoke-EthRpc -RpcUrl $RemoteNodeUrl -Method "eth_blockNumber"
if ($null -ne $remoteBlk) {
    Write-Host "  [OK] Remote Node ($RemoteNodeUrl) -> LIVE | Block #$([Convert]::ToInt64($remoteBlk, 16))" -ForegroundColor Green
} else {
    Write-Host "  [FAIL] Remote Node ($RemoteNodeUrl) -> UNREACHABLE (Verify port/firewall)" -ForegroundColor Red
}

if ([string]::IsNullOrWhiteSpace($EtherscanApiKey)) {
    Write-Host "  [SKIP] Etherscan V2 API -> Set `$env:ETHERSCAN_API_KEY first to test." -ForegroundColor Yellow
} else {
    $esUrl = "https://etherscan.io"
    try {
        $esRes = Invoke-RestMethod -Uri $esUrl -Method Get -TimeoutSec 10 -ErrorAction Stop
        if ($esRes.result -and $esRes.result -match "^0x") {
            Write-Host "  [OK] Etherscan V2 API -> REACHABLE | Mainnet Block #$([Convert]::ToInt64($esRes.result, 16))" -ForegroundColor Green
        } else {
            Write-Host "  [WARN] Etherscan V2 API -> $($esRes.result)" -ForegroundColor Yellow
        }
    }
    catch {
        Write-Host "  [FAIL] Etherscan V2 API -> $($_.Exception.Message)" -ForegroundColor Red
    }
}
Write-Host ""
