Set-Location "C:\AiAgency101"

# 1. Check Python & Git versions safely
$GitVer    = if (Get-Command git -ErrorAction SilentlyContinue) { (& git --version) } else { "Not detected" }
$PythonVer = if (Get-Command python -ErrorAction SilentlyContinue) { (& python --version) } else { "Not detected" }

Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host " AIAGENCY.101 LOCAL RUNTIME READY (C:\AiAgency101)" -ForegroundColor Cyan
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host " GIT VERSION      : $GitVer" -ForegroundColor Green
Write-Host " PYTHON VERSION   : $PythonVer" -ForegroundColor Green
Write-Host " DOCKER STATUS    : Not installed (Using native Python + PowerShell 5.1)" -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan

# 2. Create Python virtual environment & install dependencies if requirements.txt exists
if ($PythonVer -ne "Not detected") {
    if (-not (Test-Path ".\venv")) {
        Write-Host "`n[PYTHON] Creating local virtual environment (.\venv)..." -ForegroundColor Cyan
        & python -m venv venv
    }
    if (Test-Path ".\requirements.txt") {
        Write-Host "[PYTHON] Installing packages from requirements.txt..." -ForegroundColor Cyan
        & .\venv\Scripts\python.exe -m pip install --upgrade pip --quiet
        & .\venv\Scripts\pip.exe install -r requirements.txt --quiet
    }
}

# 3. List available Python & PowerShell entry scripts in C:\AiAgency101
Write-Host "`n[AVAILABLE ENTRY SCRIPTS IN C:\AiAgency101]:" -ForegroundColor Magenta
Get-ChildItem -File | Where-Object { $_.Extension -in ".py", ".ps1" } | Select-Object Name, Length | Format-Table -AutoSize
