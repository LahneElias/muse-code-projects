Residential VPN local proxy helper v5 (on demand)

Install:
1. Extract this zip.
2. Double-click Install-PortHelper.vbs (zero-window silent install) or Install-PortHelper.bat.
   No console window is created during sign-in or while the watcher runs.

How it works:
- A small hidden watcher waits for this trigger file:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.trigger.json
- When Muse writes a query_port trigger after you send the safety trigger word, the watcher queries once which 127.0.0.1 TCP port the residential_vpn process is listening on.
- When Muse writes a close_system_proxy trigger after you send the end trigger word, the watcher turns the Windows system proxy fully off once: ProxyEnable=0 AND AutoConfigURL cleared, then refreshes WinInet. (Previously AutoConfigURL was left behind, which caused Muse's HttpClient to fall back to direct connections and lose network access.)
- When Muse writes an apply_pac_proxy trigger, the watcher auto-detects the currently listening residential_vpn port (or uses trigger.foreign_port if given, only after verifying it is listening), regenerates proxy.pac (UTF-8 without BOM) from a single source of truth, sets AutoConfigURL, ProxyEnable=1, ProxyServer=127.0.0.1:<port> and a synchronized ProxyOverride bypass list (loopback/private ranges + domestic domains), then refreshes WinInet. This keeps browsers (PAC), Magpie and desktop clients (manual proxy + ProxyOverride) on the same split-routing rules. If no local proxy port is listening, it leaves the system proxy unchanged and returns status=port_not_listening.
- Watchdog (every 5 s) repairs configuration drift automatically. The Residential VPN app rewrites the Windows proxy itself: on start it saves a snapshot to AppData\Roaming\ResidentialVPN\proxy-backup.json, and on exit restore-proxy.ps1 writes that snapshot back. That snapshot can contain a stale port and a short bypass list, which silently breaks Muse. The watchdog detects a drifted/missing PAC, a dead proxy port or a stale PAC body and re-aligns AutoConfigURL, ProxyServer, ProxyOverride and proxy.pac to the live residential proxy port.
  - The watchdog yields to other proxy owners: if the system proxy points at a live port that is NOT the residential proxy port (for example Clash), it does nothing.
  - If you explicitly send close_system_proxy, the helper records managed=false and the watchdog stops touching the proxy until you trigger apply_pac_proxy again.
- Results are written to:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.json
- An append-only action history is kept in:
  Documents\Muse\ResidentialProxyPort\helper-log.jsonl (last 200 entries)
- Watchdog repairs and unexpected errors are recorded in:
  Documents\Muse\ResidentialProxyPort\helper-error.log (last 100 entries)
- The watcher deletes the trigger file before processing so a new trigger written during processing is never lost. A trigger that is read while still being written is retried instead of being dropped.
- It starts automatically after Windows sign-in via a hidden Task Scheduler task named ClaudeResidentialProxyPortHelper (AtLogOn + 5-minute repetition, Hidden, IgnoreNew, no execution time limit, restarts up to 3 times after a crash, -WindowStyle Hidden). No Startup .bat / cmd.exe console window is created at sign-in.
- It does not change AdsPower settings or Residential VPN settings.
- Port detection uses the Win32 GetExtendedTcpTable API instead of slow Get-NetTCPConnection WMI queries, keeping trigger handling around 10-30 ms and idle CPU near zero (~2 file checks/sec, ~95 MB working set).
- proxy.pac routes domestic domains DIRECT and sends everything else to the residential proxy. The DIRECT fallback after PROXY is disabled by default, so a dead proxy fails fast instead of silently leaking traffic through the local IP. Set $pacDirectFallback = $true in Watch-ResidentialProxyPortTrigger.ps1 to re-enable it.
- It does not send data over the network.

Uninstall:
- Double-click Uninstall-PortHelper.vbs (zero-window silent uninstall) or Uninstall-PortHelper.bat.
  This removes the hidden scheduled task, stops the watcher, restores the Windows proxy settings it owns and deletes only the helper's own files.
