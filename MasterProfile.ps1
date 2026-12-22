function Write-RdLfRaw {
    param([string]$TargetPath, [string]$Text)
    $norm = ($Text -replace "`r`n", "`n") -replace "`r", "`n"
    [System.IO.File]::WriteAllText($TargetPath, $norm, (New-Object System.Text.UTF8Encoding($false)))
}
function Write-RdJsonLf {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][object]$Data, [int]$Depth = 10)
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $json = ($Data | ConvertTo-Json -Depth $Depth) -replace "`r`n", "`n"
    if (-not $json.EndsWith("`n")) { $json += "`n" }
    [System.IO.File]::WriteAllText($Path, $json, $utf8NoBom)
}

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13
$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$env:PATH = "C:\RobclawD\bin;$env:PATH"
if (Test-Path 'C:\RobclawD') { Set-Location 'C:\RobclawD' }

if (Get-Module -ListAvailable -Name PSReadLine) {
    Import-Module PSReadLine -ErrorAction SilentlyContinue
    $psrlCmd = Get-Command Set-PSReadLineOption -ErrorAction SilentlyContinue
    if ($psrlCmd -and $psrlCmd.Parameters.ContainsKey('PredictionSource')) {
        Set-PSReadLineOption -PredictionSource History
        Set-PSReadLineOption -PredictionViewStyle ListView
    }
    Set-PSReadLineOption -EditMode Windows -ErrorAction SilentlyContinue
    Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward -ErrorAction SilentlyContinue
    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward -ErrorAction SilentlyContinue
}

function Show-Clean-Tree {
    param([string]$Path = "C:\RobclawD", [string]$Indent = "")
    if ($Indent -eq "") {
        Write-Host "Folder PATH listing" -ForegroundColor Gray
        Write-Host "Volume serial number is 40MHZ-115200" -ForegroundColor Gray
        Write-Host $Path -ForegroundColor Yellow
    }
    $Items = @(Get-ChildItem -Path $Path | Where-Object { $_.Name -notlike ".git*" -and $_.Name -notlike "node_modules*" })
    for ($i = 0; $i -lt $Items.Count; $i++) {
        if ($i -gt 15) { Write-Host "${Indent}|-- ... [Remaining items compressed]"; break }
        $IsLast = ($i -eq ($Items.Count - 1))
        if ($IsLast) { $Connector = "\-- " } else { $Connector = "|-- " }
        if ($Items[$i].PSIsContainer) { $Color = "Yellow" } else { $Color = "White" }
        Write-Host "${Indent}${Connector}$($Items[$i].Name)" -ForegroundColor $Color
        if ($Items[$i].PSIsContainer -and ($Indent.Length -lt 8)) {
            if ($IsLast) { $NextIndent = $Indent + "    " } else { $NextIndent = $Indent + "|   " }
            Show-Clean-Tree -Path $Items[$i].FullName -Indent $NextIndent
        }
    }
}

function prompt {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) { $prefix = "[ADMIN|40MHz]" } else { $prefix = "[PS5.1|40MHz]" }
    Write-Host "$prefix " -NoNewline -ForegroundColor Cyan
    Write-Host "$(Get-Location)" -NoNewline -ForegroundColor Yellow
    return " > "
}

function Invoke-EvmBftRpc {
    param([string]$RpcUrl = "http://127.0.0.1:8545", [string]$Method = "eth_blockNumber", [array]$Params = @())
    $payload = @{ jsonrpc = "2.0"; method = $Method; params = $Params; id = 1 } | ConvertTo-Json -Compress -Depth 5
    try {
        $resp = Invoke-RestMethod -Uri $RpcUrl -Method Post -Body $payload -ContentType "application/json" -TimeoutSec 10
        if ($resp.error) { Write-Error "[-] EVM RPC Error ($($resp.error.code)): $($resp.error.message)"; return $null }
        return $resp.result
    } catch { Write-Warning "[-] EVM Node unreachable at $RpcUrl"; return $null }
}

function Get-OllamaStack {
    param([int[]]$Ports = @(11434, 11435))
    foreach ($port in $Ports) {
        try {
            $res = Invoke-RestMethod -Uri "http://127.0.0.1:$port/api/tags" -Method Get -TimeoutSec 2
            $models = ($res.models | ForEach-Object { $_.name }) -join ", "
            if (-not $models) { $models = "No models loaded" }
            Write-Host "[+] Ollama Node :$port ONLINE | Models: $models" -ForegroundColor Green
        } catch { Write-Host "[-] Ollama Node :$port OFFLINE" -ForegroundColor DarkGray }
    }
}



function Invoke-TenetM2 {
    param([int]$ArcStep = 64800, [double]$OmegaWindow = 86400.0)
    $Seeds = @(0.034, 0.052, 0.75, 0.15)
    $TotalArcs = 1296000; $FwdAccum = 0.0; $RevAccum = 0.0; $PincerNodes = 0
    for ($arc = 0; $arc -le $TotalArcs; $arc += $ArcStep) {
        $invArc = $TotalArcs - $arc
        $seed = $Seeds[$PincerNodes % 4]
        $FwdAccum += [Math]::Sin(($arc / $TotalArcs) * 2.0 * [Math]::PI + $seed) * [Math]::Cos(($arc / $OmegaWindow) * 40.0)
        $RevAccum += [Math]::Sin(($invArc / $TotalArcs) * 2.0 * [Math]::PI + $seed) * [Math]::Cos(($invArc / $OmegaWindow) * 40.0)
        $PincerNodes++
    }
    $NetDelta = [Math]::Round([Math]::Abs($FwdAccum - $RevAccum), 10)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $hash = "0x" + ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes("M2:${FwdAccum}:${RevAccum}:${NetDelta}:40MHZ"))) -replace "-", "").ToLower()
    Write-Host "[+] M2 Pincer | t+: $([Math]::Round($FwdAccum,6)) | t-: $([Math]::Round($RevAccum,6)) | Delta: $NetDelta | Root: $hash" -ForegroundColor Cyan
    return $hash
}

