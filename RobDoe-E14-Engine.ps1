#Requires -Version 5.1
param(
    [string]$Seal = "ROBDOE_E14_CORE_v1",
    [string]$Node9000Url = "http://localhost:9000/api/status",
    [string]$Node9001Url = "http://localhost:9001/api/status",
    [int]$SocketPort = 0,
    [int]$TickIntervalMs = 1000,
    [int]$MaxTicks = 0,
    [switch]$SelfTest
)

$ErrorActionPreference = "Stop"
$global:UnifiedFieldState = [System.Collections.Concurrent.ConcurrentDictionary[string, object]]::new()

$UserDocs    = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::MyDocuments)
$LedgerPath  = Join-Path $UserDocs "RobDoe\Ledger"
$WitnessPath = Join-Path $UserDocs "RobDoe\Witness"
$OraclePath  = Join-Path $UserDocs "RobDoe\Oracle"
foreach ($d in @($LedgerPath, $WitnessPath, $OraclePath)) { if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null } }

$LedgerFile  = Join-Path $LedgerPath  "Execution_Ledger.csv"
$WitnessFile = Join-Path $WitnessPath "Execution_Ledger_Witness.csv"
$DagSealFile = Join-Path $OraclePath  "E14_MerkleDagBTree_Seal.json"
$Header      = "Timestamp,NodeID,WalletID,SHA1028x8201AHS_Fingerprint,Prev_SHA256,PulseClass,OperatorSeal,EvalRating,RawPayload"
if (-not (Test-Path -LiteralPath $LedgerFile))  { Set-Content -Path $LedgerFile  -Value $Header -Encoding Unicode }
if (-not (Test-Path -LiteralPath $WitnessFile)) { Set-Content -Path $WitnessFile -Value $Header -Encoding Unicode }

function Get-SHA1028x8201AHS([string]$InputText) {
    $enc = [System.Text.Encoding]::Unicode
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $b1 = $enc.GetBytes("AHS-INIT-ATMOS-E14"); $b2 = $enc.GetBytes($InputText)
        $init = New-Object byte[] ($b1.Length + $b2.Length)
        [Buffer]::BlockCopy($b1, 0, $init, 0, $b1.Length); [Buffer]::BlockCopy($b2, 0, $init, $b1.Length, $b2.Length)
        $st = $sha.ComputeHash($init)
        $lbl = $enc.GetBytes("COMP-E14-8201")
        $buf = New-Object byte[] ($st.Length + 4 + $lbl.Length)
        [Buffer]::BlockCopy($lbl, 0, $buf, ($st.Length + 4), $lbl.Length)
        for ($i = 1; $i -le 8201; $i++) {
            [Buffer]::BlockCopy($st, 0, $buf, 0, $st.Length)
            [Buffer]::BlockCopy([BitConverter]::GetBytes([uint32]$i), 0, $buf, $st.Length, 4)
            $st = $sha.ComputeHash($buf)
        }
        $all = New-Object System.Collections.Generic.List[byte]
        $blk = New-Object byte[] ($st.Length + 4)
        for ($j = 0; $j -lt 5; $j++) {
            [Buffer]::BlockCopy($st, 0, $blk, 0, $st.Length)
            [Buffer]::BlockCopy([BitConverter]::GetBytes([uint32]$j), 0, $blk, $st.Length, 4)
            $all.AddRange($sha.ComputeHash($blk))
        }
        return (-join ($all | ForEach-Object { $_.ToString("X2") })).Substring(0, 257)
    } finally { $sha.Dispose() }
}

function Get-FastSha256([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))) -replace '-', '').ToLower() }
    finally { $sha.Dispose() }
}

function Build-BTree([array]$SortedItems, [int]$Order = 4) {
    if (-not $SortedItems -or $SortedItems.Count -eq 0) { return $null }
    if ($SortedItems.Count -le ($Order - 1)) {
        $sig = ($SortedItems | ForEach-Object { "$($_.Key):$($_.Hash)" }) -join "|"
        return [PSCustomObject]@{ NodeHash = (Get-FastSha256 "LEAF::$sig"); IsLeaf = $true; Keys = @($SortedItems); Children = @() }
    }
    $step = [math]::Ceiling($SortedItems.Count / $Order); $pivots = @(); $children = @(); $idx = 0
    while ($idx -lt $SortedItems.Count) {
        $end = [math]::Min($idx + $step - 1, $SortedItems.Count)
        $slice = $SortedItems[$idx..($end - 1)]
        if ($slice.Count -gt 0) { $children += (Build-BTree $slice $Order) }
        if ($end -lt $SortedItems.Count) { $pivots += $SortedItems[$end] }
        $idx = $end + 1
    }
    $pSig = ($pivots | ForEach-Object { "$($_.Key):$($_.Hash)" }) -join "|"
    $cSig = ($children | ForEach-Object { $_.NodeHash }) -join "|"
    return [PSCustomObject]@{ NodeHash = (Get-FastSha256 "NODE::$pSig::$cSig"); IsLeaf = $false; Keys = @($pivots); Children = @($children) }
}

