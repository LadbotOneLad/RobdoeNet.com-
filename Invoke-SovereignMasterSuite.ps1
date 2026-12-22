#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Numerics
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12

function Get-Sha256Hex {
    param([string]$InputText)
    $Sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $Bytes = [System.Text.Encoding]::UTF8.GetBytes($InputText)
        $Hash  = $Sha.ComputeHash($Bytes)
        return ([System.BitConverter]::ToString($Hash) -replace '-', '').ToLowerInvariant()
    }
    finally {
        $Sha.Dispose()
    }
}

function Invoke-MerkleFold {
    param([string[]]$LeafHashes)
    if (-not $LeafHashes -or $LeafHashes.Count -eq 0) {
        return ("0" * 64)
    }
    $Level = [System.Collections.Generic.List[string]]::new($LeafHashes)
    while ($Level.Count -gt 1) {
        if ($Level.Count % 2 -ne 0) {
            $Level.Add($Level[$Level.Count - 1])
        }
        $Next = [System.Collections.Generic.List[string]]::new()
        for ($i = 0; $i -lt $Level.Count; $i += 2) {
            $Next.Add((Get-Sha256Hex -InputText ($Level[$i] + $Level[$i + 1])))
        }
        $Level = $Next
    }
    return $Level[0]
}

function Invoke-SafeEvmRpc {
    param(
        [string]$Method,
        [object[]]$Params = @(),
        [string]$RpcUrl = "http://127.0.0.1:8546"
    )
    $Body = @{ jsonrpc = "2.0"; method = $Method; params = $Params; id = 1 } | ConvertTo-Json -Depth 6 -Compress
    $Resp = Invoke-RestMethod -Uri $RpcUrl -Method Post -ContentType "application/json" -Body $Body -TimeoutSec 6

    if ($null -ne $Resp -and $Resp.PSObject.Properties['error'] -and $null -ne $Resp.error) {
        throw "RPC Error ($($Resp.error.code)): $($Resp.error.message)"
    }
    if ($null -eq $Resp -or -not $Resp.PSObject.Properties['result']) {
        throw "Malformed RPC response from $RpcUrl"
    }
    return $Resp.result
}

function Get-KrakenAudOracle {
    $Ub = [System.UriBuilder]::new("https", (@("api", "kraken", "com") -join "."), 443, "0/public/Ticker")
    $Ub.Query = "pair=ETHAUD,ETHUSD,POLUSD,XBTAUD,XBTUSD"
    $Resp = Invoke-RestMethod -Uri $Ub.Uri -Method Get -TimeoutSec 10

    if ($null -ne $Resp -and $Resp.PSObject.Properties['error'] -and $Resp.error.Count -gt 0) {
        throw "Kraken API Error: $($Resp.error -join '; ')"
    }
    if ($null -eq $Resp -or -not $Resp.PSObject.Properties['result']) {
        throw "Kraken Ticker missing 'result' object."
    }

    $R = $Resp.result
    $EthAudKey = if ($R.PSObject.Properties['ETHAUD']) { 'ETHAUD' } elseif ($R.PSObject.Properties['XETHZAUD']) { 'XETHZAUD' } else { throw "ETHAUD missing" }
    $EthUsdKey = if ($R.PSObject.Properties['XETHZUSD']) { 'XETHZUSD' } elseif ($R.PSObject.Properties['ETHUSD']) { 'ETHUSD' } else { throw "ETHUSD missing" }
    $PolUsdKey = if ($R.PSObject.Properties['POLUSD']) { 'POLUSD' } elseif ($R.PSObject.Properties['POLZUSD']) { 'POLZUSD' } else { throw "POLUSD missing" }
    $BtcAudKey = if ($R.PSObject.Properties['XBTAUD']) { 'XBTAUD' } elseif ($R.PSObject.Properties['XXBTZAUD']) { 'XXBTZAUD' } else { $null }
    $BtcUsdKey = if ($R.PSObject.Properties['XXBTZUSD']) { 'XXBTZUSD' } elseif ($R.PSObject.Properties['XBTUSD']) { 'XBTUSD' } else { $null }

    [decimal]$EthAud   = [decimal]$R.$EthAudKey.c[0]
    [decimal]$EthUsd   = [decimal]$R.$EthUsdKey.c[0]
    [decimal]$PolUsd   = [decimal]$R.$PolUsdKey.c[0]
    [decimal]$UsdToAud = [Math]::Round(($EthAud / $EthUsd), 6)
    [decimal]$PolAud   = [Math]::Round(($PolUsd * $UsdToAud), 4)
    [decimal]$BtcAud   = if ($null -ne $BtcAudKey) { [decimal]$R.$BtcAudKey.c[0] } else { 0.0 }
    [decimal]$BtcUsd   = if ($null -ne $BtcUsdKey) { [decimal]$R.$BtcUsdKey.c[0] } else { 0.0 }

    return [ordered]@{
        status        = "online"
        source        = "Kraken_Public_Ticker_Live"
        eth_aud       = $EthAud
        eth_usd       = $EthUsd
        pol_aud       = $PolAud
        pol_usd       = $PolUsd
        btc_aud       = $BtcAud
        btc_usd       = $BtcUsd
        usd_to_aud_fx = $UsdToAud
    }
}