function Invoke-72ChOnChakra {
    param(
        [string]$ScanRoot = "C:\Users\xyoai\BioMerkleOracle\Anthropic-Cybersecurity-SkillsftRobdoe.com",
        [int]$Channels = 72
    )
    $Chakras = @(
        @{ Name = "MULADHARA   [ROOT]       "; Color = "DarkRed";    Freq = 396 },
        @{ Name = "SVADHISTHANA[SACRAL]     "; Color = "DarkYellow"; Freq = 417 },
        @{ Name = "MANIPURA    [SOLAR]      "; Color = "Yellow";     Freq = 528 },
        @{ Name = "ANAHATA     [HEART]      "; Color = "Green";      Freq = 639 },
        @{ Name = "VISHUDDHA   [THROAT]     "; Color = "Cyan";       Freq = 741 },
        @{ Name = "AJNA        [THIRD EYE]  "; Color = "Blue";       Freq = 852 },
        @{ Name = "SAHASRARA   [CROWN]      "; Color = "Magenta";    Freq = 963 }
    )
    $TotalArcs = 1296000
    $ArcPerChannel = [int]($TotalArcs / $Channels)
    $Seeds = @(0.034, 0.052, 0.75, 0.15)
    $Files = @()
    if (Test-Path $ScanRoot) {
        $Files = @(Get-ChildItem -Path $ScanRoot -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notlike "*\.git\*" })
    }
    Write-Host "==============================================================================" -ForegroundColor Gray
    Write-Host " 72-ChOn // 7-CHAKRA COLOR-CODED & ARC-ALIGNED CHANNEL ROUTER (40MHz / 115200)" -ForegroundColor White
    Write-Host "==============================================================================" -ForegroundColor Gray
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $MasterChain = "0x0000000000000000000000000000000000000000000000000000000000000000"
    for ($ch = 1; $ch -le $Channels; $ch++) {
        $chakra = $Chakras[($ch - 1) % 7]
        $seed = $Seeds[($ch - 1) % 4]
        $arcStart = ($ch - 1) * $ArcPerChannel
        $arcEnd = $ch * $ArcPerChannel
        $BucketCount = 0
        if ($Files.Count -gt 0) {
            for ($f = ($ch - 1); $f -lt $Files.Count; $f += $Channels) { $BucketCount++ }
        }
        $payload = "ChOn:${ch}:$($chakra.Name):${arcStart}-${arcEnd}:${seed}:${BucketCount}:${MasterChain}"
        $MasterChain = "0x" + ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($payload))) -replace "-", "").ToLower()
        $chLabel = "Ch-{0:D2}" -f $ch
        $arcLabel = "{0,7}..{1,-7}" -f $arcStart, $arcEnd
        Write-Host "[$chLabel] " -NoNewline -ForegroundColor White
        Write-Host "$($chakra.Name) " -NoNewline -ForegroundColor $chakra.Color
        Write-Host "| $($chakra.Freq)Hz | Arc: $arcLabel | Files: $($BucketCount.ToString().PadLeft(3)) | $($MasterChain.Substring(0,18))..." -ForegroundColor $chakra.Color
    }
    Write-Host "==============================================================================" -ForegroundColor Gray
    Write-Host "[+] 72-CHANNEL TERMINAL CHAKRA MERKLE ROOT : $MasterChain" -ForegroundColor Green
    Write-Host "[+] TOTAL FILES ROUTED ACROSS 72 CHANNELS  : $($Files.Count)" -ForegroundColor Cyan
    Write-Host "==============================================================================" -ForegroundColor Gray
    return $MasterChain
}

function Get-RobStatus {
    Write-Host "=======================================================================" -ForegroundColor Gray
    Write-Host " ROBCLAWD // SOVEREIGN POWERSHELL 5.1 DIAGNOSTICS HUD (40MHz / 115200)" -ForegroundColor Cyan
    Write-Host "=======================================================================" -ForegroundColor Gray
    foreach ($t in @("git", "python", "ffmpeg", "ollama", "gh")) {
        $cmd = Get-Command $t -ErrorAction SilentlyContinue
        if ($cmd) { Write-Host "[OK] $($t.PadRight(8)) -> $($cmd.Source)" -ForegroundColor Green }
        else { Write-Host "[--] $($t.PadRight(8)) -> Not in PATH" -ForegroundColor Yellow }
    }
    Get-OllamaStack
    Write-Host "=======================================================================" -ForegroundColor Gray
}

