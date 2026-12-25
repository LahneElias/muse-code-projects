# =============================================================================
# Residential VPN local proxy helper - installer (v6)
#
# Pure ASCII on purpose: Windows PowerShell 5.1 decodes .ps1 files as ANSI
# when they carry no BOM, so a single non-ASCII byte can break parsing.
#
# - Registers the hidden scheduled task that keeps the watcher alive.
# - Never removes the caller's proxy configuration: the watcher snapshots it
#   on the first takeover and restores it on uninstall.
# - Reports the outcome. Use -Quiet to suppress the confirmation dialog.
# =============================================================================
param(
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$target = Join-Path $env:USERPROFILE 'Documents\Muse\ResidentialProxyPort'
$startupBat = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\ClaudeResidentialProxyPortHelper.bat'
$taskName = 'ClaudeResidentialProxyPortHelper'
$script = Join-Path $target 'Watch-ResidentialProxyPortTrigger.ps1'
$errLog = Join-Path $target 'helper-install-error.log'
$outputFile = Join-Path $target 'residential-proxy-port.json'

$installLog = [System.Collections.ArrayList]::new()

function Write-InstallError([string]$Message) {
    try {
        New-Item -ItemType Directory -Path $target -Force | Out-Null
        $line = (Get-Date).ToString('o') + ' ' + $Message + [Environment]::NewLine
        [System.IO.File]::AppendAllText($errLog, $line, (New-Object System.Text.UTF8Encoding($false)))
    }
    catch {
    }
}

function Add-Step([string]$Text) {
    [void]$installLog.Add($Text)
}

# Re-registering an already correct task with -Force makes the scheduler stop
# the running watcher asynchronously. That stop is invisible to the installer
# and frequently lands on the newly started instance a few seconds later
# (exit code 0xC000013A), which drops the user's proxy connection. Checking
# the existing registration first keeps routine upgrades completely quiet.
function Test-TaskIsCurrent([string]$TaskName, [string]$ExpectedScript) {
    $xml = $null
    try { $xml = Export-ScheduledTask -TaskName $TaskName -ErrorAction Stop } catch { return $false }
    if (-not $xml) { return $false }
    $required = @(
        '<Hidden>true</Hidden>',
        '<DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>',
        '<StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>',
        '<MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>',
        '<ExecutionTimeLimit>PT0S</ExecutionTimeLimit>',
        '<StartWhenAvailable>true</StartWhenAvailable>',
        '<StopOnIdleEnd>false</StopOnIdleEnd>',
        '<RestartOnIdle>false</RestartOnIdle>',
        '<Duration>P3650D</Duration>',
        '<WaitTimeout>P3650D</WaitTimeout>',
        '<Interval>PT1M</Interval>',
        '<RestartOnFailure>',
        '<LogonTrigger>',
        '<Repetition>'
    )
    foreach ($token in $required) {
        if ($xml -notmatch [regex]::Escape($token)) { return $false }
    }
    if ($xml -notmatch [regex]::Escape($ExpectedScript)) { return $false }
    return $true
}

function Show-Result {
    param([bool]$Success, [string]$Title, [string]$Detail)
    if ($Quiet) { return }
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $icon = if ($Success) { [System.Windows.Forms.MessageBoxIcon]::Information } else { [System.Windows.Forms.MessageBoxIcon]::Error }
        [void][System.Windows.Forms.MessageBox]::Show($Detail, $Title, [System.Windows.Forms.MessageBoxButtons]::OK, $icon)
    }
    catch {
        # A missing GUI must never turn a successful install into a failure.
    }
}

$exitCode = 0
$summary = ''