function Get-HyperliquidLiveState {
    param(
        [string]$Wallet,
        [decimal]$UsdToAud
    )
    $Sub     = @('a','p','i') -join ''
    $Dom     = @('h','y','p','e','r','l','i','q','u','i','d','.','x','y','z') -join ''
    $InfoUrl = "https://$Sub.$Dom/info"
    $Headers = @{ "User-Agent" = "RobclawD-SovereignOracle/5.1"; "Accept" = "application/json" }

    $PerpBody = @{ type = "clearinghouseState"; user = $Wallet } | ConvertTo-Json -Compress
    $SpotBody = @{ type = "spotClearinghouseState"; user = $Wallet } | ConvertTo-Json -Compress
    $MidsBody = @{ type = "allMids" } | ConvertTo-Json -Compress

    $PerpState = Invoke-RestMethod -Uri $InfoUrl -Method Post -Body $PerpBody -ContentType "application/json" -Headers $Headers -TimeoutSec 10
    $SpotState = Invoke-RestMethod -Uri $InfoUrl -Method Post -Body $SpotBody -ContentType "application/json" -Headers $Headers -TimeoutSec 10
    $AllMids   = Invoke-RestMethod -Uri $InfoUrl -Method Post -Body $MidsBody -ContentType "application/json" -Headers $Headers -TimeoutSec 10

    [decimal]$PerpEquityUsd   = 0.0
    [decimal]$WithdrawableUsd = 0.0
    [decimal]$TotalUnrealPnl  = 0.0

    if ($null -ne $PerpState -and $PerpState.PSObject.Properties['marginSummary']) {
        if ($PerpState.marginSummary.PSObject.Properties['accountValue']) {
            $PerpEquityUsd = [decimal]$PerpState.marginSummary.accountValue
        }
    }
    if ($null -ne $PerpState -and $PerpState.PSObject.Properties['withdrawable']) {
        $WithdrawableUsd = [decimal]$PerpState.withdrawable
    }

    $OpenPerps = [System.Collections.Generic.List[object]]::new()
    if ($null -ne $PerpState -and $PerpState.PSObject.Properties['assetPositions'] -and $null -ne $PerpState.assetPositions) {
        foreach ($Item in $PerpState.assetPositions) {
            if ($null -ne $Item -and $Item.PSObject.Properties['position']) {
                $P  = $Item.position
                $Sz = [decimal]$P.szi
                if ($Sz -ne 0) {
                    $Upnl = [decimal]$P.unrealizedPnl
                    $TotalUnrealPnl += $Upnl
                    $OpenPerps.Add([ordered]@{
                        coin           = $P.coin
                        size           = $Sz
                        entry_px       = [decimal]$P.entryPx
                        position_usd   = [Math]::Round([decimal]$P.positionValue, 4)
                        unrealized_pnl = [Math]::Round($Upnl, 4)
                    })
                }
            }
        }
    }

    [decimal]$SpotTotalUsd = 0.0
    $SpotHoldings = [System.Collections.Generic.List[object]]::new()
    if ($null -ne $SpotState -and $SpotState.PSObject.Properties['balances'] -and $null -ne $SpotState.balances) {
        foreach ($Bal in $SpotState.balances) {
            $Coin  = [string]$Bal.coin
            $Total = [decimal]$Bal.total
            $Hold  = [decimal]$Bal.hold
            if ($Total -gt 0 -or $Hold -gt 0) {
                [decimal]$MidPx = 0.0
                if ($Coin -in @("USDC", "USDT", "USDH", "USDE")) {
                    $MidPx = 1.0
                }
                elseif ($null -ne $AllMids -and $AllMids.PSObject.Properties[$Coin]) {
                    $MidPx = [decimal]$AllMids.$Coin
                }
                elseif ($null -ne $AllMids -and $AllMids.PSObject.Properties["$Coin/USDC"]) {
                    $MidPx = [decimal]$AllMids."$Coin/USDC"
                }

                $UsdVal = [Math]::Round(($Total * $MidPx), 4)
                $SpotTotalUsd += $UsdVal
                $SpotHoldings.Add([ordered]@{
                    coin      = $Coin
                    total     = $Total
                    hold      = $Hold
                    mid_px    = $MidPx
                    value_usd = $UsdVal
                })
            }
        }
    }

    $NetUsd = [Math]::Round(($PerpEquityUsd + $SpotTotalUsd), 4)
    $NetAud = [Math]::Round(($NetUsd * $UsdToAud), 2)

    return [ordered]@{
        status           = "online"
        wallet           = $Wallet
        perp_equity_usd  = $PerpEquityUsd
        withdrawable_usd = $WithdrawableUsd
        unrealized_pnl   = [Math]::Round($TotalUnrealPnl, 4)
        spot_equity_usd  = $SpotTotalUsd
        combined_net_usd = $NetUsd
        combined_net_aud = $NetAud
        open_perps       = $OpenPerps
        spot_balances    = $SpotHoldings
    }
}