function Invoke-ReginaNodeBanner {
    $utcNow = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    $cpu = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    $os  = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $threads = if ($cpu) { $cpu.NumberOfLogicalProcessors } else { $env:NUMBER_OF_PROCESSORS }
    $ramGb   = if ($os) { [Math]::Round($os.TotalVisibleMemorySize / 1MB, 1) } else { 31.7 }

    # Live Health Probes for AGENT-01 .. AGENT-04
    $a1Up = [bool](Test-NetConnection -ComputerName "34.42.100.71" -Port 443 -InformationLevel Quiet -WarningAction SilentlyContinue)
    $a2Up = [bool](Get-Command gh -ErrorAction SilentlyContinue)
    $a3Up = [bool](Test-Path "C:\RobclawD")
    $a4Up = [bool]((Invoke-RestMethod -Uri "http://127.0.0" -TimeoutSec 1 -ErrorAction SilentlyContinue) -or (Invoke-RestMethod -Uri "http://127.0.0.1:8545" -Method Post -Body '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' -ContentType "application/json" -TimeoutSec 1 -ErrorAction SilentlyContinue))

    $agents = @(
        @{ Id = "AGENT-01"; Up = $a1Up; Name = "Network Proxy Gateway Router"; Desc = "TLS Ingress -> STANDBY_LOCAL (34.42.100.71)" },
        @{ Id = "AGENT-02"; Up = $a2Up; Name = "Outpost Sentinel Worker     "; Desc = "Process @backupsonbackupsrobby-cyber automated API commands" },
        @{ Id = "AGENT-03"; Up = $a3Up; Name = "Lattice Storage Guard       "; Desc = "Verify local Hyper-V .avhdx & ADS integrity" },
        @{ Id = "AGENT-04"; Up = $a4Up; Name = "Byzantine Consensus Engine  "; Desc = "Validate state updates on aiagency101.xyo" }
    )

    $sha = [System.Security.Cryptography.SHA256]::Create()
    $leaves = @()
    foreach ($ag in $agents) {
        $state = if ($ag.Up) { "ONLINE" } else { "STANDBY" }
        $h = ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes("$($ag.Id):$state`:$utcNow"))) -replace "-", "").ToLower()
        $ag.Leaf = $h.Substring(0, 8)
        $leaves += $h
    }

    # Compute 4-Leaf Merkle Tree Root & Section 146 Seal Root
    $h01 = ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($leaves[0] + $leaves[1]))) -replace "-", "").ToLower()
    $h23 = ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($leaves[2] + $leaves[3]))) -replace "-", "").ToLower()
    $merkleRoot = "0x" + ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($h01 + $h23))) -replace "-", "").ToLower()
    $sealRoot   = "0x" + ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes("S146:$merkleRoot`:$utcNow"))) -replace "-", "").ToLower()
    $proofId    = "REGINA-NODE-" + $sealRoot.Substring(2, 16).ToUpper()

    # Write Sidecar JSON, NTFS Alternate Data Stream (:ReginaNodeAds), and Rolling JSONL Ledger
    $sidecarPath = "C:\RobclawD\REGINA_MULTIAGENT_ATTESTATION.json"
    $ledgerPath  = "C:\RobclawD\s146_seal_ledger.jsonl"
    $record = [ordered]@{
        proof_id    = $proofId
        utc         = $utcNow
        merkle_root = $merkleRoot
        seal_root   = $sealRoot
        agents      = $agents | ForEach-Object { @{ id = $_.Id; leaf = $_.Leaf; online = $_.Up } }
    }
    $jsonCompact = $record | ConvertTo-Json -Compress -Depth 4
    Write-RdLfRaw -TargetPath $sidecarPath -Text (($record | ConvertTo-Json -Depth 4) -replace "`r`n", "`n")
    Write-RdLfRaw -TargetPath "${sidecarPath}:ReginaNodeAds" -Text $jsonCompact
    Add-Content -Path $ledgerPath -Value $jsonCompact -Encoding ASCII

    # Render Live Banner
    Write-Host "================================================================================" -ForegroundColor Gray
    Write-Host "      [REGINA LAW v8.1] DISTRIBUTED MULTI-AGENT NODE ENVIRONMENT ACTIVE" -ForegroundColor Cyan
    Write-Host "================================================================================" -ForegroundColor Gray
    Write-Host " LEGAL MANDATE           : EVIDENCE ACT 1995 (CTH) SECTION 146 ATTESTATION" -ForegroundColor White
    Write-Host " UNIQUE PROOF ID         : $proofId" -ForegroundColor Yellow
    Write-Host " UTCNOW TIMESTAMP        : $utcNow" -ForegroundColor White
    Write-Host " SYSTEM COMMAND REGS     : COMMAND: @backupsonbackupsrobby-cyber | CAPTURE: @backupsonbackupsrobby-cyber" -ForegroundColor Cyan
    Write-Host " HARDWARE ASSET ROOT     : Node: $env:COMPUTERNAME ($threads Threads) | RAM: $ramGb GB" -ForegroundColor White
    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor Gray
    Write-Host "  MASTER FRANCHISOR      : Robdoe PTY TLD (AU Franchise Code Insulated)" -ForegroundColor White
    Write-Host "  BYZANTINE LAYERING     : E14 Oracle Infrastructure (14/14 Consensus Locked)" -ForegroundColor Green
    Write-Host "  CORE ASSET ROUTE       : RobDoe.com (STANDBY_LOCAL (34.42.100.71)) | ID: TENETAIAGENCY101" -ForegroundColor White
    Write-Host "  DEED RESOLUTION        : =====> aiagency101.xyo" -ForegroundColor Yellow
    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor Gray
    Write-Host " ACTIVE RUNTIME AGENT NODE SPECIFICATIONS (4-LEAF MERKLE TREE):" -ForegroundColor Cyan
    foreach ($ag in $agents) {
        $mark  = if ($ag.Up) { "[+]" } else { "[-]" }
        $color = if ($ag.Up) { "Green" } else { "Yellow" }
        Write-Host "  $mark $($ag.Id) [$($ag.Leaf)] | $($ag.Name) | $($ag.Desc)" -ForegroundColor $color
    }
    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor Gray
    Write-Host "  CRYPTOGRAPHIC PROVENANCE SEED ROOTS:" -ForegroundColor White
    Write-Host "    [+] 4-AGENT MERKLE TREE ROOT  : $merkleRoot" -ForegroundColor Green
    Write-Host "    [+] SECTION 146 SEAL ROOT     : $sealRoot" -ForegroundColor Cyan
    Write-Host "    [+] NTFS ADS & SIDECAR        : REGINA_MULTIAGENT_ATTESTATION.json (:ReginaNodeAds)" -ForegroundColor Yellow
    Write-Host "================================================================================" -ForegroundColor Gray
}

. 'C:\RobclawD\Koru5DEngine.ps1'

