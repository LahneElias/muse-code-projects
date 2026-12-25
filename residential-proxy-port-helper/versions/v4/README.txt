Residential VPN local proxy helper v4 (on demand)

Install:
1. Extract this zip.
2. Double-click Install-PortHelper.bat.

How it works:
- A small hidden watcher waits for this trigger file:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.trigger.json
- It does not query the proxy port periodically.
- When Muse writes a query_port trigger after you send the safety trigger word, the watcher queries once which 127.0.0.1 TCP port the residential_vpn process is listening on.
- When Muse writes a close_system_proxy trigger after you send the end trigger word, the watcher turns the Windows system proxy off once by setting ProxyEnable to 0 and refreshing WinInet settings.
- When Muse writes an apply_pac_proxy trigger, the watcher applies the PAC split proxy once: AutoConfigURL points to proxy.pac, manual proxy fallback is 127.0.0.1:7897, and domestic domains bypass the proxy.
- Results are written to:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.json
- The watcher then deletes the trigger file and waits again.
- It starts automatically after Windows sign-in through a small launcher in the Startup folder.
- It does not change AdsPower settings or Residential VPN settings.
- It does not send data over the network.

Uninstall:
- Double-click Uninstall-PortHelper.bat.
