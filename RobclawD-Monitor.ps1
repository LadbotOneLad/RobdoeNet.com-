#Requires -Version 5.1
<#
.SYNOPSIS
    PowerShell 5.1 Live Telemetry Monitor & Home Assistant Bridge for RobclawD
#>

param(
    [string]$ComPort     = "COM5",
    [int]$BaudRate       = 115200,
    [string]$LogDir      = "C:\RobclawD",
    [string]$LocalApi    = "http://localhost:9000/",
    [string]$HaUrl       = "http://homeassistant.local:8123",
    [string]$HaToken     = "", # Paste Home Assistant Long-Lived Access Token to enable HA push
    [switch]$Simulate          # Run with -Simulate to test without locking COM5
)

# Ensure output directory exists
if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
$CsvPath = Join-Path $LogDir ("telemetry_{0}.csv" -f (Get-Date -Format "yyyyMMdd_HHmmss"))

# Regex matching: [00:27:31] C:0001 | ARC: 50.20° | FlowAlignment( 60) | CONS: 66.7% | EX:0 | 95b28447da44f9f8
$Pattern = '^\[(?<Time>\d{2}:\d{2}:\d{2})\]\s+C:(?<Cycle>\d+)\s+\|\s+ARC:\s*(?<Arc>[\d\.]+)°?\s+\|\s+(?<State>[A-Za-z0-9_]+)\(\s*(?<Val>\d+)\)\s+\|\s+CONS:\s*(?<Cons>[\d\.]+)%\s+\|\s+EX:(?<Ex>\d+)\s+\|\s+(?<Hash>[0-9a-fA-F]+)$'

function Push-ToHomeAssistant {
    param($Cycle, $Arc, $State, $StateVal, $Cons, $Ex)
    if ([string]::IsNullOrWhiteSpace($HaToken)) { return }

    $Headers = @{
        "Authorization" = "Bearer $HaToken"
        "Content-Type"  = "application/json"
    }
    $Payload = @{
        state      = $State
        attributes = @{
            friendly_name = "RobclawD Controller"
            cycle         = [int]$Cycle
            arc_deg       = [double]$Arc
            state_value   = [int]$StateVal
            consistency   = [double]$Cons
            exceptions    = [int]$Ex
            hinge_mhz     = 0.052
        }
    } | ConvertTo-Json -Depth 3

    try {
        Invoke-RestMethod -Uri "$HaUrl/api/states/sensor.robclawd_telemetry" -Method Post -Headers $Headers -Body $Payload -TimeoutSec 2 | Out-Null
    } catch {
        Write-Host "  [HA WARN] Failed to push state: $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

function Process-TelemetryLine {
    param([string]$Line, [ref]$LastArc)

    if ($Line -match $Pattern) {
        $Cycle    = [int]$Matches['Cycle']
        $Arc      = [double]$Matches['Arc']
        $State    = $Matches['State']
        $StateVal = [int]$Matches['Val']
        $Cons     = [double]$Matches['Cons']
        $Ex       = [int]$Matches['Ex']
        $Hash     = $Matches['Hash']

        # 1. Integrity & Step Checks
        $HashValid = ($Hash.Length -eq 16)
        $StepDelta = if ($null -ne $LastArc.Value) { [math]::Round(($Arc - $LastArc.Value + 360) % 360, 2) } else { 50.20 }
        $LastArc.Value = $Arc

        # 2. Color-coded Console Telemetry
        $StatusColor = if ($Ex -gt 0 -or -not $HashValid) { "Red" } elseif ($State -eq "DragonWarrior" -and $StateVal -eq 100) { "Green" } else { "Cyan" }
        
        Write-Host ("[{0}] C:{1:D4} | ARC:{2,6:F2}° (Δ{3:F2}°) | {4}({5,3}) | CONS:{6,5:F1}% | EX:{7} | HASH:{8}" -f `
            $Matches['Time'], $Cycle, $Arc, $StepDelta, $State, $StateVal, $Cons, $Ex, $(if ($HashValid) { "OK" } else { "TRUNCATED($($Hash.Length))" })) -ForegroundColor $StatusColor

        # 3. Export structured row to CSV
        [PSCustomObject]@{
            Timestamp   = (Get-Date).ToString("o")
            LogTime     = $Matches['Time']
            Cycle       = $Cycle
            ArcDeg      = $Arc
            StepDelta   = $StepDelta
            State       = $State
            StateValue  = $StateVal
            Consistency = $Cons
            Exceptions  = $Ex
            Hash        = $Hash
            HashValid   = $HashValid
        } | Export-Csv -Path $CsvPath -Append -NoTypeInformation

        # 4. Sync to Home Assistant if token is configured
        Push-ToHomeAssistant -Cycle $Cycle -Arc $Arc -State $State -StateVal $StateVal -Cons $Cons -Ex $Ex
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Line)) {
        Write-Host "[RAW] $Line" -ForegroundColor DarkGray
    }
}

# --- Execution Mode ---
$LastArc = $null
Write-Host "Starting RobclawD Telemetry Engine | CSV: $CsvPath" -ForegroundColor Yellow

if ($Simulate) {
    Write-Host "Running in SIMULATION mode (Ctrl+C to stop)..." -ForegroundColor Magenta
    $c = 1; $a = 50.20
    while ($true) {
        $st = if ($c -lt 4) { "FlowAlignment" } else { "DragonWarrior" }
        $sv = if ($c -lt 4) { 50 + ($c * 10) } else { 100 }
        $fakeHash = -join ((1..16) | ForEach-Object { "{0:x}" -f (Get-Random -Max 16) })
        $simLine = "[{0}] C:{1:D4} | ARC:{2,6:F2}° | {3}({4,3}) | CONS: 66.7% | EX:0 | {5}" -f (Get-Date -Format "HH:mm:ss"), $c, $a, $st, $sv, $fakeHash
        Process-TelemetryLine -Line $simLine -LastArc ([ref]$LastArc)
        $c++; $a = ($a + 50.20) % 360
        Start-Sleep -Seconds 5
    }
} else {
    $Port = New-Object System.IO.Ports.SerialPort $ComPort, $BaudRate, ([System.IO.Ports.Parity]::None), 8, ([System.IO.Ports.StopBits]::One)
    $Port.ReadTimeout = 6000
    try {
        $Port.Open()
        Write-Host "Connected to $ComPort @ $BaudRate baud. Listening (Ctrl+C to exit)..." -ForegroundColor Green
        while ($Port.IsOpen) {
            try {
                $Line = $Port.ReadLine().Trim()
                Process-TelemetryLine -Line $Line -LastArc ([ref]$LastArc)
            } catch [System.TimeoutException] {
                Write-Host "[WARN] No UART frame received in 6s..." -ForegroundColor DarkYellow
            }
        }
    } finally {
        if ($Port.IsOpen) { $Port.Close() }
        $Port.Dispose()
        Write-Host "Serial port $ComPort closed cleanly." -ForegroundColor Yellow
    }
}
