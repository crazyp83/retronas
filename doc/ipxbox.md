# IPXBox (DOS IPX/SPX LAN tunnel)

The *Install* menu entry *ipxbox* (index 124) builds
[ipxbox](https://github.com/fragglet/ipxbox) from a pinned source commit and
runs it as `retronas-ipxbox.service`. ipxbox is a Go DOSBox-compatible IPX
server. DOSBox clients join over UDP. Real MS-DOS and Windows 9x machines can
join the same IPX network when TAP or libpcap bridging is enabled.

Typical games: Doom, Doom II, Duke Nukem 3D, Quake, Command & Conquer,
Warcraft II, StarCraft, and other IPX/SPX titles.

## Install

*Install* -> *ipxbox* -> *Install*.

The installer:

- installs Go (`golang-go`), `libpcap-dev`, and a C compiler
- if apt Go is older than 1.21 (Debian 12 ships 1.19), installs a pinned
  official Go 1.22.10 toolchain for amd64 or arm64
- builds [fragglet/ipxbox](https://github.com/fragglet/ipxbox) at commit
  `217f386de1e451ad5a5cce608e142686e3fd81df` (the project has no release tags)
- creates the unprivileged `ipxbox` user
- writes `/etc/retronas/ipxbox.conf`
- starts `retronas-ipxbox.service` on UDP **10000**
- opens UDP 10000 in the retro and modern firewalld zones

Default mode is UDP-only. That needs no extra Linux capabilities.

## Helper

```
/opt/retronas/bin/ipxbox-ctl status
/opt/retronas/bin/ipxbox-ctl configure port 10000
/opt/retronas/bin/ipxbox-ctl configure tap ipxbox0
/opt/retronas/bin/ipxbox-ctl configure pcap eth0
/opt/retronas/bin/ipxbox-ctl configure dump on
/opt/retronas/bin/ipxbox-ctl start|stop|restart|logs
```

`retronas-ipxbox` is the same helper. `status` prints the service state,
listening UDP port, server IP, and ready-to-paste client lines.

## Upstream flags (verified)

This module was checked against ipxbox `-h` at the pinned commit. The real
flags are:

| Flag | Role |
| --- | --- |
| `--port` | UDP listen port (upstream default 10000) |
| `--bridge=tap` or `--bridge=tap:NAME` | create a TAP device |
| `--bridge=pcap:IFACE` | libpcap bridge to a real Ethernet NIC |
| `--dump_packets=FILE` | write a `.pcap` capture |
| `--ethernet_framing` | `auto`, `802.2`, `802.3raw`, `snap`, `eth-ii` |
| `--enable_ipxpkt` | IPXPKT.COM TCP/IP-over-IPX (off by default) |

There is **no** `--tap`, `--pcap`, `--enable-qix`, or `--qix` flag. TAP and
pcap are values of `--bridge`. QIPX is a DOS client IPX stack, not an ipxbox
server option.

## DOSBox clients

On every DOSBox client:

```
Z:\>config -set ipx true
Z:\>ipxnet connect 192.168.1.10 10000
```

Replace the address with this RetroNAS machine. Then start the game and pick
IPX / network multiplayer.

## Real DOS and Windows 9x

UDP tunneling alone talks to DOSBox. A real Ethernet client needs bridging:

```
ipxbox-ctl configure pcap eth0
ipxbox-ctl restart
```

Use the LAN NIC that the DOS PC sits on. Match IPX frame type on every
machine (`ETHERNET_FRAMING` in `ipxbox.conf`; ipxbox default is 802.2).

On DOS:

1. Load a Packet Driver class 1, for example `rtspkt.com 0x60`
2. Load an IPX stack (Novell `LSL` / NIC driver / `IPXODI`, or another
   Ethernet IPX stack such as QIPX)
3. Start the game

Windows 9x: bind IPX/SPX-compatible Protocol to the Ethernet card and set
Frame Type to match.

TAP mode (`configure tap ipxbox0`) creates a TAP device. Bring-up is handled
by the helper. Bridging needs `CAP_NET_ADMIN` and `CAP_NET_RAW`; the helper
writes a systemd drop-in only when TAP or pcap is enabled.

## Security

DOSBox IPX has no encryption and no client login. Use a trusted LAN or VPN.
Leave `ENABLE_IPXPKT=0` unless you intend to give DOSBox clients a path onto
the host network. Packet dumps go under `/var/log/ipxbox/`.

## Config

`/etc/retronas/ipxbox.conf`:

- `PORT` default 10000. Ports below 1024 need `CAP_NET_BIND_SERVICE`.
- `BRIDGE` empty, `tap`, `tap:NAME`, or `pcap:IFACE`
- `DUMP_PACKETS` empty or `/var/log/ipxbox/NAME.pcap`
- `ETHERNET_FRAMING`, `ENABLE_IPXPKT`, `LOGGING`

Optional overrides in `retronas_vars.yml`: `retronas_ipxbox_port`,
`retronas_ipxbox_bridge`, `retronas_ipxbox_ethernet_framing`,
`retronas_ipxbox_dump_packets`, `retronas_ipxbox_enable_ipxpkt`,
`retronas_ipxbox_logging`.

Tests: `scripts/test-ipxbox.sh`.
