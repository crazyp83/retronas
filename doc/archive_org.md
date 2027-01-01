# archive.org share

The *Install* menu entry *archive-org* (index `173`) shows a short list of
archive.org items as read-only files. Clients see ordinary files. The
server fetches data when a file is read.

This module is off until you install it.

## Setup

1. Open *Install* and choose *archive-org*.
2. Choose *Install*.
3. Open `http://<retronas-ip>:8129/`.
4. On a modern PC, open `\\<retronas-ip>\archive-org` and sign in with a
   RetroNAS user.

The item list is `/etc/retronas/archive-org-items.txt`. Each line is:

```
identifier platform
```

Only listed items appear. The archive.org backend cannot list the whole
site. Identifiers and paths are checked. `..` is refused.

Starter items:

| Item | Platform | Why it is here |
| --- | --- | --- |
| `freedos-kernel` | dos | FreeDOS kernel, GPL, loose files |
| `TinyCoreCurrent` | linux | Tiny Core Linux ISO, public domain mark |
| `FD12FLOPPY` | dos | FreeDOS 1.2 boot floppy, shipped as a ZIP |

Add only items you may copy and share.

## Limits

The first read of a part of a file can take a few seconds. Later reads
use the local cache when the cache still holds that part.

The cache is small by default: 512 MB and 24 hours. It stores only the
parts of a file that were read. Change
`retronas_archive_org_cache_max_size` and
`retronas_archive_org_cache_max_age` if the VM has more disk.

ZIP, 7z and StuffIt files must be fully downloaded and unpacked before
use. They do not stream. The share adds a `.UNPACK-FIRST.txt` note next
to those files. This module does not unpack them.

Make a full local copy before you install an OS or boot from an image.
A streamed image can stall if archive.org is slow.

Classic Macs before OS X normally need AFP. This module serves Samba
only. Loose Mac files lose resource forks on this share. Disk images
are the safer Mac format. AFP is not provided here.

## Full local copies

Use the web page or:

```
retronas-archive-org keep freedos-kernel
retronas-archive-org keep TinyCoreCurrent TinyCore-current.iso
retronas-archive-org remove-copy freedos-kernel
```

The helper checks free space first. It shows size and progress. A
partial download can resume. The file is checked against archive.org's
published MD5. The finished file is renamed into place in one step.
Local copies stay after cache cleanup. The share uses a local copy
before the online file.

*Remove* deletes only copies this module made. Other files in `local/`
are left alone.

Uninstall stops the services and removes the share. Full local copies
stay.

## When archive.org is slow or down

Samba and boot do not wait for archive.org. The mount service may
restart, but the machine still boots. Full local copies keep working.
A cached part of a file keeps working while it remains in the cache.
The status page says what is wrong.

## Old clients

DOS and Windows 9x support is off by default.

Those clients need SMB1 and old LANMAN or NTLM login. Several of those
Samba settings are global. Turning them on for every share would weaken
the other shares. This module does not change the main Samba global
settings.

Modern clients use:

* `\\<retronas-ip>\archive-org` on the usual Samba port. Sign in with a
  RetroNAS user. That share asks for SMB3 encryption, so DOS and
  Windows 9x cannot open it. Guest login cannot use SMB3 encryption,
  so this share does not allow guest.
* or the dedicated Samba instance on TCP 4456, SMB2/3 only. That
  instance allows guest login. Windows can open it with
  `\\<retronas-ip>@4456\archive-org`.

DOS and Windows 9x cannot choose port 4456. To let them in, run
*Enable old clients*. That adds a second share named `archive` on the
main Samba, with 8.3 names, limited to the local network.

Risk in plain words: old SMB login is weak. Anyone on the LAN who can
reach the share can try to read it. Use this only on a private retro
network. If you already turned SMB1 off on the main Samba, this option
does not turn it back on. DOS will still fail until you enable SMB1
yourself.

## RomM

RomM exposure is off by default. It does not change an existing RomM
library or RomM config.

Each listed item has a platform. When RomM view is on, files appear
under `{{ retronas_path }}/archive-org/romm/roms/<platform>/`.

RomM hashes DOS files in full. A scan of a streamed DOS file would
download the whole file. Streamed DOS items are never placed in the
RomM folder. A verified full local DOS copy is allowed.

RomM skips hashing for linux, win, mac and a few other platforms.
Those items may appear while still streamed. The same is done for
winnt, mac-classic and macosx folders. win9x and win3x are hashed by
current RomM, so those items appear only after a verified full local
copy.

Point RomM at this folder as an extra library. Do not replace your
current library path. Do not edit the existing RomM config unless you
mean to add a second library.

Use a manual scan or a scheduled scan. Do not use the folder watcher.
A scan while the mount is down can mark items missing until a later
scan.

RomM usually runs in Docker. The RomM view uses relative links into
`local/` and `remote/`. Bind the parent `archive-org` folder, not only
`romm`, so those links resolve inside the container. A plain bind can
go stale after rclone restarts. Use mount propagation `rslave`, or
restart the RomM container after the mount restarts. The container
user must be able to read the files. `--allow-other` is set on the
rclone mount for that reason.

Example extra volume. Leave the existing library volume as it is:

```
- {{ retronas_path }}/archive-org:/romm/archive-org:ro,rslave
```

Then scan `/romm/archive-org/romm` by hand, or add that path as a
second library. The layout under that folder is `roms/<platform>/`.

## rclone

Debian 12 and 13 ship rclone 1.60.1. That version includes the
Internet Archive backend, added in 1.59, and `rclone mount`. The
installer uses the distro package when `rclone` already supports
`internetarchive`. If it does not, the installer downloads the official
rclone release and checks the published SHA256SUMS file.

The mount is anonymous and read-only. systemd starts it. A stale mount
is cleared before start.

## Ports

| Service | Port |
| --- | --- |
| Web page | TCP 8129 |
| Dedicated SMB2 share | TCP 4456 |
| Usual Samba share | TCP 445, already used by Samba |

## Tests

`tests/test-archive-org.sh` checks the helper, validation, copies,
RomM rules, and the web page. A live FUSE and Samba check runs when
those tools are present.
