# Per-console USB gadget + iSCSI storage presets

This optional RetroNAS module builds curated disk images for consoles and retro PCs that expect a
specific partition table, filesystem and folder layout. The same image can be offered as:

* a **USB Mass Storage gadget** (`configfs` `mass_storage`, with `g_mass_storage` as a fallback) on
  boards that have a USB Device Controller
* an **iSCSI LUN** through RetroNAS Disk Image Manager + iSCSI Target Mode (`targetcli` / Linux LIO)

Images live in the shared images folder (`<retronas_path>/images`, default `/data/retronas/images`).
Nothing is created or exported until you run the helper.

## Install

RetroNAS menu: **Install > console-storage > Install**.

That runs `ansible/install_console_storage_presets.yml`, installs filesystem tools (`dosfstools`,
`mtools`, `exfatprogs`, `ntfs-3g`, `fdisk`) and `targetcli-fb`, and writes:

| Path | Role |
| --- | --- |
| `/opt/retronas/bin/retronas-console-storage` | helper CLI |
| `/opt/retronas/scripts/retronas-console-storage.sh` | menu wrapper |
| `/etc/retronas/retronas-console-storage.conf` | image folder and UDC (written once) |
| `/etc/modules-load.d/retronas-console-storage-modules.conf` | `libcomposite`, `usb_f_mass_storage` |

The installer never loads `g_mass_storage` and never binds a gadget. Hosts without a UDC still
finish the install.

Optional Ansible override: `retronas_console_storage_path` in `ansible/retronas_vars.yml`.

## Helper

```
/opt/retronas/bin/retronas-console-storage list-presets
/opt/retronas/bin/retronas-console-storage create-image <preset> <size>
/opt/retronas/bin/retronas-console-storage export-usb <image>
/opt/retronas/bin/retronas-console-storage export-iscsi <image>
/opt/retronas/bin/retronas-console-storage status
/opt/retronas/bin/retronas-console-storage unexport [image]
```

Useful extras: `inspect <image>`, `udc`, `-n` / `--dry-run`, `--fs fat32|exfat|ntfs`, `--force`.

`-n` prints the planned `truncate` / `sfdisk` / `mkfs` / gadget / `targetcli` actions and writes
nothing. Use it before creating a large image.

`create-image` writes a sparse raw file, an MBR with one partition starting at sector 2048, the
preset filesystem, and the folder layout. Existing files are kept unless you pass `--force`.
Image names stay inside the images folder.

Do not export the same image over USB and iSCSI at the same time. `unexport` tears down the
gadget or LUN and leaves the file in place.

## Presets

| Preset | Filesystem | Layout | Default size | Typical export |
| --- | --- | --- | --- | --- |
| `wii` | FAT32, 32 KB clusters, MBR | `/wbfs`, `/games` | 32G | USB (Wii / vWii loaders) |
| `ps2` | FAT32 MBR (or `--fs exfat`) | `/DVD`, `/CD`, `/ART`, `/VMC`, `/CFG` | 64G | USB (OPL) |
| `ps3` | FAT32 MBR | `/PS3ISO`, `/GAMES`, `/packages` | 32G | USB |
| `xbox360` | FAT32 MBR | `/Content/0000000000000000` | 32G | USB |
| `psclassic` | FAT32 MBR | `/games` | 16G | USB |
| `snesclassic` | FAT32 MBR | `/games`, `/hakchi` | 8G | USB |
| `nesclassic` | FAT32 MBR | `/games`, `/hakchi` | 8G | USB |
| `genesmini` | FAT32 MBR | `/games` | 8G | USB |
| `win9x` | FAT32 MBR | raw LUN | 2G | iSCSI |
| `winxp` | NTFS MBR (or `--fs fat32`) | raw LUN | 8G | iSCSI |

Copy your own game dumps and install media into the folders after the image is created. RetroNAS
does not download games, firmware or operating systems.

Wii USB loaders are sensitive to cluster size: this preset forces 32 KB clusters (`mkfs.vfat -s 64`).
PlayStation 3 USB installs expect an MBR FAT32 volume, not GPT. Xbox 360 content packages live under
the all-zero profile id folder used for console-signed content.

## USB gadget hardware

USB export needs a controller listed in `/sys/class/udc`:

* Raspberry Pi Zero / Zero W / Zero 2 W: data USB port and `dtoverlay=dwc2`
* Raspberry Pi 4: USB-C in device mode
* Other SBCs with a UDC

Standard USB-A ports, most PCs and x86_64 virtual machines have **no UDC**. On those hosts
`export-usb` prints a clear message and exits 0. The image is unchanged. Use `export-iscsi`
instead, or move the image to a UDC board.

Only one gadget can own the UDC. Stop *usb-cdrom* or *linux-gadgets* before `export-usb`.

## iSCSI

`export-iscsi` calls `/opt/retronas/scripts/iscsi-target.sh map` when Disk Image Manager + iSCSI
Target Mode is installed. Otherwise it talks to `targetcli` directly. Clients attach the LUN on
TCP 3260. Windows 9x needs a third-party initiator; Windows XP uses Microsoft's iSCSI initiator.
Install **iscsi-target** as well if you want the saved LUN map restored at boot.

## Tests

```
tests/test-console-storage-presets.sh
```

The suite renders the templates, checks preset definitions, runs dry-run image creation, builds
small FAT images and verifies folder layouts, and confirms USB export is a no-op when no UDC is
present. No real gadget hardware is required.
