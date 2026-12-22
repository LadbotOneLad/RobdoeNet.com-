$RPC          = "http://127.0.0.1:8545"
$ERC20        = "0xB7f8BC63BbcaD18155201308C8f3540b07f84F5e"
$ERC721       = "0x4ed7c70F96B99c776995fB64377f0d4aB3B0e1C1"
$ERC721_Alt   = "0x68cAd734a0ff70C35bEB2B6D76aB329B82BE8A30"
$ERC1155      = "0x9A676e781A523b5d0C0e43731313A708CB607508"
$DefaultOwner = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018"

function Invoke-Chain {
    param([string]$method, [array]$params = @(), [string]$RpcUrl = $RPC)
    $r = $null
    $body = @{ jsonrpc = "2.0"; method = $method; params = $params; id = 1 } | ConvertTo-Json -Depth 10 -Compress
    try {
        $r = Invoke-RestMethod -Uri $RpcUrl -Method Post -ContentType "application/json" -Body $body -TimeoutSec 6
    } catch { return $null }
    if ((Test-Path Variable:r) -and $null -ne $r -and $r.PSObject.Properties['result']) { return $r.result }
    return $null
}

function ConvertFrom-HexUint256([string]$Hex) {
    if (-not $Hex -or $Hex -eq "0x") { return [System.Numerics.BigInteger]::Zero }
    $clean = $Hex.Replace("0x", "").PadLeft(64, '0')
    return [System.Numerics.BigInteger]::Parse("0" + $clean, [System.Globalization.NumberStyles]::HexNumber)
}

function ConvertFrom-HexAddress([string]$Hex) {
    if (-not $Hex -or $Hex.Length -lt 42) { return $null }
    return "0x" + $Hex.Substring($Hex.Length - 40)
}

function Get-ERC20Balance {
    param([string]$address = $DefaultOwner, [string]$Contract = $ERC20)
    $addrPad = $address.ToLower().Replace("0x", "").PadLeft(64, '0')
    $rawHex  = Invoke-Chain "eth_call" @(@{ to = $Contract; data = "0x70a08231$addrPad" }, "latest")
    return [PSCustomObject]@{ Contract = $Contract; Wallet = $address; BalanceWei = (ConvertFrom-HexUint256 $rawHex).ToString() }
}

function Get-ERC721Owner {
    param([int64]$tokenId = 1, [string]$Contract = $ERC721)
    $hex    = "{0:x64}" -f $tokenId
    $rawHex = Invoke-Chain "eth_call" @(@{ to = $Contract; data = "0x6352211e$hex" }, "latest")
    return [PSCustomObject]@{ Contract = $Contract; TokenId = $tokenId; Owner = (ConvertFrom-HexAddress $rawHex) }
}

function Get-ERC1155BatchBalance {
    param([string[]]$owners, [int64[]]$ids, [string]$Contract = $ERC1155)
    $count      = $owners.Count
    $offsetA    = "{0:x64}" -f 64
    $offsetB    = "{0:x64}" -f (64 + 32 + ($count * 32))
    $lenHex     = "{0:x64}" -f $count
    $ownersBody = ($owners | ForEach-Object { $_.ToLower().Replace("0x", "").PadLeft(64, '0') }) -join ""
    $idsBody    = ($ids    | ForEach-Object { "{0:x64}" -f $_ }) -join ""
    $rawHex     = Invoke-Chain "eth_call" @(@{ to = $Contract; data = "0x4e1273f4$offsetA$offsetB$lenHex$ownersBody$lenHex$idsBody" }, "latest")
    $results    = @()
    if ($rawHex -and $rawHex.Length -ge (2 + 128 + ($count * 64))) {
        $clean = $rawHex.Replace("0x", "")
        for ($i = 0; $i -lt $count; $i++) {
            $wordHex  = $clean.Substring(128 + ($i * 64), 64)
            $results += [PSCustomObject]@{ Owner = $owners[$i]; TokenId = $ids[$i]; Balance = (ConvertFrom-HexUint256 $wordHex).ToString() }
        }
    }
    return $results
}
