
#Requires -Version 5.1
$ErrorActionPreference = "Stop"
$Script:DoctrineSeed = "ENGINE-5D::EA-TELEMETRY-CORE::QUARTZ-D11::LOCK"
$Script:PrimaryVault = Join-Path (Get-Location).Path "hut_ea.primary.json"
$Script:ShadowVault  = Join-Path (Get-Location).Path "hut_ea.shadow.json"
$Script:LedgerPath   = Join-Path (Get-Location).Path "hut_ea_ledger.jsonl"

function Get-Hmac([string]$Data) {
    $h = New-Object System.Security.Cryptography.HMACSHA256
    try {
        $h.Key = [System.Text.Encoding]::UTF8.GetBytes($Script:DoctrineSeed)
        return ([System.BitConverter]::ToString($h.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Data)))).Replace("-","").ToLower()
    } finally { $h.Dispose() }
}

function Write-DualVault([int]$Tick, [string]$Sig, [string]$Hash, [double]$V, [string]$State) {
    $Vr  = [math]::Round($V, 3)
    $Mac = Get-Hmac "$Tick|$Sig|$Hash|$Vr|$State"
    $Obj = [pscustomobject]@{ ts=(Get-Date).ToString("o"); tick=$Tick; sig=$Sig; hash=$Hash; v=$Vr; state=$State; mac=$Mac }
    $J   = $Obj | ConvertTo-Json -Compress
    [System.IO.File]::WriteAllText($Script:PrimaryVault, $J, (New-Object System.Text.UTF8Encoding($false)))
    [System.IO.File]::WriteAllText($Script:ShadowVault,  $J, (New-Object System.Text.UTF8Encoding($false)))
    Add-Content -Path $Script:LedgerPath -Value $J -Encoding UTF8
}

function Read-DualVault {
    foreach ($p in @($Script:PrimaryVault, $Script:ShadowVault)) {
        if (Test-Path $p) {
            try {
                $o = Get-Content $p -Raw | ConvertFrom-Json
                if ($o.mac -eq (Get-Hmac "$($o.tick)|$($o.sig)|$($o.hash)|$($o.v)|$($o.state)")) { return $o }
            } catch { continue }
        }
    }
    return [pscustomobject]@{ tick=0; sig="GENESIS"; hash=("0"*64); v=0.0; state="GENESIS" }
}

function Invoke-ThreeCrawlers {
    $Pool = [runspacefactory]::CreateRunspacePool(1, 3); $Pool.Open()
    $S1 = {
        $sw = [System.Diagnostics.Stopwatch]::StartNew(); $b = 64
        try { $r = [System.Net.HttpWebRequest]::Create("https://1.1.1"); $r.Timeout = 2000; $resp = $r.GetResponse(); $b = [int]$resp.ContentLength; $resp.Close() } catch {}
        $sw.Stop(); [pscustomobject]@{ Id="C1_WIND"; Ms=[math]::Max(1,$sw.ElapsedMilliseconds); Bytes=[math]::Max(64,$b) }
    }
    $S2 = {
        $sw = [System.Diagnostics.Stopwatch]::StartNew(); $usd = 2500.0
        try { $wc = New-Object System.Net.WebClient; $usd = [double](($wc.DownloadString("https://coinbase.com") | ConvertFrom-Json).data.rates.USD) } catch {}
        $sw.Stop(); [pscustomobject]@{ Id="C2_EARTH"; EthUsd=$usd; Ms=[math]::Max(1,$sw.ElapsedMilliseconds) }
    }
    $S3 = {
        $os = Get-CimInstance Win32_OperatingSystem
        $ram = [math]::Round(100.0 - (($os.FreePhysicalMemory / $os.TotalVisibleMemorySize) * 100.0), 2)
        $tcp = (Get-NetTCPConnection -ErrorAction SilentlyContinue | Measure-Object).Count
        [pscustomobject]@{ Id="C3_HOST"; RamPct=$ram; Tcp=[math]::Max(1,$tcp) }
    }
    $Jobs = foreach ($sb in @($S1,$S2,$S3)) { $ps = [powershell]::Create().AddScript($sb); $ps.RunspacePool = $Pool; [pscustomobject]@{ P=$ps; H=$ps.BeginInvoke() } }
    $Out = @{}
    foreach ($j in $Jobs) { $r = $j.P.EndInvoke($j.H)[0]; $Out[$r.Id] = $r; $j.P.Dispose() }
    $Pool.Close(); $Pool.Dispose()
    return $Out
}

function Test-LedgerIntegrity {
    if (-not (Test-Path $Script:LedgerPath)) { return $false }
    foreach ($l in (Get-Content $Script:LedgerPath)) {
        $e = $l | ConvertFrom-Json
        if ($e.mac -ne (Get-Hmac "$($e.tick)|$($e.sig)|$($e.hash)|$($e.v)|$($e.state)")) { return $false }
    }
    return $true
}
