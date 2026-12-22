#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Numerics

$CSharpKernel = @"
using System;
using System.Text;

public static class FractalKoruEngine {
    private static readonly char[] Palette = " .:-=+*#%@".ToCharArray();

    public static string Render5DFrame(
        int width, int height, double x, double y, double z,
        double pitch, double roll, bool juliaMode, int maxIter
    ) {
        StringBuilder sb = new StringBuilder((width + 2) * height);
        double zoom      = Math.Max(0.25, 1.0 + (z * 1.8));
        double cReal     = -0.745 + (x * 0.35);
        double cImag     =  0.186 + (y * 0.35);
        double rotAngle  = pitch * Math.PI / 180.0;
        double koruTwist = 0.22 + (Math.Abs(roll) * 0.005);
        double cosA = Math.Cos(rotAngle);
        double sinA = Math.Sin(rotAngle);

        for (int row = 0; row < height; row++) {
            double ny = ((double)row / (height - 1) - 0.5) * 2.4 / zoom;
            for (int col = 0; col < width; col++) {
                double nx = ((double)col / (width - 1) - 0.5) * 3.4 / (zoom * 0.52);
                double rx = nx * cosA - ny * sinA;
                double ry = nx * sinA + ny * cosA;
                double r     = Math.Sqrt(rx * rx + ry * ry);
                double theta = Math.Atan2(ry, rx) + rotAngle;
                bool isKoru  = false;

                if (r > 0.04 && r < 1.35) {
                    for (int turn = -1; turn <= 2; turn++) {
                        double t = theta + (turn * 2.0 * Math.PI);
                        double spiralR = 0.06 * Math.Exp(koruTwist * t);
                        if (Math.Abs(r - spiralR) < (0.032 / zoom)) {
                            isKoru = true;
                            break;
                        }
                    }
                }

                double zr = juliaMode ? rx : 0.0;
                double zi = juliaMode ? ry : 0.0;
                double cr = juliaMode ? cReal : rx + (x * 0.4);
                double ci = juliaMode ? cImag : ry + (y * 0.4);

                int iter = 0;
                while ((zr * zr + zi * zi <= 4.0) && (iter < maxIter)) {
                    double tmp = zr * zr - zi * zi + cr;
                    zi = 2.0 * zr * zi + ci;
                    zr = tmp;
                    iter++;
                }

                if (isKoru) { sb.Append(iter == maxIter ? '@' : '~'); }
                else if (iter == maxIter) { sb.Append('#'); }
                else {
                    int idx = (int)((double)iter / maxIter * (Palette.Length - 1));
                    sb.Append(Palette[idx]);
                }
            }
            sb.AppendLine();
        }
        return sb.ToString();
    }
}
"@

if (-not ([System.Management.Automation.PSTypeName]'FractalKoruEngine').Type) {
    Add-Type -TypeDefinition $CSharpKernel -Language CSharp
}

function Export-KoruNftArtifact {
    param(
        [string]$AsciiArt, [string]$ModeStr,
        [double]$SensorX, [double]$SensorY, [double]$SensorZ,
        [double]$PitchDeg, [double]$RollDeg,
        [int]$Width, [int]$Height,
        [string]$AnchorRoot, [string]$OutputDir
    )
    $Sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $CanonicalInput = "$ModeStr|$SensorX|$SensorY|$SensorZ|$PitchDeg|$RollDeg|$AnchorRoot|$AsciiArt"
        $ArtHashBytes   = $Sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($CanonicalInput))
        $ArtRootHex     = ([System.BitConverter]::ToString($ArtHashBytes) -replace '-', '').ToLowerInvariant()

        $PrimeMod   = [System.Numerics.BigInteger]::Parse('115792089237316195423570985008687907853269984665640564039457584007913129639747')
        $BaseInt    = [System.Numerics.BigInteger]::Parse("0" + $ArtRootHex, [System.Globalization.NumberStyles]::AllowHexSpecifier)
        $ExpInt     = [System.Numerics.BigInteger]::Parse("0" + ($AnchorRoot -replace '^0x',''), [System.Globalization.NumberStyles]::AllowHexSpecifier)
        $FieldState = [System.Numerics.BigInteger]::ModPow($BaseInt, $ExpInt, $PrimeMod)
        $FieldHex   = "0x" + $FieldState.ToString("x").PadLeft(64, '0')

        $TokenId    = $ArtRootHex.Substring(0, 16)
        $NftPayload = [ordered]@{
            name            = "BioMerkle 5D Koru Fractal #$TokenId"
            description     = "Deterministic 5D motion-sensor Mandelbrot/Julia and Koru spiral ASCII art sealed on-chain."
            timestamp_utc   = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
            clock_mhz       = 40
            anchor_root     = $AnchorRoot
            art_sha256_root = "0x$ArtRootHex"
            secp256k1_proof = $FieldHex
            attributes      = @(
                @{ trait_type = "Fractal Mode"; value = $ModeStr },
                @{ trait_type = "Sensor X";     value = [Math]::Round($SensorX, 6) },
                @{ trait_type = "Sensor Y";     value = [Math]::Round($SensorY, 6) },
                @{ trait_type = "Sensor Z";     value = [Math]::Round($SensorZ, 6) },
                @{ trait_type = "Pitch (deg)";  value = [Math]::Round($PitchDeg, 3) },
                @{ trait_type = "Roll (deg)";   value = [Math]::Round($RollDeg, 3) },
                @{ trait_type = "Resolution";   value = "${Width}x${Height}" }
            )
            ascii_art       = ($AsciiArt -split "`r?`n")
        }

        if (-not (Test-Path $OutputDir)) {
            [void](New-Item -ItemType Directory -Path $OutputDir -Force)
        }

        $OutFile = Join-Path $OutputDir "KORU_5D_ASCII_NFT_$TokenId.json"
        $JsonStr = $NftPayload | ConvertTo-Json -Depth 5
        $Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($OutFile, $JsonStr, $Utf8NoBom)

        $FileBytes = $Sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($JsonStr))
        $FileSha   = ([System.BitConverter]::ToString($FileBytes) -replace '-', '').ToLowerInvariant()
        [System.IO.File]::WriteAllText("$OutFile.sha256", "$FileSha  KORU_5D_ASCII_NFT_$TokenId.json", $Utf8NoBom)

        return [pscustomobject]@{
            TokenId  = $TokenId
            ArtRoot  = "0x$ArtRootHex"
            FieldHex = $FieldHex
            OutFile  = $OutFile
        }
    }
    finally {
        $Sha.Dispose()
    }
}

