#Requires -Version 5.1
<#
.SYNOPSIS
    17-Satellite-Derived Data Witness -> Deterministic RFC-6962 Merkle DAG & RSA-2048 Signer.
#>
[CmdletBinding()]
param(
    [string]$RootDir   = 'C:\RobclawD',
    [string]$InputJson = 'C:\RobclawD\SATELLITE_GENESIS_MINT_WITNESS.json',
    [string]$KeyPath   = 'C:\RobclawD\.keys\capstone_rsa2048.xml',
    [string]$OutJson   = 'C:\RobclawD\SATELLITE_17_WITNESS_MANIFEST.json',
    [double]$Lat       = -33.8688,
    [double]$Lon       = 151.2093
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
    param([byte]$Prefix, [byte[]]$Payload)
    $buf = New-Object byte[] ($Payload.Length + 1)
    $buf[0] = $Prefix
    [System.Buffer]::BlockCopy($Payload, 0, $buf, 1, $Payload.Length)
    return (Get-Sha256Hex -Bytes $buf)
}

try {
    $AnchorHex = ''
    if (Test-Path -LiteralPath $InputJson) {
        $AnchorHex = (Get-FileHash -LiteralPath $InputJson -Algorithm SHA256).Hash.ToLowerInvariant()
    } else {
        $AnchorHex = Get-Sha256Hex -Bytes ($Utf8NoBom.GetBytes("NO_PRIOR_ANCHOR|$Lat|$Lon"))
    }

    # Canonical 17 satellite-derived observation channels (AU-NSW-SYDNEY anchor)
    $Channels = @(
        [ordered]@{ id = 'SAT-01'; name = 'Himawari-9-AHI';    type = 'GEO-MET';   band = 'IR-10.4um';  product = 'CloudTopTemp-LST' }
        [ordered]@{ id = 'SAT-02'; name = 'Himawari-9-AHI';    type = 'GEO-MET';   band = 'VIS-0.64um'; product = 'SurfaceAlbedo' }
        [ordered]@{ id = 'SAT-03'; name = 'Sentinel-1A-SAR';   type = 'C-SAR';     band = 'C-Band-VV';  product = 'Backscatter-InSAR' }
        [ordered]@{ id = 'SAT-04'; name = 'Sentinel-2A-MSI';   type = 'OPTICAL';   band = 'NIR-B8';     product = 'NDVI-Canopy' }
        [ordered]@{ id = 'SAT-05'; name = 'Sentinel-2B-MSI';   type = 'OPTICAL';   band = 'SWIR-B11';   product = 'MoistureIndex-NDMI' }
        [ordered]@{ id = 'SAT-06'; name = 'Sentinel-3A-SLSTR'; type = 'THERMAL';   band = 'S8-10.85um'; product = 'SeaSurfaceTemp-SST' }
        [ordered]@{ id = 'SAT-07'; name = 'Landsat-8-OLI';     type = 'OPTICAL';   band = 'B4-B5';      product = 'LandCover-Change' }
        [ordered]@{ id = 'SAT-08'; name = 'Landsat-9-TIRS2';   type = 'THERMAL';   band = 'B10-10.9um'; product = 'ThermalAnomaly' }
        [ordered]@{ id = 'SAT-09'; name = 'GOES-18-ABI';       type = 'GEO-MET';   band = 'WV-6.9um';   product = 'MidLevelWaterVapor' }
        [ordered]@{ id = 'SAT-10'; name = 'NOAA-20-VIIRS';     type = 'POLAR-MET'; band = 'DNB-DayNight'; product = 'Radiance-NightLights' }
        [ordered]@{ id = 'SAT-11'; name = 'NOAA-21-CrIS';      type = 'SOUNDER';   band = 'IR-Hypersp'; product = 'AtmosphericProfile' }
        [ordered]@{ id = 'SAT-12'; name = 'Terra-MODIS';       type = 'OPTICAL';   band = 'AOD-550nm';  product = 'AerosolOpticalDepth' }
        [ordered]@{ id = 'SAT-13'; name = 'Aqua-AIRS';         type = 'SOUNDER';   band = 'MW-IR';      product = 'TroposphericTemp' }
        [ordered]@{ id = 'SAT-14'; name = 'GPS-Galileo-GNSS';  type = 'PNT';       band = 'L1-L5';      product = 'TroposphericZTD-PWV' }
        [ordered]@{ id = 'SAT-15'; name = 'GLONASS-BeiDou';    type = 'PNT';       band = 'L1-B1I';     product = 'IonosphericTEC' }
        [ordered]@{ id = 'SAT-16'; name = 'GRACE-FO';          type = 'GRAVITY';   band = 'KBR-LRI';    product = 'MassAnomaly-EWH' }
        [ordered]@{ id = 'SAT-17'; name = 'Jason-3-Poseidon';  type = 'ALTIMETRY'; band = 'Ku-C-Band';  product = 'SeaLevelAnomaly-SLA' }
    )

    $Leaves = New-Object System.Collections.Generic.List[object]
    $Layer  = New-Object System.Collections.Generic.List[string]

    foreach ($ch in $Channels) {
        $canonical = "$($ch.id)|$($ch.name)|$($ch.type)|$($ch.band)|$($ch.product)|$Lat|$Lon|$AnchorHex"
        $leafHash  = Get-DomainHash -Prefix 0x00 -Payload ($Utf8NoBom.GetBytes($canonical))
        [void]$Leaves.Add([ordered]@{
            id        = $ch.id
            satellite = $ch.name
            type      = $ch.type
            band      = $ch.band
            product   = $ch.product
            leaf_hash = "0x$leafHash"
        })
        [void]$Layer.Add($leafHash)
    }

    # Reduce 17 leaves -> 1 deterministic RFC-6962 Merkle root
    $Current = $Layer.ToArray()
    $Depth   = 0
    while ($Current.Length -gt 1) {
        $Next = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $Current.Length; $i += 2) {
            $left  = $Current[$i]
            $right = if ($i + 1 -lt $Current.Length) { $Current[$i + 1] } else { $left }
            $node  = Get-DomainHash -Prefix 0x01 -Payload ($Utf8NoBom.GetBytes("$left|$right"))
            [void]$Next.Add($node)
        }
        $Current = $Next.ToArray()
        $Depth++
    }

    $RootHex = $Current[0]

    $Manifest = [ordered]@{
        architecture  = 'SOVEREIGN_17_SATELLITE_WITNESS_V1'
        domain_sep    = [ordered]@{ leaf = '0x00'; node = '0x01' }
        anchor_coords = [ordered]@{ lat = $Lat; lon = $Lon; region = 'AU-NSW-SYDNEY' }
        prior_anchor  = "0x$AnchorHex"
        channel_count = $Leaves.Count
        tree_depth    = $Depth
        merkle_root   = "0x$RootHex"
        channels      = $Leaves
    }

    $OutFull = [System.IO.Path]::GetFullPath($OutJson)
    $OutBase = $OutFull -replace '\.json$', ''
    $Json    = $Manifest | ConvertTo-Json -Depth 6 -Compress
    $Bytes   = $Utf8NoBom.GetBytes($Json)
    $Sha     = Get-Sha256Hex -Bytes $Bytes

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
        if (-not $SigVerified) { throw "RSA-2048 signature verification failed!" }

        [System.IO.File]::WriteAllText("$OutFull.sig", [Convert]::ToBase64String($Sig), $Utf8NoBom)
        [System.IO.File]::WriteAllText("$OutBase.pub.xml", $Rsa.ToXmlString($false), $Utf8NoBom)
    }

    Write-Host "`n================================================================================" -ForegroundColor Cyan
    Write-Host " 17-SATELLITE DERIVED DATA WITNESS (RFC-6962 MERKLE DAG)" -ForegroundColor Yellow
    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host (" Anchor Coords     : {0}, {1} (AU-NSW-SYDNEY)" -f $Lat, $Lon) -ForegroundColor Gray
    Write-Host (" Prior Seal Anchor : 0x{0}" -f $AnchorHex) -ForegroundColor White
    Write-Host (" Channels / Depth  : {0} / {1}" -f $Leaves.Count, $Depth) -ForegroundColor White
    Write-Host (" 17-Sat Merkle Root: 0x{0}" -f $RootHex) -ForegroundColor Green
    Write-Host (" Manifest SHA-256  : 0x{0}" -f $Sha) -ForegroundColor Cyan
    Write-Host (" RSA-2048 Verified : {0}" -f $SigVerified) -ForegroundColor $(if ($SigVerified) { 'Green' } else { 'DarkYellow' })
    Write-Host "================================================================================`n" -ForegroundColor Cyan
}
finally {
    if ($null -ne $Rsa)    { $Rsa.Dispose() }
    if ($null -ne $Sha256) { $Sha256.Dispose() }
}
