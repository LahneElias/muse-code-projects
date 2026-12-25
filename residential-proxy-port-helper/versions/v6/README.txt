Residential VPN local proxy helper v6
======================================

WHAT IT DOES
------------
A single hidden watcher keeps the Windows system proxy pointing at the local
proxy port of your residential VPN (or Clash), with a split-routing PAC so
that domestic sites go direct and everything else goes through the proxy.

It reacts to trigger files written by Muse:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.trigger.json

Supported actions (field "action" in the trigger JSON):
  query_port        Report which local ports the residential VPN / Clash listen on.
  apply_pac_proxy   Detect the live proxy port, write proxy.pac, and switch the
                    system proxy to AutoConfigURL + ProxyServer + ProxyOverride.
  close_system_proxy Turn the system proxy fully off: ProxyEnable=0 AND
                    AutoConfigURL removed, then refresh WinINet.

Optional trigger fields:
  nonce         echoed back in the result file
  foreign_port  preferred port; it is used only if it is really listening
  owner         residential | clash | auto   (default auto)
  force         true allows overwriting a proxy that another app owns
  verify        true/false toggles the real relay check for this action

Result file:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.json

INSTALL
-------
1. Extract this archive.
2. Double-click Install-PortHelper.vbs (zero console window) or
   Install-PortHelper.bat.
3. A short result dialog confirms the outcome. If it reports a failure, the
   details are in Documents\Muse\ResidentialProxyPort\helper-install-error.log.
   The installer does NOT switch the proxy on; it only registers and verifies
   the watcher.

The watcher starts automatically after sign-in through the hidden Task
Scheduler task "ClaudeResidentialProxyPortHelper" (AtLogOn + 1 minute
repetition, Hidden, IgnoreNew, no execution time limit, restarted up to 3
times after a crash). The task is registered with the idle window pushed out
and "stop the task when the machine is no longer idle" switched off, so
moving the mouse or typing can never terminate the watcher. No console
window is ever shown, at sign-in or later.

Running the installer again when the script and the task registration have not
changed is a no-op: it leaves the running watcher untouched instead of
restarting it, so re-installing never interrupts an active proxy connection.

UNINSTALL
---------
Double-click Uninstall-PortHelper.vbs or Uninstall-PortHelper.bat. A result
dialog reports what was done. The uninstaller removes the scheduled task,
stops the watcher, restores the proxy configuration that the helper took over,
and deletes only the helper's own files.

TAKEOVER BOUNDARY (read this)
------------------------------
The watcher repairs a configuration it already owns. It never decides on its
own to switch the proxy on, and it never takes the proxy away from you.

  mode = idle        The helper never applied the proxy. It performs no
                     writes at all, except removing a dead proxy port that
                     would leave the system pointing at nothing.
  mode = managed     The helper applied the proxy and still owns it. It may
                     repair port drift, a missing PAC, a stale PAC body or a
                     stale ProxyOverride.
  mode = suspended   You turned the proxy off (in Windows Settings or through
                     close_system_proxy). The watcher performs NO writes until
                     an explicit apply_pac_proxy trigger arrives.

  * ProxyEnable is never switched from 0 to 1 by the watcher.
  * A proxy that another program owns (for example Clash with its own PAC) is
    left alone.
  * "The proxy is off" is only treated as your decision after 3 consecutive
    checks, so a restarting VPN is not misread as an instruction.
  * On the very first run there is no state file, so the helper does not
    install a PAC on its own.

VERIFICATION (not just "is a port open")
---------------------------------------
After every apply or repair the helper verifies the result and writes the
state file only AFTER the verification passed:

  1. endpoint probe  A malformed request line is sent to the port. Any HTTP
                      proxy answers with an HTTP status line, while a
                      non-proxy service resets the connection. This probe
                      produces NO external traffic.
  2. PAC check       The system must have registered our AutoConfigURL, and
                      the system proxy resolver (the same path .NET clients
                      such as Muse use) must send a foreign host to our proxy
                      and a domestic host to DIRECT.
  3. relay check     One small real request (a 0 byte 204 check) is relayed
                      through the proxy. This is the only check that proves
                      the tunnel works end to end. It IS a network request;
                      set $verifyRelay = $false in the watcher script to
                      switch it off.

DUAL PROXY (Residential AND Clash)
----------------------------------
Every listening port is classified by the process that owns it; a hard coded
port number is never trusted. If the VPN process exposes several listening
ports, the helper probes them and picks the one that actually answers as an
HTTP proxy instead of giving up.

