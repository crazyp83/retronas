# Sega CD Transfer Suite

The *Install* menu entry *segacd-transfer* (index `124`) creates a
dedicated Sega CD / Mega-CD Transfer Suite staging and save-backup
workspace on RetroNAS. It is meant for Mega Drive / Genesis owners who
dump cartridges, Backup RAM, and disc images with the classic Transfer
Suite cable or a modern USB-to-serial dumper, then keep those files on
the NAS.

RetroNAS does **not** download Transfer Suite binaries (`dump.exe`,
`transfer.exe`), Mega-CD BIOS images, or game discs. Copy your own
files into the share.

## What it installs

| Path | Role |
| --- | --- |
| `{{ retronas_path }}/sega/segacd-transfer/` | Workspace (default `/data/retronas/sega/segacd-transfer`) |
| `/opt/retronas/bin/retronas-segacd-transfer` | Helper CLI |
| `/opt/retronas/scripts/retronas-segacd-transfer.sh` | Menu wrapper |
| `/etc/retronas/segacd-transfer.conf` | Path, serial device, baud |
| `/etc/samba/retronas_segacd_transfer.conf` | Samba share snippet |
| `retronas-segacd-serial-bridge.service` | Optional serial capture unit, **disabled** until a serial device is configured |

Helper commands:

```
/opt/retronas/bin/retronas-segacd-transfer status
/opt/retronas/bin/retronas-segacd-transfer list-saves
/opt/retronas/bin/retronas-segacd-transfer backup-bram
/opt/retronas/bin/retronas-segacd-transfer serial-bridge
/opt/retronas/bin/retronas-segacd-transfer stage-iso
/opt/retronas/bin/retronas-segacd-transfer client-info
```

Add `pause` when calling from the RetroNAS menu.

## Hardware: Mega Drive / Genesis link cable

Two cable styles show up in Transfer Suite workflows.

### Original Sega CD Transfer cable (parallel)