function Invoke-ExactM13Chain {
    param([string]$AnchorRoot = "0x258c6cf83364a10057289acb44faec0675ebb5ad8b657401019f649b5e33e415")

    function Reduce-Frac {
        param([System.Numerics.BigInteger]$N, [System.Numerics.BigInteger]$D)
        $G  = [System.Numerics.BigInteger]::GreatestCommonDivisor($N, $D)
        $Rn = $N / $G
        $Rd = $D / $G
        if ($Rd -eq [System.Numerics.BigInteger]::One) { return $Rn.ToString() }
        return "$($Rn.ToString())/$($Rd.ToString())"
    }

    $TotalArcs = [System.Numerics.BigInteger]::Parse("1296000")
    $SectorDen = [System.Numerics.BigInteger]::Parse("13")
    $Omega     = [System.Numerics.BigInteger]::Parse("86400")
    $SeedNums  = @([bigint]34, [bigint]52, [bigint]75, [bigint]15)
    $SeedDens  = @([bigint]1000, [bigint]1000, [bigint]100, [bigint]100)

    $Prev  = $AnchorRoot.ToLowerInvariant()
    $Roots = [System.Collections.Generic.List[string]]::new()

    for ($m = 1; $m -le 13; $m++) {
        $Idx    = ($m - 1) % 4
        $Bm     = [bigint]$m
        $ArcTxt = Reduce-Frac -N ($TotalArcs * $Bm) -D $SectorDen
        $WgtTxt = Reduce-Frac -N ($Bm * $SeedNums[$Idx] * $Omega) -D ($SectorDen * $SeedDens[$Idx])
        $Curr   = "0x" + (Get-Sha256Hex -InputText "M${m}:${Prev}:${ArcTxt}:${WgtTxt}:40MHZ")
        $Roots.Add($Curr.Substring(2))
$Prev   = $Curr
}
return [ordered]@{
anchor_root     = $AnchorRoot.ToLowerInvariant()
final_m13       = $Prev
m13_merkle_root = "0x" + (Invoke-MerkleFold -LeafHashes ([string[]]$Roots))
}
}
function Invoke-SovereignMasterSuite {
[CmdletBinding()]
param(
[string]$RobclawDir        = "C:\RobclawD",
[string]$OracleDir         = "C:\Users\xyoai\BioMerkleOracle",
[string]$RpcUrl            = "http://127.0.0.1:8546",
[string]$LocalEvmWallet    = "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266",
[string]$HyperliquidWallet = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018",
[switch]$CommitAndTag
)
$PrimeMod = [System.Numerics.BigInteger]::Parse('115792089237316195423570985008687907853269984665640564039457584007913129639747')
$Channels = @(
"bureau_of_meteorology",
"opennem-Archive",
"NEMOSIS-Archive",
"MP-SPDZ-Archive",
"spaceRobDswarm-Archive",
"EnerGi",
"lattice-",
"Anthropic-Cybersecurity-SkillsftRobdoe.com",
"open-code-review"
)
Write-Host "================================================================================" -ForegroundColor Gray
Write-Host " ROBCLAWD // UNIFIED 72-CH SOVEREIGN MASTER SUITE (40 MHz | PS 5.1 | SYDNEY)" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Gray
# 1. Live Kraken AUD/USD Oracle
[decimal]$EthAud   = 0.0
[decimal]$UsdToAud = 1.5400
$KrakenState = [ordered]@{ status = "offline" }
try {
$KrakenState = Get-KrakenAudOracle
$EthAud      = [decimal]$KrakenState.eth_aud
$UsdToAud    = [decimal]$KrakenState.usd_to_aud_fx
Write-Host (" [+] Kraken Live AUD Oracle               | ETH: ${0:N2} AUD | POL: ${1:N4} AUD | FX: {2:N4}" -f $EthAud, $KrakenState.pol_aud, $UsdToAud) -ForegroundColor Green
}
catch {
Write-Host (" [!] Kraken Live AUD Oracle               | Offline/Skipped: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
}
# 2. Strict-Mode EVM Chain 31334 Audit + Live ETH Balance
[decimal]$Local31334Eth    = 0.0
[decimal]$Local31334ValAud = 0.0
$EvmState = [ordered]@{ status = "offline"; rpc_url = $RpcUrl; chain_id = $null; block_number = $null; block_hash = ("0" * 64); eth_balance = 0.0; value_aud = 0.0 }
try {
$ChainHex = Invoke-SafeEvmRpc -Method "eth_chainId" -RpcUrl $RpcUrl
$BlockHex = Invoke-SafeEvmRpc -Method "eth_blockNumber" -RpcUrl $RpcUrl
$BlockObj = Invoke-SafeEvmRpc -Method "eth_getBlockByNumber" -Params @($BlockHex, $false) -RpcUrl $RpcUrl
$BalHex   = Invoke-SafeEvmRpc -Method "eth_getBalance" -Params @($LocalEvmWallet, "latest") -RpcUrl $RpcUrl
$ChainDec = [Convert]::ToInt64($ChainHex, 16)
$BlockDec = [Convert]::ToInt64($BlockHex, 16)
$BHash    = if ($null -ne $BlockObj -and $BlockObj.PSObject.Properties['hash']) { $BlockObj.hash } else { "0x" + ("0" * 64) }
$WeiInt   = [System.Numerics.BigInteger]::Parse("0" + ($BalHex -replace '^0x', ''), [System.Globalization.NumberStyles]::AllowHexSpecifier)
$Local31334Eth    = [decimal]$WeiInt / 1000000000000000000.0
$Local31334ValAud = [Math]::Round(($Local31334Eth * $EthAud), 2)
$EvmState = [ordered]@{
status       = "online"
rpc_url      = $RpcUrl
chain_id     = $ChainDec
block_number = $BlockDec
block_hash   = $BHash
wallet       = $LocalEvmWallet
eth_balance  = $Local31334Eth
value_aud    = $Local31334ValAud
}
Write-Host (" [+] EVM Chain {0,-26} | Block: {1,7} | ETH: {2:N4} (`${3:N2} AUD)" -f $ChainDec, $BlockDec, $Local31334Eth, $Local31334ValAud) -ForegroundColor Green
}
catch {
Write-Host (" [!] EVM RPC ({0})              | Offline/Skipped: {1}" -f $RpcUrl, $_.Exception.Message) -ForegroundColor Yellow
}
# 3. Live Hyperliquid Perp + Spot Clearinghouse State
$HlState = [ordered]@{ status = "offline"; wallet = $HyperliquidWallet; combined_net_usd = 0.0; combined_net_aud = 0.0 }
try {
$HlState = Get-HyperliquidLiveState -Wallet $HyperliquidWallet -UsdToAud $UsdToAud
Write-Host (" [+] Hyperliquid Live Clearinghouse       | Net: ${0:N4} USD | ${1:N2} AUD (Withdrawable: `${2:N2})" -f $HlState.combined_net_usd, $HlState.combined_net_aud, $HlState.withdrawable_usd) -ForegroundColor Green
}
catch {
Write-Host (" [!] Hyperliquid Live Clearinghouse       | Skipped: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
}
# 4. Native M1 -> M13 Rational Chain
$M13State = Invoke-ExactM13Chain
Write-Host (" [+] M1->M13 Rational BFT Chain           | Merkle: {0}..." -f $M13State.m13_merkle_root.Substring(0, 18)) -ForegroundColor Green
# 5. Multi-Threaded RunspacePool Plenum Hashing
$Pool = [RunspaceFactory]::CreateRunspacePool(1, [Environment]::ProcessorCount)
$Pool.ApartmentState = 'MTA'
$Pool.Open()
$FileWorker = {
param([string]$FullPath, [string]$BasePath)
$RelPath = $FullPath.Substring($BasePath.Length).TrimStart('', '/') -replace '\', '/'
$Sha = [System.Security.Cryptography.SHA256]::Create()
$Fs  = [System.IO.File]::OpenRead($FullPath)
try {
$FileHex   = ([System.BitConverter]::ToString($Sha.ComputeHash($Fs)) -replace '-', '').ToLowerInvariant()
$PairBytes = [System.Text.Encoding]::UTF8.GetBytes("$RelPath|$FileHex")
$LeafHex   = ([System.BitConverter]::ToString($Sha.ComputeHash($PairBytes)) -replace '-', '').ToLowerInvariant()
[PSCustomObject]@{ RelPath = $RelPath; LeafHash = $LeafHex }
}
finally {
$Fs.Dispose()
$Sha.Dispose()
}
}
$ChannelResults = [System.Collections.Generic.List[object]]::new()
$ActiveRoots    = [System.Collections.Generic.List[string]]::new()
$TotalFiles     = 0
$ActiveRepos    = 0
try {
foreach ($Name in $Channels) {
$Target = Join-Path $RobclawDir $Name
if (-not (Test-Path $Target)) {
Write-Host (" [-] {0,-38} | Not present locally" -f $Name) -ForegroundColor DarkGray
continue
}
$Files = @(Get-ChildItem -Path $Target -Recurse -File -Force |
Where-Object { $_.FullName -notmatch '\.git(\|$)' } |
Sort-Object FullName)
$Jobs = foreach ($F in $Files) {
$PS = [PowerShell]::Create()
$PS.RunspacePool = $Pool
[void]$PS.AddScript($FileWorker).AddArgument($F.FullName).AddArgument($Target)
[PSCustomObject]@{ Pipe = $PS; Handle = $PS.BeginInvoke() }
}
$Records = foreach ($J in $Jobs) {
$J.Pipe.EndInvoke($J.Handle)
$J.Pipe.Dispose()
}
$SortedLeaves = @($Records | Sort-Object RelPath | ForEach-Object { $_.LeafHash })
$ChanRoot     = Invoke-MerkleFold -LeafHashes $SortedLeaves
$Count        = $SortedLeaves.Count
$ActiveRepos++
$TotalFiles += $Count
$ActiveRoots.Add($ChanRoot)
Write-Host (" [+] {0,-38} | Files: {1,5} | Root: 0x{2}..." -f $Name, $Count, $ChanRoot.Substring(0, 16)) -ForegroundColor Green
$ChannelResults.Add([ordered]@{ channel = $Name; file_count = $Count; root_hash = "0x$ChanRoot" })
}
}
finally {
$Pool.Close()
$Pool.Dispose()
}
$MasterPlenumRoot = Invoke-MerkleFold -LeafHashes ([string[]]$ActiveRoots)
# 6. BioMerkleOracle 280+ Tag Folding + secp256k1 Grand Unification
$OracleHead    = "0" * 40
$OracleTagsCnt = 0
$OracleTagRoot = "0" * 64
if (Test-Path (Join-Path $OracleDir ".git")) {
$OracleHead    = (git -C $OracleDir rev-parse HEAD).Trim()
$RawTags       = @(git -C $OracleDir for-each-ref --sort=creatordate --format="%(refname:short)|%(objectname)" refs/tags)
$OracleTagsCnt = $RawTags.Count
if ($OracleTagsCnt -gt 0) {
$TagLeaves     = foreach ($T in $RawTags) { Get-Sha256Hex -InputText $T }
$OracleTagRoot = Invoke-MerkleFold -LeafHashes ([string[]]$TagLeaves)
}
}
$EvmCleanHex = ($EvmState.block_hash -replace '^0x', '').PadLeft(64, '0')
$M13CleanHex = ($M13State.m13_merkle_root -replace '^0x', '')
$WealthHash  = Get-Sha256Hex -InputText "$($HlState.combined_net_usd)|$($HlState.combined_net_aud)|$Local31334Eth|$EthAud"
$BaseInput   = Get-Sha256Hex -InputText "$MasterPlenumRoot|$OracleTagRoot|$M13CleanHex|$EvmCleanHex|$WealthHash"
$ExpInput    = Get-Sha256Hex -InputText "$OracleHead|$TotalFiles|$ActiveRepos"
$BaseInt     = [System.Numerics.BigInteger]::Parse("0" + $BaseInput, [System.Globalization.NumberStyles]::AllowHexSpecifier)
$ExpInt      = [System.Numerics.BigInteger]::Parse("0" + $ExpInput,  [System.Globalization.NumberStyles]::AllowHexSpecifier)
$FieldHex    = [System.Numerics.BigInteger]::ModPow($BaseInt, $ExpInt, $PrimeMod).ToString("x").PadLeft(64, '0')
$GrandRoot   = Get-Sha256Hex -InputText "$MasterPlenumRoot|$OracleTagRoot|$M13CleanHex|$EvmCleanHex|$WealthHash|$FieldHex"
# 7. Export Synchronized Seals + .sha256 Sidecars
$Payload = [ordered]@{
timestamp_utc             = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
local_time_sydney         = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss zzz")
repositories_sealed       = $ActiveRepos
total_files_routed        = $TotalFiles
master_plenum_root        = "0x$MasterPlenumRoot"
biomerkle_tags_folded     = $OracleTagsCnt
biomerkle_tag_merkle_root = "0x$OracleTagRoot"
kraken_live_aud_oracle    = $KrakenState
hyperliquid_live_oracle   = $HlState
evm_chain_audit           = $EvmState
m13_rational_chain        = $M13State
secp256k1_grand_field     = "0x$FieldHex"
sovereign_grand_root      = "0x$GrandRoot"
channels                  = $ChannelResults
}
$JsonText  = $Payload | ConvertTo-Json -Depth 6
$Utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$FileSha   = Get-Sha256Hex -InputText $JsonText
$RobclawSeal = Join-Path $RobclawDir "SOVEREIGN_MASTER_STATE.json"
[System.IO.File]::WriteAllText($RobclawSeal, $JsonText, $Utf8NoBom)
[System.IO.File]::WriteAllText("$RobclawSeal.sha256", "$FileSha  SOVEREIGN_MASTER_STATE.json", $Utf8NoBom)
if (Test-Path $OracleDir) {
$OracleSeal = Join-Path $OracleDir "SOVEREIGN_MASTER_STATE.json"
[System.IO.File]::WriteAllText($OracleSeal, $JsonText, $Utf8NoBom)
[System.IO.File]::WriteAllText("$OracleSeal.sha256", "$FileSha  SOVEREIGN_MASTER_STATE.json", $Utf8NoBom)
}
Write-Host "--------------------------------------------------------------------------------" -ForegroundColor Gray
Write-Host " Repositories Sealed : $ActiveRepos | Total Files Routed: $TotalFiles"
Write-Host " MASTER PLENUM ROOT  : 0x$MasterPlenumRoot" -ForegroundColor Cyan
Write-Host " BIOMERKLE TAG ROOT  : 0x$OracleTagRoot ($OracleTagsCnt tags)"
Write-Host " SOVEREIGN GRAND ROOT: 0x$GrandRoot" -ForegroundColor Yellow
Write-Host " Witness Artifacts   : $RobclawSeal (+ .sha256)"
Write-Host "================================================================================" -ForegroundColor Gray
if ($CommitAndTag) {
git -C $RobclawDir add Invoke-SovereignMasterSuite.ps1 SOVEREIGN_MASTER_STATE.json SOVEREIGN_MASTER_STATE.json.sha256
git -C $RobclawDir commit -m "Seal Real-Time Sovereign Master Suite (0x$($GrandRoot.Substring(0,16))...)"
git -C $RobclawDir tag -f "TAG_65_SOVEREIGN_MASTER_SUITE" -m "GrandRoot=0x$GrandRoot | Plenum=0x$MasterPlenumRoot"
Write-Host "[+] RobclawD Git Witness Tag Locked : TAG_65_SOVEREIGN_MASTER_SUITE" -ForegroundColor Green
if (Test-Path (Join-Path $OracleDir ".git")) {
git -C $OracleDir add SOVEREIGN_MASTER_STATE.json SOVEREIGN_MASTER_STATE.json.sha256
git -C $OracleDir commit -m "Sync Real-Time Sovereign Master Suite (0x$($GrandRoot.Substring(0,16))...)"
$Otag = "roothash-sovereign-$($GrandRoot.Substring(0,16))"
git -C $OracleDir tag -a $Otag -m "GrandRoot=0x$GrandRoot"
Write-Host "[+] BioMerkleOracle Tag Locked      : $Otag" -ForegroundColor Magenta
}
}
return [PSCustomObject]$Payload
}
Invoke-SovereignMasterSuite -CommitAndTag