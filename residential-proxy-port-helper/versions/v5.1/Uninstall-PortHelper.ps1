$ErrorActionPreference = 'Stop'
$target = Join-Path $env:USERPROFILE 'Documents\Muse\ResidentialProxyPort'
$startupBat = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\ClaudeResidentialProxyPortHelper.bat'
$taskName = 'ClaudeResidentialProxyPortHelper'

Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false

Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object {
        $_.ProcessId -ne $PID -and
        $_.CommandLine -match '-File\s+.*?(Watch-ResidentialProxyPortTrigger|Update-ResidentialProxyPort)\.ps1'
    } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

if (Test-Path -LiteralPath $startupBat) { Remove-Item -LiteralPath $startupBat -Force -ErrorAction SilentlyContinue }

if (Test-Path -LiteralPath $target) {
    foreach ($name in @('Watch-ResidentialProxyPortTrigger.ps1', 'Update-ResidentialProxyPort.ps1', 'residential-proxy-port.trigger.json', 'residential-proxy-port.json', 'helper-log.jsonl', 'helper-install-error.log')) {
        $p = Join-Path $target $name
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
    }
    if (-not (Get-ChildItem -LiteralPath $target -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
    }
}
