Residential VPN local proxy port helper

Install:
1. Extract this zip.
2. Double-click Install-PortHelper.bat.

What it does:
- Every 5 seconds, it reads which 127.0.0.1 TCP port the residential_vpn process is listening on.
- It writes only this file:
  Documents\Muse\ResidentialProxyPort\residential-proxy-port.json
- It starts automatically after Windows sign-in through a small launcher in the Startup folder.
- It does not change proxy settings, AdsPower settings, or Residential VPN settings.
- It does not send data over the network.

Uninstall:
- Double-click Uninstall-PortHelper.bat.