function Get-Web3DeedStatus {
    param([string]$Domain = "aiagency101.xyo")

    $Wallets = @(
        @{ Label = "Self-Custody #1"; Addr = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018" },
        @{ Label = "Self-Custody #2"; Addr = "0xabf4e0A237E4632b1740fdBe118162aA33b4F5aD" },
        @{ Label = "Custody Lite   "; Addr = "0x1AE2AF702063d304F8EBAC2153c91D79c62E381c" }
    )

    $Chains = @(
        @{ Name = "Ethereum"; Symbol = "ETH"; Rpc = "https://publicnode.com" },
        @{ Name = "Polygon "; Symbol = "POL"; Rpc = "https://publicnode.com" },
        @{ Name = "BNB     "; Symbol = "BNB"; Rpc = "https://publicnode.com" }
    )

    Write-Host "================================================================================" -ForegroundColor Gray
    Write-Host " WEB3 DEED & DOMAIN MINTING TELEMETRY // RESOLVES TO: $Domain" -ForegroundColor Cyan
    Write-Host "================================================================================" -ForegroundColor Gray

    foreach ($w in $Wallets) {
        Write-Host "[$($w.Label)] $($w.Addr)" -ForegroundColor Yellow
        foreach ($c in $Chains) {
            $hexBal = Invoke-EvmBftRpc -RpcUrl $c.Rpc -Method "eth_getBalance" -Params @($w.Addr, "latest")
            if ($hexBal) {
                $cleanHex = ($hexBal -replace '^0x', '')
                if ($cleanHex -eq "") { $cleanHex = "0" }
                $wei = [System.Numerics.BigInteger]::Parse("0$cleanHex", [System.Globalization.NumberStyles]::AllowHexSpecifier)
                $eth = [Math]::Round(([double]$wei / 1e18), 6)
                Write-Host "    |-- $($c.Name) : $eth $($c.Symbol)" -ForegroundColor Green
            } else {
                Write-Host "    |-- $($c.Name) : RPC_UNREACHABLE" -ForegroundColor DarkGray
            }
        }
    }

    # Check DNS / Unstoppable Resolution Metadata
    try {
        $dns = Resolve-DnsName -Name $Domain -ErrorAction SilentlyContinue
        if ($dns) {
            Write-Host "[+] DNS Record Active for $Domain" -ForegroundColor Green
        } else {
            Write-Host "[~] Web3 On-Chain Deed: $Domain (Unstoppable / XYO Namespace)" -ForegroundColor Cyan
        }
    } catch {
        Write-Host "[~] Web3 On-Chain Deed: $Domain (Unstoppable / XYO Namespace)" -ForegroundColor Cyan
    }
    Write-Host "================================================================================" -ForegroundColor Gray
}

function Register-1of1TokenDeeds {
    param([string]$OutputPath = "C:\RobclawD\sovereign_1of1_deeds.json")

    $Owners = @(
        @{ Role = "PRIMARY_SELF_CUSTODY"; Address = "0x84CA4aFC3F395ebc0b519680B546Cd604C9c2018"; Share = "100%" },
        @{ Role = "SECONDARY_SELF_CUSTODY"; Address = "0xabf4e0A237E4632b1740fdBe118162aA33b4F5aD"; Share = "100%" },
        @{ Role = "CUSTODY_LITE_VAULT"; Address = "0x1AE2AF702063d304F8EBAC2153c91D79c62E381c"; Share = "100%" }
    )

    $Deeds = @(
        @{ TokenId = "1-of-1-001"; Domain = "aiagency101.xyo"; Standard = "ERC-721"; Namespace = "XYO / Unstoppable"; AutoMint = $true },
        @{ TokenId = "1-of-1-002"; Domain = "robdoe.com"; Standard = "ERC-721"; Namespace = "DNS-Tokenized"; AutoMint = $true }
    )

    $sha = [System.Security.Cryptography.SHA256]::Create()
    $utcNow = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    $rawPayload = ($Owners | ConvertTo-Json -Compress) + "|" + ($Deeds | ConvertTo-Json -Compress)
    $deedRoot = "0x" + ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($rawPayload))) -replace "-", "").ToLower()

    $manifest = [ordered]@{
        ownership      = "100_PERCENT_SOVEREIGN"
        token_standard = "ERC-721 (1 of 1)"
        updated_utc    = $utcNow
        deed_root      = $deedRoot
        wallets        = $Owners
        tokenized_dns  = $Deeds
    }

    $jsonStr = $manifest | ConvertTo-Json -Depth 5
    Write-RdLfRaw -TargetPath $OutputPath -Text $jsonStr
    Write-RdLfRaw -TargetPath "${OutputPath}:SovereignDeedAds" -Text $deedRoot

    Write-Host "================================================================================" -ForegroundColor Gray
    Write-Host " 1-OF-1 ERC-721 TOKENIZED DEED REGISTRY // 100% SOVEREIGN OWNERSHIP LOCKED" -ForegroundColor Cyan
    Write-Host "================================================================================" -ForegroundColor Gray
    foreach ($d in $Deeds) {
        Write-Host "[+] $($d.TokenId) | $($d.Domain.PadRight(18)) | $($d.Standard) | Auto-Mint: $($d.AutoMint)" -ForegroundColor Green
    }
    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor Gray
    Write-Host "[+] Sovereign Deed Root : $deedRoot" -ForegroundColor Yellow
    Write-Host "[+] Manifest & NTFS ADS : $OutputPath (:SovereignDeedAds)" -ForegroundColor Cyan
    Write-Host "================================================================================" -ForegroundColor Gray
    return $deedRoot
}

function Invoke-EnerGiEcosystem {
    param([ValidateSet("Status", "FullPulse", "UnifiedPulse", "AcousticSeal")][string]$Mode = "Status")
    $EnerGiRoot = "C:\RobclawD\EnerGi"
    if (-not (Test-Path $EnerGiRoot)) { Write-Warning "[-] EnerGi repo not found at $EnerGiRoot"; return }
    Push-Location $EnerGiRoot
    switch ($Mode) {
        "Status"       { if (Test-Path ".\Get-EcosystemStatus.ps1")      { & ".\Get-EcosystemStatus.ps1" } }
        "FullPulse"    { if (Test-Path ".\Invoke-FullEcosystemPulse.ps1") { & ".\Invoke-FullEcosystemPulse.ps1" } }
        "UnifiedPulse" { if (Test-Path ".\Invoke-UnifiedSovereignPulse.ps1") { & ".\Invoke-UnifiedSovereignPulse.ps1" } }
        "AcousticSeal" { if (Test-Path ".\Invoke-AcousticSealBroadcast.ps1") { & ".\Invoke-AcousticSealBroadcast.ps1" } }
    }
    Pop-Location
}

$env:PATH = "C:\Users\xyoai\.foundry\bin;$env:PATH"

