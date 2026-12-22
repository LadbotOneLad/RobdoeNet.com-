[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Numerics

function Get-Sha256Hex {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $hash = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text))
    $sha.Dispose()
    return ($hash | ForEach-Object { $_.ToString("x2") }) -join ""
}

function Get-BomSouthCoastLive {
    param([string]$BomJsonUrl = "http://bom.gov.au")
    try {
        $headers = @{ "User-Agent" = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) RobdoeNet-EcoGeo/1.0" }
        $resp = Invoke-RestMethod -Uri $BomJsonUrl -Headers $headers -TimeoutSec 6
        $latest = $resp.observations.data[0]
        return [ordered]@{
            status        = "ONLINE"
            station       = "Ulladulla AWS (ID 069138 / WMO 94938)"
            local_time    = $latest.local_date_time
            temp_c        = $latest.air_temp
            wind_dir      = $latest.wind_dir
            wind_kmh      = $latest.wind_spd_kmh
            gust_kmh      = $latest.gust_kmh
            pressure_hpa  = $latest.press_msl
            rain_9am_mm   = $latest.rain_trace
        }
    } catch {
        return [ordered]@{
            status  = "OFFLINE_FALLBACK"
            station = "Ulladulla AWS (ID 069138 / WMO 94938)"
            note    = $_.Exception.Message
        }
    }
}

function Get-Unichain130Live {
    param([string[]]$RpcEndpoints = @("https://mainnet.unichain.org", "https://unichain-rpc.publicnode.com"))
    foreach ($rpc in $RpcEndpoints) {
        try {
            $blockReq = '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}'
            $gasReq   = '{"jsonrpc":"2.0","method":"eth_gasPrice","params":[],"id":2}'
            $bRes = Invoke-RestMethod -Uri $rpc -Method Post -Body $blockReq -ContentType "application/json" -TimeoutSec 4
            $gRes = Invoke-RestMethod -Uri $rpc -Method Post -Body $gasReq   -ContentType "application/json" -TimeoutSec 4

            if ($bRes.result -and $gRes.result) {
                $bHex = $bRes.result -replace '^0x', ''
                $gHex = $gRes.result -replace '^0x', ''
                $blockNum = [System.Numerics.BigInteger]::Parse("0" + $bHex, [System.Globalization.NumberStyles]::HexNumber)
                $gasWei   = [System.Numerics.BigInteger]::Parse("0" + $gHex, [System.Globalization.NumberStyles]::HexNumber)
                $gasGwei  = [Math]::Round(([double]$gasWei / 1e9), 6)

                return [ordered]@{
                    status       = "ONLINE"
                    chain_id     = 130
                    rpc_endpoint = $rpc
                    block_height = $blockNum.ToString()
                    gas_gwei     = $gasGwei
                }
            }
        } catch {}
    }
    return [ordered]@{ status = "RPC_TIMEOUT"; chain_id = 130 }
}

function global:Invoke-RobdoeNetLiveOracle {
    $utcNow   = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
    $bomData  = Get-BomSouthCoastLive
    $uniData  = Get-Unichain130Live

    $OraclePacket = [ordered]@{
        anchor_node      = "robdoenet.com"
        entity           = "ROBDOE PTY TLD"
        timestamp_utc    = $utcNow
        bom_south_coast  = $bomData
        unichain_mainnet = $uniData
    }

    $Canonical = $OraclePacket | ConvertTo-Json -Depth 5 -Compress
    $OraclePacket["oracle_seal_sig"] = "espVmark-ORACLE:" + (Get-Sha256Hex -Text $Canonical)

    $OutFile = "C:\RobclawD\ROBDOENET_LIVE_ORACLE_SEAL.json"
    $OraclePacket | ConvertTo-Json -Depth 5 | Set-Content -Path $OutFile -Encoding UTF8
    if (Test-Path "C:\Users\xyoai\BioMerkleOracle") {
        Copy-Item -Path $OutFile -Destination "C:\Users\xyoai\BioMerkleOracle\ROBDOENET_LIVE_ORACLE_SEAL.json" -Force
    }

    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host " ROBDOENET.COM // LIVE BOM SOUTH COAST + UNICHAIN-130 ORACLE SEALED (PS 5.1)" -ForegroundColor Yellow
    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host " [BOM STATION] $($bomData.station) | Status: $($bomData.status)"
    if ($bomData.status -eq "ONLINE") {
        Write-Host "   Obs Time   : $($bomData.local_time) | Temp: $($bomData.temp_c) C | Pressure: $($bomData.pressure_hpa) hPa"
        Write-Host "   Wind/Gusts : $($bomData.wind_dir) $($bomData.wind_kmh) km/h (Gusts: $($bomData.gust_kmh) km/h) | Rain: $($bomData.rain_9am_mm) mm"
    }
    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host " [UNICHAIN]    Chain ID: 130 (0x82) | RPC: $($uniData.rpc_endpoint) | Status: $($uniData.status)"
    if ($uniData.status -eq "ONLINE") {
        Write-Host "   Block Height: #$($uniData.block_height) | Live Gas: $($uniData.gas_gwei) Gwei"
    }
    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host " Oracle Seal  : $($OraclePacket.oracle_seal_sig)" -ForegroundColor Green
    Write-Host " Saved To     : $OutFile"
    Write-Host "================================================================================" -ForegroundColor Cyan
}

Set-Alias -Name "robdoe.live" -Value Invoke-RobdoeNetLiveOracle -Scope Global -Force
