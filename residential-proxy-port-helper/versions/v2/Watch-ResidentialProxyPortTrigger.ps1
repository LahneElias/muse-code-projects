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
            try {
                $trigger = Get-Content -LiteralPath $triggerPath -Raw -Encoding UTF8 | ConvertFrom-Json
                $nonce = [string]$trigger.nonce
            }
            catch {
                $nonce = $null
            }

            $result = Get-PortResult -Nonce $nonce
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