function Invoke-LiquidityInvariant {
    param([string]$StatePath = "C:\RobclawD\live_liquidity_state.json")
    if (-not (Test-Path $StatePath)) { Write-Warning "[-] Missing $StatePath"; return }
    $obj = Get-Content -Path $StatePath -Raw | ConvertFrom-Json
    $ld  = $obj.liquidity_data

    Write-Host "==============================================================================" -ForegroundColor Gray
    Write-Host " LIQUIDITY INVARIANT & PROPERTY POOLING AUDIT (INVARIANT: $($ld.invariant_base))" -ForegroundColor Cyan
    Write-Host "==============================================================================" -ForegroundColor Gray
    Write-Host " System Status : $($ld.system_status) | Compliance: AU-ATO / UK-HMRC" -ForegroundColor Green
    Write-Host " Hyper Seal    : $($obj.hyper_seal.Substring(0,32))... (SHA-512)" -ForegroundColor Yellow
    Write-Host "------------------------------------------------------------------------------" -ForegroundColor Gray

    foreach ($p in $ld.pools.PSObject.Properties) {
        $poolName = $p.Name.PadRight(8)
        $vol      = $p.Value.volume.ToString().PadLeft(10)
        $stat     = $p.Value.status
        $extra    = if ($p.Value.PSObject.Properties["anchor"]) { " (Anchor: $($p.Value.anchor))" } else { "" }
        Write-Host "  [+] $poolName | Vol: $vol | Status: $stat$extra" -ForegroundColor White
    }
    Write-Host "==============================================================================" -ForegroundColor Gray

    if (Get-Command python -ErrorAction SilentlyContinue) {
        python "C:\RobclawD\asset_tracker.py"
    }
}

function Start-OllamaNode2 {
    param([int]$Port = 11435)
    try {
        $null = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/api/tags" -Method Get -TimeoutSec 1
        Write-Host "[+] Ollama Node :$Port already ONLINE." -ForegroundColor Green
        return
    } catch {}

    $OllamaExe = "$HOME\AppData\Local\Programs\Ollama\ollama.exe"
    if (Test-Path $OllamaExe) {
        $env:OLLAMA_HOST = "127.0.0.1:$Port"
        Start-Process -FilePath $OllamaExe -ArgumentList "serve" -WindowStyle Hidden
        Remove-Item Env:\OLLAMA_HOST -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        Get-OllamaStack
    } else {
        Write-Warning "[-] Ollama binary not found at $OllamaExe"
    }
}

function Invoke-AllRepos72ChOn {
    $Repos = @(
        "C:\RobclawD\EnerGi",
        "C:\RobclawD\T800-AiGC",
        "C:\RobclawD\AiAgency.101",
        "C:\RobclawD\Anthropic-Cybersecurity-SkillsftRobdoe.com",
        "C:\RobclawD\atmospheric-truth-layer"
    )
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $roots = @()
    foreach ($r in $Repos) {
        if (Test-Path $r) {
            Write-Host "`n[~] Sweeping $r ..." -ForegroundColor Yellow
            $root = Invoke-72ChOnChakra -ScanRoot $r
            $roots += $root
        }
    }
    $master = "0x" + ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(($roots -join "|")))) -replace "-", "").ToLower()
    Write-Host "`n[+] 5-REPO UNIFIED 72-CHON MASTER ROOT : $master" -ForegroundColor Green
    return $master
}

function Test-EnerGiContracts {
    if (-not (Test-Path "C:\RobclawD\EnerGi")) { Write-Warning "[-] EnerGi folder missing"; return }
    Push-Location "C:\RobclawD\EnerGi"
    Write-Host "[~] Running Foundry Smart Contract Test Suite (forge test -vv)..." -ForegroundColor Cyan
    & "$HOME\.foundry\bin\forge.exe" test -vv
    Pop-Location
}

function Get-RobHelp {
    Write-Host "==============================================================================" -ForegroundColor Gray
    Write-Host " ROBCLAWD // MASTER POWERSHELL 5.1 COMMAND INDEX (40MHz / 115200)" -ForegroundColor Cyan
    Write-Host "==============================================================================" -ForegroundColor Gray
    $cmds = @(
        @("Get-RobStatus",             "Audit git, python, ffmpeg, ollama, gh & witness tag count"),
        @("Start-OllamaNode2",         "Boot parallel Ollama inference node on :11435"),
        @("Get-OllamaStack",           "Check online status & models on :11434 and :11435"),
        @("Invoke-EnerGiEcosystem",    "Control EnerGi chain (-Mode Status|FullPulse|UnifiedPulse|AcousticSeal)"),
        @("Test-EnerGiContracts",      "Run Foundry forge test suite on ERC-20/721/1155 contracts"),
        @("Get-Web3DeedStatus",        "Poll live ETH/POL/BNB balances across your 3 sovereign wallets"),
        @("Register-1of1TokenDeeds",   "Generate & seal 1-of-1 ERC-721 domain deed manifest + NTFS ADS"),
        @("Invoke-LiquidityInvariant", "Audit 932808725 invariant, 6 pools & SHA-512 hyper_seal"),
        @("Invoke-72ChOnChakra",       "Route any folder across 72 color-coded Chakra arcsecond channels"),
        @("Invoke-AllRepos72ChOn",     "Sweep all 5 workspace repos into one unified 72-ChOn Merkle root"),
        @("Invoke-5dKoruFractalNft",   "Render 7-Chakra 5D Koru spiral (-LiveMotion for real-time spin)"),
        @("Invoke-TenetM2",            "Compute bidirectional t+/t- temporal pincer convergence"),
        @("Invoke-ReginaNodeBanner",   "Print live Section 146 multi-agent attestation & Merkle banner"),
        @("Sync-BackupWitness",        "Commit, sign & push dev + timestamped tag to @backupsonbackupsrobby-cyber"),
        @("Start-RugbyLoop",           "Launch 24/7 zero-drop FFmpeg/VLC stream watchdog"),
        @("Show-Clean-Tree",           "Render clean ASCII directory tree (40MHZ-115200 spec)")
    )
    foreach ($c in $cmds) {
        Write-Host ("  {0,-28} -> {1}" -f $c[0], $c[1]) -ForegroundColor White
    }
    Write-Host "==============================================================================" -ForegroundColor Gray
}

