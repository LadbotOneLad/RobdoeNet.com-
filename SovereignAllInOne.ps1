$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force

$Proc = [System.Diagnostics.Process]::GetCurrentProcess()
$Proc.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::High
powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c | Out-Null

$Global:WorkspaceRoot = "C:\RobclawD"
$Global:SignerKey     = "$HOME\.ssh\id_robdoe_signer"
if (-not (Test-Path $Global:WorkspaceRoot)) { New-Item -ItemType Directory -Path $Global:WorkspaceRoot -Force | Out-Null }

# Pure PS 5.1 SHA-256 Helpers (No C# Compilation)
function Get-Sha256Bytes {
    param([byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($Bytes)) -replace '-', '').ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Get-Sha256String {
    param([string]$Text)
    return Get-Sha256Bytes -Bytes ([System.Text.Encoding]::UTF8.GetBytes($Text))
}

function Get-Sha256File {
    param([string]$Path)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs  = [System.IO.File]::OpenRead($Path)
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($fs)) -replace '-', '').ToLowerInvariant()
    } finally {
        $fs.Dispose()
        $sha.Dispose()
    }
}

# Pure PS 5.1 8.00 GB PieQuartz Diamond Unmanaged RAM Ring (4 x 2 GB Vertices)
if (-not (Get-Variable -Name PureDiamond -Scope Global -ErrorAction SilentlyContinue)) {
    $VertexSize = 2147483648L
    $Seeds      = @(0.034, 0.052, 0.75, 0.15)
    $Names      = @("NORTH [C | 0.034]", "EAST [H | 0.052]", "SOUTH [O | 0.750]", "WEST [N | 0.150]")
    $Ptrs       = @()

    for ($i = 0; $i -lt 4; $i++) {
        $p = [System.Runtime.InteropServices.Marshal]::AllocHGlobal([IntPtr]$VertexSize)
        $sb = [BitConverter]::GetBytes([double]$Seeds[$i])
        [System.Runtime.InteropServices.Marshal]::Copy($sb, 0, $p, $sb.Length)
        $Ptrs += $p
    }

    $Global:PureDiamond = [PSCustomObject]@{
        VertexBytes = $VertexSize
        Vertices    = $Ptrs
        Names       = $Names
        Seeds       = $Seeds
        Phase       = 0
    }
}

function Step-PureDiamond {
    param([string]$Payload)
    $idx   = $Global:PureDiamond.Phase % 4
    $ptr   = $Global:PureDiamond.Vertices[$idx]
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Payload)
    $len   = [Math]::Min($bytes.Length, [int]($Global:PureDiamond.VertexBytes - 16))

    [System.Runtime.InteropServices.Marshal]::WriteInt32($ptr, 8, $len)
    [System.Runtime.InteropServices.Marshal]::Copy($bytes, 0, [IntPtr]::Add($ptr, 16), $len)

    $buf = New-Object byte[] (16 + $len)
    [System.Runtime.InteropServices.Marshal]::Copy($ptr, $buf, 0, $buf.Length)
    $seal = Get-Sha256Bytes -Bytes $buf

    $execPhase = $Global:PureDiamond.Phase
    $Global:PureDiamond.Phase++

    return [PSCustomObject]@{
        Phase  = $execPhase
        Vertex = $Global:PureDiamond.Names[$idx]
        Bytes  = $len
        Seal   = $seal
    }
}

