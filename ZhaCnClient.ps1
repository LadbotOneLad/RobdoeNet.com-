#Requires -Version 5.1
$script:ZhaCnBaseUrl  = 'http://127.0.0.1:8000'
$baseDir              = if ($PSScriptRoot) { $PSScriptRoot } else { $PWD.Path }
$script:ZhaCnAuditLog = Join-Path $baseDir 'zha_cn_audit.jsonl'

function Write-ZhaCnAudit {
    param(
        [Parameter(Mandatory)] [string] $Action,
        [Parameter(Mandatory)] [string] $Target,
        [hashtable] $Payload = @{}
    )
    $entry = [ordered]@{
        timestamp = (Get-Date).ToUniversalTime().ToString('o')
        action    = $Action
        target    = $Target
        payload   = $Payload
    } | ConvertTo-Json -Compress -Depth 10

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::AppendAllText($script:ZhaCnAuditLog, ($entry + "`r`n"), $utf8NoBom)
}

function Invoke-ZhaCnRequest {
    param(
        [Parameter(Mandatory)] [string] $Path,
        [ValidateSet('GET', 'POST')] [string] $Method = 'GET',
        [hashtable] $Body = $null,
        [string] $BaseUrl = $script:ZhaCnBaseUrl
    )
    $uri = ($BaseUrl.TrimEnd('/')) + '/' + ($Path.TrimStart('/'))
    $params = @{
        Uri         = $uri
        Method      = $Method
        ContentType = 'application/json; charset=utf-8'
        ErrorAction = 'Stop'
    }
    if ($null -ne $Body) {
        $json = $Body | ConvertTo-Json -Depth 10 -Compress
        $params['Body'] = [System.Text.Encoding]::UTF8.GetBytes($json)
    }
    Invoke-RestMethod @params
}

function Get-ZhaCnDevices {
    param([string] $BaseUrl = $script:ZhaCnBaseUrl)
    Invoke-ZhaCnRequest -Path '/api/zha-cn/devices' -Method 'GET' -BaseUrl $BaseUrl
}

function Set-ZhaCnDeviceState {
    param(
        [Parameter(Mandatory)] [string] $DeviceId,
        [Parameter(Mandatory)] [string] $Command,
        [hashtable] $Attributes = @{},
        [string] $BaseUrl = $script:ZhaCnBaseUrl
    )
    $body = @{ command = $Command; attributes = $Attributes }
    $escapedId = [Uri]::EscapeDataString($DeviceId)
    $res = Invoke-ZhaCnRequest -Path "/api/zha-cn/devices/$escapedId/control" -Method 'POST' -Body $body -BaseUrl $BaseUrl
    Write-ZhaCnAudit -Action 'device_control' -Target $DeviceId -Payload $body
    $res
}

function Get-ZhaCnGroups {
    param([string] $BaseUrl = $script:ZhaCnBaseUrl)
    Invoke-ZhaCnRequest -Path '/api/zha-cn/groups' -Method 'GET' -BaseUrl $BaseUrl
}

function Set-ZhaCnGroupState {
    param(
        [Parameter(Mandatory)] [string] $GroupName,
        [Parameter(Mandatory)] [string] $Command,
        [string] $BaseUrl = $script:ZhaCnBaseUrl
    )
    $body = @{ command = $Command }
    $escapedName = [Uri]::EscapeDataString($GroupName)
    $res = Invoke-ZhaCnRequest -Path "/api/zha-cn/groups/$escapedName/control" -Method 'POST' -Body $body -BaseUrl $BaseUrl
    Write-ZhaCnAudit -Action 'group_control' -Target $GroupName -Payload $body
    $res
}

function Get-ZhaCnPlatforms {
    param([string] $BaseUrl = $script:ZhaCnBaseUrl)
    Invoke-ZhaCnRequest -Path '/api/zha-cn/platforms' -Method 'GET' -BaseUrl $BaseUrl
}

function Sync-ZhaCnPlatforms {
    param([string] $BaseUrl = $script:ZhaCnBaseUrl)
    $res = Invoke-ZhaCnRequest -Path '/api/zha-cn/sync' -Method 'GET' -BaseUrl $BaseUrl
    Write-ZhaCnAudit -Action 'platform_sync' -Target 'all'
    $res
}

function Get-ZhaCnScenes {
    param([string] $BaseUrl = $script:ZhaCnBaseUrl)
    Invoke-ZhaCnRequest -Path '/api/zha-cn/scenes' -Method 'GET' -BaseUrl $BaseUrl
}

function Invoke-ZhaCnScene {
    param(
        [Parameter(Mandatory)] [string] $SceneName,
        [string] $BaseUrl = $script:ZhaCnBaseUrl
    )
    $escapedScene = [Uri]::EscapeDataString($SceneName)
    $res = Invoke-ZhaCnRequest -Path "/api/zha-cn/scenes/$escapedScene/activate" -Method 'POST' -Body @{} -BaseUrl $BaseUrl
    Write-ZhaCnAudit -Action 'scene_activate' -Target $SceneName
    $res
}