# --- ROBCLAWD MODULAR STACK AUTO-LOADER & MASTER STATUS ---
$RobclawModules = @(
    "C:\RobclawD\Invoke-CyberShieldAudit.ps1",
    "C:\RobclawD\Invoke-BlackjackMatrix8D.ps1",
    "C:\RobclawD\Invoke-RouletteAlgebra37.ps1",
    "C:\RobclawD\Invoke-DreamtimeKoruJulia.ps1",
    "C:\RobclawD\Invoke-5dKoruLiveStream.ps1"
)

foreach ($mod in $RobclawModules) {
    if (Test-Path $mod) {
        . $mod
    }
}

function Get-RobclawDStatus {
    Set-Location "C:\RobclawD"
    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host " ROBCLAWD // MASTER SYSTEM STATUS (40 MHz | PS 5.1)" -ForegroundColor Yellow
    Write-Host "================================================================================" -ForegroundColor Cyan

    $HeadInfo = git log -n 1 --oneline --decorate 2>$null
    $TagCount = @(git tag --list 2>$null).Count
    Write-Host " Git Witness Head : $HeadInfo" -ForegroundColor Green
    Write-Host " Total Witness Tags: $TagCount" -ForegroundColor Cyan

    foreach ($port in @(11434, 11435, 9001)) {
        $listening = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
        $label = if ($port -eq 9001) { "EHF Biometric API" } else { "Ollama Node" }
        $state = if ($listening) { "ONLINE" } else { "OFFLINE" }
        $color = if ($listening) { "Green" } else { "DarkGray" }
        Write-Host (" Port {0,-5} ({1,-17}) : {2}" -f $port, $label, $state) -ForegroundColor $color
    }

    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host " Loaded Commands  : Invoke-13MsMastery | Invoke-CyberShieldAudit" -ForegroundColor White
    Write-Host "                    Invoke-BlackjackMatrix8D | Invoke-13HandSprintAt156" -ForegroundColor White
    Write-Host "                    Invoke-RouletteAlgebra37 | Invoke-Roulette3PartMatrix" -ForegroundColor White
    Write-Host "                    Invoke-DreamtimeKoruJulia | Invoke-5dKoruLiveStream" -ForegroundColor White
    Write-Host "================================================================================" -ForegroundColor Cyan
}
function Invoke-EhfEngine {
    param(
        [int]$HeartRate   = 60,
        [int]$HrvScore    = 85,
        [int]$StressScore = 25,
        [int]$SleepScore  = 90,
        [int]$EnergyScore = 88,
        [double]$GridSync = 95.0
    )

    $now = Get-Date
    $hr  = $now.Hour

    # 1. Circadian Rhythm & Brain Wave Band Mapping (24h Clock)
    if ($hr -ge 22 -or $hr -lt 2) {
        $phase = "DEEP_SLEEP";     $state = "Sleep";      $freq = "1.0 Hz (Delta)"
    } elseif ($hr -ge 2 -and $hr -lt 6) {
        $phase = "LIGHT_SLEEP";    $state = "Recovery";   $freq = "2.0 Hz (Delta)"
    } elseif ($hr -ge 6 -and $hr -lt 7) {
        $phase = "WAKE_UP";        $state = "Relaxed";    $freq = "10.0 Hz (Alpha)"
    } elseif ($hr -ge 7 -and $hr -lt 9) {
        $phase = "MORNING_PEAK";   $state = "Peak Focus"; $freq = "10.0 Hz (Alpha-Beta)"
    } elseif ($hr -ge 9 -and $hr -lt 12) {
        $phase = "FOCUS_WINDOW";   $state = "Deep Work";  $freq = "6.0 Hz (Theta)"
    } elseif ($hr -ge 12 -and $hr -lt 15) {
        $phase = "POST_LUNCH_DIP"; $state = "Relaxed";    $freq = "10.0 Hz (Alpha)"
    } elseif ($hr -ge 15 -and $hr -lt 17) {
        $phase = "AFTERNOON_PEAK"; $state = "Creative";   $freq = "20.0 Hz (Beta-Gamma)"
    } else {
        $phase = "EVENING_WIND";   $state = "Relaxed";    $freq = "10.0 Hz (Alpha)"
    }

    # 2. Performance Score & Consensus Alignment Readiness
    $perfScore = [Math]::Round((($HrvScore + (100 - $StressScore) + $SleepScore + $EnergyScore) / 4.0), 2)
    $readiness = [Math]::Round((($perfScore + $GridSync) / 2.0), 2)

    if ($readiness -ge 90) {
        $gate = "CRITICAL_READY"; $color = "Green"
    } elseif ($readiness -ge 75) {
        $gate = "READY";          $color = "Cyan"
    } elseif ($readiness -ge 60) {
        $gate = "CAUTION";        $color = "Yellow"
    } else {
        $gate = "NOT_READY";      $color = "Red"
    }

    # 3. Smart Biomarker Triggers
    $recs = @()
    if ($HeartRate -gt 100)  { $recs += "HR > 100 BPM: Deep breathing breaks (4-7-8 technique)" }
    if ($HeartRate -lt 50)   { $recs += "HR < 50 BPM: Light movement to increase circulation" }
    if ($SleepScore -lt 70)  { $recs += "Sleep < 70%: Avoid screens 1hr before bed, cool room (16-18C)" }
    if ($StressScore -gt 60) { $recs += "Stress > 60: 5-min meditation or cold exposure (15C)" }
    if ($recs.Count -eq 0)   { $recs += "Biomarkers optimal: Execute 90-min deep work block & hydrate (500ml water + electrolytes)" }

    Write-Host "==============================================================================" -ForegroundColor Gray
    Write-Host " EHF // EFFICIENT HUMAN FREQUENCY & CONSENSUS ALIGNMENT ENGINE" -ForegroundColor Cyan
    Write-Host "==============================================================================" -ForegroundColor Gray
    Write-Host " Local Time        : $($now.ToString('yyyy-MM-dd HH:mm:ss')) | Phase: $phase" -ForegroundColor White
    Write-Host " Cognitive State   : $state | Optimal Band: $freq" -ForegroundColor Yellow
    Write-Host " Biomarkers        : HR ${HeartRate}bpm | HRV ${HrvScore}ms | Stress ${StressScore} | Sleep ${SleepScore}% | Energy ${EnergyScore}%" -ForegroundColor White
    Write-Host " Performance Score : $perfScore% | Grid Sync: $GridSync%" -ForegroundColor Cyan
    Write-Host " Decision Gate     : $readiness% -> [$gate]" -ForegroundColor $color
    Write-Host "------------------------------------------------------------------------------" -ForegroundColor Gray
    foreach ($r in $recs) {
        Write-Host "  [+] $r" -ForegroundColor $color
    }
    Write-Host "==============================================================================" -ForegroundColor Gray
}

