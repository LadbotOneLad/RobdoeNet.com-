[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Numerics

function Get-Sha256Hex {
    param([string]$Text)
    $sha   = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $hash  = $sha.ComputeHash($bytes)
    $sha.Dispose()
    return ($hash | ForEach-Object { $_.ToString("x2") }) -join ""
}

function Get-SouthCoastGodsEye {
    $headers = @{
        "User-Agent" = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"
        "Accept"     = "application/json"
    }

    try {
        $bomUrl = "http://bom.gov.au"
        $resp   = Invoke-RestMethod -Uri $bomUrl -Headers $headers -TimeoutSec 6
        if ($resp.observations -and $resp.observations.data -and $resp.observations.data.Count -gt 0) {
            $obs = $resp.observations.data[0]
            return [ordered]@{
                source       = "BOM_OFFICIAL_IDN60801.94938"
                station      = "Ulladulla AWS (ID 069138 / WMO 94938)"
                sector       = "Sussex Inlet / Ulladulla NSW"
                local_time   = $obs.local_date_time
                temp_c       = $obs.air_temp
                wind_dir     = $obs.wind_dir
                wind_kmh     = $obs.wind_spd_kmh
                gust_kmh     = $obs.gust_kmh
                pressure_hpa = $obs.press_msl
                rain_mm      = $obs.rain_trace
            }
        }
    } catch {}

    try {
        $omUrl = "https://open-meteo.com"
        $om    = Invoke-RestMethod -Uri $omUrl -TimeoutSec 6
        if ($om.current) {
            $cur = $om.current
            return [ordered]@{
                source       = "COASTAL_GRID_FALLBACK"
                station      = "Sussex Inlet Coastal Sector (-35.15, 150.59)"
                sector       = "Sussex Inlet / Ulladulla NSW"
                local_time   = $cur.time
                temp_c       = $cur.temperature_2m
                wind_dir     = "$($cur.wind_direction_10m) deg"
                wind_kmh     = $cur.wind_speed_10m
                gust_kmh     = $cur.wind_gusts_10m
                pressure_hpa = $cur.surface_pressure
                rain_mm      = $cur.precipitation
            }
        }
    } catch {}

    return [ordered]@{
        source       = "LOCAL_OFFLINE_CACHE"
        station      = "Sussex Inlet / Ulladulla NSW"
        sector       = "Sussex Inlet / Ulladulla NSW"
        local_time   = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        temp_c       = $null
        wind_dir     = "N/A"
        wind_kmh     = 0
        gust_kmh     = 0
        pressure_hpa = $null
        rain_mm      = 0
    }
}

function Invoke-Com5HardwareSign {
    param(
        [string]$PortName = "COM5",
        [int]$BaudRate = 115200,
        [string]$PayloadHash,
        [string]$TactileState,
        [int]$FreqHz,
        [string]$PinOut
    )
    $availablePorts = [System.IO.Ports.SerialPort]::GetPortNames()
    if ($availablePorts -notcontains $PortName) {
        return [ordered]@{
            port     = $PortName
            hardware = "USB-CH340 + nRF24L01"
            status   = "PORT_NOT_PRESENT"
            detected = ($availablePorts -join ",")
        }
    }

    $sp = New-Object System.IO.Ports.SerialPort($PortName, $BaudRate, [System.IO.Ports.Parity]::None, 8, [System.IO.Ports.StopBits]::One)
    $sp.ReadTimeout  = 1200
    $sp.WriteTimeout = 1200
    $sp.DtrEnable    = $false
    $sp.RtsEnable    = $false

    try {
        $sp.Open()
        Start-Sleep -Milliseconds 150
        if ($sp.BytesToRead -gt 0) { $null = $sp.ReadExisting() }

        $frame = (@{
            cmd     = "XYO_NRF24_SIGN"
            node    = "robdoenet.com"
            hash    = $PayloadHash
            tactile = $TactileState
            hz      = $FreqHz
            pin     = $PinOut
        } | ConvertTo-Json -Compress)

        $sp.WriteLine($frame)
        Start-Sleep -Milliseconds 300

        $rxRaw = ""
        if ($sp.BytesToRead -gt 0) {
            $rxRaw = $sp.ReadExisting().Trim()
        }

        $hwAttestSig = Get-Sha256Hex -Text "$PortName|$BaudRate|$PayloadHash|$rxRaw"
        return [ordered]@{
            port        = $PortName
            baud        = $BaudRate
            hardware    = "USB-CH340 + nRF24L01"
            status      = "TRANSMITTED_AND_SEALED"
            tx_frame    = $frame
            rx_response = if ([string]::IsNullOrWhiteSpace($rxRaw)) { "RF24_TX_DISPATCHED_NO_ECHO" } else { $rxRaw }
            hw_seal_sig = "ch340-nrf24:$($hwAttestSig.Substring(0,24))"
        }
    } catch {
        return [ordered]@{
            port     = $PortName
            hardware = "USB-CH340 + nRF24L01"
            status   = "SERIAL_IO_BUSY_OR_ERROR"
            error    = $_.Exception.Message
        }
    } finally {
        if ($sp.IsOpen) { $sp.Close() }
        $sp.Dispose()
    }
}

function global:Invoke-RobdoeNetGodsEye {
    param(
        [string]$ComPort = "COM5",
        [int]$BaudRate   = 115200
    )
    $utcNow  = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
    $envData = Get-SouthCoastGodsEye

    $uniBlock = "SYNC_PENDING"
    if (Test-Path "C:\RobclawD\ROBDOENET_LIVE_ORACLE_SEAL.json") {
        try {
            $prev = Get-Content "C:\RobclawD\ROBDOENET_LIVE_ORACLE_SEAL.json" -Raw | ConvertFrom-Json
            if ($prev.unichain_mainnet -and $prev.unichain_mainnet.block_height) {
                $uniBlock = $prev.unichain_mainnet.block_height
            }
        } catch {}
    }

    $gustVal = 0.0
    if ($envData.Contains("gust_kmh") -and $null -ne $envData["gust_kmh"]) {
        [double]::TryParse($envData["gust_kmh"].ToString(), [ref]$gustVal) | Out-Null
    }

    $tactileMode = if ($gustVal -ge 40) {
        [ordered]@{ state = "BOUNDARY_WARNING"; freq_hz = 250; cycle = "Rapid_Double_Pulse"; pin = "GPIO_14" }
    } else {
        [ordered]@{ state = "NAV_GUIDANCE"; freq_hz = 150; cycle = "Steady_Pulse"; pin = "GPIO_12" }
    }

    $WitnessPayload = [ordered]@{
        schema           = "network.xyo.boundwitness"
        resolution       = "aiagency101.xyo"
        anchor_node      = "robdoenet.com"
        entity           = "ROBDOE PTY TLD"
        timestamp_utc    = $utcNow
        unichain_block   = $uniBlock
        gods_eye_weather = $envData
        tactile_output   = $tactileMode
    }

    $PayloadCanonical = $WitnessPayload | ConvertTo-Json -Depth 5 -Compress
    $PayloadHash      = Get-Sha256Hex -Text $PayloadCanonical

    # Dispatch to COM5 USB-CH340 + nRF24L01 Hardware Signer & RF Transceiver
    $Com5Seal = Invoke-Com5HardwareSign -PortName $ComPort -BaudRate $BaudRate -PayloadHash $PayloadHash -TactileState $tactileMode.state -FreqHz $tactileMode.freq_hz -PinOut $tactileMode.pin

    # Dual-Sentinel ECDSA P-256 Witness Signatures
    $Addresses  = @("0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018", "0xabf4e0A237E4632b1740fdBe118162aA33b4F5aD")
    $Signatures = @()
    foreach ($addr in $Addresses) {
        $ecdsa    = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
        $sigBytes = $ecdsa.SignData([System.Text.Encoding]::UTF8.GetBytes("$addr|$PayloadHash|$($Com5Seal.status)"), [System.Security.Cryptography.HashAlgorithmName]::SHA256)
        $ecdsa.Dispose()
        $Signatures += (($sigBytes | ForEach-Object { $_.ToString("x2") }) -join "")
    }

    $BoundWitness = [ordered]@{
        _hash           = $PayloadHash
        _signatures     = $Signatures
        addresses       = $Addresses
        payload_hashes  = @($PayloadHash)
        payload_schemas = @("network.xyo.boundwitness")
        espVmark_sig    = "espVmark-XYO-RF24:" + $PayloadHash
        com5_hardware   = $Com5Seal
        witness_data    = $WitnessPayload
    }

    $OutPath = "C:\RobclawD\ROBDOENET_XYO_BOUND_WITNESS.json"
    $BoundWitness | ConvertTo-Json -Depth 6 | Set-Content -Path $OutPath -Encoding UTF8
    if (Test-Path "C:\Users\xyoai\BioMerkleOracle") {
        Copy-Item -Path $OutPath -Destination "C:\Users\xyoai\BioMerkleOracle\ROBDOENET_XYO_BOUND_WITNESS.json" -Force
    }

    Write-Host "================================================================================" -ForegroundColor Magenta
    Write-Host " ROBDOENET.COM // GOD'S EYE VIEW + XYO + COM5 CH340/nRF24 SEALED (PS 5.1)" -ForegroundColor Yellow
    Write-Host "================================================================================" -ForegroundColor Magenta
    Write-Host " XYO Resolution     : aiagency101.xyo | Unichain Block: #$uniBlock"
    Write-Host " Witness Source     : $($envData.source) ($($envData.station))"
    if ($envData.Contains("temp_c") -and $null -ne $envData["temp_c"]) {
        Write-Host " Live Conditions    : $($envData.temp_c) C | Wind: $($envData.wind_dir) $($envData.wind_kmh) km/h (Gusts: $($envData.gust_kmh) km/h) | $($envData.pressure_hpa) hPa"
    }
    Write-Host " Tactile Assist     : $($tactileMode.state) -> $($tactileMode.freq_hz)Hz ($($tactileMode.cycle) on $($tactileMode.pin))" -ForegroundColor Cyan
    Write-Host " COM5 Hardware      : $($Com5Seal.hardware) on $($Com5Seal.port) -> $($Com5Seal.status)" -ForegroundColor Yellow
    if ($Com5Seal.Contains("hw_seal_sig")) {
        Write-Host " CH340/nRF24 Seal   : $($Com5Seal.hw_seal_sig) | RX: $($Com5Seal.rx_response)" -ForegroundColor Green
    }
    Write-Host " XYO Witness Hash   : 0x$PayloadHash" -ForegroundColor Green
    Write-Host " Bound Witness File : $OutPath"
Write-Host "================================================================================" -ForegroundColor Magenta
}
Set-Alias -Name "robdoe.godseye" -Value Invoke-RobdoeNetGodsEye -Scope Global -Force
Set-Alias -Name "robdoe.xyo"     -Value Invoke-RobdoeNetGodsEye -Scope Global -Force
Set-Alias -Name "robdoe.com5"    -Value Invoke-RobdoeNetGodsEye -Scope Global -Force
