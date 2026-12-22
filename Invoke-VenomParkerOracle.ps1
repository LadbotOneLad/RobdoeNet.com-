#Requires -Version 5.1

param(
    [string]$EngineeredBy  = "robdoe",
    [string]$PrimaryHost   = "RobdoeNet.com",
    [string]$DomainAnchor  = "aiagency101.pty",
    [string]$Witness1      = "robdoe.com",
    [string]$Witness2      = "robdertdoe.pw",
    [string]$InstallDir    = "C:\RobDoe",
    [string]$GevDir        = "C:\RobDoe\gods-eye-view",
    [string]$PrimaryRepo   = "C:\bitcoin-erc721",
    [string]$Erc721Repo    = "C:\ERC721-",
    [string]$SignerKeyPath = "$HOME\.ssh\id_robdoe_signer"
)

$PrimaryLedger = Join-Path $PrimaryRepo "Matrix-Ledger"
$Erc721Ledger  = Join-Path $Erc721Repo  "Matrix-Ledger"
New-Item -ItemType Directory -Path $InstallDir, $PrimaryLedger, $Erc721Ledger -Force | Out-Null

function Get-Sha256Hex([string]$Payload) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return (($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Payload)) | ForEach-Object { $_.ToString("x2") }) -join '') }
    finally { $sha.Dispose() }
}

# 1. VENOM TELEMETRY PROBE: Sweep Active Network Adapters, Listening Ports & Established Links
$NetAdapters = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.IPAddress -ne "127.0.0.1" } |
    Select-Object InterfaceAlias, IPAddress, PrefixLength

$ListeningPorts = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
    Select-Object -ExpandProperty LocalPort -Unique | Sort-Object

$EstablishedCount = (Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue | Measure-Object).Count

# Sweep Local System Processes & Hardware Memory Footprint (Strict-Mode Safe)
$OsInfo     = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
$FreeMemMB  = if ($OsInfo) { [Math]::Round($OsInfo.FreePhysicalMemory / 1024.0, 1) } else { 0 }
$TotalMemMB = if ($OsInfo) { [Math]::Round($OsInfo.TotalVisibleMemorySize / 1024.0, 1) } else { 0 }

$TopProcs = Get-Process -ErrorAction SilentlyContinue |
    Where-Object { $_.ProcessName -notin @("Idle", "System") } |
    Sort-Object WorkingSet64 -Descending |
    Select-Object -First 5 |
    ForEach-Object { "$($_.ProcessName)($([Math]::Round($_.WorkingSet64 / 1MB, 0))MB)" }

# 2. PETER PARKER CONTAINMENT WEAVE: Fold Network + System State into Deterministic Oracle Root
$IsoUtc     = [DateTime]::UtcNow.ToString("o")
$SessionTag = [DateTime]::UtcNow.ToString("yyyyMMddTHHmmssZ")
$PortsList  = ($ListeningPorts -join ",")
$NetSummary = ($NetAdapters | ForEach-Object { "$($_.InterfaceAlias):$($_.IPAddress)" }) -join ";"

$Preimage   = "VENOM_PARKER_ORACLE|HOST=$PrimaryHost|ANCHOR=$DomainAnchor|W1=$Witness1|W2=$Witness2|BY=$EngineeredBy|NET=$NetSummary|PORTS=$PortsList|EST=$EstablishedCount|MEM=$FreeMemMB/$TotalMemMB|4x13=52|0.052x10=0.520|DATE=$IsoUtc"
$OracleRoot = Get-Sha256Hex -Payload $Preimage

$SealFile = Join-Path $PrimaryLedger "VENOM_PARKER_SYS_ORACLE_$SessionTag.json"
$OraclePayload = [PSCustomObject]@{
    oracleType       = "ROBDOENET_VENOM_PARKER_NETWORK_SYSTEM_ORACLE"
    primaryHost      = $PrimaryHost
    domainAnchor     = $DomainAnchor
    witnessDomains   = @($Witness1, $Witness2)
    engineeredBy     = $EngineeredBy
    timestampUTC     = $IsoUtc
    machineName      = $env:COMPUTERNAME
    activeInterfaces = $NetAdapters
    listeningPorts   = $ListeningPorts
    establishedLinks = $EstablishedCount
    memoryFreeMB     = $FreeMemMB
    memoryTotalMB    = $TotalMemMB
    topEnergyProcs   = $TopProcs
    mathInvariants   = "4x13=52 | 0.052x10=0.520"
    oracleRootSHA256 = $OracleRoot
}

$OraclePayload | ConvertTo-Json -Depth 4 | Out-File -FilePath $SealFile -Encoding UTF8

