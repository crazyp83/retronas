# RetroBridgeBBS (Classic Mac serial / telnet file downloader)

RetroBridgeBBS turns a RetroNAS machine into a single-user pseudo-BBS for
Classic Macintosh computers. Connect a 68k or PowerPC Mac with a serial
null-modem cable, or telnet from a Mac that already has TCP, then download
files you placed on the NAS.

This module is inspired by equant's RetroBridgeBBS project discussed on
68kMLA. RetroNAS does **not** download software from Macintosh Garden or
any other archive, and it does **not** include copyrighted files. Copy
your own disk images and archives into the drop folder.

## What gets installed

* `/opt/retronas/bin/retrobridgebbs-server` — Python serial/TCP server
* `/opt/retronas/bin/retronas-retrobridgebbs` — helper CLI
* `retronas-retrobridgebbs.service` — systemd unit
* Drop folder: `{{ retronas_path }}/apple/mac-bbs/` (default `/data/retronas/apple/mac-bbs`)
* Config: `/etc/retronas/retrobridgebbs.conf`
* Optional telnet: TCP **2323** (configurable)

Packages: `python3`, `python3-serial`, `lrzsz`.

A VM with no serial adapter still installs. The service stays up, logs that
the serial device is missing, and keeps telnet available.

## Drop folder

Served extensions:

| Extension | Typical contents |
| --- | --- |
| `.sit` | StuffIt archive |
| `.hqx` | BinHex 4.0 |
| `.bin` | MacBinary or raw binary |
| `.img` | Disk image |
| `.dsk` | Disk image |
| `.sea` | Self-extracting archive |

Other files are ignored. Paths that try to leave the drop folder are rejected.

## Serial cabling (Classic Mac null-modem)

Classic Macs use a Mini-DIN-8 printer or modem port, not a PC DB-9.

1. Use the **modem** port when both printer and modem ports exist. The
   printer port is often claimed by AppleTalk / LocalTalk.
2. Turn **AppleTalk off** in the Chooser. On many PowerBooks you must
   restart after that change. A busy serial port shows up as
   "Serial device unavailable".
3. Cable path:
   * Mac Mini-DIN-8 → Mini-DIN-8 to USB serial adapter, **or**
   * Mac Mini-DIN-8 → Mini-DIN-8 to DB-9 Mac serial cable → USB-RS232 adapter
     on the RetroNAS machine.
4. The link must be **null-modem**: TX and RX crossed, ground connected.
   Hardware handshake is optional; RetroBridgeBBS uses 8N1 with no handshake.
5. On RetroNAS the default device is `/dev/ttyUSB0`. Prefer a stable name
   such as `/dev/serial/by-id/usb-...` in
   `retronas_retrobridgebbs_serial_device`.
6. Baud: **9600** is safest on older Macs. 19200, 38400, and 57600 also
   work on later machines. Match the same rate in ZTerm or MacTerminal.

USB serial adapters appear as `/dev/ttyUSB*` or `/dev/ttyACM*`. List them
with:

```
/opt/retronas/bin/retronas-retrobridgebbs list-serial
```

## Telnet (optional, VM friendly)

If the Mac already has MacTCP / Open Transport, or you are testing from a
modern machine:

```
telnet <retronas-ip> 2323
```

ZTerm, NCSA Telnet, and BetterTelnet can open a TCP session and still use
XMODEM / YMODEM / ZMODEM. LanDisc also defaults its telnet UI to 2323. If
both modules run, change `retronas_retrobridgebbs_telnet_port` or
`retronas_landisc_telnet_port`.

## ZTerm setup

1. Install ZTerm on the Classic Mac.
2. **Settings → Connection**
   * Serial: modem port, baud matching RetroNAS, 8 data bits, no parity,
     1 stop bit, handshake none.
   * Or TCP/telnet to the RetroNAS IP and port 2323.
3. **Settings → Transfer**
   * Prefer **ZMODEM**. YMODEM and XMODEM also work.
   * Receive folder: somewhere with free disk space.
