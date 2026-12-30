# DOS startup menu builder

The *Install* menu entry *dos-startup* (index `172`) builds boot menus
for FreeDOS, your own MS-DOS 6.22, and Windows 98 DOS mode.

The builder writes `CONFIG.SYS` or `FDCONFIG.SYS` and `AUTOEXEC.BAT`
with only the choices that suit the PC. A 286 does not get EMS software
choices. A PC with no mouse does not get mouse choices. Each driver is
loaded once per choice: the mouse is `CTMOUSE.EXE` in `AUTOEXEC.BAT`,
never both a `.SYS` and an `.EXE`.

RetroNAS does **not** include MS-DOS, Windows, or vendor driver
binaries. Optional FreeDOS parts, when you place them in
`dos-startup/drivers`, are listed in `LICENSES.TXT`.

## Hardware details

Enter the PC by hand on the web page or with a JSON profile. A later
hardware scanner can fill the same JSON. This module does not scan
hardware.

| Field | Values |
| --- | --- |
| `name` | 1-32 chars, lowercase letters, digits, `_` or `-` |
| `os` | `freedos`, `msdos622`, `win98dos` |
| `cpu` | `8086`, `286`, `386`, `486`, `pentium`, `later` |
| `memory_kb` | 256-1048576 |
| `sound` | `none`, `sb`, `sb16`, `awe32`, `ess`, `custom` |
| `network` | `none`, `ne2000`, `3c509`, `rtl8139`, `custom` |
| `mouse` | `none`, `serial`, `ps2`, `bus` |
| `cdrom` | true or false |
| `games` | optional list of fussy-game overrides |

Example:

```
{
  "name": "office-486",
  "os": "freedos",
  "cpu": "486",
  "memory_kb": 16384,
  "sound": "sb16",
  "network": "ne2000",
  "mouse": "ps2",
  "cdrom": true
}
```

Profile names, form fields, and uploads are checked. Paths may not
contain `..`. Generated startup files reject `%`, `&`, `|`, and other
command characters.

## Menu choices

When the hardware allows them, the menu can include:

- EMS, XMS, or basic memory, each with mouse and CD-ROM, mouse only, or neither
- Most free memory
- Network
- Sound setup, only when a sound command is configured
- Disk cache
- Safe mode
- One extra choice per saved game profile

MS-DOS 6.22 and Windows 98 DOS mode allow nine items on one menu.
When a PC would need more, EMS, XMS, basic memory, and games are
grouped under submenus. FreeDOS accepts only a single menu digit, so
its menu is one static list of at most 9 choices. The default FreeDOS
set is EMS with mouse and CD-ROM, EMS with mouse only, XMS with mouse
and CD-ROM, XMS with mouse only, basic memory, most free memory,
network, disk cache, and safe mode, leaving out any that do not suit
the PC. The web page, command line, and JSON profile can pick a
different set of at most 9. The page says when choices were left out
to stay within 9.

The default choice is an everyday one with mouse and CD-ROM when the
PC has them. It is never most free memory or safe mode.

UDVD2 needs XMS, so FreeDOS basic-memory choices do not load that
CD-ROM driver.

A sound card sets `BLASTER` in every normal choice, including EMS and
XMS. Safe mode leaves `BLASTER` unset.

HIMEMX, JEMM386, and UDVD2 need a 386 or better, so FreeDOS profiles
for an 8086 or 286 do not load them. MS-DOS `HIMEM.SYS` can run on a
286, so a 286 MS-DOS profile still gets XMS.

XMS-only choices load HIMEM without an EMS manager, so upper memory
blocks are not created. EMS and most-free-memory choices load the EMS
manager (`RAM` or `NOEMS`) and `DOS=HIGH,UMB` on a 386 or later.

Windows 98 DOS mode writes files for `C:\RNDOS` and does not replace
the normal Windows `CONFIG.SYS`. Point the shortcut MS-DOS mode
settings at those files.

## Output

```
{{ retronas_path }}/dos-startup/
  profiles/     saved JSON
  out/<name>/   generated folder
  images/       <name>.img floppy and <name>.dsk disk
  reports/      MEM reports
  drivers/      optional FreeDOS parts you add
```

Existing profiles, folders, and images are left alone unless you pass
`--force`. `--force` first keeps a timestamped backup. On the web page,
a second write asks you to confirm the replace, then keeps that backup.

The floppy and disk images are FAT data images. They are not bootable
unless you add boot files from your own DOS media.

## DOS installer

Copy the generated folder to the PC and run `INSTALL.BAT`.

1. `INSTALL.BAT` warns that the startup files will be replaced. Lines
   such as SCSI drivers, keyboard settings, and country settings in the
   old files are not copied into the new menu.
2. The first originals are copied to `C:\RNBOOT\ORIG` once. Later
   installs never overwrite that folder. FreeDOS originals include
   `FDCONFIG.SYS` and `FDAUTO.BAT` when those files exist.
3. If a backup copy fails, the install stops before the new files are
   treated as installed.
4. New files are copied into place. Windows 98 DOS mode writes `C:\RNDOS`.
5. After a good boot, `MARKOK.BAT` saves the current files as
   `C:\RNBOOT\LAST`.
6. `RESTORE O` or `RESTORIG.BAT` restores the first originals.
   `RESTORE L` or `RESTLAST.BAT` restores the last working setup.
7. `MEMSAVE.BAT` writes `MEM /C` to `C:\RNBOOT\MEMRPT.TXT`.

Upload that report on the web page or run
`retronas-dos-startup mem-suggest <profile> MEMRPT.TXT`.
The builder quotes figures from the report and does not invent free
memory numbers.

## Access

| How | Where |
| --- | --- |
| Web page | `http://<retronas-ip>:8128/` HTML, no JavaScript |
| CLI | `retronas-dos-startup` |
| Share | `{{ retronas_path }}/dos-startup` |

TCP 8128 is opened in the retro and modern firewalld zones.

## Command line

```
retronas-dos-startup save office-486.json
retronas-dos-startup menu office-486
retronas-dos-startup generate office-486
retronas-dos-startup floppy office-486
retronas-dos-startup disk office-486
retronas-dos-startup mem-suggest office-486 MEMRPT.TXT
```

## Tests

`tests/test-dos-startup.sh` checks generated files, menu choices,
validation, and images. MS-DOS and Windows 98 boot tests need your own
system files and are not run in CI.
