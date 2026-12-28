# MiSTer Cloud Saves & USB/SD Auto-Sync

This RetroNAS module keeps MiSTer (and handheld) save files in sync across
devices and keeps a timestamped backup whenever two copies disagree. Plug-in
USB sticks and SD cards are synced only after you register their filesystem
UUID or label.

Install **MiSTer CIFS** first if this host should export the `mister` Samba
share. Auto-sync uses the same folders that module creates.

## File paths on RetroNAS

| Role | Path |
| --- | --- |
| MiSTer share saves | `{{ retronas_path }}/mister/saves` |
| Generic MiSTer saves | `{{ retronas_path }}/saves/mister` |
| Savestates | `{{ retronas_path }}/mister/savestates` and `{{ retronas_path }}/savestates/mister` |
| Curated ROMs | `{{ retronas_path }}/mister/games` |
| Sync history | `{{ retronas_path }}/saves/mister-sync/history/` |
| Cloud drop folder | `{{ retronas_path }}/saves/mister-sync/cloud/` |
| Device allowlist | `/etc/retronas/usbsync-devices.conf` |
| Helper | `/opt/retronas/bin/retronas-mister-sync` |

When MiSTer CIFS is installed, `mister/saves/<core>` is a symlink into the
generic `saves/mister` tree. Auto-sync writes both views so a CIFS-mounted
MiSTer and a USB-synced card see the same files.

## MiSTer `cifs_mount`

1. Install RetroNAS **samba** and **mister** (MiSTer CIFS).
2. On the MiSTer SD card, install `cifs_mount.sh` / `cifs_umount.sh` from
   [Scripts_MiSTer](https://github.com/MiSTer-devel/Scripts_MiSTer).
3. Edit `/media/fat/Scripts/cifs_mount.ini`:

```
SERVER="retrosmb"
SHARE="mister"
USERNAME="retronas"
PASSWORD="your-samba-password"
WAIT_FOR_SERVER="true"
MOUNT_AT_BOOT="true"
SINGLE_CIFS_CONNECTION="true"
LOCAL_DIR="*"
```

4. Reboot the MiSTer, or run `cifs_mount.sh` from the Scripts menu.

With `LOCAL_DIR="*"`, `/media/fat/saves` and `/media/fat/savestates` live on
RetroNAS. Saves written during play land in the NAS folders above. Run
**Sync Now** (or `retronas-mister-sync sync-now`) to snapshot those files into
`saves/mister-sync/history/`.

## `mister_cloud_saves`

[bleach86/mister_cloud_saves](https://github.com/bleach86/mister_cloud_saves)
syncs saves, savestates, and arcade NVRAM from each MiSTer to a cloud server.

Two supported layouts:

1. **CIFS already on RetroNAS.** Leave MiSTer saves on the `mister` share.
   Each MiSTer writes the same NAS folders. Auto-sync history still records
   changes and keeps the previous bytes when a file is replaced.
2. **Self-hosted mister_cloud_saves server.** Point the client at your server
   as described in that project's README. Copy exported save trees into
   `saves/mister-sync/cloud/saves` and `saves/mister-sync/cloud/savestates`,
   then run `retronas-mister-sync sync-now`. Incoming files that differ from
   the NAS copy are stored under `history/<stamp>-nas/` before the NAS file
   is updated.

Use one writer at a time for a given game. If two devices save the same file
with different contents, both versions stay in history; nothing is discarded.

## Handheld and MiSTer SD card registration

Auto-sync never touches an arbitrary plugged-in drive. A card is synced only
when its UUID and/or label is listed in `/etc/retronas/usbsync-devices.conf`.

1. Plug the card into RetroNAS (USB reader or SD slot).
2. Read the identity:

```
lsblk -o NAME,LABEL,UUID,FSTYPE,SIZE
```

3. Register it:

```
/opt/retronas/bin/retronas-mister-sync register-device \
  --uuid A1B2-C3D4 --label MISTERSD --name living-room
```

`--name` is optional. Default folders on the card are `saves`, `savestates`,
and `games`. Override with `--saves`, `--savestates`, and `--roms` when a
handheld uses a different layout.

4. Confirm:

```
/opt/retronas/bin/retronas-mister-sync list-devices
```

On the next plug-in, udev starts `retronas-usbsync@<kernel>.service`. The
helper mounts the registered volume read-write (`nosuid,nodev,noexec`),
copies saves both ways with conflict-safe history, pushes curated ROMs from
`mister/games` with `rsync --backup`, runs `sync`, and unmounts the volume
if this service mounted it.

Unregistered USB disks are logged and skipped. System volumes (`/`, `/boot`,
the RetroNAS data path) are refused even if someone adds them to the list.

## Helper commands

```
retronas-mister-sync status
retronas-mister-sync register-device --uuid UUID [--label LABEL] [--name NAME]
retronas-mister-sync list-devices
retronas-mister-sync sync-now
retronas-mister-sync history [relative-path]
retronas-mister-sync restore HISTORY_ID [relative-path]
```

`restore` copies the current live file into a new `pre-restore` history
folder before putting the chosen snapshot back.

## Safety notes

- Register cards by UUID whenever possible. Labels can collide.
- Keep a copy of `/etc/retronas/usbsync-devices.conf` with your RetroNAS
  backups.
- ROM sync does not delete extra files on the card.
- History lives under `saves/mister-sync/history/<UTC stamp>-<device>/`.
