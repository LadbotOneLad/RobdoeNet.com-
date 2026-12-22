#Requires -Version 5.1
$ErrorActionPreference = "Stop"

function Get-Sha256([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([System.BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text)))).Replace("-", "").ToLower()
    } finally { $sha.Dispose() }
}

function Invoke-EntropolyAufence {
    param(
        [hashtable]$Doctrine,
        [hashtable]$Field0
    )

    # OUR OFFENSIVE PACKAGES (LT + Tuilagi + Tuisova physics driving the ball)
    $OffensePackages = @{
        core_consensus = @{ Archetype = "TUILAGI_A_GAP_TRUCK";      Mass = 135.0; Vel = 9.0; CG = 0.90 } # Heavy linear momentum
        magnetic_sync  = @{ Archetype = "LAWRENCE_TAYLOR_EDGE_JET"; Mass = 108.0; Vel = 9.9; CG = 0.94 } # Max acceleration & torque
        zha_mesh_link  = @{ Archetype = "TUISOVA_LOW_CG_BARREL";    Mass = 113.0; Vel = 9.6; CG = 0.83 } # Unstoppable post-contact balance
        weak_packet    = @{ Archetype = "PRACTICE_SQUAD_BACK";      Mass = 82.0;  Vel = 7.2; CG = 1.05 } # Low mass/high CG -> gets stuffed
    }

    # 4 DEFENSIVE WALLS WE ARE ATTACKING DOWNFIELD
    $DefensiveWalls = @(
        @{ Down = 1; Defense = "COVER_2_ZONE_WALL";       Resistance_N = 8500.0  },
        @{ Down = 2; Defense = "DOUBLE_A_GAP_BLITZ";      Resistance_N = 9800.0  },
        @{ Down = 3; Defense = "ALL_MADDEN_SPY_STACK";    Resistance_N = 10900.0 },
        @{ Down = 4; Defense = "GOAL_LINE_99_OVL_STAND";  Resistance_N = 11800.0 }
    )

    # D1 -> D2: Snap ball under immutable doctrine
    $Runners = @{}
    foreach ($k in $Field0.Keys) {
        if ($Doctrine[$k] -eq $true -and $OffensePackages.ContainsKey($k)) {
            $Runners[$k] = [double]$Field0[$k]
        }
    }

    $DriveLog = @()
    $PrevHash = ""

    foreach ($wall in $DefensiveWalls) {
        $BrokeThrough = @{}
        $Stuffed      = @()

        foreach ($k in ($Runners.Keys | Sort-Object)) {
            $pkg = $OffensePackages[$k]
            $integrity = $Runners[$k]

            # Offensive Collision Force: F = (m * v / 0.10s) * (1 / CG) * SignalIntegrity
            $Leverage  = 1.0 / $pkg.CG
            $Attack_N  = (($pkg.Mass * $pkg.Vel) / 0.10) * $Leverage * $integrity

            if ($Attack_N -ge $wall.Resistance_N) {
                # Trucked the defender: gain +5% momentum surge for next down
                $BrokeThrough[$k] = [math]::Min(1.0, [math]::Round($integrity * 1.05, 6))
            } else {
                $Stuffed += "$k ($([math]::Round($Attack_N,0))N vs $($wall.Resistance_N)N)"
            }
        }

        $ActiveKeys = @($BrokeThrough.Keys | Sort-Object)
        $Canonical  = "DOWN:$($wall.Down)|DEF:$($wall.Defense)|BROKE:$($ActiveKeys -join ',')|STUFFED:$($Stuffed -join ',')"
        $MetaHash   = Get-Sha256 $Canonical

        $DriveLog += [pscustomobject]@{
            down            = $wall.Down
            defense_wall    = $wall.Defense
            wall_force_N    = $wall.Resistance_N
            broke_through   = $ActiveKeys
            stuffed_at_line = $Stuffed
            meta_entropy    = $MetaHash
        }

        $Runners  = $BrokeThrough
        $PrevHash = $MetaHash

        if ($Runners.Count -eq 0) {
            return [pscustomobject]@{
                drive_result    = "TURNOVER_ON_DOWNS"
                stopped_on_down = $wall.Down
                drive_log       = $DriveLog
            }
        }
    }

    return [pscustomobject]@{
        drive_result       = "TOUCHDOWN_DEFENSE_SHATTERED_ATTRACTOR_LOCKED"
        final_meta_entropy = $PrevHash
        scoring_runners    = $Runners
        drive_log          = $DriveLog
    }
}

# --- EXECUTE OFFENSIVE DRIVE ---
$Doctrine = @{
    core_consensus   = $true
    magnetic_sync    = $true
    zha_mesh_link    = $true
    weak_packet      = $true
    unverified_noise = $false
}

$Field0 = @{
    core_consensus   = 0.94   # Tuilagi (135kg @ 9.0m/s, 0.90m CG) -> ~12,690 N impact force
    magnetic_sync    = 0.92   # LT      (108kg @ 9.9m/s, 0.94m CG) -> ~10,464 N impact force
    zha_mesh_link    = 0.91   # Tuisova (113kg @ 9.6m/s, 0.83m CG) -> ~11,893 N impact force
    weak_packet      = 0.50   # Practice squad -> ~2,811 N (stuffed on Down 1)
    unverified_noise = 0.99   # Stripped pre-snap by doctrine
}

$Result = Invoke-EntropolyAufence -Doctrine $Doctrine -Field0 $Field0
$Result | ConvertTo-Json -Depth 5
