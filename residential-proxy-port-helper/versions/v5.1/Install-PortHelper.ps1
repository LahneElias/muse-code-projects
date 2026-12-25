$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$target = Join-Path $env:USERPROFILE 'Documents\Muse\ResidentialProxyPort'
$startupBat = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\ClaudeResidentialProxyPortHelper.bat'
$taskName = 'ClaudeResidentialProxyPortHelper'
$script = Join-Path $target 'Watch-ResidentialProxyPortTrigger.ps1'
$errLog = Join-Path $target 'helper-install-error.log'

function Write-InstallError([string]$Message) {
    try {
        New-Item -ItemType Directory -Path $target -Force | Out-Null
        $line = (Get-Date).ToString('o') + ' ' + $Message + [Environment]::NewLine
        [System.IO.File]::AppendAllText($errLog, $line, (New-Object System.Text.UTF8Encoding($false)))
    }
    catch {
    }
}

try {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
        Where-Object {
            $_.ProcessId -ne $PID -and
            $_.CommandLine -match '-File\s+.*?(Watch-ResidentialProxyPortTrigger|Update-ResidentialProxyPort)\.ps1'
        } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

    Start-Sleep -Milliseconds 800
    New-Item -ItemType Directory -Path $target -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $src 'Watch-ResidentialProxyPortTrigger.ps1') -Destination $script -Force

    foreach ($name in @('Update-ResidentialProxyPort.ps1', 'residential-proxy-port.trigger.json', 'residential-proxy-port.json', 'helper-install-error.log')) {
        $p = Join-Path $target $name
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
    }
    if (Test-Path -LiteralPath $startupBat) { Remove-Item -LiteralPath $startupBat -Force -ErrorAction SilentlyContinue }

    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $script + '"')
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -Hidden -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 0
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName $taskName
}
catch {
    Write-InstallError ($_.Exception.Message)
    exit 1
}
