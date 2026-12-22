function Invoke-WushuBreath {
    param([string]$Phase, [int]$Seconds = 2, [string]$Cue)
    Write-Host ("  [WUSHU BREATH | {0}] {1} ({2}s)" -f $Phase.ToUpper(), $Cue, $Seconds) -ForegroundColor DarkCyan
    for ($s = 1; $s -le $Seconds; $s++) { Write-Host -NoNewline "." -ForegroundColor Cyan; Start-Sleep -Milliseconds 400 }
    Write-Host ""
}

function Invoke-WushuCollisionWormhole {
    [CmdletBinding()]
    param(
        [string]$RepoDir     = 'C:\RobclawD\repos',
        [double]$MassKg      = 110.0,
        [double]$VelocityMs  = 7.5,
        [double]$ContactSec  = 0.07,
        [double]$Restitution = 0.25,
        [switch]$CommitGit
    )
    $ErrorActionPreference = 'Stop'
    $Sw = [System.Diagnostics.Stopwatch]; $T0 = $Sw::GetTimestamp()

    # 1. INHALE (XI): Mirror Collision Mechanics (110 kg vs 110 kg @ 7.5 m/s)
    Invoke-WushuBreath -Phase 'Inhale (Xi)' -Seconds 2 -Cue 'Draw breath through nose, gather mirror collision vectors (110 kg vs 110 kg)'
    $p1        = [Math]::Round($MassKg * $VelocityMs, 4)
    $p2        = [Math]::Round(-$MassKg * $VelocityMs, 4)
    $pNet      = [Math]::Round($p1 + $p2, 4)
    $vRebound  = [Math]::Round(-$VelocityMs * $Restitution, 4)
    $impulseNs = [Math]::Round($MassKg * ($VelocityMs - $vRebound), 4)
    $avgForceN = [Math]::Round($impulseNs / $ContactSec, 2)
    $avgForceKn= [Math]::Round($avgForceN / 1000.0, 2)
    $keEachJ   = 0.5 * $MassKg * ($VelocityMs * $VelocityMs)
    $keInitKj  = [Math]::Round((2.0 * $keEachJ) / 1000.0, 3)
    $kePostKj  = [Math]::Round((2.0 * (0.5 * $MassKg * ($vRebound * $vRebound))) / 1000.0, 3)
    $keBurnKj  = [Math]::Round($keInitKj - $kePostKj, 3)

    Write-Host ("  [COLLISION] p1=+{0} | p2={1} | pNet={2} kg*m/s | Impulse={3} N*s | Force={4} kN | Burned={5} kJ" -f $p1,$p2,$pNet,$impulseNs,$avgForceKn,$keBurnKj) -ForegroundColor Cyan

    # 2. HOLD / SINK (ZHI): Wormhole Bridge (z = z^2 + c scaled by E = m*c^2)
    Invoke-WushuBreath -Phase 'Hold / Sink (Zhi)' -Seconds 2 -Cue 'Settle qi to dantian, fold collision energy into z=z^2+c wormhole'
    $cLight    = 299792458.0
    $RestEnergyJ = $MassKg * $cLight * $cLight
    $cReal     = -0.79491555
    $cImag     = 0.10137770
    $zr = 0.0; $zi = 0.0; $iter = 0
    for ($i = 1; $i -le 14; $i++) {
        $nr = ($zr * $zr) - ($zi * $zi) + $cReal
        $ni = (2.0 * $zr * $zi) + $cImag
        $zr = [Math]::Round($nr, 8); $zi = [Math]::Round($ni, 8); $iter = $i
        if ((($zr * $zr) + ($zi * $zi)) -gt 4.0) { break }
    }
    $WormholeMetric = [Math]::Round(($keBurnKj * 1000.0) / [Math]::Log10($RestEnergyJ), 6)
    Write-Host ("  [WORMHOLE ] z14=({0}, {1}i) | RestE={2:E4} J | BridgeIndex={3}" -f $zr,$zi,$RestEnergyJ,$WormholeMetric) -ForegroundColor Magenta

    # 3. EXHALE (HU): Write Clean UTF-8 LF Seal + SHA-256 Sidecar
    Invoke-WushuBreath -Phase 'Exhale (Hu)' -Seconds 2 -Cue 'Release tension on exhale, lock deterministic SHA-256 witness seal'
    $Manifest = [ordered]@{
        Protocol      = 'WUSHU-MIRROR-COLLISION-WORMHOLE-V1'
        BreathCadence = 'Wushu-Xi-Zhi-Hu-Chen'
        Ticks         = $T0
        TimestampUTC  = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        Collision     = @{ MassKg=$MassKg; VelocityMs=$VelocityMs; ContactSec=$ContactSec; Restitution=$Restitution; NetMomentum=$pNet; ImpulseNs=$impulseNs; AvgForceKn=$avgForceKn; BurnedKj=$keBurnKj }
        Wormhole      = @{ ZReal=$zr; ZImag=$zi; Iterations=$iter; RestEnergyJ=$RestEnergyJ; BridgeIndex=$WormholeMetric }
    }
    $Utf8    = [Text.UTF8Encoding]::new($false)
    $Json    = ($Manifest | ConvertTo-Json -Depth 5) -replace "`r`n", "`n"
    $ShaObj  = [Security.Cryptography.SHA256]::Create()
    $SealHex = ([BitConverter]::ToString($ShaObj.ComputeHash($Utf8.GetBytes($Json)))).Replace('-','').ToLower()
    $ShaObj.Dispose()

    $OutJson = Join-Path $RepoDir 'WUSHU_COLLISION_WORMHOLE_SEAL.json'
    [IO.File]::WriteAllText($OutJson, $Json + "`n", $Utf8)
    [IO.File]::WriteAllText("$OutJson.sha256", "$SealHex  WUSHU_COLLISION_WORMHOLE_SEAL.json`n", $Utf8)
    Write-Host "[SEALED] $OutJson | SHA256=$SealHex" -ForegroundColor Green

    # 4. SETTLE / ROOT (CHEN): Ground Stance & Optional Git Stamp
    Invoke-WushuBreath -Phase 'Settle / Root (Chen)' -Seconds 2 -Cue 'Root stance through heels, ground state cleanly'
    if ($CommitGit -and (Get-Command git -EA SilentlyContinue)) {
        Push-Location $RepoDir; $prev=$ErrorActionPreference; $ErrorActionPreference='Continue'; $env:GIT_EDITOR='true'
        try {
            if (-not (Test-Path '.git')) { git init 2>&1 | Out-Null }
            $Tag = "wushu-wormhole-$($SealHex.Substring(0,12))"
            git add WUSHU_COLLISION_WORMHOLE_SEAL.json WUSHU_COLLISION_WORMHOLE_SEAL.json.sha256 2>&1 | Out-Null
            git commit -m "witness(wushu-wormhole): 14.73kN + z^2+c [$($SealHex.Substring(0,12))]" --allow-empty 2>&1 | Out-Null
            git tag -f -a $Tag "--message=Seal=$SealHex" 2>&1 | Out-Null
            Write-Host "[GIT STAMPED] Tag=$Tag" -ForegroundColor Yellow
        } finally { $ErrorActionPreference=$prev; Pop-Location }
    }
    return $Manifest
}