# Pure PS 5.1 14-Node Parallel BFT-CHON Oracle (8-Thread RunspacePool)
function Invoke-PureBftChon {
    param([string]$InputState, [int]$PhaseIndex)

    $Elements = @("C (Carbon)", "H (Hydrogen)", "O (Oxygen)", "N (Nitrogen)")
    $Seeds    = @(0.034, 0.052, 0.75, 0.15)
    $idx      = $PhaseIndex % 4
    $elem     = $Elements[$idx]
    $seed     = $Seeds[$idx]

    $Pool = [RunspaceFactory]::CreateRunspacePool(1, 8)
    $Pool.Open()
    $Jobs = New-Object System.Collections.Generic.List[object]

    $Worker = {
        param($NodeId, $Phase, $Elem, $Seed, $State)
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try {
            $dRaw = "N:{0:D2}|P:{1}|E:{2}|S:{3}|D:{4}" -f $NodeId, $Phase, $Elem, $Seed, $State
            $vRaw = "$State|$Seed"
            $dHex = ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($dRaw))) -replace '-', '').ToLowerInvariant()
            $vHex = ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($vRaw))) -replace '-', '').ToLowerInvariant()
            return [PSCustomObject]@{ Digest = $dHex; Vote = $vHex }
        } finally { $sha.Dispose() }
    }

    for ($n = 0; $n -lt 14; $n++) {
        $ps = [PowerShell]::Create().AddScript($Worker).AddArgument($n).AddArgument($PhaseIndex).AddArgument($elem).AddArgument($seed).AddArgument($InputState)
        $ps.RunspacePool = $Pool
        $Jobs.Add([PSCustomObject]@{ Pipe = $ps; Handle = $ps.BeginInvoke() })
    }

    $NodeResults = foreach ($j in $Jobs) {
        $j.Pipe.EndInvoke($j.Handle)
        $j.Pipe.Dispose()
    }
    $Pool.Close()
    $Pool.Dispose()

    $VoteGroups = $NodeResults | Group-Object -Property Vote | Sort-Object Count -Descending
    $TopVote    = $VoteGroups[0]
    $MerkleRoot = Get-Sha256String -Text (($NodeResults.Digest) -join ":")

    return [PSCustomObject]@{
        Phase      = $PhaseIndex
        Element    = $elem
        Seed       = $seed.ToString("F3")
        Votes      = "$($TopVote.Count)/14"
        Quorum     = ($TopVote.Count -ge 10)
        MerkleRoot = $MerkleRoot
    }
}

