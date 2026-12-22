#Requires -Version 5.1
<#
.SYNOPSIS
    Deterministic RFC-6962-style Merkle DAG Root Hasher & RSA-2048 Signer (PowerShell 5.1).
#>
[CmdletBinding()]
param(
    [string]$RootDir   = 'C:\RobclawD',
    [string]$KeyPath   = 'C:\RobclawD\.keys\capstone_rsa2048.xml',
    [string]$OutJson   = 'C:\RobclawD\MERKLE_DAG_ROOT_MANIFEST.json',
    [string]$ProvePath = ''
)

$ErrorActionPreference = 'Stop'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Sha256    = [System.Security.Cryptography.SHA256]::Create()
$Rsa       = $null

function Get-Sha256Hex {
    param([byte[]]$Bytes)
    $hash = $Sha256.ComputeHash($Bytes)
    return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
}

function Get-DomainHash {
    param(
        [byte]$Prefix,
        [byte[]]$Payload
    )
    $buf = New-Object byte[] ($Payload.Length + 1)
    $buf[0] = $Prefix
    [System.Buffer]::BlockCopy($Payload, 0, $buf, 1, $Payload.Length)
    return (Get-Sha256Hex -Bytes $buf)
}

try {
    if (-not (Test-Path -LiteralPath $RootDir)) {
        throw "RootDir not found: $RootDir"
    }

    $ExcludeRegex = '\\(\.git|\.keys|cache|out|bundles|open-code-review|backupsonbackupsrobby-cyber|explorers|nextgen_tools|robdoerootauthority)(\\|$)'
    $OutFull      = [System.IO.Path]::GetFullPath($OutJson)
    $OutBase      = $OutFull -replace '\.json$', ''
    $SkipExact    = @($OutFull, "$OutFull.sha256", "$OutFull.sig", "$OutBase.pub.xml", (Join-Path $RootDir 'sync_audit.jsonl'))

    $RawFiles = Get-ChildItem -LiteralPath $RootDir -Recurse -File -Force | Where-Object {
        $fp = $PSItem.FullName
        ($fp -notmatch $ExcludeRegex) -and ($SkipExact -notcontains $fp)
    }

    $RelList = New-Object System.Collections.Generic.List[string]
    $FileMap = @{}
    foreach ($f in $RawFiles) {
        $rel = $f.FullName.Substring($RootDir.Length).TrimStart('\').Replace('\', '/')
        $FileMap[$rel] = $f
        [void]$RelList.Add($rel)
    }

    if ($RelList.Count -eq 0) {
        throw "No eligible files found under $RootDir."
    }

    $RelArray = $RelList.ToArray()
    [System.Array]::Sort($RelArray, [System.StringComparer]::Ordinal)

    $Leaves = New-Object System.Collections.Generic.List[object]
    $Layer  = New-Object System.Collections.Generic.List[string]

    foreach ($rel in $RelArray) {
        $fileObj = $FileMap[$rel]
        $fileHex = (Get-FileHash -LiteralPath $fileObj.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        [void]$Leaves.Add([ordered]@{
            path   = $rel
            sha256 = $fileHex
            bytes  = $fileObj.Length
        })
        $leafHash = Get-DomainHash -Prefix 0x00 -Payload ($Utf8NoBom.GetBytes("$rel|$fileHex"))
        [void]$Layer.Add($leafHash)
    }

    $TargetRel   = if ($ProvePath) { $ProvePath.Trim().TrimStart('\', '/').Replace('\', '/') } else { '' }
    $TargetIndex = if ($TargetRel) { [System.Array]::IndexOf($RelArray, $TargetRel) } else { -1 }
    if ($TargetRel -and $TargetIndex -lt 0) {
        throw "ProvePath '$TargetRel' was not found among hashed leaves."
    }
    $AuditProof = New-Object System.Collections.Generic.List[object]

    $Current = $Layer.ToArray()
    $TreeDepth = 0
    while ($Current.Length -gt 1) {
        $Next = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $Current.Length; $i += 2) {
            $left  = $Current[$i]
            $right = if ($i + 1 -lt $Current.Length) { $Current[$i + 1] } else { $left }

            if ($TargetIndex -ge 0 -and ($i -eq $TargetIndex -or ($i + 1) -eq $TargetIndex)) {
                $isLeft = ($i -eq $TargetIndex)
                [void]$AuditProof.Add([ordered]@{
                    level    = $TreeDepth
                    position = if ($isLeft) { 'right' } else { 'left' }
                    sibling  = if ($isLeft) { $right } else { $left }
                })
                $TargetIndex = [int]($i / 2)
            }

            $nodeHash = Get-DomainHash -Prefix 0x01 -Payload ($Utf8NoBom.GetBytes("$left|$right"))
            [void]$Next.Add($nodeHash)
        }
        $Current = $Next.ToArray()
        $TreeDepth++
    }

    $MerkleRoot = $Current[0]

    $Manifest = [ordered]@{
        architecture = 'SOVEREIGN_MERKLE_DAG_V2_RFC6962'
        domain_sep   = [ordered]@{ leaf = '0x00'; node = '0x01' }
        leaf_count   = $Leaves.Count
        tree_depth   = $TreeDepth
        merkle_root  = "0x$MerkleRoot"
        leaves       = $Leaves
    }

    $Json  = $Manifest | ConvertTo-Json -Depth 6 -Compress
    $Bytes = $Utf8NoBom.GetBytes($Json)
    $Sha   = Get-Sha256Hex -Bytes $Bytes

    [System.IO.File]::WriteAllText($OutFull, $Json, $Utf8NoBom)
    [System.IO.File]::WriteAllText("$OutFull.sha256", "$Sha  $(Split-Path -Leaf $OutFull)", $Utf8NoBom)

    $SigVerified = $false
    if (Test-Path -LiteralPath $KeyPath) {
        $Rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider(2048)
        $Rsa.PersistKeyInCsp = $false
        $Rsa.FromXmlString([System.IO.File]::ReadAllText($KeyPath, $Utf8NoBom))

        $Oid = [System.Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')
        $Sig = $Rsa.SignData($Bytes, $Oid)
        $SigVerified = $Rsa.VerifyData($Bytes, $Oid, $Sig)
        if (-not $SigVerified) {
            throw "RSA-2048 signature self-verification failed!"
        }

        [System.IO.File]::WriteAllText("$OutFull.sig", [Convert]::ToBase64String($Sig), $Utf8NoBom)
        [System.IO.File]::WriteAllText("$OutBase.pub.xml", $Rsa.ToXmlString($false), $Utf8NoBom)
    }

    Write-Host "`n================================================================================" -ForegroundColor Cyan
    Write-Host " DETERMINISTIC MERKLE DAG ROOT (V2 / RFC-6962)" -ForegroundColor Yellow
    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host (" Leaves / Depth    : {0} / {1}" -f $Leaves.Count, $TreeDepth) -ForegroundColor White
    Write-Host (" Merkle DAG Root   : 0x{0}" -f $MerkleRoot) -ForegroundColor Green
    Write-Host (" Manifest SHA-256  : 0x{0}" -f $Sha) -ForegroundColor Cyan
    Write-Host (" RSA-2048 Verified : {0}" -f $SigVerified) -ForegroundColor $(if ($SigVerified) { 'Green' } else { 'DarkYellow' })

    if ($TargetRel) {
        Write-Host ("`n Inclusion Proof   : {0}" -f $TargetRel) -ForegroundColor Yellow
        $AuditProof | ForEach-Object {
            Write-Host ("   L{0} [{1,-5}] 0x{2}" -f $PSItem.level, $PSItem.position, $PSItem.sibling) -ForegroundColor Gray
        }
    }
    Write-Host "================================================================================`n" -ForegroundColor Cyan

    # Reload manifest from disk into $global:LoadedDag for immediate inspection
    $global:LoadedDag = [System.IO.File]::ReadAllText($OutFull, $Utf8NoBom) | ConvertFrom-Json
} finally {
    if ($null -ne $Rsa)    { $Rsa.Dispose() }
    if ($null -ne $Sha256) { $Sha256.Dispose() }
}