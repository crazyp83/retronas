# Retro Install Media & Hardware/VM Optimizer Hub

The *Install* menu entry *install-hub* (index `130`) prepares RetroNAS so
real retro machines and VMs can reach OS install media, generate hardware
tuning files, and boot into the NetBoot menu even when the client has no
PXE or Open Firmware NetBoot.

RetroNAS does **not** include operating system ISOs, floppy images, ROMs,
or copyrighted binaries. Copy media you own.

## Layout

```
{{ retronas_path }}/install-media/
  dos/  win3x/  win9x/  winnt-xp/  classic-mac/
  macosx/  linux-bsd/  os2/  amigaos/  unix-workstations/
  landisc/          catalog pointers for LanDisc hot-swap
  boot-media/       generated bootstrap kits
  optimize/         generated CONFIG.SYS and tuning files
```

## Storage modes

| Mode | Behaviour |
| --- | --- |
| `link` (default) | Symlink to the source file. No extra copy. |
| `cache` | On-demand copy with LRU prune at `max_cache_mb`. |
| `mirror` | Opt-in full copy. `sync` refreshes from the source. |

```
retronas-install-hub media link /path/to.iso --category dos
retronas-install-hub media cache /path/to.iso --category win9x
retronas-install-hub media pin dos-msdos.iso
retronas-install-hub media evict dos-msdos.iso
retronas-install-hub media prune
retronas-install-hub media mirror /path/to.iso --category classic-mac
retronas-install-hub media sync
```

Pinned cache items are never pruned.

## Access

| Protocol | How |
| --- | --- |
| HTTP/1.0 | `http://<retronas-ip>:8118/` HTML 3.2, no JavaScript |
| Samba | share `install-media` |
| AFP | volume `[Install Media]` |
| NFS | `{{ retronas_path }}` (already exported) and optional `/etc/exports.d/retronas-install-media.exports` |
| FTP | existing ProFTPD tree under `{{ retronas_path }}` |
| LanDisc | `landisc/` catalog symlinks so ISOs and boot floppies can be hot-swapped |

The home page cross-links the Windows (`:8115`), Mac (`:8116`), and
Universal Legacy OS (`:8117`) Update Hubs.

## Post-Install Essentials & Recommended Apps

After an OS is installed and optimized, `/` and `/optimize` link to each
Update Hub `/apps` page:

| OS family | Apps page |
| --- | --- |
| Windows 3.x / 9x / NT / 2000 / XP | `http://<retronas-ip>:8115/apps` |
| Classic Mac OS and Mac OS X | `http://<retronas-ip>:8116/apps` |
| DOS, Linux, BSD, OS/2, AmigaOS, UNIX | `http://<retronas-ip>:8117/apps` |

Those pages list required first-party and third-party utilities plus
recommended everyday and maintenance apps.

TCP `8118` is opened in the retro and modern firewalld zones.

## Optimizer

HTML 3.2 wizard: `http://<retronas-ip>:8118/optimize`

```
retronas-install-hub optimize
retronas-install-hub dos-mem --target 486 --ems --cdrom --network mtcp --sound sb16
retronas-install-hub windows
retronas-install-hub mac
retronas-install-hub other
```

DOS targets: `286`, `386`, `486`, `pentium`, `86box`, `dosbox-x`, `qemu`,
`vmware`, `virtualbox`. Generated files use a `[MENU]` with Max Conventional
RAM, EMS Gaming, Network + CD-ROM, and Clean Boot. `MEMAUDIT.BAT` runs
`MEM /C /P` and lists conventional RAM hogs.

Win98SE profiles include `[vcache] MaxFileCache=524288` and
`[386Enh] MaxPhysPage=40000`. When `/opt/retronas/bin/retronas-ai-lookup`
is present, `optimize --lookup "<motherboard or hypervisor>"` can query it.

## Universal NetBoot Bootstrap Media

RetroNAS owns bootstrap media generation. LanDisc owns slot serving,
hot-swapping, and disc-switcher clients.

Page: `http://<retronas-ip>:8118/boot-media`

```
retronas-install-hub build-boot-media --kind all
```

### iPXE (`pc-ipxe`)

`retronas-chain.ipxe` chainloads LanDisc v0.2.1:

```
http://<retronas-ip>:8080/boot/landisc.ipxe?arch=${arch}&platform=${platform}&manufacturer=${manufacturer}&product=${product}&mac=${mac}&return=http://<retronas-ip>:8118/netboot/menu.ipxe
```

`/netboot/menu.ipxe` also offers:

- iSCSI sanboot `:3260` `iqn.2026-12.productions.crazyp.landisc:install`
- `GET /boot/ipxe-load?slot=install&image=<urlencoded>&keep=0|1`

The LanDisc HTTP port is configurable (`retronas_install_hub_landisc_http_port`,
default `8080`). If `/etc/retronas/landisc/pxe.env` exists, that file's
`LANDISC_HTTP_PORT` wins (the LanDisc module often remaps host HTTP to 8089).

### DOS floppy (`dos-netboot`)

Packet-driver menu for NE2000, 3C509, 3C905, Intel PRO/100, AMD PCnet, and
RTL8139. Extra menu option loads mTCP `NETDRIVE.SYS` + `SHSUCDX` for
LanDisc UDP `:2002`. `RNBOOT.BAT` fetches `/api/netboot/menu.txt` and lists:

- `GET /do?slot=disc1&image=<path>&action=load`
- Telnet `:2323`
- `NET USE Z: \\<retronas-ip>\_LANDISC`

A 1.44 MB FAT12 `.img` is written when `mkfs.fat` / `mtools` are installed.
SYS the image with your own DOS.

### Classic Mac (`mac-netboot`)

`RetroNAS-NetBoot-Launcher.applescript` plus FloppyEmu / BlueSCSI notes for
68k, NuBus PPC, and Beige G3 Macs. The launcher mounts RetroNAS
`[Install Media]` and LanDisc `views-mac` AFP shares (AppleDouble `._*`)
and points at `http://<retronas-ip>:8080/boot/mac`.

## Settings

```
retronas_install_hub_path: "/data/retronas/install-media"
retronas_install_hub_http_port: 8118
retronas_install_hub_mode: "link"
retronas_install_hub_max_cache_mb: 2048
retronas_install_hub_landisc_http_port: 8080
```

Helper config: `/etc/retronas/install-hub.conf`.

Tests: `tests/test-install-hub.sh`.
