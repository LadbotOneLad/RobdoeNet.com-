$ErrorActionPreference = "Stop"
Set-Location "C:\bitcoin-erc721"

$dagSeal = [System.IO.File]::ReadAllText("C:\bitcoin-erc721\ROBDOENET_MERKLE_DAG_MASTER_SEAL.json") | ConvertFrom-Json
$dagRoot = $dagSeal.merkle_dag_roothash
$btRoot  = $dagSeal.btree_roothash
$sig     = $dagSeal.secp256k1_signature
$royal   = $dagSeal.royal_uk_witness.tls_thumb
$satLive = $dagSeal.satellite_live_count

$branch = (git rev-parse --abbrev-ref HEAD).Trim()
$remotes = @(git remote)
$targetRemote = if ($remotes -contains "upstream") { "upstream" } elseif ($remotes -contains "origin") { "origin" } else { throw "No git remote ('upstream' or 'origin') configured in C:\bitcoin-erc721." }

Write-Host "`n=== STAGING ROBDOENET.COM CRYPTOGRAPHIC SEALS & CONTRACTS ===" -ForegroundColor Cyan
git add -A

$commitMsg = @"
seal(robdoenet.com): Merkle-DAG + B-Tree V3 + 17 Satellites + royal.uk Witness

- Merkle-DAG Roothash : $dagRoot
- B-Tree Roothash V3  : $btRoot ($($dagSeal.total_indexed_keys) keys)
- External Witnesses  : $satLive/17 Satellites + royal.uk (TLS: $royal)
- Secp256k1 Signature : $sig
"@

git commit -m $commitMsg
Write-Host ("=== PUSHING TO REMOTE '{0}' (BRANCH '{1}') ===" -f $targetRemote, $branch) -ForegroundColor Cyan
git push -u $targetRemote $branch

Write-Host "`n[PUSH COMPLETE] Cryptographically sealed state pushed to $targetRemote/$branch" -ForegroundColor Green
