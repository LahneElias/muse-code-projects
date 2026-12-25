$ErrorActionPreference = 'Stop'
$triggerPath = Join-Path $PSScriptRoot 'residential-proxy-port.trigger.json'
$outputPath = Join-Path $PSScriptRoot 'residential-proxy-port.json'
$logPath = Join-Path $PSScriptRoot 'helper-log.jsonl'
$inetKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$pacPath = Join-Path $env:USERPROFILE 'proxy.pac'
$pacUrl = 'file:///' + ($pacPath -replace '\\', '/')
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
        } | ConvertTo-Json -Compress
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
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
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tempPath, $json, $utf8NoBom)
    Move-Item -LiteralPath $tempPath -Destination $outputPath -Force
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
    }
}

function Get-PortResult {
    param([AllowNull()][string]$Nonce)

    try {
        $processes = @(Get-Process -Name 'residential_vpn' -ErrorAction SilentlyContinue)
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

function Apply-PacProxy {
    param(
        [AllowNull()][string]$Nonce,
        [int]$ForeignPort = 0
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
                updated_at = (Get-Date).ToString('o')
            }
        }

        $directChecks = ($directDomains | ForEach-Object { "(host == `"$($_.TrimStart('.'))`" || dnsDomainIs(host, `"$_`"))" }) -join " ||`r`n      "
        $pac = "function FindProxyForURL(url, host) {`r`n" +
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
            "  return `"PROXY 127.0.0.1:$port; DIRECT`";`r`n" +
            "}`r`n"
        [System.IO.File]::WriteAllText($pacPath, $pac, (New-Object System.Text.UTF8Encoding($false)))

        Set-ItemProperty -LiteralPath $inetKey -Name 'AutoConfigURL' -Value $pacUrl -ErrorAction Stop
        Set-ItemProperty -LiteralPath $inetKey -Name 'ProxyEnable' -Value 1 -ErrorAction Stop
        Set-ItemProperty -LiteralPath $inetKey -Name 'ProxyServer' -Value "127.0.0.1:$port" -ErrorAction Stop
        Set-ItemProperty -LiteralPath $inetKey -Name 'ProxyOverride' -Value $proxyOverride -ErrorAction Stop
        Refresh-WinInet

        $after = Get-ProxyState
        $applied = ($after.auto_config_url -eq $pacUrl -and $after.proxy_enable -eq 1 -and $after.proxy_server -eq "127.0.0.1:$port")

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
        proxy_state = Get-ProxyState
        updated_at = (Get-Date).ToString('o')
    })

    while ($true) {
        if (Test-Path -LiteralPath $triggerPath) {
            $raw = Get-Content -LiteralPath $triggerPath -Raw -Encoding UTF8
            Remove-Item -LiteralPath $triggerPath -Force -ErrorAction SilentlyContinue

            $nonce = $null
            $action = 'query_port'
            $foreignPort = 0
            $parseError = $null
            try {
                $trigger = $raw | ConvertFrom-Json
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
                $nonce = $null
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

        Start-Sleep -Milliseconds 500
    }
}
finally {
    if ($hasMutex) {
        $mutex.ReleaseMutex()
    }
    $mutex.Dispose()
}
