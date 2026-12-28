# MSX GR8NET & MSXPi

The *Install* menu entry *msx-net* (index `130`) prepares RetroNAS so an MSX
with a GR8NET cartridge, Nextor / MSX-DOS 2, or MSXPi can list and download
disk images and ROMs from the LAN.

RetroNAS does **not** include MSX disk images, ROM files, cassette images,
GR8NET firmware, or the MSXPi server / ROM. Copy files from media you own.

## Folders

```
{{ retronas_path }}/msx/dsk      .dsk disk images
{{ retronas_path }}/msx/rom      .rom cartridge images
{{ retronas_path }}/msx/cas      .cas cassette images
{{ retronas_path }}/msx/gr8net   GR8NET disks/ and roms/ staging
{{ retronas_path }}/msx/msxpi    MSXPi home (msxpi.ini, disks/, software/)
```

Keep names short. GR8NET browse works best with 8.3 names or names of 23
characters or fewer, and file names must not contain double quotes.

## HTTP/1.0 disk and ROM server

`retronas-msx-net.service` serves the `msx` tree on TCP **8122** by default
(`retronas_msx_net_http_port`). The server speaks HTTP/1.0 with
`Content-Length` and `Connection: close` so GR8NET `HTTP:` / `HTTR:` devices
and `NETBLOAD` / `DSKSETIMG` can fetch files.

Directory indexes:

- HTML 3.2 (`<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 3.2 Final//EN">`)
- plain text at `index.txt` or `?format=txt`

Direct downloads of `.dsk`, `.rom`, `.cas`, and `.com` use
`application/octet-stream`. `GET /health` returns a one-line status.

```
http://<retronas-ip>:8122/
http://<retronas-ip>:8122/index.txt
http://<retronas-ip>:8122/dsk/GAME.DSK
http://<retronas-ip>:8122/rom/GAME.ROM
```

Set `retronas_msx_net_http_enable: false` to skip the service.

## FTP

The same process can run a read-only FTP server on TCP **2122**
(`retronas_msx_net_ftp_port`) with PASV ports **21220-21229**. Anonymous
login is accepted. GR8NET's BASIC FTP client uses `PASV`, `LIST`, and
`RETR`. STOR and other write commands are refused.

TCP 8122, 2122, and the PASV range are opened in the retro and modern
firewalld zones when those zones exist (multi-NIC layouts included).

## Samba / Nextor

When Samba is already installed, the installer adds share `[msx]` pointing
at the MSX folder (`retronas_msx_net_share`). GR8NET SMB and a PC running
Nextor tools can copy files that way. Guest access stays off.

## GR8NET commands

Replace `<ip>` with the RetroNAS address.

```
CALL NETBROWSE("http://<ip>:8122/")
CALL NETSETHOST("<ip>")
CALL NETSETPORT(8122)
CALL NETSETPATH("/rom")
CALL NETSETNAME("GAME.ROM")
CALL NETBLOAD(,2)
CALL DSKSETIMG("http://<ip>:8122/dsk/GAME.DSK")
CALL DSKLDIMG
OPEN "HTTP:http://<ip>:8122/dsk/GAME.DSK" AS #1
```

`HTGET` / `HGET` on MSX-DOS:

```
HGET http://<ip>:8122/rom/GAME.ROM GAME.ROM
```

FTP from the GR8NET BASIC client: set the host to `<ip>`, port `2122`,
then `USER anonymous`, `PASV`, `LIST`, `RETR dsk/GAME.DSK`.

## MSX-DOS 2 / Nextor

```
HGET http://<ip>:8122/dsk/GAME.DSK GAME.DSK
HGET http://<ip>:8122/rom/GAME.ROM GAME.ROM
```

After the download, `GAME.DSK` can be mounted with the Nextor tools you
already use, or copied onto a Nextor drive.

## MSXPi

MSXPi is a CPLD interface plus a Python `msxpi-server` (GPIO on a
Raspberry Pi, TCP 5000 for openMSX, or a serial link). This module
**stages** the home directory and config; it does not download the
upstream server.

Staging layout:

```
{{ retronas_path }}/msx/msxpi/msxpi.ini
{{ retronas_path }}/msx/msxpi/disks
{{ retronas_path }}/msx/msxpi/software
{{ retronas_path }}/msx/msxpi/serial
```

Helper config `/etc/retronas/msx-net.conf` records the bridge:

| Bridge | Setting | Typical use |
| --- | --- | --- |
| `gpio` | `retronas_msx_net_msxpi_bridge` | Raspberry Pi wired to the MSXPi interface (I/O ports `$56` `$57` `$5A`) |
| `serial` | `retronas_msx_net_msxpi_serial` | USB/UART link, default `/dev/ttyAMA0` |
| `network` | `retronas_msx_net_msxpi_port` | openMSX MSXPi device, default TCP `5000` |

Copy `msxpi-server.py` and its `msxpi_*.py` modules from
[costarc/MSXPi](https://github.com/costarc/MSXPi) into `msx/msxpi/`. Keep
the ROM, server, and MSX `.COM` files on the same MSXPi release (1.7.0
LINK2 is not compatible with older ROMs).

Then set `retronas_msx_net_msxpi_enable: true` and run the installer
again. `retronas-msxpi.service` starts `/opt/retronas/bin/msxpi-server`.

MSX-side commands after the matching `.COM` files are on a disk:

```
p ver
p dir
pcopy msxpiboot.dsk
CALL MSXPIVER
CALL MSXPI("1,C000,dir /home/pi/msxpi")
```

On RetroNAS the staged home is `{{ retronas_path }}/msx/msxpi` unless you
export `MSXPI_HOME`.

## Helper

```
/opt/retronas/bin/retronas-msx status
/opt/retronas/bin/retronas-msx list
/opt/retronas/bin/retronas-msx client-info
```

The same helper is installed as `/opt/retronas/scripts/retronas-msx.sh`
for the RetroNAS menu.

- `status` reports folders, HTTP/FTP ports, Samba share, and whether
  `msxpi-server.py` is staged.
- `list` walks `dsk/`, `rom/`, `cas/`, `msxpi/`, and `gr8net/`.
- `client-info` prints the GR8NET, MSX-DOS, Nextor, and MSXPi commands
  with the current server IP and ports.

## openMSX and WebMSX testing

These checks do not need a real MSX.

1. Install the module and copy a `.dsk` you own to `msx/dsk/GAME.DSK`.
2. From a PC on the same LAN:

```
curl -0 http://<retronas-ip>:8122/health
curl -0 http://<retronas-ip>:8122/
curl -0 http://<retronas-ip>:8122/index.txt
curl -0 -o GAME.DSK http://<retronas-ip>:8122/dsk/GAME.DSK
```

3. **openMSX**: Disk -> Insert disk image, or enable the MSXPi device and
   point `msxpiserver_port` at TCP 5000 after staging `msxpi-server.py`.
   GR8NET is not a stock openMSX device; use the HTTP/FTP URLs above from
   an MSX-DOS image that already has `HGET` or a UNAPI Ethernet stack, or
   load the `.dsk` / `.rom` as a local file after `curl`.
4. **WebMSX**: open the emulator, choose Load disk / Load ROM, and pick
   the file downloaded from `http://<retronas-ip>:8122/dsk/` or
   `.../rom/`. You can also paste the HTTP URL if the WebMSX build you
   use accepts remote images.

## Settings

In `ansible/retronas_vars.yml`:

```
retronas_msx_net_path: "/data/retronas/msx"
retronas_msx_net_http_enable: true
retronas_msx_net_http_host: "0.0.0.0"
retronas_msx_net_http_port: 8122
retronas_msx_net_ftp_enable: true
retronas_msx_net_ftp_port: 2122
retronas_msx_net_ftp_pasv_min: 21220
retronas_msx_net_ftp_pasv_max: 21229
retronas_msx_net_smb_enable: true
retronas_msx_net_share: "msx"
retronas_msx_net_msxpi_enable: false
retronas_msx_net_msxpi_bridge: "network"
retronas_msx_net_msxpi_port: 5000
retronas_msx_net_msxpi_serial: "/dev/ttyAMA0"
```

Helper settings also live in `/etc/retronas/msx-net.conf`.

Tests: `scripts/test-msx-net.sh`.
