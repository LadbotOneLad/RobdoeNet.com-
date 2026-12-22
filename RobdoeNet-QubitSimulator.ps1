$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Numerics

function Get-Sha256Hex {
    param([string]$Text)
    $sha   = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $hash  = $sha.ComputeHash($bytes)
    $sha.Dispose()
    return ($hash | ForEach-Object { $_.ToString("x2") }) -join ""
}

function global:Invoke-RobdoeNetQubit {
    param(
        [int]$NumQubits = 4,
        [int]$Shots     = 2048
    )

    $dim      = [int][Math]::Pow(2, $NumQubits)
    $state    = New-Object System.Numerics.Complex[] $dim
    $state[0] = [System.Numerics.Complex]::One

    $invSqrt2 = 1.0 / [Math]::Sqrt(2.0)
    for ($i = 0; $i -lt $dim; $i += 2) {
        $a = $state[$i]
        $b = $state[$i + 1]
        $state[$i]     = ($a + $b) * $invSqrt2
        $state[$i + 1] = ($a - $b) * $invSqrt2
    }

    for ($q = 1; $q -lt $NumQubits; $q++) {
        $bitMask = 1 -shl $q
        for ($i = 0; $i -lt $dim; $i++) {
            if ((($i -band 1) -eq 1) -and (($i -band $bitMask) -eq 0)) {
                $targetIdx = $i -bor $bitMask
                $tmp = $state[$i]
                $state[$i] = $state[$targetIdx]
                $state[$targetIdx] = $tmp
            }
        }
    }

    $rng    = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
    $buf    = New-Object byte[] 8
    $counts = @{}

    for ($s = 0; $s -lt $Shots; $s++) {
        $rng.GetBytes($buf)
        $u = ([BitConverter]::ToUInt64($buf, 0) / [double][UInt64]::MaxValue)
        $cumProb = 0.0
        for ($i = 0; $i -lt $dim; $i++) {
            $prob = [Math]::Pow($state[$i].Magnitude, 2)
            $cumProb += $prob
            if ($u -le $cumProb -or $i -eq ($dim - 1)) {
                $ket = "|" + [Convert]::ToString($i, 2).PadLeft($NumQubits, '0') + ">"
                $counts[$ket] = [int]$counts[$ket] + 1
                break
            }
        }
    }
    $rng.Dispose()

    $utcNow = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
    $tableRows = @(
        $counts.GetEnumerator() | Sort-Object Name | ForEach-Object {
            [ordered]@{
                Eigenstate  = $_.Key
                Shots       = $_.Value
                Probability = [Math]::Round(($_.Value / $Shots) * 100.0, 2)
            }
        }
    )

    $SealObject = [ordered]@{
        anchor_node       = "robdoenet.com"
        entity            = "ROBDOE PTY TLD"
        timestamp_utc     = $utcNow
        num_qubits        = $NumQubits
        hilbert_dimension = $dim
        shots             = $Shots
        entanglement      = "GHZ_MAXIMAL_SUPERPOSITION"
        eigenstates       = $tableRows
    }

    $Canonical = $SealObject | ConvertTo-Json -Depth 5 -Compress
    $StateHash = Get-Sha256Hex -Text $Canonical
    $SealObject["qubit_seal_sig"] = "espVmark-QUBIT:" + $StateHash

    $OutSeal = "C:\RobclawD\ROBDOENET_QUBIT_STATE_SEAL.json"
    $SealJson = $SealObject | ConvertTo-Json -Depth 5
    $SealJson | Set-Content -Path $OutSeal -Encoding UTF8

    if (Test-Path "C:\Users\xyoai\BioMerkleOracle") {
        $SealJson | Set-Content -Path "C:\Users\xyoai\BioMerkleOracle\ROBDOENET_QUBIT_STATE_SEAL.json" -Encoding UTF8
    }

    $LedgerFile = "C:\RobclawD\Matrix-Ledger\MATRIX_JURY_LOGS.json"
    if (Test-Path (Split-Path -Parent $LedgerFile)) {
        $logLine = ([ordered]@{ time = $utcNow; event = "QUBIT_COLLAPSE_SEALED"; qubits = $NumQubits; shots = $Shots; sig = $StateHash } | ConvertTo-Json -Compress)
        Add-Content -Path $LedgerFile -Value $logLine -Encoding UTF8
    }

    $esc = [char]27
    Write-Host "$esc[38;5;51m================================================================================$esc[0m"
    Write-Host "$esc[38;5;82m ROBDOENET.COM // PERMANENT $NumQubits-QUBIT GHZ STATE-VECTOR SEALED (PS 5.1)$esc[0m"
    Write-Host "$esc[38;5;51m================================================================================$esc[0m"
    Write-Host " Hilbert Space Dim  : 2^$NumQubits = $dim Complex Amplitudes | Shots: $Shots"
    Write-Host " Quantum State Seal : espVmark-QUBIT:$($StateHash.Substring(0,24))..." -ForegroundColor Green
    Write-Host " Saved & Mirrored   : $OutSeal"
    Write-Host "$esc[38;5;51m--------------------------------------------------------------------------------$esc[0m"
    $tableRows | ForEach-Object { [PSCustomObject]$_ } | Format-Table -AutoSize
    Write-Host "$esc[38;5;51m================================================================================$esc[0m"
}

Set-Alias -Name "robdoe.qubit" -Value Invoke-RobdoeNetQubit -Scope Global -Force
