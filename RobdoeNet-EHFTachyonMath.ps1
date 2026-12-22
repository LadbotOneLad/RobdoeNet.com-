Add-Type -AssemblyName System.Numerics

function Get-Sha256Hex {
    param([string]$Text)
    $sha   = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $hash  = $sha.ComputeHash($bytes)
    $sha.Dispose()
    return ($hash | ForEach-Object { $_.ToString("x2") }) -join ""
}

function global:Invoke-RobdoeNetEHFTachyon {
    param(
        [double]$MetaMassEv = 1.0,
        [double[]]$BetaSpectrum = @(1.0001, 1.41421356237, 1.61803398875, 2.71828182846, 3.14159265359, 10.0)
    )

    # Exact SI Physical Constants
    $h   = 6.62607015e-34
    $c   = 299792458.0
    $eV  = 1.602176634e-19
    $esc = [char]27

    # 1. EHF SPECTRUM (30 GHz - 300 GHz) PLANCK E = h*f MATRIX
    $ehfFreqsGHz = @(30.0, 40.0, 60.0, 72.0, 144.0, 240.0, 300.0)
    $ehfResults  = foreach ($fGHz in $ehfFreqsGHz) {
        $fHz        = $fGHz * 1e9
        $energyJ    = $h * $fHz
        $energyEv   = $energyJ / $eV
        $wavelength = ($c / $fHz) * 1000.0
        [PSCustomObject]@{
            Band_GHz      = "{0:N1} GHz" -f $fGHz
            Wavelength_mm = "{0:N4} mm" -f $wavelength
            Energy_J      = "{0:E6}" -f $energyJ
            Energy_meV    = "{0:N6} meV" -f ($energyEv * 1000.0)
        }
    }

    # 2. COMPLEX-PLANE TACHYON RELATIVISTIC SOLVER (m = i*mu, v > c)
    $muKg      = ($MetaMassEv * $eV) / ($c * $c)
    $imagMass  = New-Object System.Numerics.Complex(0.0, $muKg)
    $cSq       = [System.Numerics.Complex]::new(($c * $c), 0.0)

    $tachyonResults = foreach ($beta in $BetaSpectrum) {
        if ($beta -le 1.0) { continue }

        # Complex Lorentz Factor: gamma = 1 / Sqrt(1 - beta^2)
        $oneMinusBetaSq = New-Object System.Numerics.Complex((1.0 - ($beta * $beta)), 0.0)
        $gammaComplex   = [System.Numerics.Complex]::Reciprocal([System.Numerics.Complex]::Sqrt($oneMinusBetaSq))

        # Relativistic Energy: E = m * c^2 * gamma (resolves to strictly real energy)
        $energyComplex  = $imagMass * $cSq * $gammaComplex
        $energyRealJ    = [Math]::Abs($energyComplex.Real)
        $energyRealEv   = $energyRealJ / $eV

        # Momentum p = (mu * v) / Sqrt(beta^2 - 1) & De Broglie-Planck Frequency f = E / h
        $denom          = [Math]::Sqrt(($beta * $beta) - 1.0)
        $momentumNs     = ($muKg * ($beta * $c)) / $denom
        $freqHz         = $energyRealJ / $h
        $freqTHz        = $freqHz / 1e12
        $coneAngleDeg   = [Math]::Acos(1.0 / $beta) * (180.0 / [Math]::PI)

        [PSCustomObject]@{
            Velocity_c      = "{0:N5}c" -f $beta
            Complex_Gamma   = "{0:N4}i" -f $gammaComplex.Imaginary
            Energy_eV       = "{0:N6} eV" -f $energyRealEv
            Planck_Freq_THz = "{0:N4} THz" -f $freqTHz
            Momentum_Ns     = "{0:E4}" -f $momentumNs
            Cherenkov_Deg   = "{0:N2} deg" -f $coneAngleDeg
        }
    }

    $utcNow = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
    $digest = Get-Sha256Hex -Text (($ehfResults | ConvertTo-Json -Compress) + ($tachyonResults | ConvertTo-Json -Compress) + $utcNow)

    Write-Host "$esc[38;5;51m================================================================================$esc[0m"
    Write-Host "$esc[38;5;226m ROBDOENET.COM // PURE PS 5.1 EHF (E=hf) & COMPLEX TACHYON SOLVER$esc[0m"
    Write-Host "$esc[38;5;51m================================================================================$esc[0m"
    Write-Host " SI Planck Constant (h) : $h J*s | Speed of Light (c): $c m/s"
    Write-Host " Tachyon Meta-Mass (mu) : $MetaMassEv eV/c^2 (m = i*mu on Complex Plane)"
    Write-Host " Math Tensor Seal       : espVmark-EHF:$($digest.Substring(0,24))" -ForegroundColor Green
    Write-Host "$esc[38;5;51m--------------------------------------------------------------------------------$esc[0m"
    Write-Host " [1] EHF QUANTUM ENERGY SPECTRUM (E = h * f):" -ForegroundColor Yellow
    $ehfResults | Format-Table -AutoSize
    Write-Host " [2] SUPERLUMINAL TACHYON KINEMATICS (v = beta*c > c | E = m*c^2*gamma):" -ForegroundColor Magenta
    $tachyonResults | Format-Table -AutoSize
    Write-Host "$esc[38;5;51m================================================================================$esc[0m"
}

Set-Alias -Name "robdoe.tachyon" -Value Invoke-RobdoeNetEHFTachyon -Scope Global -Force
Set-Alias -Name "robdoe.ehf"     -Value Invoke-RobdoeNetEHFTachyon -Scope Global -Force
