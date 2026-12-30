# Computer systems for RomM

The *Install* menu entry *computers-romm* (index `171`) imports computer
disk and optical images into the RetroNAS `roms/` layout so RomM can scan
them the same way it scans consoles.

Covered systems: MS-DOS, Windows 3.x, Windows 9x, Windows NT/2000/XP+,
Classic Mac OS, Mac OS X, Apple II, OS/2, and network operating systems
such as NetWare and LANtastic.

RetroNAS does **not** include operating-system or game images. Import dumps
you own.

## Platform slugs

Slugs were checked against RomM `backend/utils/platform_slugs.py`
(`UniversalPlatformSlug`) and `backend/utils/platform_aliases.py`.

| RetroNAS src | RomM slug | Native to RomM? |
| --- | --- | --- |
| `microsoft/dos` | `dos` | Yes |
| `microsoft/windows` | `win` | Yes |
| `microsoft/windows/installers` | `windows-apps` | Yes |
| `microsoft/windows/windows3x` | `win3x` | Yes |
| `microsoft/windows/windows9x` | `win9x` | Yes |
| `microsoft/windows/windowsnt` | `winnt` | **Custom platform** |
| `apple/macintosh` | `mac` | Yes |
| `apple/macintoshiicx` | `mac` | Yes (same Classic Mac platform) |
| `apple/macintoshlc` | `mac` | Yes (same Classic Mac platform) |
| `apple/macintoshse30` | `mac` | Yes (same Classic Mac platform) |
| `apple/macintoshquadra800` | `mac` | Yes (same Classic Mac platform) |
| `apple/macosx` | `macosx` | **Custom platform** |
| `apple/appleii` | `appleii` | Yes |
| `apple/appleiigs` | `apple-iigs` | Yes |
| `platform/os2` | `os2` | Yes |
| `platform/network-os` | `network-os` | **Custom platform** |

RomM has no built-in slug for Windows NT/2000/XP, Mac OS X, or network
operating systems. Those three folders become custom platforms. In RomM,
bind them under `system.platforms` if you want a different display name.
Existing src folders and native slugs were not renamed.

## Computers/ import

Paul's server keeps source images in `{{ retronas_path }}/Computers/` with
folders such as `MS-DOS`, `Dos`, `Windows 3.1`, `Windows 9x`,
`Windows NT-XP+`, `Classic Mac OS`, `Mac OS X`, Apple II, and
`Network Operating Systems`.

The mapping file is `/etc/retronas/computers-folder-map.yml`. Folder names
are matched without regard to case. Edit that file if your tree uses
different names. The installer writes it once and does not overwrite local
edits.

```
retronas-computers-import              # dry-run (default)
retronas-computers-import --apply      # hardlink into roms/<src>/
retronas-computers-import --verify-dat # optional igir check
```

The helper never moves or deletes source files. If a destination already
exists it is left unchanged. Hardlinks are required: when the source and
`roms/` tree are on different filesystems the helper reports the failure
and does not copy.

A CSV log is written under `{{ retronas_path }}/computers-import/`.

DAT verification is optional. It reuses `igir` from *ROM Import DAT mode*
when that module is installed. Current libretro-database TOSEC coverage
includes Apple II. Other computer systems are verified only when you place
a custom DAT in `romimport-dat/dats/custom/<system>/`.

After import, run *romm* > *Run* (or wait for the daily timer) so the
flattener hardlinks the new files into `{{ retronas_path }}/romm/roms/<slug>/`.

## Flattener

RomM CIFS now installs `scripts/flatten_romdir.py` from this repository
instead of downloading `minorOffense/romdirflattener`. That upstream script
is GPL-2.0; this replacement is original MIT-licensed code. The CLI is
unchanged:

```
flatten-romdir.sh [--dryrun] <source_directory> <flat_directory>
```

Changes from the downloaded script:

- Extension matching ignores case, so `DISK1.IMG` is linked.
- Computer formats are accepted, including `.ima`, `.vfd`, `.dsk`, `.hdm`,
  `.vhd`, `.vhdx`, `.vmdk`, `.qcow2`, `.hda`, `.hfv`, `.image`, `.dmg`,
  `.toast`, `.cdr`, `.sit`, `.hqx`, `.po`, `.2mg`, `.woz`, `.nib`, `.do`,
  `.td0`, `.imd`, `.86f`, and `.flp`.
- Child system folders are not flattened into a parent. Files under
  `microsoft/windows/windows3x` stay out of the `win` platform folder.
- Basename collisions keep every file. Multi-disk sets stay together in a
  game folder. RomM treats each top-level folder in a platform directory as
  one multi-file ROM.
- The script never deletes or overwrites. It never copies when a hardlink
  cannot be created across filesystems.

Existing installs pick this up the next time *romm* is installed or the
daily `retronas-romm-dirs` timer runs. Links created by the old script are
left in place. If Windows 3.x or 9x files were previously flattened into
`romm/roms/win/`, those leftover links stay until you remove them yourself.

## Menu and Cockpit

*Install* > *computers-romm* opens the terminal menu. Dry-run, apply, and
DAT verify are non-interactive `script-static` actions, so they also appear
in the Cockpit catalog.

## Tests

```
bash tests/test-computers-romm.sh
```

The suite uses tiny synthetic files. It does not need a live RomM server.
