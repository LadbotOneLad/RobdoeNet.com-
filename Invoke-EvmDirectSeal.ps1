[CmdletBinding()]
param(
    [string]$RpcUrl = "http://127.0.0.1:8545",
    [string]$TargetContract = "",
    [string]$Anchor = "aiagency101.pty",
    [string]$Target = "aiagency101.xyo",
    [double[]]$Seeds = @(0.034, 0.052, 0.75, 0.15),
    [double]$GravityScale = 1.618034,
    [int]$WeaverChambers = 14,
    [int]$MaxFractalIter = 72,
    [switch]$BroadcastTx
)

$ErrorActionPreference = "Stop"
$Sw = [System.Diagnostics.Stopwatch]::StartNew()
$Utf8 = [System.Text.UTF8Encoding]::new($false)

function Invoke-EvmRpc {
    param([string]$Method, [object[]]$Params = @())
    $Body = @{ jsonrpc = "2.0"; method = $Method; params = $Params; id = 1 } | ConvertTo-Json -Depth 5 -Compress
    $Resp = Invoke-RestMethod -Uri $RpcUrl -Method Post -ContentType "application/json" -Body $Body -TimeoutSec 10
    if ($Resp.PSObject.Properties['error']) {
        throw "EVM RPC Error ($Method): $($Resp.error.message)"
    }
    return $Resp.result
}

# 1. Pull Live On-Chain EVM State
$ChainIdHex  = Invoke-EvmRpc -Method "eth_chainId"
$BlockNumHex = Invoke-EvmRpc -Method "eth_blockNumber"
$LatestBlock = Invoke-EvmRpc -Method "eth_getBlockByNumber" -Params @($BlockNumHex, $false)

$ChainId    = [Convert]::ToInt64($ChainIdHex, 16)
$BlockNum   = [Convert]::ToInt64($BlockNumHex, 16)
$BlockHash  = $LatestBlock.hash
$StateRoot  = $LatestBlock.stateRoot
$LockedTick = [System.Diagnostics.Stopwatch]::GetTimestamp()

# 2. Pure PS 5.1 Mathematical & Gravitational Invariants
$EffectiveG = [Math]::Round(9.80665 * $GravityScale, 6)
$Tau        = 2.0 * [Math]::PI
$Phase      = ([double]$LockedTick / [double][System.Diagnostics.Stopwatch]::Frequency) % $Tau
$cRe        = [Math]::Round(-0.745 + 0.113 * [Math]::Cos($Phase), 8)
$cIm        = [Math]::Round(0.113 * [Math]::Sin($Phase), 8)

$SpeedOfLight = [bigint]299792458
$C2           = $SpeedOfLight * $SpeedOfLight
$MassUnits    = [bigint](($BlockNum % 1000000) + 1)
$EnergyMC2    = $MassUnits * $C2

# 3. Gravity-Scaled Penduline Tit Spout Tension + Sociable Weaver 14-Chamber Lattice
$SeedStr  = ($Seeds -join ",")
$NestSeed = "GRAV-WEAVER-TIT-BFT-$WeaverChambers|G:$EffectiveG|CHAIN:$ChainId|BLOCK:$BlockNum|BHASH:$BlockHash|SROOT:$StateRoot|SEEDS:$SeedStr|$Anchor->$Target|40MHz"

$Pool = [RunspaceFactory]::CreateRunspacePool(1, $WeaverChambers)
$Pool.Open()