$Listener = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $SocketPort)
$Listener.Start()
$AssignedPort = ($Listener.LocalEndpoint).Port
$DagChain = New-Object System.Collections.Generic.List[object]
$PrevDagNode = "0" * 64
$Tick = 0
if ($SelfTest -and $MaxTicks -eq 0) { $MaxTicks = 3 }

Write-Host "ROBDOE // E14 SOVEREIGN ENGINE ONLINE | SEAL: $Seal | L1 SOCKET: 127.0.0.1:$AssignedPort" -ForegroundColor Cyan

try {
    while ($MaxTicks -eq 0 -or $Tick -lt $MaxTicks) {
        $Tick++
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $rawFrame = $null
        if ($Listener.Pending()) {
            $c = $Listener.AcceptTcpClient()
            try { $line = (New-Object IO.StreamReader($c.GetStream(), [Text.Encoding]::UTF8)).ReadLine(); if ($line) { $rawFrame = $line | ConvertFrom-Json } }
            finally { $c.Close() }
        }
        $n9000 = $null; $n9001 = $null
        try { $n9000 = Invoke-RestMethod -Uri $Node9000Url -TimeoutSec 1 } catch {}
        try { $n9001 = Invoke-RestMethod -Uri $Node9001Url -TimeoutSec 1 } catch {}
        $arcVal = if ($n9000 -and ($null -ne $n9000.PSObject.Properties["arc"])) { [double]$n9000.PSObject.Properties["arc"].Value } else { [math]::Round(($Tick * 50.20) % 360, 2) }
        $ts = (Get-Date).ToString("o")
        $co2 = [Math]::Round((420.0 + (Get-Random -Minimum -50 -Maximum 50) / 10.0), 2)
        $h2  = [Math]::Round((0.55 + (Get-Random -Minimum -5 -Maximum 5) / 100.0), 4)
        $pulse = if ($co2 -gt 423.0) { "E14_ELEV_CARBON" } elseif ($co2 -lt 417.0) { "E14_LOW_CARBON" } else { "E14_COMP_STABLE" }
        $payload = "ROBDOE_E14_ATOM_TICK|Domain:robdoe.com|Node:E14_$env:COMPUTERNAME|Wallet:0x1ae2af702063d304f8ebac2153c91d79c62e381c|Time:$ts|N2:78.084%|O2:20.946%|CO2:${co2}ppm|H2:${h2}ppm|Seal:$Seal"
        $fp = Get-SHA1028x8201AHS $payload
        $prevHash = "INITIAL_GENESIS_BLOCK"
        if (Test-Path -LiteralPath $LedgerFile) {
            $last = Get-Content -LiteralPath $LedgerFile -Encoding Unicode | Select-Object -Last 1
            if ($last -and $last -notmatch "^Timestamp") { $parts = $last.Split(','); if ($parts.Count -ge 4) { $prevHash = $parts[3].Trim('"') } }
        }
        $sw.Stop()
        $eval = if ($payload.Length -gt 125) { "MATRIX_E14_OPTIMAL" } else { "MATRIX_STANDARD" }
        $csvRow = '"{0}","E14_{1}","0x1ae2af702063d304f8ebac2153c91d79c62e381c","{2}","{3}","{4}","{5}","{6}","{7}"' -f $ts, $env:COMPUTERNAME, $fp, $prevHash, $pulse, $Seal, $eval, $payload
        Add-Content -LiteralPath $LedgerFile  -Value $csvRow -Encoding Unicode
        Add-Content -LiteralPath $WitnessFile -Value $csvRow -Encoding Unicode

        $dagNodeId = Get-FastSha256 "$ts::$fp::$PrevDagNode"
        $DagChain.Add([PSCustomObject]@{ Key = ("TICK_{0:D6}" -f $Tick); Hash = $fp.Substring(0, 64); Parents = @($PrevDagNode); DagNodeId = $dagNodeId })
        $PrevDagNode = $dagNodeId
        $bTree = Build-BTree ($DagChain.ToArray() | Sort-Object Key) 4
        $grand = Get-FastSha256 "E14_GRAND::$($bTree.NodeHash)::$PrevDagNode"
        [PSCustomObject]@{ Engine = "ROBDOE-E14-DAG-BTREE"; Seal = $Seal; UpdatedAt = $ts; TotalTicks = $DagChain.Count; BTreeRootHash = $bTree.NodeHash; MerkleDagTip = $PrevDagNode; GrandUnifiedRoot = $grand; BTreeIndex = $bTree } | ConvertTo-Json -Depth 12 | Out-File $DagSealFile -Encoding UTF8

        Write-Host ("[{0}] T:{1:D4} | {2,-15} | {3,-18} | AHS:{4}... | DAG:{5} | {6}ms" -f (Get-Date -Format "HH:mm:ss"), $Tick, $pulse, $eval, $fp.Substring(0, 20), $PrevDagNode.Substring(0, 12), [Math]::Round($sw.Elapsed.TotalMilliseconds, 1)) -ForegroundColor Green
        if ($MaxTicks -eq 0 -or $Tick -lt $MaxTicks) { Start-Sleep -Milliseconds $TickIntervalMs }
    }
} finally {
    $Listener.Stop()
    Write-Host "E14 Sovereign Engine stopped cleanly. Socket $AssignedPort closed." -ForegroundColor Yellow
}
