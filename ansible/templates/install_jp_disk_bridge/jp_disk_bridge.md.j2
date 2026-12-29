# Japanese retro disk bridge (PC-98, X68000, FM Towns)

The *Install* menu entry *jp-disk-bridge* stores and converts disk images
for NEC PC-98, Sharp X68000, and Fujitsu FM Towns. It reuses RetroNAS
dosfstools / mtools FAT helpers, the DOS FAT loop-mount pattern, and the
Floppy Disk Manager FlashFloppy / Gotek export layout.

RetroNAS does **not** include copyrighted OS, BIOS, or game images. Copy
media you own into the platform folders.

## Install

From the RetroNAS menu: **Install > jp-disk-bridge**.

Or:

```
ansible-playbook /opt/retronas/ansible/install_jp_disk_bridge.yml
```

## Folders

| Path | Role |
| --- | --- |
| `{{ retronas_path }}/pc98/floppy` | PC-98 `.hdm` `.fdi` `.d88` `.nfd` and niche `.hd5` `.hd4` `.dd6` `.dd9` `.hdb` `.ddb` |
| `{{ retronas_path }}/pc98/hdd` | PC-98 `.hdi` `.nhd` hard disk images |
| `{{ retronas_path }}/x68000/floppy` | X68000 `.xdf` `.dim` `.d88` |
| `{{ retronas_path }}/x68000/hdd` | X68000 `.hdf` (SASI) `.hds` (SCSI) |
| `{{ retronas_path }}/fmtowns/floppy` | FM Towns `.d88` `.bin` `.hdm` |
| `{{ retronas_path }}/fmtowns/cd` | FM Towns `.cue` `.bin` `.iso` `.chd` `.mds` `.mdf` `.ccd` |
| `*/gotek` | FlashFloppy / Gotek export |
| `*/hfe` | HxC `.hfe` export |
| `*/files` | Extracted FAT files with UTF-8 names |
| `{{ retronas_path }}/jp-disk/mount` | Loop-mount points |

Samba shares `[pc98]`, `[x68000]`, and `[fmtowns]` are added when Samba is
installed.

## Helper

```
/opt/retronas/bin/retronas-jp-disk status
/opt/retronas/bin/retronas-jp-disk list [pc98|x68000|fmtowns]
/opt/retronas/bin/retronas-jp-disk inspect FILE [--json]
/opt/retronas/bin/retronas-jp-disk convert FILE --to FORMAT [--out PATH]
/opt/retronas/bin/retronas-jp-disk create pc98|x68000|fmtowns
/opt/retronas/bin/retronas-jp-disk extract FILE DEST
/opt/retronas/bin/retronas-jp-disk mount FILE [MOUNTPOINT]
/opt/retronas/bin/retronas-jp-disk umount [MOUNTPOINT]
/opt/retronas/bin/retronas-jp-disk gotek-export [PLATFORM]
/opt/retronas/bin/retronas-jp-disk hfe-export FILE [--out PATH]
/opt/retronas/bin/retronas-jp-disk charset --from cp932 --to utf-8 TEXT
/opt/retronas/bin/retronas-jp-disk identify FILE [--ai]
/opt/retronas/bin/retronas-jp-disk tools
```

Add `pause` when calling from the RetroNAS menu. The CLI is
non-interactive unless `pause` is present.

Conversion targets: `hdm`, `xdf`, `raw`, `img`, `bin`, `fdi`, `hdi`,
`d88`, `nfd`, `nhd`, `dim`, `iso`, `hfe`.

## Formats

The helper includes Python parsers so conversion works even when optional
tools are missing.

| Format | Machines | Notes |
| --- | --- | --- |
| `.hdm` `.xdf` `.img` `.bin` | PC-98 / X68000 / FM Towns | Raw 1232K 2HD, 1024 x 8 x 77 x 2 |
| `.fdi` `.hdi` | PC-98 Anex86 | 32-byte header, default 4096-byte pad |
| `.d88` `.d68` `.d77` `.d98` | All three, plus PC-88 | Track table + per-sector headers |
| `.nfd` | PC-98 T98-Next | R0 and R1 |
| `.nhd` | PC-98 T98-Next HDD | 512-byte `T98HDDIMAGE.R0` header |
| `.dim` `.dcp` `.dcu` | X68000 / PC-98 | 256-byte header + raw payload |
| `.hdf` `.hds` | X68000 | Human68k HDD, partition / BPB inspect |
| `.cue` `.bin` `.iso` | FM Towns CD | `bchunk` when installed, else MODE1 strip |
| `.hd5` `.hd4` `.dd6` `.dd9` | PC-98 | Niche BKDSK raw sizes |
| `.hdb` `.ddb` | PC-98 N88-BASIC | Mixed density, inspect only |

