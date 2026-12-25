$ErrorActionPreference = 'Stop'
$triggerPath = Join-Path $PSScriptRoot 'residential-proxy-port.trigger.json'
$outputPath = Join-Path $PSScriptRoot 'residential-proxy-port.json'
$mutex = New-Object System.Threading.Mutex($false, 'Local\ClaudeResidentialProxyPortHelper')
$hasMutex = $false

function Write-Result {
    param([System.Collections.IDictionary]$Result)

    $json = $Result | ConvertTo-Json -Depth 5
    $tempPath = "$outputPath.tmp.$PID"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tempPath, $json, $utf8NoBom)
    Move-Item -LiteralPath $tempPath -Destination $outputPath -Force
}

function Get-PortResult {
    param([AllowNull()][string]$Nonce)

    try {
        $processes = @(Get-Process -Name 'residential_vpn' -ErrorAction SilentlyContinue)
        $processIds = @($processes | ForEach-Object { $_.Id })
        $listeners = @()

        if ($processIds.Count -gt 0) {
            $listeners = @(
                Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
                    Where-Object {
                        $processIds -contains $_.OwningProcess -and
                        $_.LocalAddress -eq '127.0.0.1'
                    } |
                    Sort-Object LocalPort |
                    ForEach-Object {
                        [ordered]@{
                            host = '127.0.0.1'
                            port = [int]$_.LocalPort
                            pid = [int]$_.OwningProcess
                        }
                    }
            )
        }

        if ($processes.Count -eq 0) {
            $status = 'not_running'
        }
        elseif ($listeners.Count -eq 1) {
            $status = 'ok'
        }
        elseif ($listeners.Count -eq 0) {
            $status = 'no_listener'
        }
        else {
            $status = 'multiple_listeners'
        }

        return [ordered]@{
            status = $status
            nonce = $Nonce
            host = if ($listeners.Count -eq 1) { '127.0.0.1' } else { $null }
            port = if ($listeners.Count -eq 1) { [int]$listeners[0].port } else { $null }
            pid = if ($listeners.Count -eq 1) { [int]$listeners[0].pid } else { $null }
            listeners = $listeners
            process_ids = $processIds
            updated_at = (Get-Date).ToString('o')
        }
    }
    catch {
        return [ordered]@{
            status = 'error'
            nonce = $Nonce
            host = $null
            port = $null
            pid = $null
            listeners = @()
            process_ids = @()
            updated_at = (Get-Date).ToString('o')
            error = $_.Exception.Message
        }
    }
}

function Close-SystemProxy {
    param([AllowNull()][string]$Nonce)

    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    try {
        $before = Get-ItemProperty -LiteralPath $key -ErrorAction Stop
        $previousEnable = $before.ProxyEnable
        $previousServer = $before.ProxyServer

        Set-ItemProperty -LiteralPath $key -Name 'ProxyEnable' -Value 0 -ErrorAction Stop

        try {
            if (-not ('ResidentialProxyHelper.WinInet' -as [type])) {
                Add-Type -Namespace ResidentialProxyHelper -Name WinInet -MemberDefinition '[DllImport("wininet.dll")] public static extern bool InternetSetOptionW(IntPtr h, int o, IntPtr b, int l);'
            }
            [void][ResidentialProxyHelper.WinInet]::InternetSetOptionW([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
            [void][ResidentialProxyHelper.WinInet]::InternetSetOptionW([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
        }
        catch {
        }

        $after = Get-ItemProperty -LiteralPath $key -ErrorAction Stop
        $closed = ([int]$after.ProxyEnable -eq 0)

        return [ordered]@{
            status = if ($closed) { 'system_proxy_closed' } else { 'error' }
            action = 'close_system_proxy'
            nonce = $Nonce
            previous_proxy_enable = $previousEnable
            previous_proxy_server = $previousServer
            proxy_enable = [int]$after.ProxyEnable
            proxy_server = $after.ProxyServer
            updated_at = (Get-Date).ToString('o')
        }
    }
    catch {
        return [ordered]@{
            status = 'error'
            action = 'close_system_proxy'
            nonce = $Nonce
            updated_at = (Get-Date).ToString('o')
            error = $_.Exception.Message
        }
    }
}

try {
    $hasMutex = $mutex.WaitOne(0)
    if (-not $hasMutex) {
        exit 0
    }

    Write-Result ([ordered]@{
        status = 'idle'
        nonce = $null
        host = $null
        port = $null
        pid = $null
        listeners = @()
        process_ids = @()
        updated_at = (Get-Date).ToString('o')
    })

    while ($true) {
        if (Test-Path -LiteralPath $triggerPath) {
            $nonce = $null
            $action = 'query_port'
            try {
                $trigger = Get-Content -LiteralPath $triggerPath -Raw -Encoding UTF8 | ConvertFrom-Json
                $nonce = [string]$trigger.nonce
                if ($trigger.action) {
                    $action = [string]$trigger.action
                }
            }
            catch {
                $nonce = $null
            }

            if ($action -eq 'close_system_proxy') {
                $result = Close-SystemProxy -Nonce $nonce
            }
            else {
                $result = Get-PortResult -Nonce $nonce
            }
            Write-Result $result
            Remove-Item -LiteralPath $triggerPath -Force -ErrorAction SilentlyContinue
        }

        Start-Sleep -Milliseconds 500
    }
}
finally {
    if ($hasMutex) {
        $mutex.ReleaseMutex()
    }
    $mutex.Dispose()
}
