$ErrorActionPreference = 'Stop'
$triggerPath = Join-Path $PSScriptRoot 'residential-proxy-port.trigger.json'
$outputPath = Join-Path $PSScriptRoot 'residential-proxy-port.json'
$logPath = Join-Path $PSScriptRoot 'helper-log.jsonl'
$errorLogPath = Join-Path $PSScriptRoot 'helper-error.log'
$statePath = Join-Path $PSScriptRoot 'helper-state.json'
$inetKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$pacPath = Join-Path $env:USERPROFILE 'proxy.pac'
$pacUrl = 'file:///' + ($pacPath -replace '\\', '/')

# $true  = 代理不可用时回退直连（可能以本地 IP 出口，存在泄漏风险）
# $false = 代理不可用时直接失败（推荐：确保境外流量必定走住宅代理）
$pacDirectFallback = $false

# 看门狗周期（秒）：检测住宅代理端口漂移并自动重新对齐系统代理
$watchdogIntervalSeconds = 5

# 读取触发器时的重试次数（防止读到写入一半的 JSON）
$triggerReadRetries = 6

$directDomains = @(
    '.cn', '.qq.com', '.gtimg.com', '.gtimg.cn',
    '.wechat.com', '.servicewechat.com', '.tencent.com', '.myqcloud.com', '.qcloud.com',
    '.douyin.com', '.iesdouyin.com', '.snssdk.com', '.amemv.com',
    '.douyinvod.com', '.bytedance.com', '.volcengine.com', '.volces.com',
    '.antdigital.com', '.aliyuncs.com', '.alibaba.com', '.aliyun.com',
    '.deepseek.com', '.minimaxi.com', '.baidu.com', '.taobao.com',
    '.jd.com', '.bilibili.com', '.zhihu.com', '.zhimg.com',
    '.163.com', '.126.com', '.sina.com', '.sohu.com',
    '.meituan.com', '.pinduoduo.com', '.xiaohongshu.com', '.kuaishou.com',
    '.xiaomi.com', '.huawei.com'
)
$proxyOverride = 'localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.2*;172.30.*;172.31.*;192.168.*;' +
    (($directDomains | ForEach-Object { ('*' + $_) + ';' + $_.TrimStart('.') }) -join ';') + ';<local>'

$mutex = New-Object System.Threading.Mutex($false, 'Local\ClaudeResidentialProxyPortHelper')
$hasMutex = $false
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-ErrorLog {
    param([string]$Message)
    try {
        $line = (Get-Date).ToString('o') + ' ' + $Message + [Environment]::NewLine
        [System.IO.File]::AppendAllText($errorLogPath, $line, $utf8NoBom)
        $lines = @(Get-Content -LiteralPath $errorLogPath -ErrorAction SilentlyContinue)
        if ($lines.Count -gt 100) {
            [System.IO.File]::WriteAllLines($errorLogPath, ($lines | Select-Object -Last 100), $utf8NoBom)
        }
    }
    catch {
    }
}

function Write-Log {
    param([System.Collections.IDictionary]$Result)
    try {
        $line = [ordered]@{
            ts = (Get-Date).ToString('o')
            action = if ($Result.Contains('action')) { $Result['action'] } else { 'query_port' }
            status = $Result['status']
            proxy_enable = if ($Result.Contains('proxy_enable')) { $Result['proxy_enable'] } else { $null }
            proxy_server = if ($Result.Contains('proxy_server')) { $Result['proxy_server'] } else { $null }
            foreign_port = if ($Result.Contains('foreign_port')) { $Result['foreign_port'] } else { $null }
            port = if ($Result.Contains('port')) { $Result['port'] } else { $null }
            note = if ($Result.Contains('note')) { $Result['note'] } else { $null }
        } | ConvertTo-Json -Compress
        [System.IO.File]::AppendAllText($logPath, $line + [Environment]::NewLine, $utf8NoBom)
        $lines = @(Get-Content -LiteralPath $logPath -ErrorAction SilentlyContinue)
        if ($lines.Count -gt 200) {
            [System.IO.File]::WriteAllLines($logPath, ($lines | Select-Object -Last 200), $utf8NoBom)
        }
    }
    catch {
    }
}

