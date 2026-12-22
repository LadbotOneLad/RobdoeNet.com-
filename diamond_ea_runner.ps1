#Requires -Version 5.1
param([switch]$VerifyLedger, [int]$Cycles = 12)
$ErrorActionPreference = "Stop"
. (Join-Path (Get-Location).Path "ea_crawlers_core.ps1")

if ($VerifyLedger) {
    if (Test-LedgerIntegrity) { Write-Host "[VERIFIED] HMAC-SHA256 Chain Intact." -ForegroundColor Green; exit 0 }
    Write-Host "[ALERT] Ledger Tamper Detected!" -ForegroundColor Red; exit 1
}

$D11 = 2.31e-12; $Eps = 3.98e-11; $Thick = 0.005; $Area = 0.04
$Inertia = 0.5 * 450.0 * [math]::Pow(1.25, 2)
$CritRad = [math]::Atan(1.25 / 0.85)

$Ring = @(
    @{ Tag="[WIND ]"; El="WIND";   M=108.0; V=9.9; dt=0.11; C="Cyan"     },
    @{ Tag="  //  "; El="QUARTZ"; M=100.0; V=9.2; dt=0.12; C="DarkGray" },
    @{ Tag="[EARTH]"; El="EARTH";  M=135.0; V=9.0; dt=0.10; C="Green"    },
    @{ Tag="  \\  "; El="QUARTZ"; M=102.0; V=9.3; dt=0.12; C="DarkGray" },
    @{ Tag="[WATER]"; El="WATER";  M=113.0; V=9.6; dt=0.10; C="Blue"     },
    @{ Tag="  //  "; El="QUARTZ"; M=101.0; V=9.1; dt=0.12; C="DarkGray" },
    @{ Tag="[FIRE ]"; El="FIRE";   M=128.0; V=9.7; dt=0.10; C="Red"      },
    @{ Tag="  \\  "; El="QUARTZ"; M=105.0; V=9.4; dt=0.11; C="DarkGray" }
)

function Show-Hut([int]$T, [string]$H, $Tel, [string]$Sig, [double]$F, [double]$V, [string]$St, [string]$Col) {
    $R = for ($i=0; $i -lt 8; $i++) { $Ring[($i+$T)%8] }
    $c1 = $Tel["C1_WIND"]; $c2 = $Tel["C2_EARTH"]; $c3 = $Tel["C3_HOST"]
    Clear-Host
    Write-Host "================================================================================" -ForegroundColor DarkGray
    Write-Host " DIAMOND HUT // EA TELEMETRY CORE | Tick:#$T | Sig:$Sig | Hash:$($H.Substring(0,16))..." -ForegroundColor White
    Write-Host " C1[WIND]:$($c1.Ms)ms | C2[EARTH]:ETH `$$($c2.EthUsd) | C3[HOST]:RAM $($c3.RamPct)% TCP:$($c3.Tcp)" -ForegroundColor Yellow
    Write-Host " Force:$([math]::Round($F,1))N | Quartz:$([math]::Round($V,2))V | Status:$St" -ForegroundColor $Col
    Write-Host "================================================================================`n" -ForegroundColor DarkGray
    Write-Host "                " -NoNewline; Write-Host $R[7].Tag -ForegroundColor $R[7].C -NoNewline; Write-Host "  -------  " -ForegroundColor DarkGray -NoNewline; Write-Host $R[0].Tag -ForegroundColor $R[0].C -NoNewline; Write-Host "  -------  " -ForegroundColor DarkGray -NoNewline; Write-Host $R[1].Tag -ForegroundColor $R[1].C
    Write-Host "                  \            |            /`n                   \       .---^---.       /" -ForegroundColor DarkGray
    Write-Host "            " -NoNewline; Write-Host $R[6].Tag -ForegroundColor $R[6].C -NoNewline; Write-Host " === < " -ForegroundColor DarkGray -NoNewline; Write-Host "DIAMOND HUT" -ForegroundColor White -BackgroundColor DarkBlue -NoNewline; Write-Host " > === " -ForegroundColor DarkGray -NoNewline; Write-Host $R[2].Tag -ForegroundColor $R[2].C
    Write-Host "                   /       '---v---'       \`n                  /            |            \" -ForegroundColor DarkGray
    Write-Host "                " -NoNewline; Write-Host $R[5].Tag -ForegroundColor $R[5].C -NoNewline; Write-Host "  -------  " -ForegroundColor DarkGray -NoNewline; Write-Host $R[4].Tag -ForegroundColor $R[4].C -NoNewline; Write-Host "  -------  " -ForegroundColor DarkGray -NoNewline; Write-Host $R[3].Tag -ForegroundColor $R[3].C
}

$Boot = Read-DualVault; $BaseT = [int]$Boot.tick; $PrevH = [string]$Boot.hash
for ($s = 1; $s -le $Cycles; $s++) {
    $Tick = $BaseT + $s; $Lead = $Ring[$Tick % 8]; $Theta = ($Tick % 8) * ([math]::PI / 4.0)
    $Tel  = Invoke-ThreeCrawlers
    $c1 = $Tel["C1_WIND"]; $c3 = $Tel["C3_HOST"]
    $NetMod  = [math]::Max(0.85, [math]::Min(1.25, 1.0 + ((150.0 - $c1.Ms) / 1000.0)))
    $HostMod = 1.0 + ($c3.RamPct / 400.0)
    $EASig   = if ($c1.Ms -lt 120 -and $c3.RamPct -lt 85) { "LONG_LATTICE_LOCK" } elseif ($c3.RamPct -ge 85) { "DEFENSIVE_HEDGE" } else { "NEUTRAL_HOLD" }
    $Force   = (($Lead.M * $Lead.V) / $Lead.dt) * $NetMod * $HostMod
    $Stress  = ($Force / $Area) * [math]::Max(0.25, [math]::Abs([math]::Cos($Theta)))
    $Volts   = ($D11 * $Stress * $Thick) / $Eps
    $Deflect = 0.5 * (($Force * 0.85) / $Inertia) * [math]::Pow($Lead.dt, 2)

    if ($Deflect -ge $CritRad) {
        $Safe = Read-DualVault; $PrevH = Get-Hmac "$($Safe.hash)|BREACH_RECOVERED|$Tick"
        Write-DualVault -Tick $Tick -Sig $EASig -Hash $PrevH -V $Volts -State "VAULT_RESTORED"
        Show-Hut -T $Tick -H $PrevH -Tel $Tel -Sig $EASig -F $Force -V $Volts -St "SPIKE ABSORBED -> VAULT RESTORED" -Col "Red"
    } else {
        $PrevH = Get-Hmac "$PrevH|$Tick|$EASig|$([math]::Round($Volts,2))"
        Write-DualVault -Tick $Tick -Sig $EASig -Hash $PrevH -V $Volts -State "LATTICE_LOCKED"
        Show-Hut -T $Tick -H $PrevH -Tel $Tel -Sig $EASig -F $Force -V $Volts -St "LOCKED ($($Lead.El))" -Col $Lead.C
    }
    Start-Sleep -Milliseconds 350
}
Write-Host "`n[EA LOCKED] Replay audit anytime: .\diamond_ea_runner.ps1 -VerifyLedger" -ForegroundColor Green
