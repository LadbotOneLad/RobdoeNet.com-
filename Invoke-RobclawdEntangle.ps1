function Invoke-RobclawdEntangle {
    [CmdletBinding()]
    param(
        [string]$BaseDir = 'C:\RobclawD\repos',
        [string]$SshKey  = "$HOME\.ssh\id_robdoe_signer"
    )
    $ErrorActionPreference = 'Stop'; $env:GIT_EDITOR = 'true'
    if (-not (Test-Path $BaseDir)) { New-Item -ItemType Directory -Path $BaseDir -Force | Out-Null }

    $Targets = @(
        @{ Name = 'RobdoeDeepSeekN-V3';                       Slug = 'backupsonbackupsrobby-cyber/RobdoeDeepSeekN-V3' },
        @{ Name = 'hardesty48368-art.github.io.ftRobdoe.com'; Slug = 'backupsonbackupsrobby-cyber/hardesty48368-art.github.io.ftRobdoe.com' },
        @{ Name = 'RuViewftRobdoe.com';                       Slug = 'backupsonbackupsrobby-cyber/RuViewftRobdoe.com' }
    )

    Push-Location $BaseDir
    $prevEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        if (-not (Test-Path '.git')) { git init 2>&1 | Out-Null }
        if (Test-Path $SshKey) {
            $env:GIT_SSH_COMMAND = 'ssh -i "{0}" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new' -f $SshKey
        }

        $EntangledNodes = foreach ($T in $Targets) {
            $Dest = Join-Path $BaseDir $T.Name
            $Url  = "https://github.com"

            if (-not (Test-Path $Dest)) {
                Write-Host "[CLONING] $($T.Slug) -> $Dest" -ForegroundColor Cyan
                if (Get-Command gh -ErrorAction SilentlyContinue) {
                    gh repo clone $T.Slug $Dest 2>&1 | Out-Null
                } else {
                    git clone $Url $Dest 2>&1 | Out-Null
                }
            } else {
                Write-Host "[SYNCING] Updating existing $($T.Name)..." -ForegroundColor DarkCyan
                git -C $Dest pull --ff-only 2>&1 | Out-Null
            }

            # Register cleanly as a tracked submodule in C:\RobclawD\repos
            git rm --cached -f $T.Name 2>&1 | Out-Null
            git submodule add -f $Url $T.Name 2>&1 | Out-Null

            $HeadSha = (git -C $Dest rev-parse HEAD 2>$null).Trim()
            $Branch  = (git -C $Dest rev-parse --abbrev-ref HEAD 2>$null).Trim()
            Write-Host ("  -> [ENTANGLED] {0,-42} | Branch={1} | HEAD={2}" -f $T.Name, $Branch, $HeadSha) -ForegroundColor Green

            [ordered]@{
                Repo       = $T.Slug
                LocalPath  = $Dest
                Branch     = $Branch
                HeadCommit = $HeadSha
            }
        }

        $Ticks = [System.Diagnostics.Stopwatch]::GetTimestamp()
        $Manifest = [ordered]@{
            Protocol       = 'ROBCLAWD-TRINITY-ENTANGLEMENT-V1'
            TimestampUTC   = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
            MonotonicTicks = $Ticks
            ParentRepo     = $BaseDir
            EntangledRepos = $EntangledNodes
        }

        $Utf8    = [Text.UTF8Encoding]::new($false)
        $Json    = ($Manifest | ConvertTo-Json -Depth 5) -replace "`r`n", "`n"
        $ShaObj  = [Security.Cryptography.SHA256]::Create()
        $SealHex = ([BitConverter]::ToString($ShaObj.ComputeHash($Utf8.GetBytes($Json)))).Replace('-','').ToLower()
        $ShaObj.Dispose()

        $OutJson = Join-Path $BaseDir 'ROBCLAWD_ENTANGLEMENT_SEAL.json'
        [IO.File]::WriteAllText($OutJson, $Json + "`n", $Utf8)
        [IO.File]::WriteAllText("$OutJson.sha256", "$SealHex  ROBCLAWD_ENTANGLEMENT_SEAL.json`n", $Utf8)

        git add .gitmodules ROBCLAWD_ENTANGLEMENT_SEAL.json ROBCLAWD_ENTANGLEMENT_SEAL.json.sha256 ($Targets.Name) 2>&1 | Out-Null
        git commit -m "entangle(robclawd): bind DeepSeekN-V3 + ftRobdoe.com + RuView [$($SealHex.Substring(0,12))]" --allow-empty 2>&1 | Out-Null
        $Tag = "entangle-trinity-$($SealHex.Substring(0,12))"
        git tag -f -a $Tag "--message=Trinity Entanglement Seal=$SealHex" 2>&1 | Out-Null

        Write-Host "[MASTER ENTANGLEMENT SEAL] $SealHex | Tag=$Tag" -ForegroundColor Yellow
        return $Manifest
    } finally {
        $ErrorActionPreference = $prevEap
        Pop-Location
    }
}
