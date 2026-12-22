Add-Type -AssemblyName System.Windows.Forms
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = "Continue"

$RepoPath = "C:\bitcoin-erc721"
$RobPath  = "C:\RobclawD"
$OutSeal  = Join-Path $RepoPath "STRING_THEORY_72CRAWLER_1OF1_SEAL.json"

# 1. Build 72 Internal & Ecosystem Crawler Targets (1-to-1 mapped to the 72 Strings)
$BaseTargets = @(
    "http://127.0.0.1:31337",
    "http://127.0.0.1:31334",
    "http://34.68.218.70",
    "http://34.42.100.71",
    "https://robertdoe.pw",
    "https://romanticio.com",
    "https://romanticio.info",
    "https://romanticio.link",
    "https://soakdoe.pw",
    "https://surchargedoe.pw",
    "https://theonlyio.com",
    "https://theonlyio.info",
    "https://theonlyio.link",
    "https://web3io.pw",
    "https://opentimestamps.org",
    "https://opentimestamps.org",
    "https://eternitywall.com",
    "https://catallaxy.com"
)

# Add local repo JSON/Solidity/Vyper artifacts as internal file:// crawler targets up to 72 total
$LocalFiles = @(Get-ChildItem -Path $RepoPath, $RobPath -File -ErrorAction SilentlyContinue | Select-Object -First 60)
$CrawlerTargets = New-Object System.Collections.Generic.List[PSObject]

for ($i = 1; $i -le 72; $i++) {
    if ($i -le $BaseTargets.Count) {
        $CrawlerTargets.Add([PSCustomObject]@{ Id = $i; Type = "HTTP/RPC"; Target = $BaseTargets[$i - 1] })
    } else {
        $fIdx = ($i - $BaseTargets.Count - 1) % [Math]::Max(1, $LocalFiles.Count)
        $fObj = if ($LocalFiles.Count -gt 0) { $LocalFiles[$fIdx].FullName } else { $RepoPath }
        $CrawlerTargets.Add([PSCustomObject]@{ Id = $i; Type = "LOCAL_FS"; Target = $fObj })
    }
}

# 2. Launch 72 Parallel Background Crawler Workers via .NET RunspacePool
Write-Host "`n=== INITIALIZING 72 PARALLEL INTERNAL/ECOSYSTEM WEB CRAWLERS ===" -ForegroundColor Cyan
$Pool = [RunspaceFactory]::CreateRunspacePool(1, 24)
$Pool.Open()

$CrawlerScript = {
    param($Id, $Type, $Target)
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $sw  = [System.Diagnostics.Stopwatch]::StartNew()
    $status = "OFFLINE"
    $digest = "0x0000000000000000"

    try {
        if ($Type -eq "HTTP/RPC") {
            if ($Target -match "127\.0\.0\.1") {
                $res = Invoke-RestMethod -Uri $Target -Method Post -Body '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' -ContentType "application/json" -TimeoutSec 2 -ErrorAction Stop
                $status = "RPC_LIVE($($res.result))"
                $bytes  = [System.Text.Encoding]::UTF8.GetBytes("$Target|$($res.result)")
            } else {
                $resp   = Invoke-WebRequest -Uri $Target -Method Get -TimeoutSec 4 -UseBasicParsing -ErrorAction Stop
                $status = "HTTP_$($resp.StatusCode)"
                $bytes  = [System.Text.Encoding]::UTF8.GetBytes("$Target|$($resp.StatusCode)|$($resp.Content.Length)")
            }
            $digest = "0x" + (($sha.ComputeHash($bytes)[0..7] | ForEach-Object { $_.ToString("x2") }) -join '')
        } else {
            if (Test-Path $Target) {
                $raw    = [System.IO.File]::ReadAllBytes($Target)
                $digest = "0x" + (($sha.ComputeHash($raw)[0..7] | ForEach-Object { $_.ToString("x2") }) -join '')
                $status = "INDEXED($($raw.Length)B)"
            }
        }
    } catch {
        $status = "TIMEOUT/CLOSED"
        $bytes  = [System.Text.Encoding]::UTF8.GetBytes("$Target|ERR")
        $digest = "0x" + (($sha.ComputeHash($bytes)[0..7] | ForEach-Object { $_.ToString("x2") }) -join '')
    } finally {
        $sw.Stop()
        $sha.Dispose()
    }

    return [PSCustomObject]@{
        crawler_id = $Id
        type       = $Type
        target     = $Target
        status     = $status
        latency_ms = $sw.ElapsedMilliseconds
        digest     = $digest
    }
}