function Get-EhfApi {
    param([int]$Port = 9001, [string]$Endpoint = "status")
    $uri = [string]::Join('/', @("http://127.0.0.1:$Port", "api", "ehf", $Endpoint))
    try {
        return Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec 3
    } catch {
        Write-Warning "[-] EHF API offline on :$Port ÃƒÂ¢Ã¢â€šÂ¬Ã¢â‚¬Â starting ehf_server.py..."
        Start-Process -FilePath "python" -ArgumentList "C:\RobclawD\ehf_server.py" -WindowStyle Hidden
        Start-Sleep -Seconds 2
        return Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec 3
    }
}

function Update-EhfBiomarkers {
    param(
        [int]$HeartRate = 60,
        [int]$Hrv = 68,
        [int]$Stress = 22,
        [int]$SleepQuality = 90,
        [int]$Energy = 88,
        [int]$MentalClarity = 91,
        [int]$Port = 9001
    )
    $uri = [string]::Join('/', @("http://127.0.0.1:$Port", "api", "ehf", "biomarkers"))
    $payload = @{
        heart_rate     = $HeartRate
        hrv            = $Hrv
        stress         = $Stress
        sleep_quality  = $SleepQuality
        energy         = $Energy
        mental_clarity = $MentalClarity
    } | ConvertTo-Json -Compress
    $res = Invoke-RestMethod -Uri $uri -Method Post -Body $payload -ContentType "application/json" -TimeoutSec 3
    Write-Host "[+] EHF Biomarkers Updated on :$Port -> Readiness: $((Get-EhfApi -Port $Port).readiness_level)" -ForegroundColor Green
    return $res
}

function Invoke-TriCultureE14 {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $RuHello  = -join ([char[]](0x041F,0x0440,0x0438,0x0432,0x0435,0x0442,0x002C,0x0020,0x0420,0x043E,0x0431,0x0021))
    $RuStatus = -join ([char[]](0x0421,0x0438,0x0441,0x0442,0x0435,0x043C,0x0430,0x0020,0x0415,0x0031,0x0034,0x0020,0x0430,0x043A,0x0442,0x0438,0x0432,0x043D,0x0430))

    $Nodes = @(
        @{ Id = "E14-01"; Lang = "MURRI "; Phrase = "Galiya! Yalga-ya (Peace on Country)"; Color = "DarkYellow" },
        @{ Id = "E14-02"; Lang = "MAORI "; Phrase = "Kia ora! Mauri ora ki te ao (Life force)"; Color = "Green" },
        @{ Id = "E14-03"; Lang = "RUSSIA"; Phrase = "$RuHello - $RuStatus (40MHz Lock)"; Color = "Cyan" },
        @{ Id = "E14-04"; Lang = "MURRI "; Phrase = "Bujari gamarruwa (Good day from Eora / Sydney)"; Color = "Yellow" },
        @{ Id = "E14-05"; Lang = "MAORI "; Phrase = "Kia kaha, kia maia, kia manawanui (Stay strong)"; Color = "Magenta" },
        @{ Id = "E14-06"; Lang = "RUSSIA"; Phrase = "Poryadok i Tochnost - 1,296,000 Arcseconds"; Color = "Blue" },
        @{ Id = "E14-07"; Lang = "UNISON"; Phrase = "Woven Sovereign Core: Country + Koru + Consensus"; Color = "White" }
    )

    $sha = [System.Security.Cryptography.SHA256]::Create()
    $chain = "0x0000000000000000000000000000000000000000000000000000000000000000"

    Write-Host "==============================================================================" -ForegroundColor Gray
    Write-Host " E14 // TRI-CULTURAL SOVEREIGN RESONATOR (RUSSIAN + MURRI + MAORI)" -ForegroundColor Cyan
    Write-Host "==============================================================================" -ForegroundColor Gray

    foreach ($n in $Nodes) {
        $payload = "$($n.Id):$($n.Lang):$($n.Phrase):$chain"
        $chain = "0x" + ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($payload))) -replace "-", "").ToLower()
        Write-Host "[$($n.Id)] [$($n.Lang)] " -NoNewline -ForegroundColor White
        Write-Host "$($n.Phrase)" -NoNewline -ForegroundColor $n.Color
        Write-Host (" | {0}..." -f $chain.Substring(0,14)) -ForegroundColor DarkGray
    }

    Write-Host "==============================================================================" -ForegroundColor Gray
    Write-Host "[+] Woven Tri-Cultural Merkle Root : $chain" -ForegroundColor Green
    Write-Host "==============================================================================" -ForegroundColor Gray
    return $chain
}

