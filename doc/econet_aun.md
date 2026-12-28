# PiEconetBridge / AUN file server

The *Install* menu entry *econet-aun* (index 130) builds
[PiEconetBridge](https://github.com/cr12925/PiEconetBridge) `econet-hpbridge`
from the pinned v2.1.1 tag and runs it as `retronas-econet-aun.service`.
The file server speaks Acorn Universal Networking (AUN) over UDP so BBC Micro,
BBC Master, Archimedes, and RISC OS machines can log on and use a shared
disc tree.

Default listen port is **UDP 32768**, the Acorn AUN port. The file server
station is **1.254**. Files live in `/data/retronas/acorn/econet/`
(or `retronas_path` + `/acorn/econet/`).

The same service works in two ways:

- **LAN AUN only.** BeebEm, B-Em, RPCEmu, and Acorn Ethernet / AUN machines
  talk UDP 32768. No Econet hardware is required. The bridge is started with
  `econet-hpbridge -l`.
- **Optional PiEconetBridge hardware.** If `/dev/econet-gpio` exists, the
  bridge also opens the real Econet wire so BBC Micro and Master machines on
  that cable can reach the same file server.

## Install

*Install* -> *econet-aun* -> *Install*.

The installer:

- installs a C compiler, Git, OpenSSL headers, and libattr headers
- builds [cr12925/PiEconetBridge](https://github.com/cr12925/PiEconetBridge)
  at tag `v2.1.1` (commit `e2c22529902008bfc2b7bfbacf65412a4787a147`)
- installs `econet-hpbridge` under `/opt/retronas/bin/econet-aun/`
- creates the share and disc directories
- writes `/etc/retronas/econet-aun.conf`
- starts `retronas-econet-aun.service` on UDP **32768**
- opens UDP 32768 in the retro and modern firewalld zones

This module builds the userspace bridge only. It does not compile the
Raspberry Pi `econet-gpio` kernel module. Fit the HAT and install that
driver separately if you want a real Econet wire.

## Share layout

PiEconetBridge treats each top-level directory whose name starts with a
digit as an Econet disc. The installer creates:

| Directory | Econet disc | Use |
| --- | --- | --- |
| `0LIBRARY` | 0 | Library and boot files |
| `1STORAGE` | 1 | User storage |
| `2IMAGES` | 2 | `.ssd`, `.dsd`, `.adf`, and `.inf` drops |
| `3RISCOS` | 3 | RISC OS files |

`auto_inf` in the share root tells the file server to keep load and execute
addresses in `.inf` sidecar files. That works on filesystems without
extended attributes. On first start the server creates `Passwords` with
user `SYST` and a blank password.

Copy files into those directories with Samba, SFTP, or the RetroNAS file
tools. `retronas-econet list` shows discs and image files.

## Helper

```
/opt/retronas/bin/retronas-econet status
/opt/retronas/bin/retronas-econet stations
/opt/retronas/bin/retronas-econet add-station 2.10 192.168.1.50
/opt/retronas/bin/retronas-econet list
/opt/retronas/bin/retronas-econet client-info
```

`status` prints the service state, UDP port, station, share, and whether
the bridge is in IP-only or hardware mode. `stations` lists the AUN map.
`add-station` writes a `STATION` line to `/etc/retronas/econet-aun.conf`
and regenerates the bridge config. Unmapped emulators can still join on
the dynamic network (default 2).

## BBC Master and BBC Micro (`*I AM`)

A Master or BBC B with an Econet ROM logs on with:

```
*I AM 254 SYST
```

or, when the machine knows its network number:

```
*I AM 1.254 SYST
```

`SYST` is the system user created on first start. Change the password later
with `*PASS`. Catalogue the current disc with `*CAT`.

Machines on a local Econet wire still use network 0 for other stations on
that same cable. The file server is defined as `1.254` inside
PiEconetBridge; the bridge translates the network number on the wire.

## Acorn AUN, Archimedes, and RISC OS

AUN carries Econet frames in UDP. Acorn machines and Ethernet cards use
port **32768**. Point the client at this RetroNAS host and station 254
(or `1.254`).

On RISC OS:

```
*CONFIGURE FS 254
*I AM SYST
```

If the machine has a stable IP address, add a fixed map:

```
retronas-econet add-station 2.20 192.168.1.20
```

Acorn AUN hosts usually want `NONE` rather than `AUTOACK`:

```
retronas-econet add-station 2.20 192.168.1.20 32768 NONE
```

## BeebEm, B-Em, and RPCEmu

**BeebEm**

1. *Options* -> *Econet*
2. Enable Econet, set a station number such as 10
3. Use AUN and point the file server at this host, UDP 32768
4. Example `Econet.cfg` (station 254 is the file server):

```
0 254 192.168.1.10 32768
0 10 127.0.0.1 32769
```

Replace `192.168.1.10` with the RetroNAS address.

**B-Em**

Enable Econet / AUN and set the file server to `<retronas-ip>:32768`.

**RPCEmu**

*Settings* -> *Network* -> *AUN*. Use this host, UDP 32768, and log on
as for RISC OS.

Unmapped emulators are accepted on dynamic network 2 with `AUTOACK`,
which suits BeebEm and B-Em.

## PiEconetBridge hardware

A real BBC Micro or Master Econet needs:

- a PiEconetBridge HAT (or equivalent) on a supported Raspberry Pi
- the `econet-gpio` kernel module and `/dev/econet-gpio`
- an Econet clock on the cable

Set `HARDWARE=auto` (the default) in `/etc/retronas/econet-aun.conf`.
When the device node exists, the generated bridge config starts with:

```
WIRE NET 1 ON DEVICE /dev/econet-gpio
FILESERVER ON 1.254 PATH /data/retronas/acorn/econet
```

`HARDWARE=off` forces IP-only mode even if the device is present.
`HARDWARE=on` refuses to start if the device is missing.

The service account must be able to open `/dev/econet-gpio`. If the
official PiEconetBridge install created an `econet` group, add the
RetroNAS user to that group.

PiEconetBridge configuration requires network numbers 1-254. Network 0
is not written in the bridge file; the bridge substitutes 0 on the local
wire the same way Acorn bridges do.

## Configuration

`/etc/retronas/econet-aun.conf`:

- `PORT` UDP port, default 32768
- `FS_NET` / `FS_STATION` file server address, default 1.254
- `FS_PATH` share root
- `HARDWARE` `auto`, `on`, or `off`
- `WIRE_DEVICE` default `/dev/econet-gpio`
- `WIRE_NET` local Econet network when hardware is used
- `DYNAMIC_NET` / `DYNAMIC_ACK` for unmapped AUN clients
- `STATION <net>.<stn> <ip> [port] [AUTOACK|NONE]` maps

The helper writes `/etc/retronas/econet-hpbridge.cfg` from that file.
`EXPOSE HOST` is last, as PiEconetBridge requires. Restart
`retronas-econet-aun` after edits.

Optional overrides in `retronas_vars.yml`: `retronas_econet_aun_port`,
`retronas_econet_aun_network`, `retronas_econet_aun_station`,
`retronas_econet_aun_path`, `retronas_econet_aun_hardware`,
`retronas_econet_aun_wire_device`, `retronas_econet_aun_wire_net`,
`retronas_econet_aun_dynamic_net`, `retronas_econet_aun_dynamic_ack`.

Verified `econet-hpbridge` flags on v2.1.1: `-c` config path, `-l`
IP-only, `-s` dump config, `-z` debug. There is no `--port` flag.

UDP 32768 is opened in the retro and modern firewalld zones, including
multi-NIC / VLAN layouts.

Tests: `scripts/test-econet-aun.sh`.