$Jobs = @()
foreach ($ct in $CrawlerTargets) {
    $ps = [PowerShell]::Create().AddScript($CrawlerScript).AddArgument($ct.Id).AddArgument($ct.Type).AddArgument($ct.Target)
    $ps.RunspacePool = $Pool
    $Jobs += [PSCustomObject]@{ Pipe = $ps; Handle = $ps.BeginInvoke() }
}

$CrawlerResults = @()
foreach ($j in $Jobs) {
    $CrawlerResults += $j.Pipe.EndInvoke($j.Handle)
    $j.Pipe.Dispose()
}
$Pool.Close()
$Pool.Dispose()

$CrawlerMap = @{}
foreach ($cr in $CrawlerResults) { $CrawlerMap[$cr.crawler_id] = $cr }
$LiveCount = @($CrawlerResults | Where-Object { $_.status -match "LIVE|HTTP_200|INDEXED" }).Count
Write-Host ("  [OK] 72/72 Crawlers Completed ({0}/72 Active & Indexed)" -f $LiveCount) -ForegroundColor Green
Start-Sleep -Milliseconds 700

# 3. 14 Color-Coded Chakra Alignment Spectrum mapped across all 72 Strings + 72 Crawlers
$Spectrum = @(
    @{ Name = "Earth Star";    Hex = "#4A2C2A"; Color = "DarkRed" },
    @{ Name = "Root";          Hex = "#E53935"; Color = "Red" },
    @{ Name = "Sacral";        Hex = "#FB8C00"; Color = "DarkYellow" },
    @{ Name = "Solar Plexus";  Hex = "#FDD835"; Color = "Yellow" },
    @{ Name = "Higher Solar";  Hex = "#C0CA33"; Color = "Yellow" },
    @{ Name = "Heart";         Hex = "#43A047"; Color = "Green" },
    @{ Name = "Higher Heart";  Hex = "#00ACC1"; Color = "Cyan" },
    @{ Name = "Throat";        Hex = "#1E88E5"; Color = "Blue" },
    @{ Name = "Alta Major";    Hex = "#3949AB"; Color = "DarkBlue" },
    @{ Name = "Third Eye";     Hex = "#5E35B1"; Color = "DarkMagenta" },
    @{ Name = "Crown";         Hex = "#8E24AA"; Color = "Magenta" },
    @{ Name = "Soul Star";     Hex = "#F48FB1"; Color = "Magenta" },
    @{ Name = "Universal";     Hex = "#ECEFF1"; Color = "White" },
    @{ Name = "Source / Gold"; Hex = "#FFD54F"; Color = "Yellow" }
)

$Glyphs     = " .'`^,:;Il!i><~+_-?][}{1)(|/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@$"
$GlyphLen   = $Glyphs.Length
$Width      = 58
$FrameCount = 0
$LastCapture = @()
$LastSensor  = @{ X = 0; Y = 0 }

[Console]::CursorVisible = $false
Clear-Host

