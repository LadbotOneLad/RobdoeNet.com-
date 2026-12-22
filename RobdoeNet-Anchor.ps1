function Get-Sha256Hex {
    param([string]$Text)
    $sha   = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $hash  = $sha.ComputeHash($bytes)
    $sha.Dispose()
    return ($hash | ForEach-Object { $_.ToString("x2") }) -join ""
}

$esc        = [char]27
$PlenumSeal = "C:\RobclawD\MASTER_PLENUM_SEAL.json"
$BridgeSeal = "C:\Users\xyoai\BioMerkleOracle\ROBCLAWD_PLENUM_BRIDGE_SEAL.json"
$RobdoeSeal = "C:\RobclawD\ROBDOENET_ANCHOR_SEAL.json"
$utcNow     = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")

$PlenumHash = "UNSEALED"
$BridgeHash = "UNSEALED"
if (Test-Path $PlenumSeal) { $PlenumHash = Get-Sha256Hex -Text (Get-Content $PlenumSeal -Raw) }
if (Test-Path $BridgeSeal) { $BridgeHash = Get-Sha256Hex -Text (Get-Content $BridgeSeal -Raw) }

$AnchorObject = [ordered]@{
    anchor_node          = "robdoenet.com"
    authority_domain     = "robdoe.com"
    entity               = "ROBDOE PTY TLD"
    operator_identity    = "RobDoe"
    truth_engine         = "ATL https://0-robdoenet.com"
    timestamp_utc        = $utcNow
    plenum_seal_sha256   = $PlenumHash
    biomerkle_seal_sha256 = $BridgeHash
    tactile_assist_layer = [ordered]@{
        nav_guidance     = @{ freq_hz = 150; cycle = "Steady"; pin_out = "GPIO_12" }
        boundary_warning = @{ freq_hz = 250; cycle = "Double_Pulse"; pin_out = "GPIO_14" }
        zone_transition  = @{ freq_hz = 80;  cycle = "Long_Sweep"; pin_out = "GPIO_27" }
    }
}

$CanonicalJson = $AnchorObject | ConvertTo-Json -Depth 5 -Compress
$AnchorObject["robdoenet_anchor_sig"] = "espVmark:" + (Get-Sha256Hex -Text $CanonicalJson)

$FinalJson = $AnchorObject | ConvertTo-Json -Depth 5
$FinalJson | Set-Content -Path $RobdoeSeal -Encoding UTF8
if (Test-Path "C:\Users\xyoai\BioMerkleOracle") {
    $FinalJson | Set-Content -Path "C:\Users\xyoai\BioMerkleOracle\ROBDOENET_ANCHOR_SEAL.json" -Encoding UTF8
}

Write-Host "$esc[38;5;82m================================================================================$esc[0m"
Write-Host "$esc[38;5;214m ROBDOENET.COM // SOVEREIGN PLENUM ANCHOR SEALED (40 MHz | PS 5.1)$esc[0m"
Write-Host "$esc[38;5;82m================================================================================$esc[0m"
Write-Host " Anchor Node        : robdoenet.com (ROBDOE PTY TLD)"
Write-Host " Plenum Seal Hash   : 0x$($PlenumHash.Substring(0,16))..."
Write-Host " BioMerkle Hash     : 0x$($BridgeHash.Substring(0,16))..."
Write-Host " robdoenet.com Sig  : $($AnchorObject.robdoenet_anchor_sig)"
Write-Host " Artifact Locked    : $RobdoeSeal"
Write-Host "$esc[38;5;82m================================================================================$esc[0m"