function Clone-RobRepo {
    param([Parameter(Mandatory=$true)][string]$Repo)
    Push-Location "C:\RobclawD"

    $parts = $Repo -split '/'
    if ($parts.Count -ne 2) { Write-Warning "[-] Format must be Owner/RepoName"; Pop-Location; return }
    $owner = $parts[0]
    $name  = $parts[1]
    $targetDir = Join-Path "C:\RobclawD" $name

    if (-not (Test-Path $targetDir)) {
        $repoUrl = [string]::Join('/', @('https://github.com', $owner, "$name.git"))
        Write-Host "[~] Cloning $Repo -> $targetDir ..." -ForegroundColor Cyan
        git clone -c core.protectNTFS=false -c core.symlinks=false $repoUrl
    } else {
        Write-Host "[~] $name already exists locally ÃƒÂ¢Ã¢â€šÂ¬Ã¢â‚¬Â updating & re-sealing..." -ForegroundColor Yellow
    }

    # Isolate folder in parent .gitignore
    $gitIgnore = "C:\RobclawD\.gitignore"
    if ((Test-Path $gitIgnore) -and (-not (Select-String -Path $gitIgnore -Pattern "^$([regex]::Escape($name))/" -Quiet))) {
        Add-Content -Path $gitIgnore -Value "$name/" -Encoding ASCII
    }

    if (Test-Path $targetDir) {
        $chRoot  = Invoke-72ChOnChakra -ScanRoot $targetDir
        $files   = @(Get-ChildItem -Path $targetDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notlike "*\.git\*" })
        $headSha = (git -C $targetDir rev-parse --short=12 HEAD 2>$null).Trim()
        $branch  = (git -C $targetDir rev-parse --abbrev-ref HEAD 2>$null).Trim()
        $utcNow  = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        $safeKey = ($name -replace '[^a-zA-Z0-9]', '_').ToUpper()
        $proofId = "${safeKey}-72CH-" + $chRoot.Substring(2, 12).ToUpper()

        $sealFile = Join-Path "C:\RobclawD" "${safeKey}_SEAL.json"
        $sealObj  = [ordered]@{
            proof_id      = $proofId
            repository    = $Repo
            branch        = $branch
            head          = $headSha
            files_routed  = $files.Count
            chakra_root   = $chRoot
            timestamp_utc = $utcNow
        }
        [System.IO.File]::WriteAllText($sealFile, (($sealObj | ConvertTo-Json -Depth 3) -replace "`r`n", "`n"), [System.Text.UTF8Encoding]::new($false))
        Write-RdLfRaw -TargetPath "${sealFile}:RepoSealAds" -Text "$proofId|$chRoot"

        Write-Host "[+] Sealed : $Repo ($($files.Count) files) -> $sealFile" -ForegroundColor Green

        try {
            $port = New-Object System.IO.Ports.SerialPort "COM5", 115200, "None", 8, "One"
            $port.DtrEnable = $true; $port.RtsEnable = $true; $port.Open()
            $port.WriteLine("REPO_SEAL|ID:$proofId|FILES:$($files.Count)|ROOT:$chRoot`r`n")
            $port.Close(); $port.Dispose()
        } catch {}

        Sync-BackupWitness -Message "feat(repo): lock $Repo 72-ChOn seal $chRoot"
    }
    Pop-Location
}

function Invoke-AllRepos72ChOn {
    # Dynamically discover every cloned git repository inside C:\RobclawD
    $RepoDirs = @(Get-ChildItem -Path "C:\RobclawD" -Directory | Where-Object { Test-Path (Join-Path $_.FullName ".git") })
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $roots = @()
    $totalFiles = 0

    Write-Host "==============================================================================" -ForegroundColor Gray
    Write-Host " MASTER MULTI-REPO 72-CHON SWEEP ($($RepoDirs.Count) REPOSITORIES DETECTED)" -ForegroundColor Cyan
    Write-Host "==============================================================================" -ForegroundColor Gray

    foreach ($dir in $RepoDirs) {
        Write-Host "`n[~] Channeling $($dir.Name) ..." -ForegroundColor Yellow
        $root = Invoke-72ChOnChakra -ScanRoot $dir.FullName
        $count = @(Get-ChildItem -Path $dir.FullName -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notlike "*\.git\*" }).Count
        $totalFiles += $count
        $roots += "$($dir.Name):$root"
    }

    $master = "0x" + ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(($roots -join "|")))) -replace "-", "").ToLower()
    Write-Host "`n==============================================================================" -ForegroundColor Gray
    Write-Host "[+] REPOSITORIES SWEPT      : $($RepoDirs.Count) repositories ($totalFiles total files)" -ForegroundColor White
    Write-Host "[+] UNIFIED 72-CHON ROOT    : $master" -ForegroundColor Green
    Write-Host "==============================================================================" -ForegroundColor Gray
    return $master
}
if (Test-Path "C:\RobclawD\Invoke-RobclawDMasterSeal.ps1") { . "C:\RobclawD\Invoke-RobclawDMasterSeal.ps1" }

function Sync-BackupWitness {
    param(
        [string]$Message = "chore(witness): dual-account state lock",
        [string]$TagPrefix = "regina-law"
    )
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    Push-Location "C:\RobclawD"

    git add .
    git commit -S -m "$Message" 2>$null
    $tagName = "$TagPrefix-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    git tag -a $tagName -m "Dual-Account Witness Lock [$tagName] // @backupsonbackupsrobby-cyber + @LadbotOneLad"

    $Remotes = @(
        @("backupsonbackupsrobby-cyber", "origin"),
        @("LadbotOneLad", "ladbot")
    )
    foreach ($r in $Remotes) {
        Write-Host "[~] Pushing witness seal -> @$($r[0]) ($($r[1]))..." -ForegroundColor Cyan
        gh auth switch -u $r[0] 2>$null
        gh auth setup-git
        git push $r[1] dev --force 2>$null
        git push $r[1] $tagName 2>$null
    }

    gh auth switch -u backupsonbackupsrobby-cyber 2>$null
    gh auth setup-git
    Write-Host "[+] Dual-Account Witness Locked & Pushed ($tagName) -> @backupsonbackupsrobby-cyber + @LadbotOneLad" -ForegroundColor Green
    Pop-Location
    $ErrorActionPreference = $prevEap
}

# Auto-import modular .psm1 architecture
Get-ChildItem -Path "C:\RobclawD\modules\*.psm1" -ErrorAction SilentlyContinue | ForEach-Object {
    Import-Module $_.FullName -Force -Global
}