function Write-Result {
    param([System.Collections.IDictionary]$Result)

    $json = $Result | ConvertTo-Json -Depth 5
    $tempPath = "$outputPath.tmp.$PID"
    try {
        [System.IO.File]::WriteAllText($tempPath, $json, $utf8NoBom)
        $moved = $false
        for ($i = 0; $i -lt 4; $i++) {
            try {
                Move-Item -LiteralPath $tempPath -Destination $outputPath -Force -ErrorAction Stop
                $moved = $true
                break
            }
            catch {
                Start-Sleep -Milliseconds 60
            }
        }
        if (-not $moved) {
            # 目标文件被占用无法原子替换时，退化为直接覆盖写入
            [System.IO.File]::WriteAllText($outputPath, $json, $utf8NoBom)
            if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
        }
    }
    catch {
        Write-ErrorLog ('Write-Result failed: ' + $_.Exception.Message)
    }
    Write-Log $Result
}

function Ensure-NativeHelpers {
    if (('FastTcpListenerTable' -as [type]) -and ('ResidentialProxyHelper.WinInet' -as [type])) {
        return
    }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Net;
using System.Runtime.InteropServices;
namespace ResidentialProxyHelper {
  public static class WinInet {
    [DllImport("wininet.dll")]
    public static extern bool InternetSetOptionW(IntPtr h, int o, IntPtr b, int l);
  }
}
public static class FastTcpListenerTable {
  [StructLayout(LayoutKind.Sequential)]
  struct MIB_TCPROW_OWNER_PID { public uint dwState; public uint dwLocalAddr; public uint dwLocalPort; public uint dwRemoteAddr; public uint dwRemotePort; public uint dwOwningPid; }
  [DllImport("iphlpapi.dll", SetLastError=true)]
  static extern int GetExtendedTcpTable(IntPtr pTcpTable, ref int dwOutBufLen, bool sort, int ipVersion, int tblClass, int reserved);
  public static string[] GetLoopbackOrAnyListeners() {
    int len = 0;
    GetExtendedTcpTable(IntPtr.Zero, ref len, false, 2, 3, 0);
    IntPtr ptr = Marshal.AllocHGlobal(len);
    try {
      int rc = GetExtendedTcpTable(ptr, ref len, true, 2, 3, 0);
      if (rc != 0) return new string[0];
      int count = Marshal.ReadInt32(ptr);
      int stride = Marshal.SizeOf(typeof(MIB_TCPROW_OWNER_PID));
      var list = new List<string>();
      for (int i = 0; i < count; i++) {
        var row = (MIB_TCPROW_OWNER_PID)Marshal.PtrToStructure(IntPtr.Add(ptr, 4 + i * stride), typeof(MIB_TCPROW_OWNER_PID));
        if (row.dwState != 2) continue;
        var addr = new IPAddress((long)row.dwLocalAddr).ToString();
        if (addr != "127.0.0.1" && addr != "0.0.0.0") continue;
        int port = (int)((row.dwLocalPort >> 8) | ((row.dwLocalPort & 0xFF) << 8));
        list.Add(addr + "|" + port + "|" + row.dwOwningPid);
      }
      return list.ToArray();
    } finally { Marshal.FreeHGlobal(ptr); }
  }
}
'@
}