$ChamberWorker = {
    param($ChamberId, $Seed, $BaseRe, $BaseIm, $MaxIter, $TotalChambers, $EffG, $GScale)
    $Sha = [System.Security.Cryptography.SHA512Cng]::new()

    # Mandelbrot chamber coordinates
    $cR = $BaseRe + (($ChamberId - 7) * 0.0041)
    $cI = $BaseIm + (($ChamberId - 7) * 0.0037)
    $zRe = 0.0; $zIm = 0.0
    $escIter = $MaxIter

    for ($k = 1; $k -le $MaxIter; $k++) {
        $nRe = ($zRe * $zRe) - ($zIm * $zIm) + $cR
        $nIm = (2.0 * $zRe * $zIm) + $cI
        $zRe = $nRe; $zIm = $nIm
        if ((($zRe * $zRe) + ($zIm * $zIm)) -gt 4.0) { $escIter = $k; break }
    }
    $zMag = [Math]::Round([Math]::Sqrt(($zRe * $zRe) + ($zIm * $zIm)), 8)

    # Sociable Weaver core thermal insulation vs exterior ballast mass
    $DistFromCore  = [Math]::Abs($ChamberId - (($TotalChambers - 1) / 2.0))
    $ThermalIndex  = [Math]::Round(1.0 - ($DistFromCore / [Math]::Max($TotalChambers, 1)) * 0.25, 6)
    $BallastMassKg = [Math]::Round(0.042 + ($ThermalIndex * 0.018), 6)

    # Cape Penduline Tit gravity-scaled spout tension (Fg = m * g_eff) & aperture pinch
    $SpoutTensionN = [Math]::Round($BallastMassKg * $EffG, 6)
    $PinchAperture = [Math]::Round(1.0 / (1.0 + ($SpoutTensionN * $GScale)), 6)

    # Scale recursive arc-steps proportionally to gravitational tension (base 92,571 * GScale)
    $ScaledSteps = [Math]::Max([int][Math]::Round(92571 * [Math]::Min([Math]::Max($GScale, 0.25), 4.0)), 1000)

    # Decoy lower pocket hash (captures low-tension probes)
    [byte[]]$DecoyBuf = [System.Text.Encoding]::UTF8.GetBytes("$Seed|DECOY-POCKET-$ChamberId|TENSION=$SpoutTensionN|ITER=$escIter")
    $DecoyHash = ([System.BitConverter]::ToString($Sha.ComputeHash($DecoyBuf)) -replace "-", "").ToLowerInvariant()

    # Pinched hidden real chamber hash (gravity-locked depth)
    [byte[]]$RealBuf = [System.Text.Encoding]::UTF8.GetBytes("$Seed|PINCHED-SPOUT-$ChamberId|PINCH=$PinchAperture|ZMAG=$zMag|THERM=$ThermalIndex")
    for ($i = 0; $i -lt $ScaledSteps; $i++) {
        $RealBuf = $Sha.ComputeHash($RealBuf)
    }
    $RealChamberHash = ([System.BitConverter]::ToString($RealBuf) -replace "-", "").ToLowerInvariant()
    $Sha.Dispose()

    [PSCustomObject]@{
        Chamber       = $ChamberId
        BallastKg     = $BallastMassKg
        TensionN      = $SpoutTensionN
        PinchAperture = $PinchAperture
        Steps         = $ScaledSteps
        DecoyPocket   = $DecoyHash.Substring(0, 16)
        RealChamber   = $RealChamberHash
    }
}

$Jobs = for ($C = 0; $C -lt $WeaverChambers; $C++) {
    $PS = [PowerShell]::Create().AddScript($ChamberWorker).AddArgument($C).AddArgument($NestSeed).AddArgument($cRe).AddArgument($cIm).AddArgument($MaxFractalIter).AddArgument($WeaverChambers).AddArgument($EffectiveG).AddArgument($GravityScale)
    $PS.RunspacePool = $Pool
    [PSCustomObject]@{ P = $PS; H = $PS.BeginInvoke() }
}

$ChambersOut = foreach ($J in $Jobs) {
    $Res = $J.P.EndInvoke($J.H)
    $J.P.Dispose()
    $Res
}
$Pool.Close()
$Pool.Dispose()

# 4. Fold All 14 Gravity-Pinched Real Chambers + Modular Invariant into EVM bytes32 Seal
$OrderedReal = ($ChambersOut | Sort-Object Chamber | ForEach-Object { $_.RealChamber }) -join ""
$RootSha = [System.Security.Cryptography.SHA512Cng]::new()
$RawNestSeal512 = ([System.BitConverter]::ToString($RootSha.ComputeHash($Utf8.GetBytes($OrderedReal))) -replace "-", "").ToLowerInvariant()
$RootSha.Dispose()

