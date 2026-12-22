$ErrorActionPreference = 'Stop'
$moduleDir = 'C:\RobclawD\RobclawD.CryptoToolkit'
$psm1Path  = 'C:\RobclawD\RobclawD.CryptoToolkit\RobclawD.CryptoToolkit.psm1'
$psd1Path  = 'C:\RobclawD\RobclawD.CryptoToolkit\RobclawD.CryptoToolkit.psd1'
if (-not (Test-Path $moduleDir)) { New-Item -Path $moduleDir -ItemType Directory -Force | Out-Null }
$code = @'
#Requires -Version 5.1
Set-StrictMode -Version Latest

Add-Type -AssemblyName System.Numerics
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Script:DefaultLogPath = 'C:\RobclawD\AuditLog.csv'

$Script:RpcPools = @{
    'Ethereum' = @(('https://' + 'publicnode.com'), ('https://' + 'eth.drpc.org'))
    'BSC'      = @(('https://' + 'publicnode.com'), ('https://' + 'bsc-dataseed.bnbchain.org'), ('https://' + 'bsc.drpc.org'))
    'Base'     = @(('https://' + 'publicnode.com'), ('https://' + 'mainnet.base.org'), ('https://' + 'base.drpc.org'))
    'Arbitrum' = @(('https://' + 'publicnode.com'), ('https://' + 'arb1.arbitrum.io/rpc'), ('https://' + 'arbitrum.drpc.org'))
    'Polygon'  = @(('https://' + 'publicnode.com'), ('https://' + 'polygon-rpc.com'), ('https://' + 'polygon.drpc.org'))
    'Solana'   = @(('https://' + 'publicnode.com'), ('https://' + 'solana.com'))
}

function Invoke-ChainRpc {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Endpoints,
        [Parameter(Mandatory)][string]$JsonBody,
        [int]$BaseDelayMs = 300
    )

    $headers = @{ 'User-Agent' = 'RobclawD-CryptoToolkit/1.0 (PowerShell 5.1)' }

    foreach ($url in $Endpoints) {
        Start-Sleep -Milliseconds $BaseDelayMs
        try {
            $response = Invoke-RestMethod -Uri $url -Method Post -Body $JsonBody -ContentType 'application/json' -Headers $headers -TimeoutSec 10
            if ($null -ne $response.result -or $null -ne $response.error) {
                return $response
            }
        }
        catch {
            Write-Verbose "Endpoint [$url] failed: $($_.Exception.Message)"
        }
    }

    Write-Warning "All configured RPC endpoints failed or rate-limited for payload: $JsonBody"
    return $null
}

function ConvertFrom-HexUnits {
    [CmdletBinding()]
    [OutputType([decimal])]
    param(
        [AllowEmptyString()][string]$HexString,
        [ValidateRange(0, 36)][int]$Decimals = 18
    )

    if ([string]::IsNullOrWhiteSpace($HexString) -or $HexString -eq '0x') {
        return 0d
    }

    $cleanHex = $HexString -replace '^0x', ''
    $bigInt   = [System.Numerics.BigInteger]::Parse('0' + $cleanHex, [System.Globalization.NumberStyles]::HexNumber)
    $divisor  = [System.Numerics.BigInteger]::Pow(10, $Decimals)

    $remainder = [System.Numerics.BigInteger]::Zero
    $whole     = [System.Numerics.BigInteger]::DivRem($bigInt, $divisor, [ref]$remainder)
    $fraction  = [double]$remainder / [double]$divisor

    return ([decimal]$whole + [decimal]$fraction)
}

