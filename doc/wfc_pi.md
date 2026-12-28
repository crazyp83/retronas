# WFC-pi Wi-Fi Revival AP

RetroNAS module that turns a dedicated 2.4 GHz adapter into a headless
Nintendo WFC revival access point for **Nintendo DS, Wii, and Wii U vWii**.

The official Nintendo Wi-Fi Connection service is gone. Revival DNS servers
such as **Kaeru WFC** and **Wiimmfi** answer the old WFC host names so
unmodified consoles can still play online. Most DS games only speak
**2.4 GHz 802.11b** with **open** or **WEP** security. That radio is not
safe to put on a household LAN. This module therefore builds an **isolated**
AP: its own subnet, DHCP, and DNS forwarding, with no bridge onto the main
network.

Install from *Install > wfc-pi*, or:

```
ansible-playbook /opt/retronas/ansible/install_wfc_pi.yml
```

Helper: `/opt/retronas/bin/retronas-wfc-pi`

```
retronas-wfc-pi status
retronas-wfc-pi list-ifaces
retronas-wfc-pi start
retronas-wfc-pi stop
retronas-wfc-pi set-dns 178.62.43.212 95.217.77.181
retronas-wfc-pi client-info
```

On a VM with no Wi-Fi hardware the packages, configs, systemd units, and
helper still install. `hostapd` is **not** started, so the playbook does
not fail.

## USB Wi-Fi dongle selection

Nintendo DS and DS Lite need **2.4 GHz 802.11b**. Wii and vWii also use
2.4 GHz (802.11b/g). A 5 GHz-only adapter will not work.

Use a **dedicated USB dongle**. Do **not** use:

- the adapter that already carries the RetroNAS LAN or modern Wi-Fi
  (`retronas_net_modern_interface`, often `wlan0`)
- the Raspberry Pi onboard radio if that radio is the LAN uplink
- any interface that is already in a Linux bridge

Good candidates are inexpensive 2.4 GHz USB adapters with in-kernel
SoftMAC drivers (`ath9k_htc`, `rt2800usb`, `rtw88_usb`, `mt7601u`).
Avoid adapters that only work as a managed client and cannot run
`hostapd` AP mode. Check with:

```
/opt/retronas/bin/retronas-wfc-pi list-ifaces
iw list
```

Set the chosen name in `ansible/retronas_vars.yml`:

```
retronas_wfc_wifi_iface: "wlan1"
```

Leave it empty until the dongle is plugged in. The installer **refuses**
an interface that is already listed as a RetroNAS retro, modern, Wi-Fi,
or management NIC.

Debian 12 and 13 (trixie) packages used here: `hostapd`, `dnsmasq`, `iw`.

## Open / WEP security isolation

Open and WEP networks can be joined by anyone in radio range. Treat the
WFC-pi SSID as hostile:

1. **Never bridge** the WFC interface onto the main LAN, a VLAN trunk, or
   `br0`. The helper refuses to start if the iface is a bridge or a
   bridge member.
2. **Never reuse** the LAN Wi-Fi NIC. Defaults reserve `eth0` / `wlan0`
   and any multi-NIC firewalld lists.
3. Clients get addresses on `10.99.3.0/24` (configurable). Forwarded
   traffic to RFC1918 / link-local destinations is dropped. Internet
   access uses NAT so the console can reach the revival servers.
4. `ap_isolate=1` stops WFC clients from talking to each other.
5. Optional MAC filter: set `retronas_wfc_mac_filter` to the console
   MAC addresses (DS: System Settings or a WFC-enabled game; Wii:
   *Wii Settings > Internet > Console Information*).
6. When RetroNAS firewalld zones exist, the installer adds a
   `retronas-wfc` zone plus DROP policies from modern/retro onto the AP.
   Multi-NIC layouts keep the WFC dongle out of the modern zone.

Default SSID is `WFC-pi`, channel 6, security `open`. WEP is available
for titles that refuse an open AP:

```
retronas_wfc_security: "wep"
retronas_wfc_wep_key: "abcde"
```

Do not commit a real WEP key. WPA/WPA2 is intentionally unsupported:
original DS hardware cannot join those networks.

## DS / Wii WFC DNS setup

The AP hands out DHCP and tells clients to use the AP (`10.99.3.1`) as
DNS. The dedicated dnsmasq forwards queries to the revival servers:

| Role | Default | Variable |
| --- | --- | --- |
| Primary | `178.62.43.212` (Kaeru WFC) | `retronas_wfc_dns_primary` |
| Secondary | `95.217.77.181` (Wiimmfi) | `retronas_wfc_dns_secondary` |

Change them with the helper (no playbook re-run required):

```
retronas-wfc-pi set-dns 178.62.43.212
retronas-wfc-pi set-dns 95.217.77.181 178.62.43.212
```

You can also point a custom revival DNS at the same variables.

### Nintendo DS / DS Lite / DSi (DS mode)

1. Start any WFC-enabled game and open *Nintendo WFC Settings*.
2. *Wi-Fi Connection Settings* > an empty slot > *Search for an Access Point*.
3. Join `WFC-pi` (or your SSID). Leave the key empty for an open AP.
4. Set *Auto-obtain DNS* to **No**.
5. Set **both** Primary and Secondary DNS to `178.62.43.212` (Kaeru) or
   leave auto-obtain on so the AP DNS is used. Some DS titles skip a
   missing secondary, so fill both slots.
6. Save and run *Test Connection*.

DSi *System Settings > Internet* slots 1-3 are the same DS radio and
still need 2.4 GHz open/WEP.

### Wii

1. *Wii Options > Wii Settings > Internet > Connection Settings*.
2. Pick an empty slot > *Wireless Connection* > *Search for an Access Point*.
3. Join `WFC-pi`.
4. *Auto-obtain DNS*: **No**. Primary `178.62.43.212` or `95.217.77.181`,
   secondary the other revival address or `1.1.1.1`.
5. Save and test the connection.

### Wii U vWii

Open the vWii *Wii Menu* and follow the Wii steps above. The Wii U
system menu itself can use a modern WPA network; vWii WFC titles still
need this 2.4 GHz AP if you want the isolated revival SSID.

## Services and files

| Path | Purpose |
| --- | --- |
| `/etc/retronas/wfc-pi.conf` | Runtime settings |
| `/etc/hostapd/retronas-wfc.conf` | hostapd |
| `/etc/retronas/wfc-pi-dnsmasq.conf` | dedicated DHCP/DNS |
| `retronas-wfc-hostapd.service` | AP radio |
| `retronas-wfc-dnsmasq.service` | DHCP + revival DNS |
| `/opt/retronas/bin/retronas-wfc-pi` | helper CLI |

Tests: `scripts/maint/tests/test-wfc-pi.sh`.
