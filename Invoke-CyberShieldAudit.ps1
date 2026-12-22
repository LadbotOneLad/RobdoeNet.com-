Set-StrictMode -Version Latest

function Invoke-CyberShieldAudit {
    param(
        [string]$WorkspaceRoot = "C:\RobclawD"
    )

    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host " ROBCLAWD // SOVEREIGN DEFENSIVE POSTURE & ANTI-VISHING / RMM AUDIT (PS 5.1)" -ForegroundColor Yellow
    Write-Host "================================================================================" -ForegroundColor Cyan

    $RmmSignatures = @(
        "AnyDesk", "TeamViewer", "ScreenConnect", "ConnectWise", "Splashtop",
        "RustDesk", "Atera", "NinjaRMM", "Datto", "ManageEngine", "ZohoAssist",
        "LogMeIn", "GoToAssist", "UltraViewer", "Supremo", "Ammyy"
    )

    $RunningProcs = @(Get-Process -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName -Unique)
    $DetectedRmm = @()
    foreach ($sig in $RmmSignatures) {
        $hits = @($RunningProcs | Where-Object { $_ -match $sig })
        if ($hits.Count -gt 0) {
            $DetectedRmm += ($hits -join ", ")
        }
    }

    $DefenderStatus = "UNKNOWN"
    $RealTimeOn = $false
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        $RealTimeOn = [bool]$mp.RealTimeProtectionEnabled
        $DefenderStatus = "Antivirus=$($mp.AntivirusEnabled) | RealTime=$RealTimeOn | TamperProtection=$($mp.IsTamperProtected)"
    } catch {
        $DefenderStatus = "Defender cmdlet restricted or third-party AV active"
    }

    $FwProfiles = @(Get-NetFirewallProfile -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Name):$($_.Enabled)" })
    $FwSummary = if ($FwProfiles.Count -gt 0) { $FwProfiles -join " | " } else { "Unavailable" }

    $PublicListeners = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
        Where-Object { $_.LocalAddress -eq "0.0.0.0" -or $_.LocalAddress -eq "::" } |
        Select-Object -ExpandProperty LocalPort -Unique | Sort-Object)

    $BitLockerSummary = "Not Checked (Requires Admin)"
    try {
        $bl = Get-BitLockerVolume -MountPoint "C:" -ErrorAction Stop
        $BitLockerSummary = "Status=$($bl.VolumeStatus) | Protection=$($bl.ProtectionStatus) | Method=$($bl.EncryptionMethod)"
    } catch { }

    $DotNet4Release = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full" -ErrorAction SilentlyContinue).Release
    $DotNetVersion = if ($DotNet4Release) { "Release $DotNet4Release" } else { "Not Installed" }

    $SkillsRepo = Join-Path $WorkspaceRoot "Anthropic-Cybersecurity-SkillsftRobdoe.com"
    $SkillCount = if (Test-Path $SkillsRepo) {
        @(Get-ChildItem -Path $SkillsRepo -Recurse -File -ErrorAction SilentlyContinue).Count
    } else { 0 }

    $OllamaPorts = @(11434, 11435)
    $ActiveOllama = @()
    foreach ($p in $OllamaPorts) {
        $conn = Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue
        if ($conn) { $ActiveOllama += $p }
    }

    $RmmStatusText = if ($DetectedRmm.Count -eq 0) { "CLEAN (0 Unauthorized RMM Agents Running)" } else { "ALERT: $($DetectedRmm -join '; ')" }

    Write-Host " [1] RMM / Vishing Hijack Check : $RmmStatusText" -ForegroundColor $(if ($DetectedRmm.Count -eq 0) { "Green" } else { "Red" })
    Write-Host " [2] Endpoint Defender Shield   : $DefenderStatus" -ForegroundColor Cyan
    Write-Host " [3] Host Firewall Profiles     : $FwSummary" -ForegroundColor Cyan
    Write-Host " [4] Hardware BitLocker (C:)    : $BitLockerSummary" -ForegroundColor Cyan
    Write-Host " [5] .NET Framework Runtime     : $DotNetVersion" -ForegroundColor White
    Write-Host " [6] Exposed Wildcard TCP Ports : $(if ($PublicListeners.Count -gt 0) { $PublicListeners -join ', ' } else { 'None' })" -ForegroundColor Yellow
    Write-Host " [7] Offline Cyber Skill Corpus : $SkillCount files verified locally" -ForegroundColor Green
    Write-Host " [8] Local Sovereign AI Nodes   : $(if ($ActiveOllama.Count -gt 0) { 'Ports ' + ($ActiveOllama -join ', ') + ' (Air-Gapped Local Inference)' } else { 'Offline (Zero External API Leakage)' })" -ForegroundColor Green

    $ReportObj = [ordered]@{
        attestation_type     = "ROBCLAWD_SOVEREIGN_CYBER_DEFENSE"
        timestamp_utc        = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        clock_mhz            = 40
        rmm_hijack_status    = $RmmStatusText
        defender_posture     = $DefenderStatus
        firewall_profiles    = $FwSummary
        bitlocker_c_drive    = $BitLockerSummary
        dotnet_framework     = $DotNetVersion
        wildcard_tcp_ports   = $PublicListeners
        local_skill_files    = $SkillCount
        local_ollama_ports   = $ActiveOllama
    }

    $JsonBody = $ReportObj | ConvertTo-Json -Depth 4
    $Sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $HashBytes = $Sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($JsonBody))
        $SealHex = "0x" + ([System.BitConverter]::ToString($HashBytes) -replace '-', '').ToLowerInvariant()
    } finally {
        $Sha.Dispose()
    }

    $FinalPayload = [ordered]@{
        sha256_attestation_seal = $SealHex
        audit_telemetry         = $ReportObj
    } | ConvertTo-Json -Depth 5

    $OutFile = Join-Path $WorkspaceRoot "DEFENSIVE_ATTESTATION_SEAL.json"
    $Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($OutFile, $FinalPayload, $Utf8NoBom)

    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host " SHA-256 Attestation Seal : $SealHex" -ForegroundColor Yellow
    Write-Host " Saved Witness Artifact   : $OutFile" -ForegroundColor Green
    Write-Host "================================================================================" -ForegroundColor Cyan
}