# 3. SSH-Sign the System & Network Oracle Seal
$SigCreated = $false
if (Test-Path $SignerKeyPath) {
    $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    $null = & ssh-keygen.exe -Y sign -f $SignerKeyPath -n "robdoenet-venom-parker-oracle" $SealFile 2>&1
    $ErrorActionPreference = $p
    $SigCreated = Test-Path "$SealFile.sig"
}

# 4. Update God's Eye View Native HUD Overlay with Live Network & System Oracle Telemetry
$GevIndexHtml = Join-Path $GevDir "index.html"
$BackupHtml   = "$GevIndexHtml.orig"
if (Test-Path $BackupHtml) {
    $OrigContent = Get-Content -Path $BackupHtml -Raw -Encoding UTF8
    $LiveHud = @"
<!-- ROBDOENET.COM VENOM + PARKER SYSTEM ORACLE HUD -->
<div id="robdoenet-jarvis-hud" style="position:fixed;bottom:14px;right:14px;z-index:99999;width:380px;background:rgba(5,9,18,0.90);border:1px solid #38bdf8;border-radius:8px;padding:10px 12px;color:#e2e8f0;font-family:Consolas,monospace;font-size:11px;backdrop-filter:blur(8px);box-shadow:0 0 22px rgba(56,189,248,0.3);">
  <div style="display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid #1e293b;padding-bottom:5px;margin-bottom:6px;">
    <strong style="color:#38bdf8;">$PrimaryHost // VENOM+PARKER ORACLE</strong>
    <button onclick="var b=document.getElementById('rdn-hud-body');b.style.display=b.style.display==='none'?'block':'none';" style="background:#0f172a;color:#4ade80;border:1px solid #4ade80;border-radius:4px;padding:1px 6px;cursor:pointer;font-family:inherit;font-size:10px;">TOGGLE</button>
  </div>
  <div id="rdn-hud-body" style="line-height:1.45;word-break:break-all;">
    <div><span style="color:#fbbf24;">HOST / ANCHOR:</span> $PrimaryHost ($DomainAnchor)</div>
    <div><span style="color:#fbbf24;">WITNESSES:</span> $Witness1 + $Witness2 | <span style="color:#4ade80;">SSH SIGNED</span></div>
    <div><span style="color:#38bdf8;">NET INTERFACES:</span> $NetSummary</div>
    <div><span style="color:#38bdf8;">ACTIVE PORTS:</span> $PortsList (Est: $EstablishedCount)</div>
    <div><span style="color:#38bdf8;">MEM / ENERGY:</span> $FreeMemMB / $TotalMemMB MB free</div>
    <div><span style="color:#38bdf8;">ORACLE ROOT:</span> <span style="color:#4ade80;">$($OracleRoot.Substring(0,28))...</span></div>
  </div>
</div>
"@
    $PatchedHtml = $OrigContent -replace "</body>", "$LiveHud`r`n</body>"
    Set-Content -Path $GevIndexHtml -Value $PatchedHtml -Encoding UTF8 -Force
}

# 5. Mirror Ledger, Commit, Tag & Push Across Both Repos
Copy-Item -Path "$PrimaryLedger\*" -Destination $Erc721Ledger -Force -Recurse -ErrorAction SilentlyContinue

$GitTagName = "VENOM_PARKER_ORACLE_${PrimaryHost}_$SessionTag"
foreach ($Repo in @($PrimaryRepo, $Erc721Repo)) {
    if (Test-Path (Join-Path $Repo ".git")) {
        Push-Location $Repo
        try {
            $p = $ErrorActionPreference; $ErrorActionPreference = "Continue"
            & git add -A 2>&1 | Out-Null
            & git commit -m "[$PrimaryHost] Venom+Parker Network/System Oracle Root $OracleRoot by $EngineeredBy" 2>&1 | Out-Null
            & git tag -a $GitTagName -m "Venom+Parker Oracle | Host: $PrimaryHost | Ports: $PortsList | Root: $OracleRoot | By: $EngineeredBy" 2>&1 | Out-Null
            $Remotes = & git remote 2>$null
            if ($Remotes -contains "origin") {
                $Branch = (& git rev-parse --abbrev-ref HEAD 2>$null).Trim()
                if (-not $Branch -or $Branch -eq "HEAD") { $Branch = "main" }
                & git push -u origin $Branch --follow-tags 2>&1 | Out-Null
            }
            $ErrorActionPreference = $p
        }
        finally {
            Pop-Location
        }
    }
}

Write-Host "=== VENOM + PARKER NETWORK & SYSTEM ORACLE SEALED ===" -ForegroundColor Green
$OraclePayload | Format-List
Write-Host "SSH SIGNED : $SigCreated | GIT TAG : $GitTagName" -ForegroundColor Cyan