try {
    while ($true) {
        $FrameCount++
        $pt = [System.Windows.Forms.Cursor]::Position
        $vx = $pt.X
        $vy = $pt.Y
        $LastSensor = @{ X = $vx; Y = $vy }
        $phase = ($FrameCount * 0.42) + (($vx * 0.004) + ($vy * 0.006))

        [Console]::SetCursorPosition(0, 0)

        Write-Host "=======================================================================================================================" -ForegroundColor Cyan
        Write-Host (" ROBDOENET 1-OF-1 | 72 INTERNAL CRAWLERS + 72 COLOR STRING FIELD | LIVE: {0}/72 | SENSOR X={1,-4} Y={2,-4} | FR #{3,-5} [CTRL+C]" -f $LiveCount, $vx, $vy, $FrameCount) -ForegroundColor White
        Write-Host " ANCHORS: 07/01 & 13/03 | ELEMENTS: EARTH [01-18] | WIND [19-36] | WATER [37-54] | FIRE [55-72]" -ForegroundColor Yellow
        Write-Host "=======================================================================================================================" -ForegroundColor Cyan

        $currentFrame = New-Object System.Collections.Generic.List[PSObject]

        for ($s = 1; $s -le 72; $s++) {
            $bandIdx = [int][Math]::Min(13, [Math]::Floor((($s - 1) / 72.0) * 14))
            $band    = $Spectrum[$bandIdx]
            $elemTag = if ($s -le 18) { "EARTH" } elseif ($s -le 36) { "WIND " } elseif ($s -le 54) { "WATER" } else { "FIRE " }
            $cr      = $CrawlerMap[$s]
            $latMod  = ($cr.latency_ms % 50) * 0.02

            $sb    = New-Object System.Text.StringBuilder
            $freq1 = 0.08 + ($s * 0.0065)
            $freq2 = 0.05 + ((72 - $s) * 0.004)

            for ($x = 0; $x -lt $Width; $x++) {
                $w1   = [Math]::Sin(($x * $freq1) + $phase + ($s * 0.22) + $latMod)
                $w2   = [Math]::Cos(($x * $freq2) - ($phase * 1.15) + ($vy * 0.008))
                $w3   = [Math]::Sin((($x - ($Width / 2.0)) * 0.12) + ($vx * 0.008))
                $amp  = (($w1 + $w2 + $w3) + 3.0) / 6.0
                $gIdx = [int][Math]::Min($GlyphLen - 1, [Math]::Max(0, [Math]::Floor($amp * $GlyphLen)))
                [void]$sb.Append($Glyphs[$gIdx])
            }

            $waveStr = $sb.ToString()
            $stShort = $cr.status.PadRight(15).Substring(0, 15)
            Write-Host (" [{0:D2}|{1}|{2,-13}|C{0:D2}:{3}] {4}" -f $s, $elemTag, $band.Name, $stShort, $waveStr) -ForegroundColor $band.Color

            $currentFrame.Add([PSCustomObject]@{
                string_id      = $s
                crawler_id     = "CRAWLER-{0:D2}" -f $s
                crawler_target = $cr.target
                crawler_status = $cr.status
                crawler_digest = $cr.digest
                element        = $elemTag.Trim()
                band           = $band.Name
                hex_color      = $band.Hex
                waveform       = $waveStr
            })
        }

        Write-Host "=======================================================================================================================" -ForegroundColor Cyan
        $LastCapture = @($currentFrame)
        Start-Sleep -Milliseconds 55
    }
}
finally {
    [Console]::CursorVisible = $true
    $NowUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")

    if ($LastCapture.Count -gt 0) {
        $nft72Seal = [ordered]@{
            schema           = "ROBDOENET-ERC721-72CRAWLER-72STRING-1OF1-V3"
            captured_utc     = $NowUtc
            captured_frame   = $FrameCount
            sensor_vector    = $LastSensor
            crawlers_active  = $LiveCount
            crawlers_total   = 72
            token_id         = 1
            supply           = "1-of-1"
            owner_wallet     = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018"
            anchors          = @("07/01", "13/03")
            strings_and_crawlers = $LastCapture
        }

        $nft72Seal | ConvertTo-Json -Depth 6 | Set-Content -Path $OutSeal -Encoding UTF8 -Force
        $h256 = (Get-FileHash -Path $OutSeal -Algorithm SHA256).Hash.ToLower()
        $h512 = (Get-FileHash -Path $OutSeal -Algorithm SHA512).Hash.ToLower()
        Set-Content -Path "$OutSeal.sha256" -Value $h256 -NoNewline -Encoding ASCII -Force
        Set-Content -Path "$OutSeal.sha512" -Value $h512 -NoNewline -Encoding ASCII -Force

        Write-Host "`n`n[CTRL+C CAPTURED & SEALED] Frame #$FrameCount | Active Crawlers: $LiveCount/72 | Sensor X=$($LastSensor.X), Y=$($LastSensor.Y)" -ForegroundColor Green
        Write-Host "[FILE]   $OutSeal" -ForegroundColor White
        Write-Host "[SHA256] $h256" -ForegroundColor Cyan
        Write-Host "[SHA512] $h512`n" -ForegroundColor Magenta
    }
}
