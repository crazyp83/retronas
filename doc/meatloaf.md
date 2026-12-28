# Meatloaf HTTP Disk Server (Commodore 64 / 128 / VIC-20 / Plus/4)

The *Install* menu entry *meatloaf* (index `130`) starts a lightweight
HTTP/1.0 disk and PRG server (`retronas-meatloaf.service`) so a Commodore
with [Meatloaf](https://meatloaf.cc/) ESP32 firmware can load programs and
disk images from RetroNAS.

Meatloaf plugs into the IEC serial port and pretends to be a disk drive.
Filenames can be HTTP URLs. RetroNAS does **not** include Commodore disk
images, tapes, cartridges, or copyrighted programs. Copy files from media
you own.

## Share path

```
{{ retronas_path }}/commodore/meatloaf
```

Supported names:

| Extension | Use |
| --- | --- |
| `.prg` | Commodore program, loaded directly |
| `.d64` `.d71` `.d81` | 1541 / 1571 / 1581 disk images |
| `.g64` | 1541 GCR bitstream image |
| `.t64` `.tap` | Tape archive / datasette pulse image |
| `.crt` | Cartridge image |
| `.zip` | Archive of the files above |

## HTTP/1.0 server

Default listen address is `0.0.0.0` TCP **8120**
(`retronas_meatloaf_port`). The server speaks HTTP/1.0 with
`Content-Length` and `Connection: close` so the ESP32 client does not need
chunked encoding.

Directory requests:

- User-Agent containing `MEATLOAF`: BASIC v2 listing PRG (`LOAD"...",8` then `LIST`)
- `Accept: application/json` or `?format=json`: JSON listing
- `?format=text`: plain-text listing
- otherwise: a simple HTML index

Direct downloads of `.prg` and disk images are `application/octet-stream`.
Range requests are supported.

To list files **inside** a disk image:

```
http://<retronas-ip>:8120/DISK.D64/$
http://<retronas-ip>:8120/DISK.D64/?format=json
```

If VICE `c1541` is installed, listings use it. Otherwise a Python parser
reads D64/D71/D81 directory sectors. Nested paths such as
`/DISK.D64/START.PRG` extract that file from the image.

Health check: `GET /health` returns `RetroNAS Meatloaf HTTP`.

## Meatloaf firmware

Flash Meatloaf onto a supported ESP32 board (current builds prefer
ESP32-S3). Join the same LAN as RetroNAS. The Commodore still uses IEC
device numbers; Meatloaf is commonly device 8.

Project: https://github.com/idolpx/meatloaf

## C64 / C128 / VIC-20 / Plus/4 LOAD commands

Directory of the RetroNAS share:

```
LOAD"HTTP://<retronas-ip>:8120/",8
LIST
```

Load a PRG:

```
LOAD"HTTP://<retronas-ip>:8120/GAME.PRG",8
RUN
```

Load the first program on a disk image:

```
LOAD"HTTP://<retronas-ip>:8120/DISK.D64/*",8
```

Load a named program from a D64:

```
LOAD"HTTP://<retronas-ip>:8120/DISK.D64/START.PRG",8
```

C128 uses the same `LOAD` syntax in C64 mode and in C128 BASIC.
VIC-20 uses the same line; the program must fit in available RAM.
Plus/4 BASIC 3.5 uses the same `LOAD"...",8` form.

`/opt/retronas/bin/retronas-meatloaf client-info` prints these commands
with the current RetroNAS IP and port filled in.

## Helper

```
/opt/retronas/bin/retronas-meatloaf status
/opt/retronas/bin/retronas-meatloaf list
/opt/retronas/bin/retronas-meatloaf inspect DISK.D64
/opt/retronas/bin/retronas-meatloaf client-info
```

The same helper is installed as `/opt/retronas/scripts/meatloaf.sh` for
the RetroNAS menu.

- `status` reports the share path, listen port, systemd state, `/health`,
  `c1541` availability, and file counts.
- `list` walks the share (or a subdirectory).
- `inspect` lists files inside a `.d64`, `.d71`, `.d81`, `.t64`, or `.zip`.
- `client-info` prints the C64 `LOAD"HTTP://<ip>:8120/...",8` commands.

## Firewall

When RetroNAS firewalld zones are active, TCP 8120 is opened on the
`retronas-retro` and `retronas-modern` zones, including multi-NIC / VLAN
layouts.

## Settings

In `ansible/retronas_vars.yml`:

```
retronas_meatloaf_host: "0.0.0.0"
retronas_meatloaf_port: 8120
retronas_meatloaf_path: ""
retronas_meatloaf_enable: true
```

An empty `retronas_meatloaf_path` means
`{{ retronas_path }}/commodore/meatloaf`. Helper settings also live in
`/etc/retronas/meatloaf.conf`. Re-run *Install > meatloaf* after changing
the Ansible variables.

Set `retronas_meatloaf_enable: false` to install the files and leave the
service stopped.

Tests: `scripts/test-meatloaf.sh`.