$RootBig      = [bigint]::Parse("0" + $RawNestSeal512.Substring(0, 64), [System.Globalization.NumberStyles]::HexNumber)
$PrimeBig     = [bigint]1000000007
$GravInt      = [bigint][Math]::Round($EffectiveG * 1000000)
$ModInvariant = [bigint]::ModPow(($RootBig + $EnergyMC2 + $GravInt), ([bigint]65537), $PrimeBig).ToString()

$FinalSha = [System.Security.Cryptography.SHA512Cng]::new()
$FinalSeal512 = ([System.BitConverter]::ToString($FinalSha.ComputeHash($Utf8.GetBytes("$RawNestSeal512|$ModInvariant|$($EnergyMC2.ToString())|G=$EffectiveG"))) -replace "-", "").ToLowerInvariant()
$FinalSha.Dispose()

$Bytes32Seal = "0x" + $FinalSeal512.Substring(0, 64)
$TotalHashes = ($ChambersOut | Measure-Object -Property Steps -Sum).Sum
$AvgTension  = [Math]::Round(($ChambersOut | Measure-Object -Property TensionN -Average).Average, 6)
$AvgPinch    = [Math]::Round(($ChambersOut | Measure-Object -Property PinchAperture -Average).Average, 6)

# 5. Live On-Chain Broadcast via Session Key ($env:LIVE_EVM_PRIVATE_KEY)
$TxHash = "NOT_BROADCAST"
if ($BroadcastTx) {
    if ([string]::IsNullOrWhiteSpace($env:LIVE_EVM_PRIVATE_KEY)) {
        throw "Set `$env:LIVE_EVM_PRIVATE_KEY in your session first before using -BroadcastTx."
    }
    if (-not (Get-Command cast -ErrorAction SilentlyContinue)) {
        throw "Foundry 'cast' not found in PATH."
    }
    $Recipient = if (-not [string]::IsNullOrWhiteSpace($TargetContract)) { $TargetContract } else { "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018" }
    $TxOut = & cast send $Recipient --value 0 --data $Bytes32Seal --rpc-url $RpcUrl --private-key $env:LIVE_EVM_PRIVATE_KEY 2>&1 | Out-String
    if ($TxOut -match "transactionHash\s+(0x[a-fA-F0-9]{64})") {
        $TxHash = $Matches[1]
    } else {
        $TxHash = $TxOut.Trim()
    }
}

$Sw.Stop()

Write-Host "`n+========================================================================+" -ForegroundColor Yellow
Write-Host "|  GRAVITY-SCALED PENDULINE + WEAVER // EVM BFT-14 SEAL (PURE PS 5.1)    |" -ForegroundColor Yellow
Write-Host "+------------------------------------------------------------------------+" -ForegroundColor Yellow
Write-Host "| RPC ENDPOINT  : $RpcUrl (ChainId: $ChainId | Block: #$BlockNum)"
Write-Host "| GRAVITY FIELD : ${GravityScale}x (${EffectiveG} m/s^2) | Avg Tension: $AvgTension N"
Write-Host "| SPOUT PINCH   : Avg Aperture $AvgPinch | Total Hashes: $TotalHashes"
Write-Host "| FRACTAL & MOD : z=z^2+c ($cRe, ${cIm}i) | ModPow: $ModInvariant"
Write-Host "| BYTES32 SEAL  : $Bytes32Seal" -ForegroundColor Green
Write-Host "| TX BROADCAST  : $TxHash" -ForegroundColor Cyan
Write-Host "| WALL TIME     : $([Math]::Round($Sw.Elapsed.TotalMilliseconds, 2)) ms"
Write-Host "+========================================================================+" -ForegroundColor Yellow

[PSCustomObject]@{
    BlockNum     = $BlockNum
    GravityScale = $GravityScale
    EffectiveG   = $EffectiveG
    AvgTensionN  = $AvgTension
    AvgPinch     = $AvgPinch
    ModInvariant = $ModInvariant
    Bytes32Seal  = $Bytes32Seal
    TxHash       = $TxHash
    Chambers     = $ChambersOut
}