function Invoke-AddressScan {
    <#
    .SYNOPSIS
        Validates and scans EVM and Solana addresses across major networks.
    .DESCRIPTION
        Queries native balances, transaction nonces, and contract bytecode across Ethereum,
        BNB Smart Chain, Base, Arbitrum, Polygon, and Solana Mainnet.
    .EXAMPLE
        '0x7d73496d792fa2c8144788e88217fa4e9a7e18ea' | Invoke-AddressScan
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [ValidateNotNullOrEmpty()]
        [string]$Address,

        [ValidateSet('All', 'Ethereum', 'BSC', 'Base', 'Arbitrum', 'Polygon', 'Solana')]
        [string[]]$Networks = @('All'),

        [switch]$ExportCsv,
        [string]$CsvPath = $Script:DefaultLogPath
    )

    begin {
        $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        $evmConfigs = @(
            @{ Name = 'Ethereum'; Symbol = 'ETH' },
            @{ Name = 'BSC';      Symbol = 'BNB' },
            @{ Name = 'Base';     Symbol = 'ETH' },
            @{ Name = 'Arbitrum'; Symbol = 'ETH' },
            @{ Name = 'Polygon';  Symbol = 'POL' }
        )
    }

    process {
        $clean = $Address.Trim()
        if (-not $seen.Add($clean)) {
            Write-Verbose "Skipping duplicate address: $clean"
            return
        }

        $timestamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        $records   = New-Object System.Collections.Generic.List[PSObject]

        if ($clean -cmatch '^0x[0-9a-fA-F]{40}$') {
            $targetChains = if ($Networks -contains 'All') {
                $evmConfigs
            } else {
                $evmConfigs | Where-Object { $Networks -contains $_.Name }
            }

            $balBody  = @{ jsonrpc = '2.0'; method = 'eth_getBalance';          params = @($clean, 'latest'); id = 1 } | ConvertTo-Json -Compress
            $codeBody = @{ jsonrpc = '2.0'; method = 'eth_getCode';             params = @($clean, 'latest'); id = 2 } | ConvertTo-Json -Compress
            $txBody   = @{ jsonrpc = '2.0'; method = 'eth_getTransactionCount'; params = @($clean, 'latest'); id = 3 } | ConvertTo-Json -Compress

            foreach ($chain in $targetChains) {
                $pool     = $Script:RpcPools[$chain.Name]
                $balResp  = Invoke-ChainRpc -Endpoints $pool -JsonBody $balBody
                $codeResp = Invoke-ChainRpc -Endpoints $pool -JsonBody $codeBody
                $txResp   = Invoke-ChainRpc -Endpoints $pool -JsonBody $txBody

                if ($null -ne $balResp -and -not [string]::IsNullOrEmpty($balResp.result)) {
                    $bal        = ConvertFrom-HexUnits -HexString $balResp.result -Decimals 18
                    $txNonce    = if ($txResp -and $txResp.result) { [Convert]::ToInt64(($txResp.result -replace '^0x', ''), 16) } else { 0 }
                    $isContract = ($null -ne $codeResp -and $codeResp.result -and $codeResp.result -ne '0x')

                    $obj = [PSCustomObject]@{
                        Timestamp = $timestamp
                        Address   = $clean
                        Network   = $chain.Name
                        Type      = if ($isContract) { 'Smart Contract' } else { 'EOA Wallet' }
                        Balance   = [Math]::Round($bal, 8)
                        Symbol    = $chain.Symbol
                        TxNonce   = $txNonce
                        IsActive  = ($bal -gt 0 -or $txNonce -gt 0 -or $isContract)
                    }
                    $records.Add($obj)
                }
            }
        }
        elseif ($clean -cmatch '^[1-9A-HJ-NP-Za-km-z]{32,44}$') {
            if ($Networks -contains 'All' -or $Networks -contains 'Solana') {
                $pool     = $Script:RpcPools['Solana']
                $balBody  = @{ jsonrpc = '2.0'; id = 1; method = 'getBalance';     params = @($clean) } | ConvertTo-Json -Compress
                $infoBody = @{ jsonrpc = '2.0'; id = 2; method = 'getAccountInfo'; params = @($clean, @{ encoding = 'base64' }) } | ConvertTo-Json -Depth 4 -Compress

                $balResp  = Invoke-ChainRpc -Endpoints $pool -JsonBody $balBody
                $infoResp = Invoke-ChainRpc -Endpoints $pool -JsonBody $infoBody

                if ($null -ne $balResp -and $null -ne $balResp.result) {
                    $sol  = [decimal]($balResp.result.value / 1e9)
                    $info = if ($infoResp -and $infoResp.result) { $infoResp.result.value } else { $null }
                    $type = if ($info -and $info.executable) { 'Program' } elseif ($info) { 'Wallet / SPL Mint' } else { 'Unfunded Account' }

                    $obj = [PSCustomObject]@{
                        Timestamp = $timestamp
                        Address   = $clean
                        Network   = 'Solana'
                        Type      = $type
                        Balance   = [Math]::Round($sol, 8)
                        Symbol    = 'SOL'
                        TxNonce   = $null
                        IsActive  = ($sol -gt 0 -or $null -ne $info)
                    }
                    $records.Add($obj)
                }
            }
        }
        else {
            Write-Error "Invalid address syntax: '$clean'"
            return
        }

        if ($ExportCsv -and $records.Count -gt 0) {
            $records | Export-Csv -Path $CsvPath -NoTypeInformation -Append -Encoding UTF8
        }

        $records
    }
}

