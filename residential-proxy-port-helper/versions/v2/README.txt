Residential VPN local proxy port helper v2 (on demand)

Install:
1. Extract this zip.
2. Double-click Install-PortHelper.bat.

How it works:
- A small hidden watcher waits for this trigger file:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.trigger.json
- It does not query the proxy port periodically.
- When Muse writes the trigger file after you send the trigger word, the watcher queries once which 127.0.0.1 TCP port the residential_vpn process is listening on.
- It writes the result to:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.json
- It then deletes the trigger file and waits again.
- It starts automatically after Windows sign-in through a small launcher in the Startup folder.
- It does not change proxy settings, AdsPower settings, or Residential VPN settings.
- It does not send data over the network.

Uninstall:
- Double-click Uninstall-PortHelper.bat.
