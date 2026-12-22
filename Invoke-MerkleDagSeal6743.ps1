function Invoke-MerkleDagSeal6743 {
    [CmdletBinding()]
    param(
        [string]$TargetDir = "C:\bitcoin-erc721",
        [string]$AnchorSeal = "0x33d4f27f2733501945e0a6a55bd443c1e57af557498aa55e178bf7c20a979d06",
        [int]$BlockRef = 6743,
        [switch]$CommitGit
    )
    $ErrorActionPreference = "Stop"
    if (-not (Test-Path $TargetDir)) { throw "Target directory not found: $TargetDir" }

    $Sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        $SkipNames = @("MERKLE_DAG_SEAL_6743.json", "MERKLE_DAG_SEAL_6743.json.sha256")
        $Files = Get-ChildItem -Path $TargetDir -File -Recurse | Where-Object {
            $_.FullName -notmatch "\\\.git(\\|$)" -and ($SkipNames -notcontains $_.Name)
        } | Sort-Object FullName

        $Nodes = [ordered]@{}
        $LeafIds = New-Object System.Collections.Generic.List[string]

        foreach ($F in $Files) {
            $RelPath = ($F.FullName.Substring($TargetDir.Length)).TrimStart("\") -replace "\\", "/"
            $FileHash = ([BitConverter]::ToString($Sha256.ComputeHash([IO.File]::ReadAllBytes($F.FullName)))).Replace("-", "").ToLower()
            $LeafPayload = "LEAF|BLK=$BlockRef|$RelPath|$FileHash|$($F.Length)"
            $LeafId = ([BitConverter]::ToString($Sha256.ComputeHash([Text.Encoding]::UTF8.GetBytes($LeafPayload)))).Replace("-", "").ToLower()

            $Nodes[$LeafId] = [ordered]@{
                id         = $LeafId
                kind       = "leaf"
                path       = $RelPath
                size       = $F.Length
                fileSha256 = $FileHash
                parents    = @()
            }
            $LeafIds.Add($LeafId)
        }

        $CurrentLayer = @($LeafIds)
        if ($CurrentLayer.Count -eq 0) {
            $EmptyPayload = "EMPTY-DAG|BLK=$BlockRef|$TargetDir|$($AnchorSeal.ToLower())"
            $RootHash = ([BitConverter]::ToString($Sha256.ComputeHash([Text.Encoding]::UTF8.GetBytes($EmptyPayload)))).Replace("-", "").ToLower()
        } else {
            $Depth = 0
            while ($CurrentLayer.Count -gt 1) {
                $NextLayer = New-Object System.Collections.Generic.List[string]
                for ($i = 0; $i -lt $CurrentLayer.Count; $i += 2) {
                    $Left = $CurrentLayer[$i]
                    $Right = if (($i + 1) -lt $CurrentLayer.Count) { $CurrentLayer[$i + 1] } else { $Left }
                    $Parents = if ((($i / 2) % 4) -eq 0) { @($Left, $Right, $AnchorSeal.ToLower()) } else { @($Left, $Right) }

                    $EdgePayload = "DAG|BLK=$BlockRef|D=$Depth|P=" + ($Parents -join ",")
                    $NodeId = ([BitConverter]::ToString($Sha256.ComputeHash([Text.Encoding]::UTF8.GetBytes($EdgePayload)))).Replace("-", "").ToLower()

                    $Nodes[$NodeId] = [ordered]@{
                        id      = $NodeId
                        kind    = "dag-node"
                        depth   = $Depth
                        parents = $Parents
                    }
                    $NextLayer.Add($NodeId)
                }
                $CurrentLayer = @($NextLayer)
                $Depth++
            }
            $RootHash = $CurrentLayer[0]
        }

        $Stamp = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        $DagBundle = [ordered]@{
            timestamp     = $Stamp
            system        = "RobdoeNet-ECO-GEO-MerkleDAG"
            rootDir       = $TargetDir
            blockRef      = $BlockRef
            anchorSeal    = $AnchorSeal
            leafCount     = $LeafIds.Count
            totalNodes    = $Nodes.Count
            merkleDagRoot = $RootHash
            nodes         = $Nodes
        }

        $OutJson = Join-Path $TargetDir "MERKLE_DAG_SEAL_6743.json"
        $JsonStr = $DagBundle | ConvertTo-Json -Depth 8
        [IO.File]::WriteAllText($OutJson, $JsonStr, [Text.UTF8Encoding]::new($false))

        $ManifestSha = ([BitConverter]::ToString($Sha256.ComputeHash([IO.File]::ReadAllBytes($OutJson)))).Replace("-", "").ToLower()
        [IO.File]::WriteAllText("$OutJson.sha256", "$ManifestSha  MERKLE_DAG_SEAL_6743.json`n", [Text.UTF8Encoding]::new($false))

        Write-Host "[MERKLE DAG #6743 SEALED] Leaves=$($LeafIds.Count) | Nodes=$($Nodes.Count)" -ForegroundColor Cyan
        Write-Host "  MERKLE DAG ROOT : $RootHash" -ForegroundColor Green
        Write-Host "  MANIFEST SHA256 : $ManifestSha" -ForegroundColor Yellow

        if ($CommitGit -and (Test-Path (Join-Path $TargetDir ".git")) -and (Get-Command git -ErrorAction SilentlyContinue)) {
            Push-Location $TargetDir
            try {
                $env:GIT_EDITOR = "true"
                git add MERKLE_DAG_SEAL_6743.json MERKLE_DAG_SEAL_6743.json.sha256
                git commit -m "seal(merkle-dag-6743): root [$($RootHash.Substring(0,16))]" --allow-empty | Out-Null
                $Tag = "merkle-dag-6743-" + $RootHash.Substring(0,12)
                git tag -f -a $Tag -m "Merkle DAG Root Seal on Block #6743: $RootHash" | Out-Null
                Write-Host "  [GIT TAG] $Tag" -ForegroundColor Magenta
            } finally {
                Pop-Location
            }
        }
    } finally {
        $Sha256.Dispose()
    }
}