function Refresh-WinInet {
    try {
        Ensure-NativeHelpers
        [void][ResidentialProxyHelper.WinInet]::InternetSetOptionW([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
        [void][ResidentialProxyHelper.WinInet]::InternetSetOptionW([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
    }
    catch {
    }
}

function Get-FastTcpListeners {
    Ensure-NativeHelpers
    return @([FastTcpListenerTable]::GetLoopbackOrAnyListeners() | ForEach-Object {
        $p = $_ -split '\|'
        [ordered]@{ host = '127.0.0.1'; port = [int]$p[1]; pid = [int]$p[2] }
    })
}

function Get-ProxyState {
    $p = Get-ItemProperty -LiteralPath $inetKey -ErrorAction Stop
    return [ordered]@{
        proxy_enable = [int]$p.ProxyEnable
        proxy_server = [string]$p.ProxyServer
        auto_config_url = [string]$p.AutoConfigURL
        proxy_override_length = if ($null -ne $p.ProxyOverride) { ([string]$p.ProxyOverride).Length } else { 0 }
    }
}

function Get-ResidentialProcesses {
    $procs = @(Get-Process -Name 'residential_vpn' -ErrorAction SilentlyContinue)
    if ($procs.Count -eq 0) {
        # 兜底：进程名可能被改写或带版本后缀。
        # Get-Process 全量枚举较慢，因此做节流，避免 VPN 离线期间持续占用 CPU。
        if (-not $script:processScanThrottleUntil) {
            $script:processScanThrottleUntil = [DateTime]::MinValue
        }
        if ((Get-Date) -ge $script:processScanThrottleUntil) {
            $script:processScanThrottleUntil = (Get-Date).AddSeconds(60)
            $procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^residential[_\-]?vpn' })
        }
    }
    return $procs
}

function Get-PortResult {
    param([AllowNull()][string]$Nonce)

    try {
        $processes = @(Get-ResidentialProcesses)
        $processIds = @($processes | ForEach-Object { $_.Id })
        $allListeners = @(Get-FastTcpListeners)

        $listeners = @(
            $allListeners |
                Where-Object { $processIds -contains $_.pid } |
                Sort-Object port
        )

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

        $clashListener = @($allListeners | Where-Object { $_.port -eq 7897 } | Select-Object -First 1)

        return [ordered]@{
            status = $status
            nonce = $Nonce
            host = if ($listeners.Count -eq 1) { '127.0.0.1' } else { $null }
            port = if ($listeners.Count -eq 1) { [int]$listeners[0].port } else { $null }
            pid = if ($listeners.Count -eq 1) { [int]$listeners[0].pid } else { $null }
            listeners = $listeners
            process_ids = $processIds
            clash_listening = [bool]$clashListener
            clash_port = 7897
            clash_pid = if ($clashListener) { [int]$clashListener.pid } else { $null }
            proxy_state = Get-ProxyState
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

function Resolve-ForeignPort {
    param(
        [int]$RequestedPort = 0,
        [System.Collections.IDictionary]$PortInfo
    )

    $candidate = $null
    if ($RequestedPort -gt 0) {
        $candidate = $RequestedPort
    }
    elseif ($PortInfo['listeners'].Count -eq 1) {
        $candidate = [int]$PortInfo['listeners'][0].port
    }
    elseif ($PortInfo['clash_listening']) {
        $candidate = 7897
    }

    if (-not $candidate) {
        return $null
    }

    $isListening = @($PortInfo['listeners'] | Where-Object { [int]$_.port -eq $candidate }).Count -gt 0
    if (-not $isListening -and $candidate -eq 7897 -and $PortInfo['clash_listening']) {
        $isListening = $true
    }

    if (-not $isListening) {
        return $null
    }
    return $candidate
}

function Close-SystemProxy {
    param([AllowNull()][string]$Nonce)

    try {
        $before = Get-ProxyState

        Set-ItemProperty -LiteralPath $inetKey -Name 'ProxyEnable' -Value 0 -ErrorAction Stop
        Remove-ItemProperty -LiteralPath $inetKey -Name 'AutoConfigURL' -ErrorAction SilentlyContinue
        Refresh-WinInet

        $after = Get-ProxyState
        $closed = ($after.proxy_enable -eq 0 -and [string]::IsNullOrEmpty($after.auto_config_url))

        Write-HelperState ([ordered]@{
            managed = $false
            port = $null
            pac_url = $null
            updated_at = (Get-Date).ToString('o')
        })

        return [ordered]@{
            status = if ($closed) { 'system_proxy_closed' } else { 'error' }
            action = 'close_system_proxy'
            nonce = $Nonce
            previous_proxy_enable = $before.proxy_enable
            previous_proxy_server = $before.proxy_server
            previous_auto_config_url = $before.auto_config_url
            proxy_enable = $after.proxy_enable
            proxy_server = $after.proxy_server
            auto_config_url = $after.auto_config_url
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

function Build-PacContent {
    param([int]$Port)

    $directChecks = ($directDomains | ForEach-Object { "(host == `"$($_.TrimStart('.'))`" || dnsDomainIs(host, `"$_`"))" }) -join " ||`r`n      "
    $proxyLine = if ($pacDirectFallback) { "PROXY 127.0.0.1:$Port; DIRECT" } else { "PROXY 127.0.0.1:$Port" }

    return "function FindProxyForURL(url, host) {`r`n" +
        "  host = host.toLowerCase();`r`n`r`n" +
        "  if (isPlainHostName(host) || shExpMatch(host, `"localhost`") ||`r`n" +
        "      isInNet(host, `"127.0.0.0`", `"255.0.0.0`") ||`r`n" +
        "      isInNet(host, `"10.0.0.0`", `"255.0.0.0`") ||`r`n" +
        "      isInNet(host, `"172.16.0.0`", `"255.240.0.0`") ||`r`n" +
        "      isInNet(host, `"192.168.0.0`", `"255.255.0.0`") ||`r`n" +
        "      isInNet(host, `"169.254.0.0`", `"255.255.0.0`")) {`r`n" +
        "    return `"DIRECT`";`r`n" +
        "  }`r`n`r`n" +
        "  if ($directChecks) {`r`n" +
        "    return `"DIRECT`";`r`n" +
        "  }`r`n`r`n" +
        "  return `"$proxyLine`";`r`n" +
        "}`r`n"
}

function Apply-PacProxy {
    param(
        [AllowNull()][string]$Nonce,
        [int]$ForeignPort = 0,
        [string]$Note = $null
    )

    try {
        $before = Get-ProxyState
        $portInfo = Get-PortResult -Nonce $null
        $port = Resolve-ForeignPort -RequestedPort $ForeignPort -PortInfo $portInfo

        if (-not $port) {
            return [ordered]@{
                status = 'port_not_listening'
                action = 'apply_pac_proxy'
                nonce = $Nonce
                requested_foreign_port = if ($ForeignPort -gt 0) { $ForeignPort } else { $null }
                listeners = $portInfo.listeners
                clash_listening = $portInfo.clash_listening
                proxy_state = $before
                error = 'No listening local proxy port; system proxy left unchanged.'
                note = $Note
                updated_at = (Get-Date).ToString('o')
            }
        }

        [System.IO.File]::WriteAllText($pacPath, (Build-PacContent -Port $port), $utf8NoBom)

        Set-ItemProperty -LiteralPath $inetKey -Name 'AutoConfigURL' -Value $pacUrl -ErrorAction Stop
        Set-ItemProperty -LiteralPath $inetKey -Name 'ProxyEnable' -Value 1 -ErrorAction Stop
        Set-ItemProperty -LiteralPath $inetKey -Name 'ProxyServer' -Value "127.0.0.1:$port" -ErrorAction Stop
        Set-ItemProperty -LiteralPath $inetKey -Name 'ProxyOverride' -Value $proxyOverride -ErrorAction Stop
        Refresh-WinInet

        $after = Get-ProxyState
        $applied = ($after.auto_config_url -eq $pacUrl -and $after.proxy_enable -eq 1 -and $after.proxy_server -eq "127.0.0.1:$port")

        Write-HelperState ([ordered]@{
            managed = $true
            port = $port
            pac_url = $pacUrl
            updated_at = (Get-Date).ToString('o')
        })

        return [ordered]@{
            status = if ($applied) { 'pac_proxy_applied' } else { 'error' }
            action = 'apply_pac_proxy'
            nonce = $Nonce
            previous_proxy_enable = $before.proxy_enable
            previous_proxy_server = $before.proxy_server
            previous_auto_config_url = $before.auto_config_url
            proxy_enable = $after.proxy_enable
            proxy_server = $after.proxy_server
            foreign_port = $port
            auto_config_url = $after.auto_config_url
            proxy_override = (Get-ItemProperty -LiteralPath $inetKey -ErrorAction Stop).ProxyOverride
            pac_path = $pacPath
            note = $Note
            updated_at = (Get-Date).ToString('o')
        }
    }
    catch {
        return [ordered]@{
            status = 'error'
            action = 'apply_pac_proxy'
            nonce = $Nonce
            updated_at = (Get-Date).ToString('o')
            error = $_.Exception.Message
            note = $Note
        }
    }
}

function Read-HelperState {
    try {
        if (Test-Path -LiteralPath $statePath) {
            $raw = [System.IO.File]::ReadAllText($statePath)
            if (-not [string]::IsNullOrWhiteSpace($raw)) {
                return ($raw | ConvertFrom-Json)
            }
        }
    }
    catch {
    }
    return $null
}

function Write-HelperState {
    param([System.Collections.IDictionary]$State)
    try {
        $json = $State | ConvertTo-Json -Depth 4
        $tmp = "$statePath.tmp.$PID"
        [System.IO.File]::WriteAllText($tmp, $json, $utf8NoBom)
        Move-Item -LiteralPath $tmp -Destination $statePath -Force -ErrorAction Stop
    }
    catch {
        Write-ErrorLog ('Write-HelperState failed: ' + $_.Exception.Message)
    }
}

# 看门狗：住宅代理重启后本地端口会变（52231 -> 59919 等），
# 且住宅 VPN 应用自身也会写系统代理（清空 AutoConfigURL、改写 ProxyServer/ProxyOverride），
# 二者叠加会导致系统代理指向失效端口并丢失 PAC 分流，进而让 Muse 断连。
#
# 接管边界（避免与 Clash Verge 等第三方互相争抢）：
#   仅当当前 ProxyServer 指向的端口「就是住宅代理的实时端口」时才接管，
#   说明代理仍由住宅 VPN 体系持有，此时把 PAC 与端口重新对齐是安全的。
#   若 ProxyServer 指向的是别的程序的端口（如 Clash 的 7897），则完全不干预。
function Invoke-Watchdog {
    try {
        $helperState = Read-HelperState

        # 用户已通过 close_system_proxy 主动关闭代理：永久尊重该意图，不再自动接管
        if ($helperState -and $helperState.managed -eq $false) { return $null }

        $info = Get-PortResult -Nonce $null
        $live = @($info.listeners)
        if ($live.Count -ne 1) { return $null }

        $livePort = [int]$live[0].port
        $state = Get-ProxyState

        $configuredPort = $null
        if ($state.proxy_server -match '^(?:https?=://)?(?:127\.0\.0\.1|localhost):(\d+)$') {
            $configuredPort = [int]$Matches[1]
        }

        $allListeners = @(Get-FastTcpListeners)
        $configuredAlive = $false
        if ($null -ne $configuredPort) {
            $configuredAlive = @($allListeners | Where-Object { [int]$_.port -eq $configuredPort }).Count -gt 0
        }

        $pacIsOurs = ($state.auto_config_url -eq $pacUrl)
        $needsRepair = $false
        $reason = ''
        $detail = ''

        if ($pacIsOurs) {
            # PAC 仍由本助手持有：端口漂移或 PAC 内容陈旧都需要修复
            if ($state.proxy_server -ne "127.0.0.1:$livePort") {
                $needsRepair = $true
                $reason = 'auto-repair:port-drift'
                $detail = ("ProxyServer=" + $state.proxy_server + " -> 127.0.0.1:$livePort")
            }
            else {
                try {
                    $pacText = if (Test-Path -LiteralPath $pacPath) { [System.IO.File]::ReadAllText($pacPath) } else { '' }
                    if ($pacText -notmatch [regex]::Escape("PROXY 127.0.0.1:$livePort")) {
                        $needsRepair = $true
                        $reason = 'auto-repair:pac-content-stale'
                        $detail = ("proxy.pac does not contain port " + $livePort)
                    }
                }
                catch {
                    $needsRepair = $true
                    $reason = 'auto-repair:pac-read-failed'
                    $detail = $_.Exception.Message
                }
            }
        }
        elseif ($null -ne $configuredPort -and $configuredPort -eq $livePort) {
            # 系统代理指向的正是住宅代理端口，但 PAC 被第三方清空：夺回 PAC 分流
            $needsRepair = $true
            $reason = 'auto-repair:pac-missing'
            $detail = ("AutoConfigURL=" + $state.auto_config_url + " -> " + $pacUrl)
        }
        elseif ($null -eq $configuredPort -or -not $configuredAlive) {
            # 代理端口为空或为死端口（住宅 VPN 退出时会回写启动前的陈旧快照）：夺回
            $needsRepair = $true
            $reason = 'auto-repair:stale-port'
            $detail = ("ProxyServer=" + $state.proxy_server + " (dead or missing) -> 127.0.0.1:$livePort")
        }
        else {
            # 代理端口存活且不属于住宅代理：第三方（如 Clash）持有代理，交还控制权
            return $null
        }

        if (-not $needsRepair) { return $null }

        $res = Apply-PacProxy -Nonce ("watchdog-" + $livePort) -ForeignPort $livePort -Note ($reason + ' ' + $detail)
        Write-ErrorLog ("Watchdog: " + $reason + ' | ' + $detail)
        return $res
    }
    catch {
        Write-ErrorLog ('Watchdog error: ' + $_.Exception.Message)
        return $null
    }
}

function Read-TriggerContent {
    $raw = $null
    $lastError = $null
    for ($attempt = 0; $attempt -lt $triggerReadRetries; $attempt++) {
        try {
            $candidate = Get-Content -LiteralPath $triggerPath -Raw -Encoding UTF8 -ErrorAction Stop
            $null = $candidate | ConvertFrom-Json -ErrorAction Stop
            return [ordered]@{ raw = $candidate; error = $null }
        }
        catch {
            $lastError = $_.Exception.Message
            Start-Sleep -Milliseconds 80
        }
    }
    return [ordered]@{ raw = $null; error = $lastError }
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
        proxy_state = Get-ProxyState
        updated_at = (Get-Date).ToString('o')
    })

    $nextWatchdog = (Get-Date).AddSeconds($watchdogIntervalSeconds)

    while ($true) {
        try {
            if (Test-Path -LiteralPath $triggerPath) {
                $read = Read-TriggerContent
                Remove-Item -LiteralPath $triggerPath -Force -ErrorAction SilentlyContinue

                $nonce = $null
                $action = 'query_port'
                $foreignPort = 0
                $parseError = $read.error

                if (-not $parseError) {
                    try {
                        $trigger = $read.raw | ConvertFrom-Json
                        $nonce = [string]$trigger.nonce
                        if ($trigger.action) {
                            $action = [string]$trigger.action
                        }
                        if ($trigger.foreign_port) {
                            $foreignPort = [int]$trigger.foreign_port
                        }
                    }
                    catch {
                        $parseError = $_.Exception.Message
                    }
                }

                if ($parseError) {
                    $result = [ordered]@{
                        status = 'error'
                        action = $action
                        nonce = $null
                        error = "Invalid trigger JSON: $parseError"
                        updated_at = (Get-Date).ToString('o')
                    }
                }
                elseif ($action -eq 'close_system_proxy') {
                    $result = Close-SystemProxy -Nonce $nonce
                }
                elseif ($action -eq 'apply_pac_proxy') {
                    $result = Apply-PacProxy -Nonce $nonce -ForeignPort $foreignPort
                }
                else {
                    $result = Get-PortResult -Nonce $nonce
                }
                Write-Result $result
            }
        }
        catch {
            # 单次触发处理异常不得终止监听进程
            Write-ErrorLog ('Trigger handling error: ' + $_.Exception.Message)
        }

        try {
            if ((Get-Date) -ge $nextWatchdog) {
                $nextWatchdog = (Get-Date).AddSeconds($watchdogIntervalSeconds)
                $null = Invoke-Watchdog
            }
        }
        catch {
            Write-ErrorLog ('Watchdog loop error: ' + $_.Exception.Message)
        }

        Start-Sleep -Milliseconds 500
    }
}
catch {
    Write-ErrorLog ('Fatal error: ' + $_.Exception.Message)
    exit 1
}
finally {
    if ($hasMutex) {
        $mutex.ReleaseMutex()
    }
    $mutex.Dispose()
}