When only Clash is running, the split-routing PAC is maintained for the Clash
port as well. If Clash ships its own PAC, that PAC is left untouched.

When Clash is running alongside the residential VPN, hosts that need a stable
overseas exit (GitHub and its API/asset hosts, Muse/Meta endpoints, and the
Chrome Web Store) are sent through Clash first with the residential port as a
fallback: "PROXY 127.0.0.1:<clash>; PROXY 127.0.0.1:<residential>". This is a
host list rather than a wildcard because raw.githubusercontent.com and
gist.github.com are unreliable on the Clash exit. The watcher manages both
edges of this chain: it adds the Clash-first entry when Clash starts, and
retires it once Clash stops or moves to another port, so no client ever keeps
hitting a dead local proxy. When Clash is not running, the PAC collapses back
to the single residential proxy.

BACKUP AND RESTORE
------------------
Before the first takeover the helper snapshots the proxy configuration into
Documents\Muse\ResidentialProxyPort\helper-backup.json. On uninstall the
snapshot is restored, but only for the values that still belong to the helper.
If you or another program changed the proxy settings afterwards, those changes
are preserved and the uninstaller reports that it skipped the restore.

LOGS AND STATE
--------------
  helper-log.jsonl      append only action history, last 400 entries, including
                        watchdog repairs (field "source": trigger | watchdog)
  helper-error.log      unexpected errors and watchdog decisions, last 200 entries
  helper-state.json     mode, owner, port and the last verification result
  helper-backup.json    snapshot of the configuration from before the takeover

PERFORMANCE
-----------
Port detection uses the Win32 GetExtendedTcpTable API instead of the slow
Get-NetTCPConnection WMI query, and the table is retried when it grows between
the sizing call and the fetch call. The watchdog polls every 10 s while
everything is healthy and every 5 s while something is wrong, and it only
enumerates processes when a decision actually needs the owner of a port.
Idle CPU usage is well below 1 % of one core and the working set is around
100 MB.

NOTES
-----
  * All .ps1 files are pure ASCII on purpose. Windows PowerShell 5.1 decodes
    a BOM-less .ps1 as ANSI, so a single non-ASCII byte can break parsing.
  * File.Replace needs a real backup path in PowerShell 5.1: passing $null
    binds to an empty string and throws "The path is not of a legal form".
    Set-FileAtomic stages a sibling .bak.<pid> file and deletes it after the
    atomic replace; Remove-StaleTempFiles cleans both .tmp.<pid> and .bak.<pid>
    leftovers after a crash.
  * The scheduled task is registered with "Stop the task if the machine is no
    longer idle" switched off and with the idle window pushed far out. With
    the default the scheduler ends the watcher as soon as the user touches
    the machine, which looks like a random crash (exit code 0xC000013A) and
    leaves the proxy unrepaired.
  * The repeating trigger restarts the watcher within one minute after an
    abnormal exit, so a killed instance costs at most one minute of proxy
    self-healing.
  * Staging files left behind by a crashed write ("<file>.tmp.<pid>") are
    reclaimed automatically on the next start.
  * proxy.pac sends domestic domains DIRECT and everything else to the proxy.
    The DIRECT fallback behind PROXY is disabled by default, so a dead proxy
    fails fast instead of silently leaking traffic through the local IP.
    Set $pacDirectFallback = $true to re-enable it.
  * The helper does not change AdsPower settings or Residential VPN settings.

===============================================================================
中文说明
===============================================================================

用途
----
一个隐藏运行的监听进程，把 Windows 系统代理始终指向本机住宅代理（Residential
VPN）或 Clash 的代理端口，并用 PAC 做分流：国内站点直连，其余流量走代理。

安装 / 卸载
-----------
双击 Install-PortHelper.vbs（零黑窗）或 Install-PortHelper.bat。结束后会弹出
一个结果对话框，明确告知成功还是失败；失败细节见
Documents\Muse\ResidentialProxyPort\helper-install-error.log。
卸载同理，双击 Uninstall-PortHelper.vbs 即可。
安装过程不会替你打开代理，只负责注册并验证监听进程。若脚本与计划任务均未
变化，重复运行安装器不会重启正在运行的监听进程，不会打断代理连接。

