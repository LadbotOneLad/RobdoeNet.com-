Add-Type -AssemblyName System.Numerics
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Script:RpcPools = @{
    "Ethereum" = @("https://publicnode.com", "https://drpc.org")
    "BSC"      = @("https://publicnode.com", "https://binance.org", "https://drpc.org")
    "Base"     = @("https://publicnode.com", "https://base.org", "https://drpc.org")
    "Arbitrum" = @("https://publicnode.com", "https://arbitrum.io", "https://drpc.org")
    "Polygon"  = @("https://publicnode.com", "https://polygon-rpc.com", "https://drpc.org")
    "Solana"   = @("https://publicnode.com", "https://solana.com")
}

function Invoke-ChainRpc {
    param(
        [string[]]$Endpoints,
        [string]$JsonBody,
        [int]$DelayMs = 250
    )
    $headers = @{ "User-Agent" = "PS51-ChainScanner/1.0" }
    Start-Sleep -Milliseconds $DelayMs

    foreach ($url in $Endpoints) {
        try {
            $resp = Invoke-RestMethod -Uri $url -Method Post -Body $JsonBody -ContentType "application/json" -Headers $headers -TimeoutSec 8
            if ($null -ne $resp.result -or $null -ne $resp.error) {
                return $resp
            }
        } catch {
            Write-Verbose "Node failed ($url): $($_.Exception.Message)"
        }
    }
    return $null
}

function ConvertFrom-HexUnits {
    param(
        [string]$HexString,
        [int]$Decimals = 18
    )
    if ([string]::IsNullOrWhiteSpace($HexString) -or $HexString -eq "0x") { return 0d }
    $cleanHex = $HexString -replace '^0x', ''
    $bigInt   = [System.Numerics.BigInteger]::Parse("0" + $cleanHex, [System.Globalization.NumberStyles]::HexNumber)
    $divisor  = [Math]::Pow(10, $Decimals)
    return [decimal]([double]$bigInt / $divisor)
}

function Scan-Address {
    param(
        [Parameter(Mandatory=$true, ValueFromPipeline=$true)]
        [string]$Address
    )
    process {
        $clean = $Address.Trim()

        if ($clean -cmatch '^0x[0-9a-fA-F]{40}$') {
            $balBody  = @{ jsonrpc="2.0"; method="eth_getBalance"; params=@($clean, "latest"); id=1 } | ConvertTo-Json -Compress
            $codeBody = @{ jsonrpc="2.0"; method="eth_getCode";    params=@($clean, "latest"); id=2 } | ConvertTo-Json -Compress
            $txBody   = @{ jsonrpc="2.0"; method="eth_getTransactionCount"; params=@($clean, "latest"); id=3 } | ConvertTo-Json -Compress

            $evmChains = @(
                @{ Name="Ethereum"; Symbol="ETH" },
                @{ Name="BSC";      Symbol="BNB" },
                @{ Name="Base";     Symbol="ETH" },
                @{ Name="Arbitrum"; Symbol="ETH" },
                @{ Name="Polygon";  Symbol="POL" }
            )

            foreach ($chain in $evmChains) {
                $pool     = $Script:RpcPools[$chain.Name]
                $balResp  = Invoke-ChainRpc -Endpoints $pool -JsonBody $balBody
                $codeResp = Invoke-ChainRpc -Endpoints $pool -JsonBody $codeBody
                $txResp   = Invoke-ChainRpc -Endpoints $pool -JsonBody $txBody

                if ($balResp -and $balResp.result) {
                    $bal   = ConvertFrom-HexUnits -HexString $balResp.result -Decimals 18
                    $txCnt = [Convert]::ToInt64(($txResp.result -replace '^0x',''), 16)
                    $isContract = ($codeResp.result -and $codeResp.result -ne "0x")

                    [PSCustomObject]@{
                        Address = $clean
                        Network = $chain.Name
                        Type    = if ($isContract) { "Smart Contract" } else { "Wallet (EOA)" }
                        Balance = "{0:N6} {1}" -f $bal, $chain.Symbol
                        TxNonce = $txCnt
                        Active  = ($bal -gt 0 -or $txCnt -gt 0 -or $isContract)
                    }
                }
            }
        }
        elseif ($clean -cmatch '^[1-9A-HJ-NP-Za-km-z]{32,44}$') {
            $pool     = $Script:RpcPools["Solana"]
            $balBody  = @{ jsonrpc="2.0"; id=1; method="getBalance";     params=@($clean) } | ConvertTo-Json -Compress
            $infoBody = @{ jsonrpc="2.0"; id=2; method="getAccountInfo"; params=@($clean, @{ encoding="base64" }) } | ConvertTo-Json -Depth 4 -Compress

            $balResp  = Invoke-ChainRpc -Endpoints $pool -JsonBody $balBody
            $infoResp = Invoke-ChainRpc -Endpoints $pool -JsonBody $infoBody

            if ($balResp -and $null -ne $balResp.result) {
                $sol  = [decimal]($balResp.result.value / 1e9)
                $info = $infoResp.result.value
                $type = if ($info.executable) { "Program" } elseif ($info) { "Wallet / SPL Mint" } else { "Empty Account" }

                [PSCustomObject]@{
                    Address = $clean
                    Network = "Solana"
                    Type    = $type
                    Balance = "{0:N6} SOL" -f $sol
                    TxNonce = "N/A"
                    Active  = ($sol -gt 0 -or $null -ne $info)
                }
            }
        }
        else {
            Write-Warning "Invalid address format: $clean"
        }
    }
}

function Get-EvmTokenBalance {
    param(
        [Parameter(Mandatory=$true)][string]$WalletAddress,
        [Parameter(Mandatory=$true)][string]$TokenContract,
        [ValidateSet("Ethereum","BSC","Base","Arbitrum","Polygon")][string]$Network = "BSC",
        [int]$Decimals = 18
    )
    $paddedWallet = ($WalletAddress -replace '^0x', '').ToLower().PadLeft(64, '0')
    $callData     = "0x70a08231" + $paddedWallet

    $body = @{
        jsonrpc = "2.0"
        method  = "eth_call"
        params  = @(@{ to = $TokenContract; data = $callData }, "latest")
        id      = 1
    } | ConvertTo-Json -Depth 4 -Compress

    $resp = Invoke-ChainRpc -Endpoints $Script:RpcPools[$Network] -JsonBody $body
    if ($resp -and $resp.result) {
        $tokens = ConvertFrom-HexUnits -HexString $resp.result -Decimals $Decimals
        return [PSCustomObject]@{
            Wallet   = $WalletAddress
            Contract = $TokenContract
            Network  = $Network
            Balance  = $tokens
        }
    }
}

function Get-TokenValue {
    param(
        [string]$CoinGeckoId = "solana",
        [decimal]$Amount = 1
    )
    $headers = @{ "User-Agent" = "PS51-ChainScanner/1.0" }
    $uri = "https://coingecko.com"
    
    $data = Invoke-RestMethod -Uri $uri -Headers $headers -TimeoutSec 8
    $usdRate = [decimal]$data.$CoinGeckoId.usd
    $audRate = [decimal]$data.$CoinGeckoId.aud

    [PSCustomObject]@{
        Asset     = $CoinGeckoId
        Quantity  = $Amount
        Price_USD = "`$$usdRate"
        Price_AUD = "A`$$audRate"
        Total_USD = "`${0:N2}" -f ($Amount * $usdRate)
        Total_AUD = "A`${0:N2}" -f ($Amount * $audRate)
    }
}
