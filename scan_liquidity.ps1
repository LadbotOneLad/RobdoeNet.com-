# ==============================================================================
# ECOSYSTEM LIQUIDITY, RESERVES & TOKEN SUPPLY SCANNER (PowerShell 5.1)
# ==============================================================================
$Chains = @{
    "31334" = "http://127.0.0.1:31334"
    "31337" = "http://127.0.0.1:31337"
}

function Invoke-EthCall {
    param([string]$RpcUrl, [string]$To, [string]$Data)
    $payload = "{`"jsonrpc`":`"2.0`",`"method`":`"eth_call`",`"params`":[{`"to`":`"$To`",`"data`":`"$Data`"},`"latest`"],`"id`":1}"
    try {
        $res = Invoke-RestMethod -Uri $RpcUrl -Method Post -Body $payload -ContentType "application/json" -TimeoutSec 5 -ErrorAction Stop
        if ($res.error -or $res.result -eq "0x") { return $null }
        return $res.result
    } catch { return $null }
}

function Invoke-EthBalance {
    param([string]$RpcUrl, [string]$Addr)
    $payload = "{`"jsonrpc`":`"2.0`",`"method`":`"eth_getBalance`",`"params`":[`"$Addr`",`"latest`"],`"id`":1}"
    try {
        $res = Invoke-RestMethod -Uri $RpcUrl -Method Post -Body $payload -ContentType "application/json" -TimeoutSec 5 -ErrorAction Stop
        if ($res.result) {
            $wei = [System.Numerics.BigInteger]::Parse("0" + $res.result.Substring(2), [System.Globalization.NumberStyles]::AllowHexSpecifier)
            return ([double]$wei / 1e18)
        }
    } catch {}
    return 0
}

function Decode-AbiString {
    param([string]$Hex)
    if (-not $Hex -or $Hex.Length -lt 130) { return $null }
    try {
        # Standard dynamic string ABI encoding: offset (64 chars) + length (64 chars) + UTF8 bytes
        $lenHex = $Hex.Substring(66, 64)
        $strLen = [Convert]::ToInt32($lenHex, 16)
        if ($strLen -le 0 -or $strLen -gt 128) { return $null }
        $dataHex = $Hex.Substring(130, $strLen * 2)
        $bytes = for ($i = 0; $i -lt $dataHex.Length; $i += 2) {
            [Convert]::ToByte($dataHex.Substring($i, 2), 16)
        }
        return [System.Text.Encoding]::UTF8.GetString($bytes).Trim("`0")
    } catch { return $null }
}

function Decode-Uint256 {
    param([string]$Hex)
    if (-not $Hex -or $Hex.Length -lt 66) { return $null }
    try {
        return [System.Numerics.BigInteger]::Parse("0" + $Hex.Substring(2, 64), [System.Globalization.NumberStyles]::AllowHexSpecifier)
    } catch { return $null }
}

# Function Selectors
$SEL_NAME         = "0x06fdde03" # name()
$SEL_SYMBOL       = "0x95d89b41" # symbol()
$SEL_TOTAL_SUPPLY = "0x18160ddd" # totalSupply()
$SEL_GET_RESERVES = "0x0902f1ac" # getReserves() -> (uint112, uint112, uint32)
$SEL_TOKEN0       = "0x0dfe1681" # token0()
$SEL_TOKEN1       = "0xd21220a7" # token1()

foreach ($cid in $Chains.Keys) {
    $rpc = $Chains[$cid]
    Write-Host "`n==================================================================" -ForegroundColor Cyan
    Write-Host " CHAIN $cid ($rpc) - FULL LIQUIDITY & CONTRACT SCAN" -ForegroundColor Cyan
    Write-Host "==================================================================" -ForegroundColor Cyan

    $manifests = Get-ChildItem -Filter "deployment_*$cid*.json"
    $addrs = @()
    foreach ($file in $manifests) {
        $raw = Get-Content $file.FullName -Raw
        $addrs += [regex]::Matches($raw, "0x[a-fA-F0-9]{40}") | ForEach-Object { $_.Value }
    }
    $uniqueAddrs = $addrs | Select-Object -Unique

    foreach ($addr in $uniqueAddrs) {
        $nativeBal = Invoke-EthBalance -RpcUrl $rpc -Addr $addr
        $nameHex   = Invoke-EthCall -RpcUrl $rpc -To $addr -Data $SEL_NAME
        $symHex    = Invoke-EthCall -RpcUrl $rpc -To $addr -Data $SEL_SYMBOL
        $supHex    = Invoke-EthCall -RpcUrl $rpc -To $addr -Data $SEL_TOTAL_SUPPLY
        $resHex    = Invoke-EthCall -RpcUrl $rpc -To $addr -Data $SEL_GET_RESERVES

        $name   = Decode-AbiString -Hex $nameHex
        $symbol = Decode-AbiString -Hex $symHex
        $supply = Decode-Uint256 -Hex $supHex

        Write-Host "`nAddress: $addr" -ForegroundColor White
        Write-Host ("  Native Balance : {0:N4} ETH" -f $nativeBal) -ForegroundColor Gray

        if ($name -or $symbol) {
            Write-Host ("  Asset Metadata : {0} ({1})" -f $name, $symbol) -ForegroundColor Green
        }
        if ($null -ne $supply) {
            Write-Host ("  Total Supply   : {0} (raw units)" -f $supply.ToString()) -ForegroundColor Yellow
        }
        if ($resHex -and $resHex.Length -ge 194) {
            $r0 = [System.Numerics.BigInteger]::Parse("0" + $resHex.Substring(2, 64), [System.Globalization.NumberStyles]::AllowHexSpecifier)
            $r1 = [System.Numerics.BigInteger]::Parse("0" + $resHex.Substring(66, 64), [System.Globalization.NumberStyles]::AllowHexSpecifier)
            $t0Hex = Invoke-EthCall -RpcUrl $rpc -To $addr -Data $SEL_TOKEN0
            $t1Hex = Invoke-EthCall -RpcUrl $rpc -To $addr -Data $SEL_TOKEN1
            $t0 = if ($t0Hex -and $t0Hex.Length -ge 66) { "0x" + $t0Hex.Substring(26, 40) } else { "unknown" }
            $t1 = if ($t1Hex -and $t1Hex.Length -ge 66) { "0x" + $t1Hex.Substring(26, 40) } else { "unknown" }

            Write-Host "  [DEX LIQUIDITY POOL DETECTED]" -ForegroundColor Magenta
            Write-Host "    Token0 ($t0) Reserve : $r0" -ForegroundColor Magenta
            Write-Host "    Token1 ($t1) Reserve : $r1" -ForegroundColor Magenta
        }
    }
}
Write-Host ""