4. Dial or connect. The RetroBridgeBBS menu appears.
5. Type `L` to list files, `Z` to download, then the file number or name.
6. When the BBS says it is ready, choose **File → Receive ZMODEM**
   (or the ZMODEM receive button).

ZTerm is the most comfortable client for this module.

## MacTerminal setup

MacTerminal is older and simpler.

1. **Settings → Compatibility** or **Connection**: 9600 baud, 8 bits,
   no parity, 1 stop bit, modem port.
2. Connect. You should see the ASCII menu. Press Return if the screen
   stays blank (MacTerminal often sends CR).
3. MacTerminal file transfer is usually **XMODEM**. Type `D`, pick a file,
   then **File → Receive File** / XMODEM.
4. If the transfer stalls, drop to 9600 baud and disable handshake.

## White Knight and Red Ryder

Both are full terminal programs with XMODEM and often YMODEM.

* White Knight: Terminal settings 8N1, then **File → Receive** after the
  BBS starts the send.
* Red Ryder: same line settings. Use XMODEM unless your copy supports
  YMODEM or ZMODEM.

ClarisWorks also has a communications module that can do XMODEM.

## MacBinary and BinHex tips

Classic Mac files have a data fork, a resource fork, and Finder type /
creator codes. A raw serial copy of a `.sit` or application can lose that
metadata if the file was not encoded first.

* **BinHex (`.hqx`)** is 7-bit safe. It survives XMODEM and older BBS
  paths. After download, decode with BinHex 4.0, StuffIt Expander, or
  Compact Pro.
* **MacBinary (`.bin`)** keeps both forks in one file. After download,
  open it with StuffIt Expander or a MacBinary tool. If the Mac shows a
  generic document with no icon, the file is probably still MacBinary.
* **StuffIt (`.sit`)** is the usual archive. RetroBridgeBBS inspects the
  header:
  * `SIT!` — StuffIt 1.5–4 (pre-5.5). Older StuffIt can expand this on
    System 6.
  * StuffIt 5 header — needs StuffIt Expander 5.5 or later, typically
    System 7.1+.
* **`.sea`** is a self-extracting archive (a Classic Mac application).
* **`.img` / `.dsk`** are disk images. Mount them with Disk Copy,
  ShrinkWrap, or similar after download.

Do not BinHex a file twice. If a `.hqx` arrives as a text file, decode it
once on the Mac.

Keep StuffIt Expander, BinHex 4.0, and Disk Copy on the Mac before you
need them. Those utilities themselves often have to arrive as `.hqx` or
`.bin` the first time.

## Menu commands on the Mac

```
L  List files
S  Search
I  File info (StuffIt / MacBinary / BinHex)
D  Download with XMODEM
Y  Download with YMODEM
Z  Download with ZMODEM
H  Help
Q  Quit
```

## Helper CLI

```
/opt/retronas/bin/retronas-retrobridgebbs status
/opt/retronas/bin/retronas-retrobridgebbs list-files
/opt/retronas/bin/retronas-retrobridgebbs list-serial
/opt/retronas/bin/retronas-retrobridgebbs test-menu
/opt/retronas/bin/retronas-retrobridgebbs client-info
```

## Ansible settings

In `ansible/retronas_vars.yml`:

```
retronas_retrobridgebbs_path: "/data/retronas/apple/mac-bbs"
retronas_retrobridgebbs_serial_enabled: true
retronas_retrobridgebbs_serial_device: "/dev/ttyUSB0"
retronas_retrobridgebbs_serial_baud: 9600
retronas_retrobridgebbs_telnet_enabled: true
retronas_retrobridgebbs_telnet_host: "0.0.0.0"
retronas_retrobridgebbs_telnet_port: 2323
retronas_retrobridgebbs_default_protocol: "zmodem"
```

Re-run the installer after changing these values.

## Tests

```
tests/test-retrobridgebbs.sh
tests/test-firewalld-multinic.sh
```

No root, serial adapter, or Classic Mac is required.
