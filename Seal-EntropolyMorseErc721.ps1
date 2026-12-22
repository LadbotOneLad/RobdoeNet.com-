#Requires -Version 5.1
param(
  [string]$MorseSeal    = '. -. - .-. --- .--. --- .-.. -.-- -....- .-. .---- / ..-. ----- -...- .- .-. --. -- .- -..- / ... .---- -...- -.-. -.--. ..-. ----- --..-- -.. -.--.- / ... -. -....- -...- ... -. .-.--.- -- -.--. .... ..--- ..... -.... -.--. -.. .--.-. ... -. -.--.- -.--.- / ... .. --. -- .- -. -...- .... ..--- ..... -.... / ... -. .-.-. .---- -...- .-. -.--. ... -. -....- -.--.- / .... -- . - .- -.--. -. -.--.- -...- .... -- . - .- -.--. -. -....- .---- -.--.- / ... .-.-.- -...- ... -. .-.-.- / -.- --- .-. . / - ..- .- -.- .. .-. .. / -.- --- .-. . / -- .- -. .- / -.- .- / .--. ..- -- .- ..- / - . / .- - .-. .- -.- - .- / .-.-.- -.-.',
  [string]$LedgerPath   = 'C:\RobdoeNet.com\chon_ascii_oracle\chon_dag_ledger.jsonl',
  [string]$OutDir       = 'C:\RobdoeNet.com\erc721_morse_seals',
  [string]$PrimaryHost  = 'RobdoeNet.com',
  [string]$TargetDomain = 'ERC721.com'
)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'

function Get-Sha256Hex([string]$Text) {
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try { return ([System.BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text))) -replace '-', '').ToLowerInvariant() }
  finally { $sha.Dispose() }
}

$tsUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$morseSha = Get-Sha256Hex -Text $MorseSeal

$prevRoot = '0' * 64
if ([System.IO.File]::Exists($LedgerPath)) {
  $lines = Get-Content -LiteralPath $LedgerPath -Tail 1
  if ($lines) {
    $prevObj = $lines | ConvertFrom-Json
    $rootProp = $prevObj.PSObject.Properties['rootSha256']
    if ($rootProp -and $rootProp.Value) { $prevRoot = [string]$rootProp.Value }
  }
}

$tokenIdHex = '0x' + $morseSha.Substring(0, 16)
$rootSha256 = Get-Sha256Hex -Text ('{0}|{1}|{2}|{3}|{4}' -f $tsUtc, $prevRoot, $TargetDomain, $morseSha, $tokenIdHex)

$erc721Block = [ordered]@{
  schema = 'ERC-721-MORSE-SEAL-v1'; sealId = "ENTROPOLY_MORSE_$stamp"; primaryHost = $PrimaryHost
  erc721Domain = $TargetDomain; tokenIdHex = $tokenIdHex; tsUtc = $tsUtc; morseSha256 = $morseSha
  morseSeal = $MorseSeal; languages = @('te-reo-maori-ngapuhi','gamilaraay','zh-hans','ja')
  prevRoot = $prevRoot; rootSha256 = $rootSha256
}

[void][System.IO.Directory]::CreateDirectory($OutDir)
$artifactPath = Join-Path $OutDir "ERC721_MORSE_$stamp.json"
$erc721Block | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $artifactPath -Encoding UTF8

[void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $LedgerPath))
$ledgerEntry = [ordered]@{
  sealId = $erc721Block.sealId; primaryHost = $PrimaryHost; mode = 'ENTROPOLY_MORSE_ERC721'
  tokenIdHex = $tokenIdHex; morseSha256 = $morseSha; artifactPath = $artifactPath
  tsUtc = $tsUtc; prevRoot = $prevRoot; rootSha256 = $rootSha256
}
Add-Content -LiteralPath $LedgerPath -Value ($ledgerEntry | ConvertTo-Json -Compress) -Encoding UTF8
[PSCustomObject]$ledgerEntry
