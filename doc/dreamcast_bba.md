# Dreamcast Broadband Adapter (BBA) / LAN adapter helper

The *Install* menu entry *dreamcast-bba* (index `166`) prepares RetroNAS for a
Dreamcast with a **Broadband Adapter** (HIT-0400 / HIT-0401) or the Japanese
**LAN Adapter** (HIT-0300). It is independent of *dreampi* and *dialin-ppp*,
which stay dial-up.

Sega's official servers are gone. Retail BBA games still look up the original
host names. A revival DNS answers those names with the current private-server
addresses. This module writes those overrides locally so a Dreamcast can use
RetroNAS as DNS1, and it can also leave the console pointed at the public
DreamPi DNS.

RetroNAS does **not** include game discs, browser discs, dcload-ip binaries,
or Sylverant / Dreamcast Live accounts.

## Hardware

| Adapter | Codes | Chip | Notes |
| --- | --- | --- | --- |
| Broadband Adapter | HIT-0400 / HIT-400 (sticker), HIT-0401 / HIT-401 (Japanese box), US MK-50176 | Realtek RTL8139C 10/100 | Japan and US. Not region-locked. PAL software such as PSO and Toy Racer can use it. |
| LAN Adapter | HIT-0300 | Fujitsu MB86967 10 Mbit | Japan only. Official support is Dream Passport 2 for LAN. No retail games. dcload-ip 2.x can still talk to it. |