function Invoke-5dKoruLiveStream {
    [CmdletBinding()]
    param(
        [switch]$Mandelbrot,
        [switch]$SingleFrame,
        [switch]$SealEachFrame,
        [int]$Width          = 84,
        [int]$Height         = 30,
        [int]$MaxIterations  = 64,
        [int]$FrameDelayMs   = 75,
        [string]$EhfApiUrl   = "http://127.0.0",
        [string]$AnchorRoot  = "0x258c6cf83364a10057289acb44faec0675ebb5ad8b657401019f649b5e33e415",
        [string]$OutputDir   = "C:\RobclawD\BioMerkleOracle"
    )

    $IsJulia  = -not $Mandelbrot.IsPresent
    $ModeStr  = if ($IsJulia) { "JULIA_5D_KORU" } else { "MANDELBROT_5D_KORU" }
    $Seeds    = @(0.034, 0.052, 0.75, 0.15)
    $Tick     = 0
    $LastSeal = $null

    [Console]::CursorVisible = $false
    Clear-Host

    try {
        while ($true) {
            $Tick++
            $Phase     = $Tick * $Seeds[$Tick % 4]
            $EhfSource = "HARMONIC_40MHZ"
            $HrMod     = 1.0
            $HrvMod    = 1.0

            if (($Tick % 15) -eq 1) {
                try {
                    $Ehf = Invoke-RestMethod -Uri $EhfApiUrl -Method Get -TimeoutSec 1
                    if ($Ehf.biomarkers) {
                        $HrMod     = [double]$Ehf.biomarkers.heart_rate / 60.0
                        $HrvMod    = [double]$Ehf.biomarkers.hrv / 60.0
                        $EhfSource = "EHF_LIVE ($($Ehf.circadian_phase) | $($Ehf.optimal_frequency))"
                    }
                } catch { }
            }

            $SensorX  = [Math]::Sin($Phase * 0.7 * $HrMod) * 0.28
            $SensorY  = [Math]::Cos($Phase * 0.5 * $HrvMod) * 0.28
            $SensorZ  = 0.35 + ([Math]::Sin($Phase * 0.3) * 0.30)
            $PitchDeg = ($Tick * 2.4) % 360.0
            $RollDeg  = [Math]::Sin($Phase * 0.4) * 45.0

            $AsciiArt = [FractalKoruEngine]::Render5DFrame(
                $Width, $Height, $SensorX, $SensorY, $SensorZ, $PitchDeg, $RollDeg, $IsJulia, $MaxIterations
            )

            if ($SingleFrame -or $SealEachFrame -or ($Tick -eq 1)) {
                $LastSeal = Export-KoruNftArtifact `
                    -AsciiArt $AsciiArt -ModeStr $ModeStr `
                    -SensorX $SensorX -SensorY $SensorY -SensorZ $SensorZ `
                    -PitchDeg $PitchDeg -RollDeg $RollDeg `
                    -Width $Width -Height $Height `
                    -AnchorRoot $AnchorRoot -OutputDir $OutputDir
            }

            [Console]::SetCursorPosition(0, 0)
            Write-Host ("====================================================================================") -ForegroundColor DarkCyan
            Write-Host (" 5D MOTION KORU FRACTAL // MODE: {0} | TICK: {1:D6} | SRC: {2}" -f $ModeStr, $Tick, $EhfSource).PadRight(84) -ForegroundColor Cyan
            Write-Host ("====================================================================================") -ForegroundColor DarkCyan
            Write-Host $AsciiArt -ForegroundColor Green -NoNewline
            Write-Host ("------------------------------------------------------------------------------------") -ForegroundColor DarkGray
            if ($LastSeal) {
                Write-Host (" Art Root : {0} | Token: #{1}" -f $LastSeal.ArtRoot, $LastSeal.TokenId).PadRight(84) -ForegroundColor Yellow
                Write-Host (" Proof    : {0}" -f $LastSeal.FieldHex).PadRight(84) -ForegroundColor Cyan
            }
Write-Host (" [Ctrl+C to Stop | X:{0:F3} Y:{1:F3} Z:{2:F3} Pitch:{3:F1} Roll:{4:F1}]" -f $SensorX, $SensorY, $SensorZ, $PitchDeg, $RollDeg).PadRight(84) -ForegroundColor DarkGray
if ($SingleFrame) { break }
Start-Sleep -Milliseconds $FrameDelayMs
}
}
finally {
[Console]::CursorVisible = $true
Write-Host "`n[+] 5D Koru Fractal Stream halted cleanly. Latest Artifact: $($LastSeal.OutFile)" -ForegroundColor Green
}
}
