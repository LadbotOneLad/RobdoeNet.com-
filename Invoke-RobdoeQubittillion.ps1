function Get-SHA1028x8201AHS {
    param([string]$InputString)
    $enc = [Text.Encoding]::Unicode; $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $init = $enc.GetBytes("AHS-INIT-QUBITTILLION-E14"); $msg = $enc.GetBytes($InputString)
        $buf  = New-Object byte[] ($init.Length + $msg.Length)
        [Buffer]::BlockCopy($init, 0, $buf, 0, $init.Length)
        [Buffer]::BlockCopy($msg, 0, $buf, $init.Length, $msg.Length)
        $state = $sha.ComputeHash($buf)
        $lbl = $enc.GetBytes("COMP-E14-8201"); $loopBuf = New-Object byte[] ($state.Length + 4 + $lbl.Length)
        [Buffer]::BlockCopy($lbl, 0, $loopBuf, ($state.Length + 4), $lbl.Length)
        for ($i = 1; $i -le 8201; $i++) {
            [Buffer]::BlockCopy($state, 0, $loopBuf, 0, $state.Length)
            [Buffer]::BlockCopy([BitConverter]::GetBytes([uint32]$i), 0, $loopBuf, $state.Length, 4)
            $state = $sha.ComputeHash($loopBuf)
        }
        $sb = New-Object Text.StringBuilder 320; $blkBuf = New-Object byte[] ($state.Length + 4)
        for ($j = 0; $j -lt 5; $j++) {
            [Buffer]::BlockCopy($state, 0, $blkBuf, 0, $state.Length)
            [Buffer]::BlockCopy([BitConverter]::GetBytes([uint32]$j), 0, $blkBuf, $state.Length, 4)
            [void]$sb.Append(([BitConverter]::ToString($sha.ComputeHash($blkBuf)) -replace "-", ""))
        }
        return $sb.ToString().Substring(0, 257)
    } finally { $sha.Dispose() }
}
function Attach-LatticeIdentity {
    param($Decoded, [double]$GlobalOmega, [string]$OperatorSeal)
    $Sw = [Diagnostics.Stopwatch]::StartNew()
    $NodeId = "E14_" + $env:COMPUTERNAME; $Timestamp = $Decoded.WitnessTime
    $Co2 = [Math]::Round((420.0 + (Get-Random -Min -50 -Max 50) / 10), 2)
    $Bio = Get-CircadianBioelectricVector
    $Pay = "ROBDOE_E14_QUBIT|Dom:$($Config.DeploymentDomain)|Node:$NodeId|Wallet:$($Config.WalletAnchor)|Time:$Timestamp|CO2:$Co2|Circ:$($Bio.Phase)($($Bio.Wave))|BioMv:$($Bio.MagMv)|Seal:$OperatorSeal"
    $Fp = Get-SHA1028x8201AHS -InputString $Pay
    $BftObj = Invoke-Qubittillion14NodeBft -AnchorHash $Fp
    $PrevHash = "INITIAL_GENESIS_BLOCK"
    if (Test-Path $LedgerFile) {
        $Last = Get-Content $LedgerFile -Encoding Unicode | Select-Object -Last 1
        if ($Last -and $Last -notmatch "^Timestamp") { $Parts = $Last.Split(","); if ($Parts.Count -ge 5) { $PrevHash = $Parts[4].Trim('"') } }
    }
    $Sw.Stop()
    [PSCustomObject]@{
        Timestamp = $Timestamp; NodeID = $NodeId; WalletID = $Config.WalletAnchor
        QubittillionVector = $BftObj.QubittillionVector; Fingerprint = $Fp; PrevHash = $PrevHash
        PulseClass = "E14_COMP_STABLE"; Circadian = "$($Bio.Phase) ($($Bio.Wave))"; BioMagMv = $Bio.MagMv
        OperatorSeal = $OperatorSeal; BftRootHash = $BftObj.BftRootHash; DualStackStatus = "HIVE_READY"
        RawPayload = $Pay; LatencyMs = [Math]::Round($Sw.Elapsed.TotalMilliseconds, 3)
    }
}
$Sock = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Any, 0)
$Sock.Start(); $AssignedPort = ($Sock.LocalEndpoint).Port; $Sock.Stop()
$Listener = New-Object Net.HttpListener
$EndpointUrl = "http://localhost:$AssignedPort/telemetry/"
$Listener.Prefixes.Add($EndpointUrl)
$Listener.Start()
Write-Host "[ROBDOE QUBITTILLION CORE ACTIVE] -> $EndpointUrl" -ForegroundColor Green
try {
    while ($Listener.IsListening) {
        $Ctx = $Listener.GetContext(); $Req = $Ctx.Request; $Resp = $Ctx.Response
        if ($Req.HasEntityBody) {
            $Rdr = New-Object IO.StreamReader($Req.InputStream, $Req.ContentEncoding)
            $RawStream = @(ConvertFrom-Json -InputObject ($Rdr.ReadToEnd())); $Rdr.Close()
            foreach ($F in $RawStream) {
                $Dec = [PSCustomObject]@{ WitnessTime = [string]$F."1"; CoherenceK = [string]$F."2"."2" }
                $Rec = Attach-LatticeIdentity -Decoded $Dec -GlobalOmega 0.0 -OperatorSeal $Seal
                $Row = '"{0}","{1}","{2}","{3}","{4}","{5}","{6}","{7}","{8}","{9}","{10}","{11}","{12}"' -f $Rec.Timestamp, $Rec.NodeID, $Rec.WalletID, $Rec.QubittillionVector, $Rec.Fingerprint, $Rec.PrevHash, $Rec.PulseClass, $Rec.Circadian, $Rec.BioMagMv, $Rec.OperatorSeal, $Rec.BftRootHash, $Rec.DualStackStatus, $Rec.RawPayload
                Add-Content -Path $LedgerFile -Value $Row -Encoding Unicode
                Add-Content -Path $WitnessFile -Value $Row -Encoding Unicode
                Write-Host "[LOCKED] QubitVec: $($Rec.QubittillionVector) | Circadian: $($Rec.Circadian) | BioMag: $($Rec.BioMagMv) mV | BFT: $($Rec.BftRootHash)" -ForegroundColor Cyan
            }
            $Resp.StatusCode = 200
            $Buf = [Text.Encoding]::UTF8.GetBytes("{`"status`":`"OK`"}`n")
            $Resp.ContentType = "application/json"; $Resp.ContentLength64 = $Buf.Length; $Resp.OutputStream.Write($Buf, 0, $Buf.Length)
        }
        $Resp.Close()
    }
} finally { $Listener.Stop(); $Listener.Close(); $BftPool.Close(); $BftPool.Dispose() }
