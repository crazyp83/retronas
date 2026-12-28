# TashTalk & TashRouter LocalTalk Bridge

RetroNAS can bridge **serial LocalTalk** to **EtherTalk** and
**LocalTalk-over-UDP (LToUDP)** with
[TashRouter](https://github.com/lampmerchant/tashrouter) and a
[TashTalk](https://github.com/lampmerchant/tashtalk) adapter. LocalTalk Macs,
LaserWriters, and Apple II machines then reach the same Chooser zone as
Netatalk AFP, papd printers, TimeLord, and MacIP.

Install from *Install* > *tashtalk-router* (index `130` on this branch) or:

```
ansible-playbook ansible/install_tashtalk_router.yml
```

The installer clones TashRouter into `/opt/retronas/tashtalk-router`
(`retronas_tashtalk_install_path`), writes `/etc/retronas/tashrouter.yaml`,
installs `/opt/retronas/bin/retronas-tashtalk`, and enables
`retronas-tashrouter.service`.

A RetroNAS VM with **no TashTalk serial device** still installs configs and
the systemd unit. The playbook warns and does not fail. The launcher skips
the TashTalk port until a HAT or USB adapter appears. LToUDP can still run.

## Hardware

TashTalk is a LocalTalk PHY on a PIC microcontroller. The host UART must run
at **1 Mbps** with hardware flow control (RTS/CTS).

| Adapter | Typical Linux device | Notes |
| --- | --- | --- |
| TashTalk / TashTalk 2 HAT | `/dev/serial0` or `/dev/ttyAMA0` | Raspberry Pi GPIO UART. Enable the serial hardware, disable the serial console. |
| TashTalk USB (CP210x) | `/dev/ttyUSB0` | Silicon Labs VID `10c4` PID `ea60`. RetroNAS installs a udev rule. |
| Other USB serial | `/dev/ttyUSB*` / `/dev/ttyACM*` | Must support 1 Mbps and RTS/CTS. |

Cable LocalTalk with PhoneNet or Apple LocalTalk dongles. On Macs with two
serial ports, use the **printer** port, not the modem port. In the AppleTalk
control panel pick the serial / LocalTalk port.

`retronas-tashtalk list-serial` shows attached candidates.
`retronas_tashtalk_serial` pins a device; empty means auto
(`/dev/ttyUSB0`, then `/dev/serial0`, `/dev/ttyAMA0`, `/dev/ttyACM0`).

## What TashRouter bridges

TashRouter is a standards-compliant AppleTalk router. RetroNAS drives it from
`tashrouter.yaml` (upstream itself is started from a Python snippet):

* **TashTalk** — physical LocalTalk on the serial adapter. Seed network is
  `retronas_tashtalk_net_start` (default `10`).
* **LToUDP** — LocalTalk frames in UDP multicast `239.192.76.84` port
  **1954**. Used by Mini vMac, AirTalk, and other LToUDP nodes. Seed network
  default `11`.
* **EtherTalk** — Phase 2 AppleTalk on Ethernet through a macvtap
  (`macvtap0` on `eth0` by default). Seed range default `12-14`.

Default Chooser zone is `RetroNAS` (`retronas_appletalk_zone`). Override with
`retronas_tashtalk_zone`.

```
retronas_tashtalk_zone: ""            # empty = retronas_appletalk_zone
retronas_tashtalk_interface: "eth0"
retronas_tashtalk_serial: ""          # empty = auto
retronas_tashtalk_net_start: 10
retronas_tashtalk_net_end: 14
retronas_tashtalk_ltoudp_port: 1954
retronas_tashtalk_enable_tashtalk: true
retronas_tashtalk_enable_ltoudp: true
retronas_tashtalk_enable_ethertalk: true
```

Re-run the installer after changing those values.

Keep this range **off** the Netatalk `atalkd` range (default `1-1`, or the
UniFi VLAN ranges in `retronas_appletalk_vlans`). Two routers must not seed
the same AppleTalk network numbers.

## Pairing with Netatalk, papd, TimeLord, MacIP

1. Install **netatalk4** so AFP and `atalkd` exist.
2. Install **tashtalk-router** so LocalTalk joins the EtherTalk LAN.
3. Optional: **appletalk-print** so CUPS queues appear as Chooser
   LaserWriter names.
4. Optional: **timelord-macip** for clock sync and MacIP TCP/IP.
5. Optional: **apple2-netboot** for Apple II / IIGS.

On the Mac: AppleTalk On, Chooser, pick zone `RetroNAS` (or your custom
zone), then the AFP server or LaserWriter.

EtherTalk is layer 2. Classic Macs on different UniFi VLANs still need a
trunk into RetroNAS (see the Netatalk UniFi notes in the README). LToUDP is
UDP 1954 and is opened as firewalld service `retronas-tashtalk` on the
`retro` and `modern` zones, including multi-NIC / VLAN layouts.

Do not run jrouter and TashRouter as competing EtherTalk seeds on the same
host without a plan. Prefer TashRouter for LocalTalk bridging and Netatalk
`atalkd` (or TashRouter EtherTalk) as the LAN seed, with distinct net
ranges.

## Helper

```
/opt/retronas/bin/retronas-tashtalk status
/opt/retronas/bin/retronas-tashtalk list-serial
/opt/retronas/bin/retronas-tashtalk check-config
/opt/retronas/bin/retronas-tashtalk start
/opt/retronas/bin/retronas-tashtalk stop
/opt/retronas/bin/retronas-tashtalk client-info
```

The TashTalk menu wraps the same helper. `client-info` covers LocalTalk
Macs, LaserWriters, Apple II, and Mini vMac LToUDP.

## VM and missing hardware

* No `/dev/ttyUSB0` or `/dev/serial0`: installer succeeds, TashTalk port
  skipped.
* No parent NIC or macvtap: EtherTalk skipped, LToUDP can still run.
* Clone failure (no git network): configs and the unit are still written;
  re-run when the clone can succeed.

Tests (no root, no TashTalk hardware):
`scripts/maint/tests/test-tashtalk-router.sh` and
`tests/test-tashtalk-router.sh`.
