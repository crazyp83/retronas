# DriveWire for Tandy CoCo 1/2/3 and Dragon 32/64

The *Install* menu entry *drivewire* (index `130`) runs a DriveWire 3/4
server so a Color Computer or Dragon can use RetroNAS as its disks,
printer, and virtual serial ports.

DriveWire carries 256-byte sectors over the CoCo serial port or over the
emulator **Becker port**. HDB-DOS and NitrOS-9 on the CoCo see ordinary
drives. The same TCP port works for XRoar, VCC, MAME, CoCoSDC, and FujiNet.

RetroNAS does **not** include disk images, cassette images, HDB-DOS, or
CoCo ROMs. Copy files from media you own.

## Why a Python 3 server

The installer creates a Python venv and clones
[pyDriveWire](https://github.com/n6il/pyDriveWire) v0.6
(`9c85a9fe43234c7ee3f57efaa49e05902884ae36`). pyDriveWire is the widely
used Python DriveWire 4 server, but v0.6 still requires Python 2. Debian
12/13 no longer ship Python 2, so `retronas-drivewire.service` runs a
Python 3 DriveWire server from that venv. It uses the same ports, serial
devices, checksum, and disk images as pyDriveWire.

[drivewire-rs](https://github.com/justindthomas/drivewire-rs) is an
optional Rust backend. Set `retronas_drivewire_build_rs: true` when cargo
is installed. The default backend is `python`.

## Image folder

```
{{ retronas_path }}/coco/drivewire/
{{ retronas_path }}/coco/drivewire/dsk
{{ retronas_path }}/coco/drivewire/os9
{{ retronas_path }}/coco/drivewire/cas
{{ retronas_path }}/coco/drivewire/rom
```

| Extension | Use |
| --- | --- |
| `.dsk` | Disk BASIC / HDB-DOS floppy image (256-byte sectors) |
| `.os9` | NitrOS-9 / OS-9 disk image |
| `.cas` | Cassette image (listed; not mounted as a drive) |
| `.rom` | Cartridge or HDB-DOS ROM (listed) |

`.vdk` and `.jvc` images can also be mounted.

## Ports

| Port | Role |
| --- | --- |
| TCP `65504` | DriveWire / BECKER. Default for pyDriveWire, XRoar, VCC, FujiNet |
| TCP `6809` | Optional Web UI and telnet console |
| serial | `/dev/ttyUSB*` or `/dev/ttyACM*` at 38400–921600 baud, 8-N-1 |

Set `retronas_drivewire_ui_enable: false` to leave TCP 6809 closed.

When firewalld zones are active, TCP 65504 and (when enabled) TCP 6809
are opened in the retro and modern zones, including multi-NIC / VLAN
layouts.

## Real CoCo serial cable

A real CoCo 1/2/3 or Dragon uses the 4-pin DIN serial jack and a USB
serial adapter on RetroNAS.

Typical bitbanger wiring (CoCo DIN to USB-TTL):

| CoCo DIN pin | Signal | USB-serial |
| --- | --- | --- |
| 4 | TX (bitbanger) | adapter RX |
| 2 | RX | adapter TX |
| 3 | GND | GND |

A true RS-232 DB-9 adapter needs a level shifter such as a MAX232. Prefer
FTDI or CP2102 adapters.

On the CoCo, boot an HDB-DOS ROM that matches the cable:

- Bitbanger serial: `hdbdw3cc3.rom` (CoCo 3) or the matching CoCo 1/2 /
  Dragon ROM
- Becker / emulator: `hdbdw3bc3.rom` — not for a real bitbanger cable

Baud is commonly 57600 on a CoCo 2 and 115200 or 230400 on a CoCo 3.
Set `retronas_drivewire_serial_baud` to match. `serial_enable: auto`
opens the first `/dev/ttyUSB*` or `/dev/ttyACM*` if one is present. The
service still starts when no adapter is plugged in; TCP remains available.

The RetroNAS user is added to `dialout` so the service can open the
serial device.

## CoCoSDC and FujiNet (TCP)

CoCoSDC recent firmware can speak DriveWire over its high-speed UART or
over a network helper. FujiNet for CoCo uses DriveWire and the Becker
port.

Point the device at the RetroNAS address and TCP **65504**:

```
DriveWire host: <retronas-ip>
DriveWire port: 65504
```

Keep the CoCo, CoCoSDC or FujiNet, and RetroNAS on the retro LAN (or the
same trusted network). TCP 65504 has no authentication.

## XRoar

XRoar talks to DriveWire through the Becker port. Defaults already match
RetroNAS (`127.0.0.1` / `65504`). For a remote RetroNAS host:

```
xroar -machine coco3 -cart becker \
  -becker-ip 192.168.1.50 -becker-port 65504 \
  -cart-rom hdbdw3bc3.rom
```

Use a Becker-enabled HDB-DOS cartridge ROM (`hdbdw3bc3` / `hdbdw3bck`).
Then `DOS` on the CoCo talks to RetroNAS.

## VCC

In VCC 1.4.3b or OVCC:

1. Enable the Becker interface (BitBanger / Becker DLL).
2. Set IP to the RetroNAS address.
3. Set port **65504**.
4. Load a Becker HDB-DOS ROM such as `hdbdw3bc3.rom`.

MAME CoCo similarly needs the Becker port enabled in Machine Configuration.

## Helper

```
/opt/retronas/bin/retronas-drivewire status
/opt/retronas/bin/retronas-drivewire list
/opt/retronas/bin/retronas-drivewire mount 0 nos9.dsk
/opt/retronas/bin/retronas-drivewire unmount 0
/opt/retronas/bin/retronas-drivewire config
/opt/retronas/bin/retronas-drivewire client-info
```

The same helper is installed as `/opt/retronas/scripts/drivewire.sh` for
the RetroNAS menu.

- `status` shows the service, ports, serial device, backend, and mounts.
- `list` lists `.dsk`, `.os9`, `.cas`, and `.rom` files.
- `mount` / `unmount` change drives on the running server.
- `config` prints `/etc/retronas/drivewire.conf`.
- `client-info` prints XRoar, VCC, FujiNet, and serial notes.

Web UI: `http://<retronas-ip>:6809/`  
Telnet console: `telnet <retronas-ip> 6809`

## Settings

In `ansible/retronas_vars.yml`:

```
retronas_drivewire_path: ""
retronas_drivewire_tcp_enable: true
retronas_drivewire_tcp_host: "0.0.0.0"
retronas_drivewire_tcp_port: 65504
retronas_drivewire_serial_enable: "auto"
retronas_drivewire_serial_port: "auto"
retronas_drivewire_serial_baud: 115200
retronas_drivewire_ui_enable: true
retronas_drivewire_ui_host: "0.0.0.0"
retronas_drivewire_ui_port: 6809
retronas_drivewire_backend: "python"
retronas_drivewire_build_rs: false
```

Empty `retronas_drivewire_path` means `<retronas_path>/coco/drivewire`.
Live settings also live in `/etc/retronas/drivewire.conf`. Re-run
*Install > drivewire* after changing the Ansible vars.

Tests: `scripts/test-drivewire.sh`.