MAC addresses use Sega OUI `00:D0:F1`. Sources:
[dreamcast.wiki Broadband adapter](https://www.dreamcast.wiki/Broadband_adapter),
[dreamcast.wiki LAN adapter](https://www.dreamcast.wiki/LAN_adapter),
[Sega Retro](https://segaretro.org/Dreamcast_Broadband_Adapter).

The adapter replaces the modem. Use a router or the RetroNAS LAN. PSO and
Dream Passport speak DHCP or static IP only. Quake III Arena and PlanetWeb
3.0 also speak PPPoE
([archived Dreamcast Online guide](https://web.archive.org/web/20200619174221/http:/dreamcast.onlineconsoles.com/phpBB2/guides_getonline.php)).

## Install

*Install* > *dreamcast-bba*, or:

```
ansible-playbook /opt/retronas/ansible/install_dreamcast_bba.yml
```

The playbook installs `dnsmasq`, `dnsutils`, and `python3`, then writes:

| Path | Role |
| --- | --- |
| `/etc/retronas/dreamcast-bba.conf` | Helper settings (kept on reinstall) |
| `/opt/retronas/bin/retronas-dreamcast-bba` | Non-interactive CLI |
| `/etc/dnsmasq.d/retronas-dreamcast-bba.conf` | Drop-in when system dnsmasq exists |
| `/etc/dnsmasq.d/retro/retronas-dreamcast-bba.conf` | Drop-in when dnsmasq-retro exists |
| `/etc/unbound/unbound.conf.d/retronas-dreamcast-bba.conf` | Drop-in when unbound exists |
| `/etc/retronas/retronas-dreamcast-bba-dnsmasq.conf` | Dedicated DNS, used only if UDP 53 is free |
| `retronas-dreamcast-dns.service` | Dedicated DNS unit |
| `retronas-dreamcast-bba-http.service` | Optional HTTP index of the share (TCP 8127) |
| `{{ retronas_path }}/dreamcast/bba/` | dcload, homebrew, browsers, docs |

Drop-ins never set `port=`, `listen-address=`, or `dhcp-range=`. Existing
dnsmasq / dnsmasq-retro keep UDP 53 and DHCP. The dedicated unit starts only
when the helper reports `DEDICATED_DNS=1`.

firewalld: DNS is enabled in the **retronas-retro** zone only. The optional
HTTP index port is also retro-only.

## Revival servers (researched 2026-12-29)

Addresses change. Re-check the cited pages before a tournament. Defaults:

| Role | Address | Source |
| --- | --- | --- |
| DreamPi / Kazade public DNS | `46.101.91.123` | [Dreamcast Live connection guide](https://dreamcastlive.net/connection-guide/) (every BBA title: set DNS to this address). Also the DreamPi default in [Kazade/dreampi](https://github.com/Kazade/dreampi) and RetroNAS `dreampi.conf`. Wikipedia [Propeller Arena](https://en.wikipedia.org/wiki/Propeller_Arena) (March 2026 revival) tells BBA users to set DNS `46.101.91.123` for DCNet. |
| Sylverant PSO DNS / server | `138.197.20.130` (`sylverant.net` resolved to the same address via Cloudflare DNS-over-HTTPS on 2026-12-29) | [Connecting to Sylverant](https://sylverant.net/connecting-to-sylverant/) (page dated 2026-12-27): BBA DNS1 `138.197.20.130`. Sylverant DNS answers PSO names only. |
| DCNet / Flycast | `178.156.255.64` (`dns.flyca.st` → `dcnet-use.flyca.st`) | Cloudflare DoH 2026-12-29. [Dreamcast Live Outtrigger](https://dreamcastlive.net/outtrigger/) lists flyinghead `178.156.255.64`. Flycast default DNS hostname is `dns.flyca.st` ([flycast option.cpp](https://github.com/flyinghead/flycast/blob/master/core/cfg/option.cpp)). |
| Toy Racer | `209.50.50.129` TCP **2048** | [Dreamcast Live connection guide](https://dreamcastlive.net/connection-guide/) and [Toy Racer](https://dreamcastlive.net/toy-racer/). Master also listed as Shuouma `146.185.135.179`. |
| Dreamcast-Talk Quake III | `dc.dreamcast-talk.com` → `100.10.51.236` on 2026-12-29 | Cloudflare DoH. Dreamcast-Talk historically said to ping that name because the IP moves. DreamPi DNS remains the universal BBA choice. |
| Dreamcast Live site | `dreamcastlive.net` → `209.50.50.129` | Cloudflare DoH 2026-12-29. |

Public DNS on 2026-12-29 returned NXDOMAIN for `gsproduc.ath.cx`,
`pso.dream-key.com`, and `game01.st-pso.games.sega.net`. Those names must be
overridden.

This VM could not complete UDP/53 queries to `46.101.91.123` (timeouts). TCP
connects to ports 53 / 80 / 2048 on the addresses above succeeded. The helper
`test-servers` uses TCP probes for that reason.

### Local overrides

The drop-in maps these PSO names to `retronas_dreamcast_bba_pso_ip`
(default Sylverant):

* `gsproduc.ath.cx`, `pso-dc.ath.cx`
* `pso.dream-key.com`, `master.pso.dream-key.com`
* `game01`–`game04.st-pso.games.sega.net`
* `pso01.dricas.ne.jp`, `pso02.dricas.ne.jp`

It also pins `dns.flyca.st` / `dcnet-use.flyca.st` to the DCNet address and
forwards `sega.net`, `ath.cx`, `dream-key.com`, `dricas.ne.jp`,
`dream-arena.com`, and `isao.net` to the DreamPi DNS.

To play PSO on Dreamcast-Talk instead of Sylverant, set
`retronas_dreamcast_bba_pso_ip` and re-run Install.

## Dreamcast network settings

Configure with PlanetWeb 3.0, XDP, Quake III, POD SpeedZone, Unreal
Tournament, or the Outtrigger / Propeller Arena BBA menu. Settings live in
console flash and are shared by later games.

**DHCP:** IP, mask, gateway, DNS = `0.0.0.0`. POD SpeedZone reports
*Invalid Configuration* with DHCP; use Static IP
([Dreamcast Live troubleshooting](https://dreamcastlive.net/troubleshooting/)).

**Static IP (recommended with a reservation):**

| Field | Value |
| --- | --- |
| IP | Address outside the DHCP pool. DreamPi docs reserve `x.x.x.98` for the Dreamcast. |
| Mask | LAN mask, usually `255.255.255.0` |
| Gateway | Router, or RetroNAS on a standalone retro LAN |
| DNS1 | RetroNAS retro DNS (default `10.99.1.1`) **or** `46.101.91.123` |
| DNS2 | `8.8.8.8` or `1.1.1.1` |

Do **not** leave BBA DNS at `0.0.0.0`. That setting is for DreamPi dial-up
([Dreamcast Live DreamPi tutorial](https://dreamcastlive.net/dreampi-tutorial/)).

### Optional DHCP reservation

```
/opt/retronas/bin/retronas-dreamcast-bba dhcp-reserve 00:D0:F1:12:34:56 10.99.1.98
```

When dnsmasq-retro is installed the helper writes
`/etc/dnsmasq.d/retro/retronas-dreamcast-bba-dhcp.conf`:

```
dhcp-host=00:D0:F1:12:34:56,10.99.1.98,dreamcast-bba
```

Otherwise copy the same line into the LAN DHCP server.

## BBA titles and niche setups

Dreamcast Live's [games list](https://dreamcastlive.net/games/) marks BBA
support for Aero Dancing i / iSD, Bomberman Online, ClassiCube, Culdcept II
(listed, but the connection guide says BBA is **not** supported because the
game uses the DreamPi VPN), Driving Strikers, Guru Guru Onsen 2 / 3, Guru
Guru BB, Outtrigger, PSO v1/v2, POD SpeedZone, Propeller Arena, Quake III
Arena, QuakeWorld, Sakura Taisen Online (Paris / Teito), Toy Racer, Unreal
Tournament, and Monkey Ball leaderboards.

Notes:

* **PSO US/JP v2** still need the Sylverant PSO Patcher or CodeBreaker for
  the Hunter's License check. EU v2 and US/EU v1 can use the DNS trick.
* **Toy Racer BBA** asks for an IP and port: `209.50.50.129` / `2048`.
* **Quake III** US: set DNS in the game. If the master list is empty, use
  More and type a server IP.
* **Aero Dancing i / iSD** BBA support was labelled experimental and often
  wants a direct WAN address, not a home router.
* **Japanese browsers and Guru Guru / Sakura** titles are easy to miss;
  they still need the same DNS overrides.
* Modem-only revivals (ChuChu Rocket!, 4×4 Evolution, Starlancer, NBA/NFL
  2K, Ooga Booga, Planet Ring, Worms World Party, Alien Front Online, and
  others) stay on *dreampi* or *dialin-ppp*.

## Browser proxy settings (PlanetWeb / DreamKey / XDP)

Only **PlanetWeb 3.0** supports the BBA in North America. PlanetWeb 1.0,
2.0, and 2.62 do not. European **DreamKey** does not support the BBA.
Japanese **Broadband Passport**, **Dream Passport 3**, **Premier**, and
**XDP** do
([Dreamcast-Talk](https://dreamcast-talk.com/forum/viewtopic.php?t=18234)).

PlanetWeb 3.0: DHCP / Static / PPPoE, then **No Proxy**. Leave the proxy
host and port empty unless you intentionally use RetroNAS *webproxy-hub*
(`<retronas>:8085`).

XDP: Options → Network Info → Information setup → BBA. IP Auto or static.
DNS as above. Proxy empty. Save.

`retronas-dreamcast-bba browser-info` prints the same notes.

## dcload-ip / dc-load-ip netboot

dcload-ip is the KallistiOS ethernet loader. It is usually started from
CD-R, an ODE, or DreamShell, **not** from PXE. After the green screen is
up, `dc-tool-ip` pushes `.elf` / `.bin` files over UDP.

This module stages `{{ retronas_path }}/dreamcast/bba/{dcload,homebrew,browsers,docs}`
and serves that tree:

* HTTP index TCP **8127** (`retronas-dreamcast-bba-http`)
* Existing nginx / lighttpd file shares, if installed
* tftpd-hpa, whose root is already `retronas_path`
* CIFS `dreamcast/bba`

```
# boot dcload-ip on the Dreamcast, note the MAC, then:
dc-tool-ip -t <dreamcast-ip> -x /data/retronas/dreamcast/bba/homebrew/example.elf
```

dcload-ip 2.x listens on UDP **53535**; legacy loaders use **31313**
([KallistiOS dcload-ip](https://github.com/KallistiOS/dcload-ip),
[dreamcast.wiki](https://dreamcast.wiki/Using_dcload-ip_with_Linux)).
DHCP builds use IP `0.0.0.0`. Static builds need a reservation or
`arp -s`. HIT-0300 works with the combined 2.x binary.

`httpd-ack` GD-ROM dumps and DreamShell HTTP boot can read the same share.

## Helper CLI

Non-interactive. `pause` is accepted for the dialog menu.

```
/opt/retronas/bin/retronas-dreamcast-bba status
/opt/retronas/bin/retronas-dreamcast-bba render
/opt/retronas/bin/retronas-dreamcast-bba test-servers
/opt/retronas/bin/retronas-dreamcast-bba client-info
/opt/retronas/bin/retronas-dreamcast-bba dhcp-reserve [MAC] [IP]
/opt/retronas/bin/retronas-dreamcast-bba prepare-netboot
/opt/retronas/bin/retronas-dreamcast-bba browser-info
/opt/retronas/bin/retronas-dreamcast-bba start
/opt/retronas/bin/retronas-dreamcast-bba stop
```

## Optional vars

In `ansible/retronas_vars.yml`:

```
retronas_dreamcast_bba_dns_primary: "46.101.91.123"
retronas_dreamcast_bba_dns_secondary: "8.8.8.8"
retronas_dreamcast_bba_pso_ip: "138.197.20.130"
retronas_dreamcast_bba_dcnet_ip: "178.156.255.64"
retronas_dreamcast_bba_toyracer_ip: "209.50.50.129"
retronas_dreamcast_bba_http_port: 8127
retronas_dreamcast_bba_http_enable: true
```

## Tests

`scripts/test-dreamcast-bba.sh` renders templates, checks drop-ins do not
steal DHCP or port 53, runs the helper CLI offline, and runs
`ansible-playbook --syntax-check`. No Dreamcast is required.
