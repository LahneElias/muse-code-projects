Residential VPN local proxy helper v5 (on demand)

Install:
1. Extract this zip.
2. Double-click Install-PortHelper.vbs (zero-window silent install) or Install-PortHelper.bat.
   No console window is created during sign-in or while the watcher runs.

How it works:
- A small hidden watcher waits for this trigger file:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.trigger.json
- It does not query the proxy port periodically.
- When Muse writes a query_port trigger after you send the safety trigger word, the watcher queries once which 127.0.0.1 TCP port the residential_vpn process is listening on.
- When Muse writes a close_system_proxy trigger after you send the end trigger word, the watcher turns the Windows system proxy fully off once: ProxyEnable=0 AND AutoConfigURL cleared, then refreshes WinInet. (Previously AutoConfigURL was left behind, which caused Muse's HttpClient to fall back to direct connections and lose network access.)
- When Muse writes an apply_pac_proxy trigger, the watcher auto-detects the currently listening residential_vpn port (or uses trigger.foreign_port if given, only after verifying it is listening), regenerates proxy.pac (UTF-8 without BOM) from a single source of truth, sets AutoConfigURL, ProxyEnable=1, ProxyServer=127.0.0.1:<port> and a synchronized ProxyOverride bypass list (loopback/private ranges + domestic domains), then refreshes WinInet. This keeps browsers (PAC), Magpie and desktop clients (manual proxy + ProxyOverride) on the same split-routing rules. If no local proxy port is listening, it leaves the system proxy unchanged and returns status=port_not_listening.
- Results are written to:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.json
- An append-only action history is kept in:
  Documents\Muse\ResidentialProxyPort\helper-log.jsonl (last 200 entries)
- The watcher deletes the trigger file before processing so a new trigger written during processing is never lost.
- It starts automatically after Windows sign-in via a hidden Task Scheduler task named ClaudeResidentialProxyPortHelper (AtLogOn, Hidden, IgnoreNew, no execution time limit, -WindowStyle Hidden). No Startup .bat / cmd.exe console window is created at sign-in.
- It does not change AdsPower settings or Residential VPN settings.
- Port detection uses the Win32 GetExtendedTcpTable API instead of slow Get-NetTCPConnection WMI queries, keeping trigger handling around 10-30 ms and idle CPU near zero (~2 file checks/sec, ~95 MB working set).
- It does not send data over the network.

Uninstall:
- Double-click Uninstall-PortHelper.vbs (zero-window silent uninstall) or Uninstall-PortHelper.bat.
  This removes the hidden scheduled task, stops the watcher and deletes only the helper's own files.
