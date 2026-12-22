function Get-Sha256Hex {
    param([string]$Text)
    $sha   = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $hash  = $sha.ComputeHash($bytes)
    $sha.Dispose()
    return ($hash | ForEach-Object { $_.ToString("x2") }) -join ""
}

function global:Invoke-RobdoeNetDomainSeal {
    $utcNow = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")

    $MintPolicy = [ordered]@{
        anchor_node            = "robdoenet.com"
        authority_domain       = "robdoe.com"
        entity                 = "ROBDOE PTY TLD"
        primary_resolution     = "aiagency101.xyo"
        auto_mint_dns_on_chain = $true
        web3_domains_minted    = $true
        timestamp_utc          = $utcNow
        wallets                = @(
            [ordered]@{
                slot     = "W1"
                address  = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018"
                custody  = "Self-custody wallet"
                security = "Digital assets are secured by operator"
            },
            [ordered]@{
                slot     = "W2"
                address  = "0xabf4e0A237E4632b1740fdBe118162aA33b4F5aD"
                custody  = "Self-custody wallet"
                security = "Digital assets are secured by operator"
            },
            [ordered]@{
                slot     = "W3"
                address  = "0x1AE2AF702063d304F8EBAC2153c91D79c62E381c"
                custody  = "Custody Lite Wallet"
                security = "Managed custody tier"
            }
        )
    }

    $CanonicalJson = $MintPolicy | ConvertTo-Json -Depth 5 -Compress
    $MintPolicy["domain_mint_sig"] = "espVmark:" + (Get-Sha256Hex -Text $CanonicalJson)

    $SealPath1 = "C:\RobclawD\ROBDOENET_DOMAIN_MINT_SEAL.json"
    $FinalJson = $MintPolicy | ConvertTo-Json -Depth 5
    $FinalJson | Set-Content -Path $SealPath1 -Encoding UTF8

    if (Test-Path "C:\Users\xyoai\BioMerkleOracle") {
        $FinalJson | Set-Content -Path "C:\Users\xyoai\BioMerkleOracle\ROBDOENET_DOMAIN_MINT_SEAL.json" -Encoding UTF8
    }

    Write-Host "================================================================================" -ForegroundColor Green
    Write-Host " ROBDOENET.COM // DOMAIN AUTO-MINTING & RESOLUTION SEALED (aiagency101.xyo)" -ForegroundColor Yellow
    Write-Host "================================================================================" -ForegroundColor Green
    Write-Host " Resolves To          : $($MintPolicy.primary_resolution)"
    Write-Host " Auto-Mint DNS        : $($MintPolicy.auto_mint_dns_on_chain) (Web3 Always Minted: $($MintPolicy.web3_domains_minted))"
    Write-Host " Seal Signature       : $($MintPolicy.domain_mint_sig)"
    Write-Host " Witness Artifact     : $SealPath1"
    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor DarkGray
    $MintPolicy.wallets | ForEach-Object {
        [PSCustomObject]@{
            Slot    = $_.slot
            Address = $_.address
            Custody = $_.custody
        }
    } | Format-Table -AutoSize
}

Set-Alias -Name "robdoe.domains" -Value Invoke-RobdoeNetDomainSeal -Scope Global -Force