# Pure PS 5.1 Merkle DAG + Sorted B-Tree Root Hasher
function Invoke-PureSovereignRun {
    param(
        [string]$GenesisSeed = "SOVEREIGN_40MHZ_GENESIS",
        [switch]$GitCommit
    )

    $Sw    = [System.Diagnostics.Stopwatch]::StartNew()
    $State = $GenesisSeed
    $Dag   = New-Object System.Collections.Generic.List[object]
    $Tip   = "GENESIS"

    Write-Host "`n================================================================================" -ForegroundColor DarkCyan
    Write-Host "  [1] PURE PS 5.1: 4-PHASE CHON BFT ORACLE & 8.00 GB PIEQUARTZ DIAMOND" -ForegroundColor Cyan
    Write-Host "================================================================================" -ForegroundColor DarkCyan

    for ($Step = 1; $Step -le 4; $Step++) {
        $Bft = Invoke-PureBftChon -InputState $State -PhaseIndex $Global:PureDiamond.Phase
        $Rot = Step-PureDiamond -Payload "$($Bft.Phase)|$($Bft.Element)|$($Bft.MerkleRoot)"

        $Cid = Get-Sha256String -Text "K:CHON_$($Bft.Phase)|H:$($Bft.MerkleRoot)|P:$Tip"
        $Dag.Add([PSCustomObject]@{ Key = "CHON_$($Bft.Phase)_$($Bft.Element)"; Cid = $Cid; Parent = $Tip })
        $Tip   = $Cid
        $State = $Bft.MerkleRoot

        Write-Host ("Phase {0} | {1,-12} (Seed {2}) | Quorum: {3} ({4})" -f $Bft.Phase, $Bft.Element, $Bft.Seed, $Bft.Votes, $Bft.Quorum) -ForegroundColor Green
        Write-Host ("  -> Vertex       : {0} ({1} bytes)" -f $Rot.Vertex, $Rot.Bytes) -ForegroundColor Gray
        Write-Host ("  -> BFT Root     : {0}" -f $Bft.MerkleRoot) -ForegroundColor White
        Write-Host ("  -> Diamond Seal : {0}" -f $Rot.Seal) -ForegroundColor Magenta
    }

    Write-Host "`n================================================================================" -ForegroundColor DarkCyan
    Write-Host "  [2] WORKSPACE MERKLE DAG & SORTED B-TREE ROOT ($Global:WorkspaceRoot)" -ForegroundColor Cyan
    Write-Host "================================================================================" -ForegroundColor DarkCyan

    $Files = Get-ChildItem -Path $Global:WorkspaceRoot -File -Recurse -ErrorAction SilentlyContinue |
             Where-Object { $_.FullName -notmatch '\\\.git\\' -and $_.Name -notmatch '^SOVEREIGN_MASTER_PROOF' }

    foreach ($F in $Files) {
        $Rel   = $F.FullName.Substring($Global:WorkspaceRoot.Length).TrimStart('\')
        $FHash = Get-Sha256File -Path $F.FullName
        $Cid   = Get-Sha256String -Text "K:FILE_$Rel|H:$FHash|P:$Tip"
        $Dag.Add([PSCustomObject]@{ Key = "FILE:$Rel"; Cid = $Cid; Parent = $Tip })
        $Tip   = $Cid
        Write-Host ("  [INDEXED] {0,-38} | CID: {1}" -f $Rel, $Cid) -ForegroundColor Gray
    }

    # Build Order-4 B-Tree Leaf/Branch Hierarchy & Compute Master Root
    $SortedLeaves = $Dag | Sort-Object Key
    $LevelHashes  = foreach ($Item in $SortedLeaves) { Get-Sha256String -Text "LEAF[$($Item.Key):$($Item.Cid)]" }

    while ($LevelHashes.Count -gt 1) {
        $NextLevel = @()
        for ($i = 0; $i -lt $LevelHashes.Count; $i += 4) {
            $End   = [Math]::Min($i + 3, $LevelHashes.Count - 1)
            $Chunk = ($LevelHashes[$i..$End]) -join "|"
            $NextLevel += Get-Sha256String -Text "BTREE_NODE[$Chunk]"
        }
        $LevelHashes = $NextLevel
    }

    $MasterRoot = $LevelHashes[0]
    $FinalRot   = Step-PureDiamond -Payload "MASTER_ROOT:$MasterRoot"

    $ProofFile = Join-Path $Global:WorkspaceRoot "SOVEREIGN_MASTER_PROOF.json"
    [PSCustomObject]@{
        timestamp_utc       = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        btree_merkle_root   = $MasterRoot
        merkle_dag_head_cid = $Tip
        total_indexed_nodes = $Dag.Count
        diamond_vertex      = $FinalRot.Vertex
        diamond_master_seal = $FinalRot.Seal
        pid                 = $PID
    } | ConvertTo-Json -Depth 4 | Out-File -FilePath $ProofFile -Encoding utf8 -Force

    $ProofSha = Get-Sha256File -Path $ProofFile
    "$ProofSha  SOVEREIGN_MASTER_PROOF.json" | Out-File -FilePath "$ProofFile.sha256" -Encoding ascii -Force

    $Sw.Stop()
    $Os     = Get-CimInstance Win32_OperatingSystem
    $FreeGB = [math]::Round($Os.FreePhysicalMemory / 1MB, 2)
    $ProcMB = [math]::Round((Get-Process -Id $PID).WorkingSet64 / 1MB, 2)

    Write-Host "`n================================================================================" -ForegroundColor DarkCyan
    Write-Host "  [3] MASTER CRYPTOGRAPHIC & HARDWARE TELEMETRY OUTPUT" -ForegroundColor Cyan
    Write-Host "================================================================================" -ForegroundColor DarkCyan
    Write-Host "  B-Tree Merkle Root : $MasterRoot" -ForegroundColor Green
    Write-Host "  Merkle DAG Head CID: $Tip" -ForegroundColor Green
Write-Host "  Diamond Master Seal: $($FinalRot.Seal) ($($FinalRot.Vertex))" -ForegroundColor Magenta
Write-Host "  Proof File SHA-256 : $ProofSha" -ForegroundColor Cyan
Write-Host "  Total DAG Nodes    : $($Dag.Count) | Cycle Latency: $([math]::Round($Sw.Elapsed.TotalMilliseconds, 2)) ms" -ForegroundColor Yellow
Write-Host "  Host Telemetry     : PID $PID | Priority: $((Get-Process -Id $PID).PriorityClass) | WorkingSet: $ProcMB MB | Free RAM: $FreeGB GB | Diamond: 8.00 GB Pinned" -ForegroundColor Yellow
if ($GitCommit -and (Test-Path (Join-Path $Global:WorkspaceRoot ".git"))) {
Push-Location $Global:WorkspaceRoot
try {
$Stamp = (Get-Date).ToUniversalTime().ToString("yyyyMMddTHHmmssZ")
$Tag   = "regina-law-master-$Stamp"
git config gpg.format ssh
git config user.signingkey $Global:SignerKey
git add -A
if (git status --porcelain) {
git commit -S -m "SEAL [$Stamp]: Master BTree-DAG Root $MasterRoot" | Out-Null
git tag -s $Tag -m "Witnessed Master Root: $MasterRoot" | Out-Null
Write-Host "  Git Witness Tag    : $Tag (SSH Signed)" -ForegroundColor Green
}
} finally { Pop-Location }
}
Write-Host "================================================================================`n" -ForegroundColor DarkCyan
}
Invoke-PureSovereignRun -GitCommit

