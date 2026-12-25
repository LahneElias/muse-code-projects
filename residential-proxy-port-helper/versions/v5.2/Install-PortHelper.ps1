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
    # 清理旧实例：必须匹配脚本名的任意出现位置，
    # 否则 `& '...\Watch-ResidentialProxyPortTrigger.ps1'` 这类调用形式不会被终止，
    # 旧实例会长期持有互斥锁，导致新实例启动即退出。
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
        Where-Object {
            $_.ProcessId -ne $PID -and
            $_.CommandLine -match '(Watch-ResidentialProxyPortTrigger|Update-ResidentialProxyPort)\.ps1' -and
            $_.CommandLine -notmatch 'Install-PortHelper|Uninstall-PortHelper'
        } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

    Start-Sleep -Milliseconds 800
    New-Item -ItemType Directory -Path $target -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $src 'Watch-ResidentialProxyPortTrigger.ps1') -Destination $script -Force

    # helper-state.json 必须一并清理：其中 managed=false 会让看门狗永久拒绝接管
    foreach ($name in @('Update-ResidentialProxyPort.ps1', 'residential-proxy-port.trigger.json', 'residential-proxy-port.json', 'helper-install-error.log', 'helper-error.log', 'helper-state.json')) {
        $p = Join-Path $target $name
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
    }
    if (Test-Path -LiteralPath $startupBat) { Remove-Item -LiteralPath $startupBat -Force -ErrorAction SilentlyContinue }

    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $script + '"')

    # 触发器 1：登录时启动
    $triggerLogon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    # 触发器 2：周期性兜底（进程异常退出后 5 分钟内自动拉起）
    $triggerRepeat = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) `
        -RepetitionInterval (New-TimeSpan -Minutes 5) `
        -RepetitionDuration (New-TimeSpan -Days 3650)

    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    # RestartCount：脚本崩溃后 1 分钟内自动重启；IgnoreNew：已有实例时不再重复拉起
    $settings = New-ScheduledTaskSettingsSet -Hidden -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)

    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger @($triggerLogon, $triggerRepeat) `
        -Principal $principal -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName $taskName
}
catch {
    Write-InstallError ($_.Exception.Message)
    exit 1
}
