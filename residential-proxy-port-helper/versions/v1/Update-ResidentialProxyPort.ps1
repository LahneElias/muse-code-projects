param(
    [int]$IntervalSeconds = 5
)

$ErrorActionPreference = 'Stop'
$outputPath = Join-Path $PSScriptRoot 'residential-proxy-port.json'
$mutex = New-Object System.Threading.Mutex($false, 'Local\ClaudeResidentialProxyPortHelper')
$hasMutex = $false

try {
    $hasMutex = $mutex.WaitOne(0)
    if (-not $hasMutex) {
        exit 0
    }

    while ($true) {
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

            $result = [ordered]@{
                status = $status
                host = if ($listeners.Count -eq 1) { '127.0.0.1' } else { $null }
                port = if ($listeners.Count -eq 1) { [int]$listeners[0].port } else { $null }
                pid = if ($listeners.Count -eq 1) { [int]$listeners[0].pid } else { $null }
                listeners = $listeners
                process_ids = $processIds
                updated_at = (Get-Date).ToString('o')
            }
        }
        catch {
            $result = [ordered]@{
                status = 'error'
                host = $null
                port = $null
                pid = $null
                listeners = @()
                process_ids = @()
                updated_at = (Get-Date).ToString('o')
                error = $_.Exception.Message
            }
        }

        $json = $result | ConvertTo-Json -Depth 5
        $tempPath = "$outputPath.tmp.$PID"
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($tempPath, $json, $utf8NoBom)
        Move-Item -LiteralPath $tempPath -Destination $outputPath -Force

        Start-Sleep -Seconds $IntervalSeconds
    }
}
finally {
    if ($hasMutex) {
        $mutex.ReleaseMutex()
    }
    $mutex.Dispose()
}