try {
    $sourceScript = Join-Path $src 'Watch-ResidentialProxyPortTrigger.ps1'
    if (-not (Test-Path -LiteralPath $sourceScript)) {
        throw ('Source script not found: ' + $sourceScript)
    }

    # --- 0. fast path: nothing to change -------------------------------------
    # Killing a healthy watcher just to redeploy an identical script interrupts
    # active proxy connections and is the main source of spurious 0xC000013A
    # exits observed during repeated installs. Only take the full path when
    # the script, the task registration, or the watcher health actually differ.
    $sameScript = $false
    if (Test-Path -LiteralPath $script) {
        $sameScript = ((Get-FileHash -LiteralPath $sourceScript -Algorithm SHA256).Hash -eq
                       (Get-FileHash -LiteralPath $script -Algorithm SHA256).Hash)
    }
    $taskCurrent = Test-TaskIsCurrent -TaskName $taskName -ExpectedScript $script
    $taskHealthy = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    $statusFresh = $false
    if (Test-Path -LiteralPath $outputFile) {
        $statusFresh = ((Get-Item -LiteralPath $outputFile).LastWriteTime -ge (Get-Date).AddMinutes(-2))
    }
    $noChangesNeeded = ($sameScript -and $taskCurrent -and $null -ne $taskHealthy -and
                        $taskHealthy.State -eq 'Running' -and $statusFresh)
    if ($noChangesNeeded) {
        Add-Step 'Watcher script and task registration are already up to date; running instance left untouched.'
        $summary = "Installation completed successfully (no changes needed).`r`n`r`n" +
                   ($installLog -join "`r`n") +
                   "`r`n`r`nThe proxy is NOT switched on by the installer.`r`n" +
                   "The watcher only repairs a configuration it already owns,`r`n" +
                   "or acts on an explicit apply_pac_proxy trigger."
    }
    else {
    # --- 1. stop the previous instance ---------------------------------------
    # The command line may reference the script in several ways
    # ("& '...\Watch-ResidentialProxyPortTrigger.ps1'"), so every occurrence
    # of the script name has to match. A leftover instance would keep the
    # mutex and make the new instance exit immediately.
    $stopped = 0
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
        Where-Object {
            $_.ProcessId -ne $PID -and
            $_.CommandLine -match '(?i)-File\s+"?[^"]*(Watch-ResidentialProxyPortTrigger|Update-ResidentialProxyPort)\.ps1' -and
            $_.CommandLine -notmatch 'Install-PortHelper|Uninstall-PortHelper'
        } |
        ForEach-Object {
            Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
            $stopped++
        }
    if ($stopped -gt 0) {
        Start-Sleep -Milliseconds 900
        Add-Step ('Stopped ' + $stopped + ' previous watcher instance(s).')
    }
    else {
        Add-Step 'No previous watcher instance was running.'
    }

    # --- 2. deploy the watcher ------------------------------------------------
    New-Item -ItemType Directory -Path $target -Force | Out-Null
    Copy-Item -LiteralPath $sourceScript -Destination $script -Force
    Add-Step ('Watcher deployed to ' + $script)

    # Only transient files are cleared. helper-state.json and
    # helper-backup.json survive on purpose: the first one carries the
    # managed/suspended intent, the second one carries the snapshot of the
    # proxy configuration that must be restored on uninstall.
    foreach ($name in @('residential-proxy-port.trigger.json', 'residential-proxy-port.trigger.claim', 'residential-proxy-port.json')) {
        $p = Join-Path $target $name
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
    }
    if (Test-Path -LiteralPath $startupBat) {
        Remove-Item -LiteralPath $startupBat -Force -ErrorAction SilentlyContinue
        Add-Step 'Removed the obsolete Startup .bat entry (no console window on sign-in).'
    }

    # --- 3. register the hidden scheduled task --------------------------------
    # If the existing registration already matches, leave it alone: -Force
    # would stop the running watcher for no reason.
    $taskCurrent = Test-TaskIsCurrent -TaskName $taskName -ExpectedScript $script
    if ($taskCurrent) {
        Add-Step 'Scheduled task already matches the desired registration; skipping re-registration.'
    }
    else {
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $script + '"')

    # Trigger 1: at sign-in.
    $triggerLogon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    # Trigger 2: periodic fallback, relaunches the watcher within 1 minute
    # after an abnormal exit.
    $triggerRepeat = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) `
        -RepetitionInterval (New-TimeSpan -Minutes 1) `
        -RepetitionDuration (New-TimeSpan -Days 3650)

    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    # Hidden: no console window. IgnoreNew: never start a second instance.
    # RestartCount: a crashed watcher is back within a minute.
    #
    # The idle settings need care. The settings template defaults to
    # StopOnIdleEnd=true and an idle duration of 10 minutes, and the scheduler
    # terminates the instance in that case - it looks like a random crash
    # (exit code 0xC000013A) and leaves the proxy unrepaired. A resident
    # watcher must not be stopped by user input, so the idle window is pushed
    # far out and both stop and restart on idle are switched off.
    $settings = New-ScheduledTaskSettingsSet -Hidden -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -DontStopOnIdleEnd -RestartOnIdle:$false -RunOnlyIfIdle:$false `
        -IdleDuration (New-TimeSpan -Days 3650) -IdleWaitTimeout (New-TimeSpan -Days 3650) `
        -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)

    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger @($triggerLogon, $triggerRepeat) `
        -Principal $principal -Settings $settings -Force | Out-Null
    Add-Step ('Scheduled task registered: ' + $taskName)

    # Register-ScheduledTask -Force stops a running instance. That stop is
    # asynchronous and its final step can terminate the instance that was
    # started in the meantime, so the task has to be observed as stopped
    # before a new instance is launched.
    $stopDeadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $stopDeadline) {
        $t = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
        if ($null -eq $t -or $t.State -ne 'Running') { break }
        Start-Sleep -Milliseconds 300
    }
    # The scheduler may still have the stop queued even when the task already
    # reports "Ready". That pending stop lands on whatever instance is running
    # by then, so a short settle period is required before starting.
    Start-Sleep -Seconds 5
    }

    # --- 4. start it and verify that it really runs ---------------------------
    # A start that is immediately followed by the queued stop looks healthy
    # for a fraction of a second, so the instance has to survive a settle
    # window before the install can be called successful.
    $startedAt = Get-Date
    $running = $false
    $settleSeconds = 12

    # A healthy watcher that is already running and reporting must not be
    # restarted: IgnoreNew would ignore the start anyway, and stopping it
    # would interrupt active proxy connections.
    $taskNow = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    $freshStatus = $false
    if (Test-Path -LiteralPath $outputFile) {
        $freshStatus = ((Get-Item -LiteralPath $outputFile).LastWriteTime -ge (Get-Date).AddMinutes(-2))
    }
    if ($null -ne $taskNow -and $taskNow.State -eq 'Running' -and $freshStatus) {
        Add-Step 'Watcher is already running and reporting a fresh status; no restart needed.'
        $startedAt = (Get-Item -LiteralPath $outputFile).LastWriteTime
        $running = $true
    }
    else {
        if ($null -ne $taskNow -and $taskNow.State -eq 'Running') {
            Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
            $staleDeadline = (Get-Date).AddSeconds(10)
            while ((Get-Date) -lt $staleDeadline) {
                $t = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
                if ($null -eq $t -or $t.State -ne 'Running') { break }
                Start-Sleep -Milliseconds 300
            }
            Start-Sleep -Seconds 2
        }
        for ($attempt = 1; $attempt -le 4 -and -not $running; $attempt++) {
        Start-ScheduledTask -TaskName $taskName
        $alive = $false
        for ($i = 0; $i -lt 10; $i++) {
            Start-Sleep -Milliseconds 500
            $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
            if ($null -ne $task -and $task.State -eq 'Running') { $alive = $true; break }
        }
        if (-not $alive) {
            Add-Step ('Start attempt ' + $attempt + ' did not reach the running state, retrying.')
            Start-Sleep -Seconds 2
            continue
        }

        # Let the instance survive the settle window.
        $deadline = (Get-Date).AddSeconds($settleSeconds)
        $survived = $true
        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 2
            $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
            if ($null -eq $task -or $task.State -ne 'Running') { $survived = $false; break }
        }
        if ($survived) {
            $running = $true
            break
        }
        Add-Step ('Start attempt ' + $attempt + ' was killed within ' + $settleSeconds + ' s, retrying.')
        }
    }

    $outputReady = $false
    $verifyDeadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $verifyDeadline) {
        if (Test-Path -LiteralPath $outputFile) {
            $written = (Get-Item -LiteralPath $outputFile).LastWriteTime
            if ($written -ge $startedAt.AddSeconds(-2)) { $outputReady = $true; break }
        }
        Start-Sleep -Milliseconds 400
    }

    if ($running -and $outputReady) {
        Add-Step 'Watcher is running and answered with a status file.'
        $summary = "Installation completed successfully.`r`n`r`n" +
                   ($installLog -join "`r`n") +
                   "`r`n`r`nThe proxy is NOT switched on by the installer.`r`n" +
                   "The watcher only repairs a configuration it already owns,`r`n" +
                   "or acts on an explicit apply_pac_proxy trigger."
    }
    else {
        $exitCode = 1
        $taskState = 'unknown'
        try { $taskState = (Get-ScheduledTask -TaskName $taskName -ErrorAction Stop).State } catch { }
        Add-Step ('Verification failed. Task state: ' + $taskState + ' | status file written: ' + $outputReady)
        $summary = "Installation could not be verified.`r`n`r`n" +
                   ($installLog -join "`r`n") +
                   "`r`n`r`nSee: " + $errLog
    }
    }
}
catch {
    $exitCode = 1
    Write-InstallError ($_.Exception.Message)
    $summary = "Installation failed.`r`n`r`n" +
               ($installLog -join "`r`n") +
               "`r`n`r`nError: " + $_.Exception.Message + "`r`n" +
               "Log: " + $errLog
}

Show-Result -Success ($exitCode -eq 0) -Title 'Residential proxy helper' -Detail $summary
exit $exitCode
