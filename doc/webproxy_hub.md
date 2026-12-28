# RetroNAS Web Proxy Hub

The Web Proxy Hub is a small HTTP/1.0 page and Proxy Auto-Config (PAC)
service for vintage browsers. It does not replace MacProxy, Wayback Proxy,
WebOne, WRP, or FrogFind. It tells those browsers how to reach them.

Default hub URL: `http://<retronas-ip>:8085/`

PAC / WPAD:

* `http://<retronas-ip>:8085/proxy.pac`
* `http://<retronas-ip>:8085/wpad.dat`

The PAC file sends LAN and RFC1918 addresses DIRECT and sends other HTTP
requests to the chosen default proxy.

## RetroNAS proxies this hub knows

| Proxy | systemd service | Default port | Role |
| --- | --- | --- | --- |
| MacProxy Classic | `macproxy` | TCP 5001 | HTTP proxy |
| Wayback Proxy | `waybackproxy` | TCP 8888 | HTTP proxy |
| WebOne | `webone` | TCP 8080 | HTTP proxy |
| WRP | `wrp` | TCP 64888 | Web portal (open as a page) |
| FrogFind | `nginx` | TCP 80 | Web portal (`frogfind` host name) |

WRP's installer opens firewall TCP 8080, but the RetroNAS unit starts WRP
with `-l :64888`. Use 64888 unless you changed the unit.

Privoxy, ProtoWeb, and Browservice are listed only when those programs are
already installed.

## Helper commands

```
/opt/retronas/bin/retronas-webproxy status
/opt/retronas/bin/retronas-webproxy set-default macproxy
/opt/retronas/bin/retronas-webproxy pac
/opt/retronas/bin/retronas-webproxy test
/opt/retronas/bin/retronas-webproxy client-info
```

`/switch` on the hub is read-only unless `retronas_webproxy_hub_switch` is
true. Switching is limited to LAN clients.

```
/opt/retronas/bin/retronas-webproxy wpad-info
/opt/retronas/bin/retronas-webproxy enable-wpad
/opt/retronas/bin/retronas-webproxy disable-wpad
```

The hub page `/wpad-setup` shows the same router steps with the detected
RetroNAS IP filled in.

## Zero-Config WPAD Auto-Discovery (UniFi / DHCP Option 252)

IE 5+, Windows 98 SE / ME / 2000 / XP, and Mac OS X can use
**Automatically detect settings** when the LAN publishes
`http://wpad/wpad.dat`.

Port 80 WPAD is **off by default** (`retronas_webproxy_wpad_port80: false`)
so it never collides with nginx or lighttpd. Enable it with
`retronas-webproxy enable-wpad` or set the Ansible var to true and re-run
the installer.

When port 80 is free, RetroNAS starts `retronas-wpad.service` and serves
only `/wpad.dat` and `/proxy.pac`. When nginx or lighttpd already owns
port 80, RetroNAS adds a small snippet for those two URLs and leaves the
existing site alone. Any other program on port 80 is left untouched.

Replace `<retronas-ip>` with the address printed by `wpad-info`.

**UniFi**

1. Local DNS A record: `wpad` -> `<retronas-ip>`
2. DHCP Option 252 string: `http://<retronas-ip>/wpad.dat`
   (use `http://<retronas-ip>:8085/wpad.dat` if port 80 WPAD is off)

**pfSense / OPNsense**

1. Unbound Host Override: `wpad` -> `<retronas-ip>`
2. DHCP Additional BOOTP/DHCP Option 252, type String:
   `http://<retronas-ip>/wpad.dat`

**OpenWrt / dnsmasq**

```
address=/wpad/<retronas-ip>
dhcp-option=252,"http://<retronas-ip>/wpad.dat"
```

**Pi-hole / AdGuard Home**

Local DNS record: `wpad` -> `<retronas-ip>`

**Basic ISP / consumer router**

If the router cannot add DNS or DHCP option 252, paste this PAC URL into
IE, Netscape, Classilla, iCab, or Firefox:

```
http://<retronas-ip>:8085/proxy.pac
```

## Windows 3.1 / 95 / 98: Internet Explorer

1. Start the TCP/IP stack and confirm the machine can ping RetroNAS.
2. Internet Explorer 3: View, Options, Connection.
   Internet Explorer 4/5/6: Tools, Internet Options, Connections.
3. Open LAN Settings (or Proxy Settings on IE 3).
4. Tick Use automatic configuration script.
5. Enter `http://<retronas-ip>:8085/proxy.pac`.
6. If PAC fails, tick Use a proxy server and enter the host and port from
   `retronas-webproxy client-info`.

Windows 3.1 needs a Winsock such as Trumpet Winsock before IE or Netscape
can use a proxy.

## Windows 95 / 98: Netscape Navigator

1. Options or Edit, Preferences, Advanced, Proxies.
2. Choose Automatic proxy configuration.
3. Enter the PAC URL and use Reload if the dialog shows it.
4. Manual fallback: HTTP proxy = RetroNAS IP, port = the default proxy port
   (MacProxy 5001, WebOne 8080, Wayback 8888).

## Classic Mac OS 7, 8, 9

1. Control Panels, TCP/IP: Connect via Ethernet, Configure using DHCP or the
   LAN addresses for this network.
2. MacTCP or Open Transport must be working before any browser proxy.
3. Classilla: Edit, Preferences, Advanced, Proxies, Automatic proxy
   configuration URL = the PAC URL.
4. iCab: Edit, Preferences, Network, Proxies. Use the PAC URL, or a manual
   HTTP proxy host and port.
5. Internet Config stores helper and email settings. Set the proxy in the
   browser itself.

## Linux and DOS

Linux:

```
export http_proxy=http://<retronas-ip>:<proxy-port>
lynx http://example.com/
```

Or point a PAC-aware browser at `/proxy.pac`.

DOS browsers that speak HTTP can use the same manual host and port after a
packet driver and mTCP or a similar stack are loaded. There is no PAC
support in most DOS browsers.

## Optional settings

In `ansible/retronas_vars.yml`:

```
retronas_webproxy_hub_port: 8085
retronas_webproxy_hub_host: "0.0.0.0"
retronas_webproxy_hub_advertise: ""
retronas_webproxy_hub_default: "auto"
retronas_webproxy_hub_switch: false
retronas_webproxy_wpad_port80: false
```

`retronas_webproxy_hub_advertise` is the host name or IP printed in PAC and
client instructions. Empty means detect a LAN address.

Re-run the installer after changing those values.
