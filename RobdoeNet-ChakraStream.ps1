[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Numerics
. "C:\RobclawD\RobdoeNet-Web3Telemetry.ps1"

function Get-Sha256Hex {
    param([string]$Text)
    $sha   = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $hash  = $sha.ComputeHash($bytes)
    $sha.Dispose()
    return ($hash | ForEach-Object { $_.ToString("x2") }) -join ""
}

$esc = [char]27
$CHAKRAS = @(
    [ordered]@{ n = "Crown";     c = "198" }
    [ordered]@{ n = "Third Eye"; c = "39"  }
    [ordered]@{ n = "Throat";    c = "51"  }
    [ordered]@{ n = "Heart";     c = "82"  }
    [ordered]@{ n = "Solar P.";  c = "226" }
    [ordered]@{ n = "Sacral";    c = "208" }
    [ordered]@{ n = "Root";      c = "196" }
)

$rng           = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
$seedBytes     = New-Object byte[] 16
$cycleCount    = 14
$lastGitStatus = "STANDBY - INITIALIZING SYNC"
$RepoDir       = "C:\RobclawD\Matrix-Ledger"
$BTreeSealPath = "C:\RobclawD\ROBDOENET_BTREE_ROOT_SEAL.json"
$walletCache   = @(
    [ordered]@{ tag = "W1"; label = "Self-Custody"; address = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018"; base_eth = "POLLING"; eth_main = "POLLING" }
    [ordered]@{ tag = "W2"; label = "Self-Custody"; address = "0xabf4e0A237E4632b1740fdBe118162aA33b4F5aD"; base_eth = "POLLING"; eth_main = "POLLING" }
    [ordered]@{ tag = "W3"; label = "Custody Lite"; address = "0x1AE2AF702063d304F8EBAC2153c91D79c62E381c"; base_eth = "POLLING"; eth_main = "POLLING" }
)

try {
    while ($true) {
        $nowUtc    = (Get-Date).ToUniversalTime()
        $tIso      = $nowUtc.ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
        $rng.GetBytes($seedBytes)
        $h         = Get-Sha256Hex -Text (([BitConverter]::ToString($seedBytes)) + $nowUtc.Ticks)
        $secsToday = ($nowUtc.Hour * 3600) + ($nowUtc.Minute * 60) + $nowUtc.Second
        $step      = [Math]::Floor($secsToday * (7200 / 86400)) % 7200

        $osInfo      = Get-CimInstance -ClassName Win32_OperatingSystem
        $totalMemMB  = [Math]::Round($osInfo.TotalVisibleMemorySize / 1024, 0)
        $freeMemMB   = [Math]::Round($osInfo.FreePhysicalMemory / 1024, 0)
        $ramUsagePct = [Math]::Round((($totalMemMB - $freeMemMB) / $totalMemMB) * 100, 1)
        $uptimeSecs  = [Math]::Round(((Get-Date) - $osInfo.LastBootUpTime).TotalSeconds, 0)

        $activeRoot = "UNSEALED"
        if (Test-Path $BTreeSealPath) {
            try {
                $sealObj = Get-Content $BTreeSealPath -Raw | ConvertFrom-Json
                if ($sealObj.robdoenet_merkle_root) { $activeRoot = $sealObj.robdoenet_merkle_root.Substring(0, 18) + "..." }
            } catch {}
        }

        $cycleCount++
        if ($cycleCount -ge 15) {
            $cycleCount = 0
            $walletCache = Get-AllTrackedWallets

            if (Test-Path (Join-Path $RepoDir ".git")) {
                Push-Location $RepoDir
                try {
                    $oversized = @(Get-ChildItem -Recurse -File | Where-Object { $_.FullName -notmatch '\\\.git\\' -and $_.Length -gt 50MB })
                    if ($oversized.Count -eq 0) {
                        git add MATRIX_JURY_LOGS.json 2>$null
                        if (git status --porcelain MATRIX_JURY_LOGS.json) {
                            $sigShort = $h.Substring(0, 8)
                            git commit -m "Ownership Anchor: espVmark_$sigShort" 2>$null | Out-Null
                            git push origin main 2>$null | Out-Null
                            $lastGitStatus = "WITNESSED - BROADCAST SECURED [$($tIso.Substring(11,8))]"
                        } else {
                            $lastGitStatus = "SYNCED - UP TO DATE [$($tIso.Substring(11,8))]"
                        }
                    } else { $lastGitStatus = "HALTED - OVERSIZED FILE (>50MB)" }
                } catch { $lastGitStatus = "LOCAL SEALED - GIT AUTH STANDBY" } finally { Pop-Location }
            } else { $lastGitStatus = "LOCAL LEDGER ACTIVE [$($tIso.Substring(11,8))]" }
        }

        [Console]::Clear()
        Write-Host "$esc[38;5;226m================================================================================$esc[0m"
        Write-Host "$esc[38;5;82m   [ROBDOENET.COM] SOVEREIGN 7-CHAKRA + B-TREE + WEB3 TELEMETRY HUD (PS 5.1)   $esc[0m"
        Write-Host "$esc[38;5;226m================================================================================$esc[0m"
        Write-Host " $esc[33m[OWNER_NODE]$esc[0m   : robdoenet.com        | $esc[33m[ENTITY]$esc[0m    : ROBDOE PTY TLD"
        Write-Host " $esc[33m[ARC_HARMONIC]$esc[0m : $step/7200 Arcs        | $esc[33m[BTREE_ROOT]$esc[0m: $activeRoot"
        Write-Host " $esc[37m[TRUTH_ENGINE]$esc[0m : ATL v8.5.0-OWNER     | $esc[36m[SIG]$esc[0m       : espVmark:$($h.Substring(0,8))"
        Write-Host "$esc[38;5;226m================================================================================$esc[0m"
        Write-Host "     ()--> [$esc[38;5;$($CHAKRAS[0].c)m$($CHAKRAS[0].n.PadRight(9))$esc[0m]       ()--> [$esc[38;5;$($CHAKRAS[1].c)m$($CHAKRAS[1].n.PadRight(9))$esc[0m]         <- SOVEREIGN LOGIC"
        Write-Host " ()--> [$esc[38;5;$($CHAKRAS[2].c)m$($CHAKRAS[2].n.PadRight(9))$esc[0m]   ()--> [$esc[38;5;$($CHAKRAS[3].c)m$($CHAKRAS[3].n.PadRight(9))$esc[0m]   ()--> [$esc[38;5;$($CHAKRAS[4].c)m$($CHAKRAS[4].n.PadRight(9))$esc[0m]   <- STREAM WITNESSED"
        Write-Host "     ()--> [$esc[38;5;$($CHAKRAS[5].c)m$($CHAKRAS[5].n.PadRight(9))$esc[0m]       ()--> [$esc[38;5;$($CHAKRAS[6].c)m$($CHAKRAS[6].n.PadRight(9))$esc[0m]         <- HARDWARE PERMANENT"
        Write-Host "$esc[38;5;226m--------------------------------------------------------------------------------$esc[0m"
        Write-Host " $esc[38;5;196m[CORE]$esc[0m $env:PROCESSOR_ARCHITECTURE | Uptime: ${uptimeSecs}s   $esc[38;5;208m[MEM]$esc[0m ${ramUsagePct}% (${freeMemMB}MB Free)"
        Write-Host " $esc[38;5;198m[GIT ]$esc[0m $esc[38;5;82m$lastGitStatus$esc[0m"
        Write-Host "$esc[38;5;226m--------------------------------------------------------------------------------$esc[0m"
        Write-Host "$esc[33m [LIVE EVM / BASE WALLET TELEMETRY]:$esc[0m"
        foreach ($w in $walletCache) {
            Write-Host ("  [{0}] {1} ({2}) -> ETH: {3} | BASE: {4}" -f $w.tag, $w.address, $w.label, $w.eth_main, $w.base_eth)
        }
        Write-Host "$esc[38;5;226m================================================================================$esc[0m"
        Write-Host "$esc[31m [CTRL+C FOR PROMPT] Commands: robdoenet.com | robdoe.btree | robdoe.wallets | clear$esc[0m"

        $logEntry = ([ordered]@{ time = $tIso; node = "robdoenet.com"; step = $step; sig = $h; btree_root = $activeRoot; wallets = $walletCache } | ConvertTo-Json -Compress -Depth 4)
        Add-Content -Path (Join-Path $RepoDir "MATRIX_JURY_LOGS.json") -Value $logEntry -Encoding UTF8
        Start-Sleep -Seconds 1
    }
} finally { $rng.Dispose() }