function Get-EvmTokenBalance {
    <#
    .SYNOPSIS
        Queries an ERC-20 or BEP-20 contract for a wallet's exact token balance.
    .EXAMPLE
        Get-EvmTokenBalance -WalletAddress '0x7d73496d792fa2c8144788e88217fa4e9a7e18ea' -TokenContract '0x55d398326f99059fF775485246999027B3197955' -Network BSC -Decimals 18
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^0x[0-9a-fA-F]{40}$')]
        [string]$WalletAddress,

        [Parameter(Mandatory)]
        [ValidatePattern('^0x[0-9a-fA-F]{40}$')]
        [string]$TokenContract,

        [ValidateSet('Ethereum', 'BSC', 'Base', 'Arbitrum', 'Polygon')]
        [string]$Network = 'BSC',

        [ValidateRange(0, 36)]
        [int]$Decimals = 18
    )

    $paddedWallet = ($WalletAddress -replace '^0x', '').ToLower().PadLeft(64, '0')
    $callData     = '0x70a08231' + $paddedWallet

    $body = @{
        jsonrpc = '2.0'
        method  = 'eth_call'
        params  = @(@{ to = $TokenContract; data = $callData }, 'latest')
        id      = 1
    } | ConvertTo-Json -Depth 4 -Compress

    $resp = Invoke-ChainRpc -Endpoints $Script:RpcPools[$Network] -JsonBody $body
    if ($null -ne $resp -and -not [string]::IsNullOrEmpty($resp.result)) {
        $balance = ConvertFrom-HexUnits -HexString $resp.result -Decimals $Decimals
        [PSCustomObject]@{
            Timestamp     = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            Network       = $Network
            WalletAddress = $WalletAddress
            TokenContract = $TokenContract
            Balance       = $balance
        }
    }
}

function Get-AssetValuation {
    <#
    .SYNOPSIS
        Retrieves live USD and AUD spot prices and computes total holdings value.
    .EXAMPLE
        Get-AssetValuation -CoinGeckoId 'solana' -Quantity 25
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$CoinGeckoId,

        [ValidateScript({ $_ -ge 0 })]
        [decimal]$Quantity = 1
    )

    $id      = $CoinGeckoId.Trim().ToLower()
    $headers = @{ 'User-Agent' = 'RobclawD-CryptoToolkit/1.0 (PowerShell 5.1)' }
    $uri     = ('https://' + 'coingecko.com' + $id + '&vs_currencies=usd,aud')

    $response = Invoke-RestMethod -Uri $uri -Headers $headers -TimeoutSec 10
    if ($null -eq $response.$id) {
        Write-Error "Asset ID '$id' not found on CoinGecko."
        return
    }

    $usdPrice = [decimal]$response.$id.usd
    $audPrice = [decimal]$response.$id.aud

    [PSCustomObject]@{
        Timestamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        Asset     = $id
        Quantity  = $Quantity
        Spot_USD  = $usdPrice
        Spot_AUD  = $audPrice
        Value_USD = [Math]::Round(($Quantity * $usdPrice), 2)
        Value_AUD = [Math]::Round(($Quantity * $audPrice), 2)
    }
}

Export-ModuleMember -Function @(
    'Invoke-AddressScan',
    'Get-EvmTokenBalance',
    'Get-AssetValuation',
    'ConvertFrom-HexUnits'
)
'@
Set-Content -Path $psm1Path -Value $code -Encoding UTF8
New-ModuleManifest -Path $psd1Path -RootModule 'RobclawD.CryptoToolkit.psm1' -ModuleVersion '1.0.1' -Author 'RobclawD' -PowerShellVersion '5.1' -FunctionsToExport @('Invoke-AddressScan','Get-EvmTokenBalance','Get-AssetValuation','ConvertFrom-HexUnits')
Import-Module $psd1Path -Force
Write-Host '[OK] RobclawD.CryptoToolkit v1.0.1 rebuilt and loaded.' -ForegroundColor Green
