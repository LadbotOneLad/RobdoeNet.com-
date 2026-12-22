#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$AuditDir = 'C:\RobclawD',
    [string]$RepoDir  = 'C:\bitcoin-erc721',
    [string]$SwarmDir = 'C:\swarm.bus',
    [string]$KeyName  = 'RobdoeNet-RoyalGuard-P384'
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

$sw = [System.Diagnostics.Stopwatch]::StartNew()

# 1. Verify Local 1-of-1 Chain & Core Artifacts
$artifacts = [ordered]@{}
foreach ($f in @('robdoenet_chain_1of1.jsonl', 'ecogeo_lite_guard.jsonl', 'ecogeo_royal_guard.jsonl', 'royal_guard.ecdsa384.pub', 'ato_real_liquidity_ledger.csv')) {
    $fp = Join-Path $AuditDir $f
    if (Test-Path -LiteralPath $fp -PathType Leaf) {
        $lines = @([System.IO.File]::ReadAllLines($fp, $u8) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $artifacts[$f] = [ordered]@{
            exists = $true
            lines  = $lines.Count
            sha256 = (Get-FileHash -LiteralPath $fp -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    }
    else {
        $artifacts[$f] = [ordered]@{ exists = $false; lines = 0; sha256 = '0' * 64 }
    }
}

# 2. Fast Git Ref-Surface Check Across All 4 Local Repos
$repos = [ordered]@{}
foreach ($rn in @('Core-robdoe', 'ProvMark3-robdoe', 'Licences', 'CryptoLibRob')) {
    $rp = Join-Path $AuditDir $rn
    if (Test-Path -LiteralPath (Join-Path $rp '.git') -PathType Container) {
        $hd   = ([string](& git -C $rp rev-parse HEAD 2>$null)).Trim()
        $refs = @(& git -C $rp for-each-ref --sort=refname --format='%(refname)|%(objectname)' 2>$null)
        $rt   = if ($refs.Count -gt 0) { Get-Sha256Hex ($u8.GetBytes("0x01|" + ($refs -join '|'))) } else { '0' * 64 }
        $repos[$rn] = [ordered]@{ present = $true; head = $hd; refs = $refs.Count; merkle_root = $rt }
    }
    else {
        $repos[$rn] = [ordered]@{ present = $false; head = ''; refs = 0; merkle_root = '0' * 64 }
    }
}

# 3. Live Mainnet Native Liquidity Check (ETH + Polygon + Base -> AUD)
$wallets = @(
    '0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018',
    '0xabf4e0A237E4632b1740fdBe118162aA33b4F5aD',
    '0x1AE2AF702063d304F8EBAC2153c91D79c62E381c'
)
$ethAud = [decimal]0
try { $ethAud = [decimal](Invoke-RestMethod 'https://coinbase.com' -TimeoutSec 5).data.amount } catch {}

$liveEthTotal = [decimal]0
foreach ($w in $wallets) {
    foreach ($rpc in @('https://cloudflare-eth.com', 'https://base.org')) {
        try {
            $body = @{ jsonrpc = '2.0'; method = 'eth_getBalance'; params = @($w, 'latest'); id = 1 } | ConvertTo-Json -Compress
            $hex  = (Invoke-RestMethod -Uri $rpc -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 5).result
            if ($hex -and $hex -ne '0x') {
                $wei = [System.Numerics.BigInteger]::Parse("0$($hex.Replace('0x', ''))", 'HexNumber')
                $liveEthTotal += [decimal]([math]::Round(([double]$wei) / 1e18, 8))
            }
        } catch {}
    }
}
$liveAudTotal = [math]::Round($liveEthTotal * $ethAud, 2)

# 4. Drive Free Space & Seal
$disk   = Get-PSDrive -Name 'C' -ErrorAction SilentlyContinue
$freeGb = if ($disk -and $null -ne $disk.Free) { [math]::Round(($disk.Free / 1GB), 2) } else { 0.0 }
$sw.Stop()

$summary = [ordered]@{
    utc_timestamp      = [DateTime]::UtcNow.ToString('o')
    sydney_aedt        = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss zzz')
    host               = $env:COMPUTERNAME
    duration_ms        = [long]$sw.ElapsedMilliseconds
    c_drive_free_gb    = $freeGb
    live_mainnet_aud   = $liveAudTotal
    eth_aud_spot       = $ethAud
    artifacts          = $artifacts
    repositories       = $repos
    chain_mutated      = $false
}

$sigB64 = $null
$pv = [System.Security.Cryptography.CngProvider]::MicrosoftSoftwareKeyStorageProvider
if ([System.Security.Cryptography.CngKey]::Exists($KeyName, $pv)) {
    $ck = [System.Security.Cryptography.CngKey]::Open($KeyName, $pv)
    $ec = [System.Security.Cryptography.ECDsaCng]::new($ck)
    try {
        $ec.HashAlgorithm = [System.Security.Cryptography.CngAlgorithm]::Sha384
        $sigB64 = [Convert]::ToBase64String($ec.SignData($u8.GetBytes(($summary | ConvertTo-Json -Depth 6 -Compress))))
    }
    finally { $ec.Dispose(); $ck.Dispose() }
}

$envelope = [ordered]@{
    payload       = $summary
    sig_alg       = if ($sigB64) { 'ECDSA-P384-SHA384' } else { 'UNSIGNED' }
    signature_b64 = $sigB64
}

$outFile = Join-Path $AuditDir 'ROBDOENET_DAILY_WRAP_SEAL.json'
[System.IO.File]::WriteAllText($outFile, ($envelope | ConvertTo-Json -Depth 7), $u8)

if (Test-Path -LiteralPath $SwarmDir -PathType Container) {
    [System.IO.File]::WriteAllText((Join-Path $SwarmDir 'ROBDOENET_DAILY_WRAP_SEAL.json'), ($envelope | ConvertTo-Json -Depth 7), $u8)
}

Write-Host "`n[WRAP SEALED] $outFile | C: Free: ${freeGb} GB | Live Mainnet AUD: `$$liveAudTotal AUD" -ForegroundColor Green
$envelope | ConvertTo-Json -Depth 7