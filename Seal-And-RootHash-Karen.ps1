#Requires -Version 5.1
$ErrorActionPreference = "Stop"

$Root       = (Get-Location).Path
$DataDir    = Join-Path $Root "oracle_data"
$Utf8NoBom  = New-Object System.Text.UTF8Encoding($false)
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null

function Get-Sha256HexText([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        return ([System.BitConverter]::ToString($sha.ComputeHash($bytes))).Replace("-", "").ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Get-MerkleRoot([string[]]$Hashes) {
    if (-not $Hashes -or $Hashes.Count -eq 0) { return ("0" * 64) }
    $level = [string[]]$Hashes
    while ($level.Count -gt 1) {
        $next = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $level.Count; $i += 2) {
            $left  = $level[$i]
            $right = if ($i + 1 -lt $level.Count) { $level[$i + 1] } else { $level[$i] }
            $next.Add((Get-Sha256HexText "$left|$right"))
        }
        $level = $next.ToArray()
    }
    return $level[0]
}

# 1. Seal all non-sidecar, non-audit files with BOM-free .sha256 sidecars
$targets = Get-ChildItem -Path $Root -Recurse -File | Where-Object {
    $_.FullName -notmatch '\\\.git\\' -and
    $_.Extension -ne '.sha256' -and
    $_.Name -notin @('karen_folder_audit.jsonl', 'karen_merkle_root.json')
} | Sort-Object FullName

$sealedCount = 0
$entries = foreach ($f in $targets) {
    $rel     = $f.FullName.Substring($Root.Length).TrimStart('\','/').Replace('\','/')
    $hash    = (Get-FileHash -Path $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $sidecar = "$($f.FullName).sha256"
    $line    = "$hash  $($f.Name)`n"

    $needsWrite = $true
    if (Test-Path $sidecar) {
        $existing = ([System.IO.File]::ReadAllText($sidecar)).Trim()
        if ($existing -eq "$hash  $($f.Name)") { $needsWrite = $false }
    }
    if ($needsWrite) {
        $tmp = "$sidecar.tmp"
        [System.IO.File]::WriteAllText($tmp, $line, $Utf8NoBom)
        Move-Item -Path $tmp -Destination $sidecar -Force
        $sealedCount++
    }

    [pscustomobject]@{
        key    = $rel
        sha256 = $hash
    }
}

# 2. Compute true pairwise Merkle root across every sealed file
$merkleRoot = Get-MerkleRoot ($entries | ForEach-Object { $_.sha256 })

$rootDoc = [pscustomobject]@{
    generated_utc = (Get-Date).ToUniversalTime().ToString("o")
    root_path     = $Root
    file_count    = $entries.Count
    sealed_now    = $sealedCount
    merkle_root   = $merkleRoot
    entries       = $entries
}

$rootJson = Join-Path $DataDir "karen_merkle_root.json"
$tmpRoot  = "$rootJson.tmp"
[System.IO.File]::WriteAllText($tmpRoot, ($rootDoc | ConvertTo-Json -Depth 10), $Utf8NoBom)
Move-Item -Path $tmpRoot -Destination $rootJson -Force

$rootHash = (Get-FileHash -Path $rootJson -Algorithm SHA256).Hash.ToLowerInvariant()
[System.IO.File]::WriteAllText("$rootJson.sha256", "$rootHash  karen_merkle_root.json`n", $Utf8NoBom)

# 3. Run Karen steward audit
python .\karen_folder_steward.py $Root

[pscustomobject]@{
    Files      = $entries.Count
    SealedNow  = $sealedCount
    MerkleRoot = $merkleRoot
    RootDoc    = $rootJson
}