Japanese 2HD geometry is 77 cylinders, 2 heads, 8 sectors of 1024 bytes,
360 rpm (1,261,568 bytes).

## FAT, Human68k, and Shift-JIS

PC-98 and FM Towns floppies are FAT12 with 1024-byte sectors. X68000
Human68k floppies are FAT12 with 18.3 Shift-JIS names (10 extra bytes in
the directory entry). HDD images are typically FAT16.

`inspect` and `extract` decode CP932 / Shift-JIS names to UTF-8.
`extract` writes files under the destination folder.

Loop-mount uses the same idea as the DOS FAT module: strip any container
header, then mount the raw FAT payload with
`codepage=932,iocharset=utf8`. SMB and NFS can then browse the mount
point. Linux `vfat` understands 1024-byte sectors.

## Samba and NFS filenames

Japanese DOS / Human68k names are Shift-JIS. The installer writes
`/etc/samba/retronas_jp_disk_charset.conf`:

```
dos charset = CP932
unix charset = UTF-8
```

By default that snippet is included from `[global]`. Set
`retronas_jp_disk_samba_cp932: false` if Western DOS shares must keep
CP850. NFS stores names as UTF-8 on the RetroNAS filesystem. Convert a
name with:

```
retronas-jp-disk charset --from cp932 --to utf-8 NAME
iconv -f CP932 -t UTF-8
```

## Gotek / FlashFloppy and HxC

`gotek-export` converts stored floppies to raw `.img` files, writes
`FF.CFG` / `IMG.CFG` for 1232K Japanese 2HD, and leaves the result in
each platform `gotek/` folder. Copy that folder to a FAT32 USB stick.

This reuses the Floppy Disk Manager export idea with Japanese geometry
instead of IBM 1.44 MB.

`hfe-export` writes HxC `.hfe` with `hxcfe` or Greaseweazle `gw convert`.
FlashFloppy can also read the raw `.img` files.

## Tools: packaged vs built

Installed from Debian packages:

- `dosfstools` (`mkfs.fat`)
- `mtools` (`mcopy`, `mdir`)
- `libdsk-utils` (`dsktrans`)
- `bchunk`, `genisoimage`
- `lrzsz` (`sx`, `rx` for XMODEM)
- `greaseweazle` on Debian 13 / trixie and later

When the distro has no `greaseweazle` package, the installer tries
`pip3 install greaseweazle`.

`hxcfe` is not in Debian. Set `retronas_jp_disk_build_hxcfe: true` to
clone HxCFloppyEmulator and build the command-line tool into
`/opt/retronas/bin/hxcfe`. The built-in converters still handle the
Japanese container formats without hxcfe.

## Serial and network transfer

Optional helpers, not started as services:

```
retronas-jp-disk serial-send FILE [--device /dev/ttyUSB0]
retronas-jp-disk serial-recv DEST
retronas-jp-disk net-recv DEST [--port 9876] [--once]
retronas-jp-disk net-send HOST FILE
```

Serial uses XMODEM (`lrzsz`) at 9600 8N1 by default. Network uses a
simple `JPDSK1` TCP header on port 9876.

## Optional AI title lookup

Off by default. `identify FILE --ai` calls
`/opt/retronas/bin/retronas-ai-lookup` when that shared helper is
installed. Set `retronas_jp_disk_ai_lookup: true` to make lookup the
default for `identify`.

## Optional ansible variables

```
retronas_jp_disk_pc98_path: "/data/retronas/pc98"
retronas_jp_disk_x68k_path: "/data/retronas/x68000"
retronas_jp_disk_fmtowns_path: "/data/retronas/fmtowns"
retronas_jp_disk_samba_cp932: true
retronas_jp_disk_ai_lookup: false
retronas_jp_disk_build_hxcfe: false
retronas_jp_disk_net_port: 9876
```

## Tests

```
tests/test-jp-disk-bridge.sh
```

The suite is offline. It builds tiny synthetic images (no copyrighted
data), checks conversion round-trips, Shift-JIS names, menu JSON,
playbook YAML, and `ansible-playbook --syntax-check`.