The original [Sega CD Transfer](https://www.retrodev.com/transfer.html)
setup connects the Mega Drive / Genesis **player 2** controller port
(DB-9) to a PC **parallel** port (DB-25). A common way to build it is
to start from a straight-through RS-232 cable (not a null-modem cable)
and add a DB-25 adapter.

| Mega Drive DB-9 pin | PC DB-25 pin |
| --- | --- |
| 1 (D0) | 2 (D0) |
| 2 (D1) | 3 (D1) |
| 3 (D2) | 4 (D2) |
| 4 (D3) | 5 (D3) |
| 5 (+5V) | not connected |
| 6 (TL) | 15 (Error) |
| 7 (TH) | 14 (Auto Line Feed) |
| 8 (Ground) | 21 (Ground) |
| 9 (TR) | 13 (Select), optional |

Notes from the original documentation:

- Plug the cable into the **player 2** port.
- `transfer.exe` can send files of 64 KB or less into Mega Drive RAM
  so you can test a program without burning a CD-R.
- `dump.exe` reads Mega Drive, 32X, and Master System cartridges, and
  the Mega-CD BIOS, when the matching loader is running on the console.
- The PC side historically ran on Windows 98 or XP with a real parallel
  port. Map the RetroNAS `segacd-transfer` share on that PC so dumps
  land on the NAS.

This RetroNAS module does not bit-bang a parallel port. It stages the
resulting dumps and disc images, and it can capture serial dumpers.

### USB-to-serial and modern Genesis dumpers

Later community dumpers (Arduino / Pro Micro boards, USB-serial
adapters used with a Genesis Link Cable or player-2 harness) talk
**USB serial** instead of parallel. Typical settings:

- Device: `/dev/ttyUSB0`, `/dev/ttyACM0`, or a stable
  `/dev/serial/by-id/usb-...` name
- Line: **115200 8N1**
- Backup RAM cartridge read/write often uses **XMODEM**
  (`RAM_DUMP.BIN` / `RAM_WRTE.BIN` on a loader CD-R)

Set `SERIAL_DEVICE` in `/etc/retronas/segacd-transfer.conf`, then:

```
/opt/retronas/bin/retronas-segacd-transfer serial-bridge
```

The helper receives either an XMODEM transfer or a raw byte stream
(idle timeout `IDLE_SECONDS`) and writes the dump into `incoming/`.
BRAM-sized dumps are also copied into `saves/`.

### Virtual machines

A VM without a passed-through USB serial adapter has no usable
Transfer Suite port. Linux may still show phantom `/dev/ttyS*` nodes.
The helper **ignores** those unless you set `SERIAL_DEVICE` yourself.
`status` and `client-info` report that no serial device is attached.
`serial-bridge` prints the same message and exits **78**, so the
systemd unit does not restart in a loop.

The serial-bridge unit is installed **disabled**. Enable it only after
a real adapter is present:

```
systemctl enable --now retronas-segacd-serial-bridge
```

## BRAM save management

Sega CD / Mega-CD Backup RAM is a small filesystem of 64-byte blocks.

| Media | Size | Typical file |
| --- | --- | --- |
| Internal Backup RAM | 8 KB (64 Kbit) | `.brm` |
| Official Backup RAM cartridge | 128 KB (1 Mbit) | `.crm` or `.brm` |
| Maximum cart the hardware can address | 512 KB | `.brm` |

A BIOS-formatted volume ends with a 64-byte footer:

- volume name (often `___________`)
- free-block count and file count, each written four times
- `SEGA_CD_ROM`
- `RAM_CARTRIDGE___`

`list-saves` reports dump size, whether that footer is present, and
the save names stored in the directory when the image is formatted.
`backup-bram` copies dumps from `incoming/` (or a file you name) into
`saves/bram`, `saves/ramcart`, or `saves/srm`, and writes a timestamped
copy under `saves/archive/`. `backup-bram --init` writes blank formatted
8 KB and 128 KB images you can restore to hardware or an emulator.

Mega Drive cartridge SRAM extracted from an oversized Transfer Suite
dump belongs in `saves/srm` (`.srm`).

Keep a copy of internal BRAM before you format it on the console.
Internal BRAM is only 8 KB; RPG and simulation saves usually live on
the RAM cartridge.

## RetroNAS share layout

Under `{{ retronas_path }}/sega/segacd-transfer/` (owned by
`retronas:retronas`):

| Folder | Contents |
| --- | --- |
| `saves/bram` | Internal BRAM dumps (`.brm`, 8 KB) |
| `saves/ramcart` | RAM cartridge dumps (`.crm` / `.brm`) |
| `saves/srm` | Mega Drive cartridge SRAM (`.srm`) |
| `saves/archive` | Timestamped backups from `backup-bram` |
| `staging/chd` | CHD disc images you own |
| `staging/cue` | CUE sheets |
| `staging/bin` | BIN tracks referenced by those CUE sheets |
| `staging/iso` | ISO images you own |
| `clients` | Transfer Suite PC tools you already have |
| `incoming` | Dumps received by the serial bridge |
| `outgoing` | Files queued to send back to the console |
| `logs` | Serial-bridge logs |

`README.txt` in the share repeats this layout.

`stage-iso` copies `.chd`, `.iso`, `.cue`, and `.bin` files into the
matching staging folder. A `.cue` file also copies the `.bin` tracks
named in its `FILE` lines.

## Samba share

When Samba is installed, `/etc/samba/retronas_segacd_transfer.conf` is
included from `smb.conf` as `[segacd-transfer]`. Global RetroNAS Samba
already allows SMB1 (`min protocol = CORE`, LANMAN / NTLM) so a
Windows 98 or DOS Transfer Suite PC can map the share. Modern clients
negotiate SMB2/3.

The share is guest-friendly by default
(`retronas_segacd_transfer_guest: true`) and still maps writes to the
RetroNAS user. Set `retronas_segacd_transfer_guest: false` to require
the RetroNAS login. `smbd` is reloaded only when it is present and
running.

Connect from the Transfer Suite PC with
`\\retrosmb\segacd-transfer` or `\\<server-ip>\segacd-transfer`.
Point `dump.exe` output, BRAM files, and staged CUE/BIN sets at that
drive letter.

## Disc images

Stage CHD, CUE+BIN, or ISO images you already own:

```
/opt/retronas/bin/retronas-segacd-transfer stage-iso game.chd
/opt/retronas/bin/retronas-segacd-transfer stage-iso game.cue
```

Those folders are for Transfer Suite / ODE / emulator staging. They
are separate from the main RetroNAS `sega/segacd` ROM library.

## Settings

`/etc/retronas/segacd-transfer.conf` is written once and not
overwritten. Defaults can also be set in `retronas_vars.yml`:

```
retronas_segacd_transfer_path: "/data/retronas/sega/segacd-transfer"
retronas_segacd_transfer_guest: true
retronas_segacd_transfer_serial_device: ""
retronas_segacd_transfer_baud: 115200
```

Re-run the installer after changing the path or guest setting so the
folders and Samba snippet match.

## Checks

```
/opt/retronas/bin/retronas-segacd-transfer status
/opt/retronas/bin/retronas-segacd-transfer list-saves
/opt/retronas/bin/retronas-segacd-transfer client-info
systemctl status retronas-segacd-serial-bridge.service
```

Tests: `tests/test-segacd-transfer.sh`. The suite renders templates,
exercises the helper against a temporary workspace, formats and lists
BRAM images, stages CUE+BIN files, and checks missing-serial handling
without a real cable.
