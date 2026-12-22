[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Get-EvmNativeBalance {
    param(
        [string]$Address,
        [string]$RpcUrl = "https://base.org"
    )
    try {
        $payload = @{
            jsonrpc = "2.0"
            method  = "eth_getBalance"
            params  = @($Address, "latest")
            id      = 1
        } | ConvertTo-Json -Compress

        $res = Invoke-RestMethod -Uri $RpcUrl -Method Post -Body $payload -ContentType "application/json" -TimeoutSec 4
        if ($res.result) {
            $hex = $res.result -replace '^0x', ''
            if ([string]::IsNullOrEmpty($hex)) { return "0.0000" }
            $wei = [System.Numerics.BigInteger]::Parse("0" + $hex, [System.Globalization.NumberStyles]::HexNumber)
            $eth = [double]$wei / 1e18
            return ("{0:N5}" -f $eth)
        }
    } catch {}
    return "SYNC_WAIT"
}

function Get-AllTrackedWallets {
    $wallets = @(
        [ordered]@{ tag = "W1"; label = "Self-Custody"; addr = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018" }
        [ordered]@{ tag = "W2"; label = "Self-Custody"; addr = "0xabf4e0A237E4632b1740fdBe118162aA33b4F5aD" }
        [ordered]@{ tag = "W3"; label = "Custody Lite"; addr = "0x1AE2AF702063d304F8EBAC2153c91D79c62E381c" }
    )
    $results = @()
    foreach ($w in $wallets) {
        $baseBal = Get-EvmNativeBalance -Address $w.addr -RpcUrl "https://base.org"
        $ethBal  = Get-EvmNativeBalance -Address $w.addr -RpcUrl "https://llamarpc.com"
        $results += [ordered]@{
            tag      = $w.tag
            label    = $w.label
            address  = $w.addr
            base_eth = $baseBal
            eth_main = $ethBal
        }
    }
    $outPath = "C:\RobclawD\ROBDOENET_WALLET_SNAPSHOT.json"
    $results | ConvertTo-Json -Depth 4 | Set-Content -Path $outPath -Encoding UTF8
    return $results
}
