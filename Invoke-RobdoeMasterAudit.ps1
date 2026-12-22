#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$AuditDir = 'C:\RobclawD',
    [string]$RepoDir  = 'C:\bitcoin-erc721',
    [string]$SwarmDir = 'C:\swarm.bus',
    [string]$KeyName  = 'RobdoeNet-RoyalGuard-P384',
    [switch]$SkipNetwork
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$u8 = [System.Text.UTF8Encoding]::new($false)

try {
    [System.Net.ServicePointManager]::SecurityProtocol = (
        [System.Net.SecurityProtocolType]::Tls12 -bor
        [System.Net.SecurityProtocolType]::Tls11 -bor
        [System.Net.SecurityProtocolType]::Tls
    )
} catch {}

function Get-Sha256Hex([byte[]]$Bytes) {
    $s = [System.Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($s.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant() }
    finally { $s.Dispose() }
}

function Get-RepoDigest([string]$Path) {
    if (-not (Test-Path -LiteralPath (Join-Path $Path '.git') -PathType Container)) {
        return [ordered]@{ present = $false; head = ''; ref_count = 0; ref_merkle_root = '0' * 64 }
    }
    $hd   = ''
    $refs = @()
    try {
        $hd   = ([string](& git -C $Path rev-parse HEAD 2>$null)).Trim()
        $refs = @(& git -C $Path for-each-ref --sort=refname --format='%(refname)|%(objectname)' 2>$null)
    } catch {}
    $root = if ($refs.Count -gt 0) { Get-Sha256Hex ($u8.GetBytes("0x01|" + ($refs -join '|'))) } else { '0' * 64 }
    return [ordered]@{ present = $true; head = $hd; ref_count = $refs.Count; ref_merkle_root = $root }
}

$sw = [System.Diagnostics.Stopwatch]::StartNew()

# 1. Inspect Local 1-of-1 Chain & TRI_ANCHOR_GENESIS
$chainPath   = Join-Path $AuditDir 'robdoenet_chain_1of1.jsonl'
$chainBlocks = [System.Collections.Generic.List[object]]::new()
$chainSha256 = '0' * 64
if (Test-Path -LiteralPath $chainPath -PathType Leaf) {
    $chainSha256 = (Get-FileHash -LiteralPath $chainPath -Algorithm SHA256).Hash.ToLowerInvariant()
    foreach ($ln in [System.IO.File]::ReadAllLines($chainPath, $u8)) {
        if (-not [string]::IsNullOrWhiteSpace($ln)) {
            $chainBlocks.Add((ConvertFrom-Json -InputObject $ln))
        }
    }
}

$triProofs = @(Get-ChildItem -Path (Join-Path $RepoDir 'witness_proofs') -Filter 'TRI_ANCHOR_GENESIS_*.json' -ErrorAction SilentlyContinue | ForEach-Object {
    [ordered]@{
        file   = $_.Name
        sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        bytes  = $_.Length
    }
})

# 2. Multi-Repo Merkle Surface Attestation
$repoMap = [ordered]@{}
foreach ($rn in @('Core-robdoe', 'ProvMark3-robdoe', 'Licences', 'CryptoLibRob')) {
    $repoMap[$rn] = Get-RepoDigest (Join-Path $AuditDir $rn)
}

# 3. Live Mainnet Liquidity + Domain Resolution Check (Read-Only)
$wallets = @(
    @{ Label = 'SelfCustody_Primary'; Address = '0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018' },
    @{ Label = 'SelfCustody_Reserve'; Address = '0xabf4e0A237E4632b1740fdBe118162aA33b4F5aD' },
    @{ Label = 'Custody_Lite';        Address = '0x1AE2AF702063d304F8EBAC2153c91D79c62E381c' }
)

$ethAud = [decimal]0
$polAud = [decimal]0
$totalAud = [decimal]0
$mainnetPositions = [System.Collections.Generic.List[object]]::new()
$domainOwners     = [System.Collections.Generic.List[object]]::new()

if (-not $SkipNetwork) {
    try { $ethAud = [decimal](Invoke-RestMethod 'https://coinbase.com' -TimeoutSec 5).data.amount } catch {}
    try { $polAud = [decimal](Invoke-RestMethod 'https://coinbase.com' -TimeoutSec 5).data.amount } catch {}

    foreach ($d in @('aiagency101.xyo', 'robdoe.com', 'theonlyio.com', 'orchardappletree.com')) {
        $own = 'UNRESOLVED'
        try {
            $ud = Invoke-RestMethod "https://unstoppabledomains.com" -TimeoutSec 5
            if ($ud.meta.owner) { $own = [string]$ud.meta.owner }
        } catch {}
        $domainOwners.Add([ordered]@{ domain = $d; owner = $own })
    }

    $chains = @(
        @{ Name = 'Ethereum'; Symbol = 'ETH'; Rpc = 'https://cloudflare-eth.com'; Rate = $ethAud },
        @{ Name = 'Polygon';  Symbol = 'POL'; Rpc = 'https://polygon-rpc.com';    Rate = $polAud },
        @{ Name = 'Base';     Symbol = 'ETH'; Rpc = 'https://base.org';   Rate = $ethAud }
    )
    foreach ($w in $wallets) {
        foreach ($ch in $chains) {
            $bal = [decimal]0
            try {
                $body = @{ jsonrpc = '2.0'; method = 'eth_getBalance'; params = @($w.Address, 'latest'); id = 1 } | ConvertTo-Json -Compress
                $hex  = (Invoke-RestMethod -Uri $ch.Rpc -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 5).result
                if ($hex -and $hex -ne '0x') {
                    $wei = [System.Numerics.BigInteger]::Parse("0$($hex.Replace('0x', ''))", 'HexNumber')
                    $bal = [math]::Round(([double]$wei) / 1e18, 8)
                }
            } catch {}
            $audVal = [math]::Round($bal * $ch.Rate, 2)
            $totalAud += $audVal
            $mainnetPositions.Add([ordered]@{
                wallet = $w.Label; address = $w.Address; chain = $ch.Name; asset = $ch.Symbol; balance = $bal; aud_value = $audVal
            })
        }
    }
}

$sw.Stop()

# 4. Assemble & ECDSA-P384 Sign Master Unified Seal
$masterPayload = [ordered]@{
    utc_timestamp       = [DateTime]::UtcNow.ToString('o')
    aedt_timestamp      = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss zzz')
    authority           = 'robdoe.com'
    host                = $env:COMPUTERNAME
    duration_ms         = [long]$sw.ElapsedMilliseconds
    chain_1of1_sha256   = $chainSha256
    chain_1of1_blocks   = $chainBlocks.Count
    tri_anchor_proofs   = @($triProofs)
    repositories        = $repoMap
    domain_resolutions  = @($domainOwners)
    mainnet_liquidity   = [ordered]@{
        eth_aud_spot     = $ethAud
        pol_aud_spot     = $polAud
        total_liquid_aud = $totalAud
        positions        = @($mainnetPositions)
    }
    chain_mutated       = $false
}

$sigB64 = $null
$pv = [System.Security.Cryptography.CngProvider]::MicrosoftSoftwareKeyStorageProvider
if ([System.Security.Cryptography.CngKey]::Exists($KeyName, $pv)) {
    $ck = [System.Security.Cryptography.CngKey]::Open($KeyName, $pv)
    $ec = [System.Security.Cryptography.ECDsaCng]::new($ck)
    try {
        $ec.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha384
        $sigB64 = [Convert]::ToBase64String($ec.SignData($u8.GetBytes(($masterPayload | ConvertTo-Json -Depth 7 -Compress))))
    }
    finally { $ec.Dispose(); $ck.Dispose() }
}

$sealEnvelope = [ordered]@{
    payload       = $masterPayload
    sig_alg       = if ($sigB64) { 'ECDSA-P384-SHA384' } else { 'UNSIGNED' }
    signature_b64 = $sigB64
}

$sealOut = Join-Path $AuditDir 'ROBDOENET_MASTER_UNIFIED_SEAL.json'
[System.IO.File]::WriteAllText($sealOut, ($sealEnvelope | ConvertTo-Json -Depth 8), $u8)

if (Test-Path -LiteralPath $SwarmDir -PathType Container) {
    [System.IO.File]::WriteAllText((Join-Path $SwarmDir 'ROBDOENET_MASTER_UNIFIED_SEAL.json'), ($sealEnvelope | ConvertTo-Json -Depth 8), $u8)
}

Write-Host "`n[MASTER SEAL COMPLETE] $sealOut | Total Mainnet AUD: `$$totalAud AUD" -ForegroundColor Green
$sealEnvelope | ConvertTo-Json -Depth 8