接管边界（重点）
----------------
监听进程只修复"本来就属于自己"的配置，绝不擅自接管：

  idle      从未接管过。除非发现指向死端口的代理引用（否则整个系统断网），
            否则不做任何写入。
  managed   代理由本助手接管，允许修复端口漂移、PAC 丢失、PAC 内容陈旧、
            绕过表不同步。
  suspended 你主动关掉了代理（在 Windows 设置里关，或发了 close_system_proxy）。
            此时监听进程完全不写注册表，直到你再次显式触发 apply_pac_proxy。

  * 监听进程永远不会把 ProxyEnable 从 0 改成 1。
  * 别的程序自己管的代理（例如 Clash 自带 PAC）不会被抢。
  * "代理被关"要连续 3 次检查都成立才判定为你的决定，VPN 短暂重启不会被误读。
  * 首次安装没有状态文件时，不会自作主张装 PAC。

真实验证（不只是"端口在监听"）
-------------------------------
每次应用或修复后都会验证，验证通过之后才写状态文件：

  1. 端点探测：发一个畸形请求行，任何 HTTP 代理都会回一个 HTTP 状态行，
     非代理服务会直接断连。该探测不产生任何外网流量。
  2. PAC 校验：系统必须已注册我们的 AutoConfigURL，并且用系统自身的代理解析
     器（也就是 Muse 这类 .NET 客户端走的同一条路径）验证境外域名解析到代理、
     国内域名解析到 DIRECT。
  3. 转发校验：经代理发一个极小的真实请求（0 字节 204）确认隧道确实通。
     这一步会产生一次真实网络请求；不需要时把脚本里的 $verifyRelay 设为
     $false 即可关闭。

双代理闭环
----------
每个监听端口都按"占用它的进程"来判定归属，不信任写死的端口号。住宅代理
开了多个监听端口时，会逐个探测，挑真正应答 HTTP 的那个，而不是直接放弃。
只有 Clash 在跑时，同样会为 Clash 端口维护分流 PAC；若 Clash 自带 PAC，则
不去动它。

Clash 与住宅代理同时运行时，对稳定性要求高的境外主机（GitHub 及其 API /
资源域名、Muse / Meta 相关域名、Chrome 应用商店）写成"Clash 优先、住宅兜底"
的代理链；这里用精确主机清单而非通配规则，因为 raw.githubusercontent.com 和
gist.github.com 在 Clash 出口上不稳定。看门狗同时管理这条代理链的出现与
回收：Clash 启动时加入优先项，Clash 退出或换端口后自动移除，避免客户端持续
命中已失效的本地端口。Clash 未运行时，PAC 自动退回单一的住宅代理，不产生
额外连接开销。

备份与还原边界
--------------
首次接管前会把当时的代理配置快照到 helper-backup.json。卸载时只还原"仍然
属于本助手"的值；如果你或别的程序后来改过设置，那些改动会被保留，卸载器
会在结果里说明跳过了还原。

日志与状态
----------
  helper-log.jsonl    动作流水（最近 400 条），看门狗的自愈也会记进去，
                      通过 source 字段区分 trigger / watchdog
  helper-error.log    异常与看门狗决策记录（最近 200 条）
  helper-state.json   当前模式（idle/managed/suspended）、归属、端口与验证结果
  helper-backup.json  接管前的配置快照

性能
----
端口探测走 Win32 GetExtendedTcpTable，不再用慢的 Get-NetTCPConnection；
表在两次查询之间变大时会自动重试而不是直接返回空。看门狗健康时 10 秒一轮、
异常时 5 秒一轮，且只在真正需要判定端口归属时才枚举进程。空闲时 CPU 占用
远低于单核 1%，工作集约 100 MB。

注意
----
所有 .ps1 必须是纯 ASCII：Windows PowerShell 5.1 对无 BOM 的 .ps1 按 ANSI
解码，一个非 ASCII 字节就可能让脚本解析失败。
Windows PowerShell 5.1 下 File.Replace 的第 3 参数不能传 $null（会绑定成空
字符串并报 "The path is not of a legal form"）；Set-FileAtomic 因此在目标旁
临时生成 .bak.<pid> 并在替换成功后删除，崩溃残留的 .tmp.<pid> 与 .bak.<pid>
均由 Remove-StaleTempFiles 回收。
计划任务注册时显式关闭了"机器不再空闲时停止任务"，并把空闲窗口推到极远。
该项默认开启，会导致用户一碰鼠标键盘，调度器就把监听进程杀掉（退出码
0xC000013A），表现为随机崩溃、代理无人自愈。
重复触发器会在监听进程异常退出后 1 分钟内把它拉起，因此即使进程被杀，
代理最多只失去 1 分钟的自愈能力。
写文件中途崩溃留下的暂存文件（<文件>.tmp.<进程号>）会在下次启动时自动回收。
