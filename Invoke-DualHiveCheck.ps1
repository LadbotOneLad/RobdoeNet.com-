[CmdletBinding()]
param(
    [string]$Model = "llama3.2:latest",
    [string]$Endpoint1 = "http://127.0.0",
    [string]$Endpoint2 = "http://127.0.0",
    [double[]]$Seeds = @(0.034, 0.052, 0.75, 0.15),
    [int]$BftNodes = 14
)

$ErrorActionPreference = "Stop"

$Timestamp = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$StatePayload = @{
    framework = "CHON BFT-$BftNodes"
    seeds     = $Seeds
    clock_mhz = 40
    baud      = 115200
    epoch_ms  = $Timestamp
} | ConvertTo-Json -Compress

$SystemPrompt = "You are a deterministic consensus node. Verify the provided JSON state telemetry. Output ONLY a single compact JSON object with keys: status, node_count, seed_sum, verified. Do not explain or apologize."
$UserPrompt   = "Verify CHON BFT-$BftNodes lattice state: $StatePayload"

$Pool = [RunspaceFactory]::CreateRunspacePool(1, 2)
$Pool.Open()

$WorkerScript = {
    param($NodeName, $Uri, $ModelName, $Sys, $Usr)
    
    $Sw = [System.Diagnostics.Stopwatch]::StartNew()
    $Body = @{
        model   = $ModelName
        system  = $Sys
        prompt  = $Usr
        stream  = $false
        options = @{
            temperature = 0.0
            seed        = 42
            num_predict = 128
        }
    } | ConvertTo-Json -Depth 4

    try {
        $Response = Invoke-RestMethod -Uri $Uri -Method Post -Body $Body -ContentType "application/json" -TimeoutSec 60
        $Sw.Stop()
        $CleanText = $Response.response.Trim()
        
        $Sha = [System.Security.Cryptography.SHA256]::Create()
        $Bytes = [System.Text.Encoding]::UTF8.GetBytes($CleanText)
        $Hash = ([System.BitConverter]::ToString($Sha.ComputeHash($Bytes))).Replace("-", "").ToLowerInvariant()
        $Sha.Dispose()

        [PSCustomObject]@{
            Node      = $NodeName
            Status    = "OK"
            ElapsedMs = [Math]::Round($Sw.Elapsed.TotalMilliseconds, 1)
            Hash      = $Hash
            Output    = $CleanText
        }
    }
    catch {
        $Sw.Stop()
        [PSCustomObject]@{
            Node      = $NodeName
            Status    = "ERR"
            ElapsedMs = [Math]::Round($Sw.Elapsed.TotalMilliseconds, 1)
            Hash      = "0" * 64
            Output    = $_.Exception.Message
        }
    }
}

$Targets = @(
    @{ Name = "HIVE_1"; Uri = $Endpoint1 },
    @{ Name = "HIVE_2"; Uri = $Endpoint2 }
)

$Jobs = foreach ($T in $Targets) {
    $PS = [PowerShell]::Create().AddScript($WorkerScript)
    [void]$PS.AddArgument($T.Name)
    [void]$PS.AddArgument($T.Uri)
    [void]$PS.AddArgument($Model)
    [void]$PS.AddArgument($SystemPrompt)
    [void]$PS.AddArgument($UserPrompt)
    $PS.RunspacePool = $Pool
    [PSCustomObject]@{ Pipe = $PS; Handle = $PS.BeginInvoke() }
}

Write-Host "`n=== [DUAL HIVE DETERMINISTIC CHECK] Model: $Model ===" -ForegroundColor Cyan

$Results = foreach ($J in $Jobs) {
    $Res = $J.Pipe.EndInvoke($J.Handle)
    $J.Pipe.Dispose()
    $Res
}
$Pool.Close()
$Pool.Dispose()

foreach ($R in $Results) {
    Write-Host "`n[$($R.Node)] $($R.Status) | $($R.ElapsedMs) ms | SHA-256: $($R.Hash)" -ForegroundColor Green
    Write-Output $R.Output
}

if ($Results[0].Hash -eq $Results[1].Hash -and $Results[0].Status -eq "OK") {
    Write-Host "`n[CONSENSUS REACHED] HIVE_1 and HIVE_2 SHA-256 hashes match." -ForegroundColor Yellow
} else {
    Write-Host "`n[DIVERGENCE DETECTED] HIVE_1 and HIVE_2 hashes do not match." -ForegroundColor Red
}
