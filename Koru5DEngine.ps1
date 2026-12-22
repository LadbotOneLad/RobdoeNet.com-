Add-Type -AssemblyName System.Numerics

$CSharpKernelV2 = @"
using System;
using System.Text;

public static class FractalKoruEngineV2 {
    private static readonly char[] Palette = " .'`^\",:;Il!i><~+_-?][}{1)(|\\/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@$".ToCharArray();
    private static readonly int[] ChakraAnsi = new int[] { 196, 208, 226, 46, 51, 27, 201 };

    public static string Render5DFrame(
        int width, int height, double x, double y, double z,
        double pitch, double roll, bool juliaMode, int maxIter, bool colorize, out string plainAscii
    ) {
        StringBuilder colorSb = new StringBuilder((width + 16) * height);
        StringBuilder plainSb = new StringBuilder((width + 2) * height);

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
                double magSq = 0.0;
                while (((magSq = zr * zr + zi * zi) <= 16.0) && (iter < maxIter)) {
                    double tmp = zr * zr - zi * zi + cr;
                    zi = 2.0 * zr * zi + ci;
                    zr = tmp;
                    iter++;
                }

                char ch;
                int ansiCode;
                if (isKoru) {
                    ch = (iter == maxIter) ? '@' : '~';
                    ansiCode = 51;
                } else if (iter == maxIter) {
                    ch = '#';
                    ansiCode = 201;
                } else {
                    double smooth = iter + 1.0 - Math.Log(Math.Log(Math.Sqrt(magSq))) / Math.Log(2.0);
                    double norm = Math.Max(0.0, Math.Min(0.9999, smooth / maxIter));
                    int idx = (int)(norm * (Palette.Length - 1));
                    ch = Palette[idx];
                    ansiCode = ChakraAnsi[(int)(norm * 6.999)];
                }

                plainSb.Append(ch);
                if (colorize) {
                    colorSb.Append("\x1b[38;5;").Append(ansiCode).Append('m').Append(ch);
                } else {
                    colorSb.Append(ch);
                }
            }
            if (colorize) colorSb.Append("\x1b[0m");
            colorSb.AppendLine();
            plainSb.AppendLine();
        }
        plainAscii = plainSb.ToString();
        return colorSb.ToString();
    }
}
"@

if (-not ([System.Management.Automation.PSTypeName]'FractalKoruEngineV2').Type) {
    Add-Type -TypeDefinition $CSharpKernelV2 -Language CSharp
}

function Invoke-5dKoruFractalNft {
    param(
        [double]$SensorX = 0.14, [double]$SensorY = -0.22, [double]$SensorZ = 0.35,
        [double]$PitchDeg = 28.0, [double]$RollDeg = 15.0, [switch]$Mandelbrot, [switch]$LiveMotion,
        [int]$Width = 84, [int]$Height = 34, [int]$MaxIterations = 72,
        [string]$AnchorRoot = "0xee468ff9189506e7d78bcc8f4b3f519bb886bd63032ef3f8f5acdc102a4d7e89",
        [string]$OutputDir  = "C:\RobclawD"
    )
    $IsJulia = -not $Mandelbrot.IsPresent
    $Seeds = @(0.034, 0.052, 0.75, 0.15)
    $PlainAscii = ""

    if ($LiveMotion.IsPresent) {
        [Console]::CursorVisible = $false
        $tick = 0
        try {
            while ($true) {
                $arc = ($tick * 18000) % 1296000
                $rad = ($arc / 1296000.0) * 2.0 * [Math]::PI
                $s   = $Seeds[$tick % 4]
                $dx  = $SensorX + ([Math]::Sin($rad + $s) * 0.18)
                $dy  = $SensorY + ([Math]::Cos($rad + $s) * 0.18)
                $dz  = $SensorZ + ([Math]::Sin($rad * 2.0) * 0.25)
                $dp  = ($PitchDeg + ($tick * 4.5)) % 360.0
                $dr  = ($RollDeg + ($tick * 2.25)) % 360.0

                $frame = [FractalKoruEngineV2]::Render5DFrame($Width, $Height, $dx, $dy, $dz, $dp, $dr, $IsJulia, $MaxIterations, $true, [ref]$PlainAscii)
                [Console]::SetCursorPosition(0, 0)
                Write-Host " [5D KORU LIVE MOTION] Arc: $arc / 1296000 | Pitch: $([Math]::Round($dp,1))deg | Ctrl+C to Stop " -ForegroundColor Cyan
                Write-Host $frame -NoNewline
                $tick++
                Start-Sleep -Milliseconds 45
            }
        } finally {
            [Console]::CursorVisible = $true
            Write-Host "`n[!] Live motion halted cleanly (No seal written)." -ForegroundColor Yellow
        }
        return
    }

    $ColorArt = [FractalKoruEngineV2]::Render5DFrame($Width, $Height, $SensorX, $SensorY, $SensorZ, $PitchDeg, $RollDeg, $IsJulia, $MaxIterations, $true, [ref]$PlainAscii)
    Write-Host $ColorArt -NoNewline
}
