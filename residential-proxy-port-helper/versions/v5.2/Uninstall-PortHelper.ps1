$ErrorActionPreference = 'Stop'
$target = Join-Path $env:USERPROFILE 'Documents\Muse\ResidentialProxyPort'
$startupBat = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\ClaudeResidentialProxyPortHelper.bat'
$taskName = 'ClaudeResidentialProxyPortHelper'
$inetKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$pacPath = Join-Path $env:USERPROFILE 'proxy.pac'

Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false

Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object {
        $_.ProcessId -ne $PID -and
        $_.CommandLine -match '(Watch-ResidentialProxyPortTrigger|Update-ResidentialProxyPort)\.ps1' -and
        $_.CommandLine -notmatch 'Install-PortHelper|Uninstall-PortHelper'
    } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

if (Test-Path -LiteralPath $startupBat) { Remove-Item -LiteralPath $startupBat -Force -ErrorAction SilentlyContinue }

# 还原系统代理：助手托管期间写入了 PAC 与绕过表，卸载后必须清理，
# 否则会残留指向住宅代理端口的 PAC，在 VPN 离线时导致全站断网。
try {
    $p = Get-ItemProperty -LiteralPath $inetKey -ErrorAction Stop
    $pacUrl = 'file:///' + ($pacPath -replace '\\', '/')
    if ([string]$p.AutoConfigURL -eq $pacUrl) {
        Remove-ItemProperty -LiteralPath $inetKey -Name 'AutoConfigURL' -ErrorAction SilentlyContinue
    }
    Set-ItemProperty -LiteralPath $inetKey -Name 'ProxyEnable' -Value 0 -ErrorAction SilentlyContinue
    Remove-ItemProperty -LiteralPath $inetKey -Name 'ProxyServer' -ErrorAction SilentlyContinue
    Remove-ItemProperty -LiteralPath $inetKey -Name 'ProxyOverride' -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $pacPath) {
        Remove-Item -LiteralPath $pacPath -Force -ErrorAction SilentlyContinue
    }
    if (-not ('ResidentialProxyHelper.WinInet' -as [type])) {
        Add-Type -Namespace ResidentialProxyHelper -Name WinInet -MemberDefinition '[DllImport("wininet.dll")] public static extern bool InternetSetOptionW(IntPtr h, int o, IntPtr b, int l);'
    }
    [void][ResidentialProxyHelper.WinInet]::InternetSetOptionW([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
    [void][ResidentialProxyHelper.WinInet]::InternetSetOptionW([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
}
catch {
}

if (Test-Path -LiteralPath $target) {
    foreach ($name in @('Watch-ResidentialProxyPortTrigger.ps1', 'Update-ResidentialProxyPort.ps1', 'residential-proxy-port.trigger.json', 'residential-proxy-port.json', 'helper-log.jsonl', 'helper-install-error.log', 'helper-error.log', 'helper-state.json')) {
        $p = Join-Path $target $name
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
    }
    if (-not (Get-ChildItem -LiteralPath $target -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
    }
}
