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

## OS Media Finder & Downloader

Page: `http://<retronas-ip>:8118/os-finder`

JSON catalog: `http://<retronas-ip>:8118/os-finder/catalog.json`

```
retronas-install-hub find-os win98
retronas-install-hub find-os "Mac OS 9" --ai
retronas-install-hub fetch freedos-14-livecd
retronas-install-hub fetch netbsd-101-macppc --dry-run
retronas-install-hub import /path/to.iso --os win98se
retronas-install-hub import https://example.invalid/FD14-LiveCD.zip --os freedos-14-livecd
```

`fetch` downloads only the official freely redistributable image you
select, checks the catalog hash when one is present, unpacks `.zip` /
`.7z` / `.gz` when needed, and registers the image under
`install-media/<category>/`. Downloads stop at
`retronas_install_hub_max_cache_mb`.

Direct fetch covers FreeDOS 1.3/1.4, NetBSD, OpenBSD, FreeBSD, Debian
Archive, Slackware, Alpine, Tiny Core, Puppy Linux, antiX, Haiku
R1/beta5, RISC OS Open, AROS, and Apple System 7.0.1 / 7.5.3 / 7.5.5.
Mac OS X / macOS 10.6-10.15 uses `gibMacOS` / `mist-cli` guidance.

`find-os` covers proprietary vintage systems with pointers to WinWorldPC,
Internet Archive, Macintosh Garden, Macintosh Repository, MacOS9Lives,
OS9Forever, Microsoft Update Catalog, Apple Support, Hyperion
Entertainment, and Arca Noae. `find-os --ai` calls
`retronas-ai-lookup` (LiteLLM + SearXNG) for edition names, filenames,
and SHA-256 checksums. RetroNAS never bundles copyrighted ISOs.

Joel Lagace's **DOS95** is a guided `/os-finder` entry (`dos95`). It is a
custom 32-bit BIOS+UEFI OS that runs DOS, Windows 3.1, and Classic Mac
System 7 through OS 9 apps on 486DX2+ and modern PCs. RetroNAS stores
only the external link `https://getdos95.com/` (lean storage) and does
not bundle DOS95 media.

## RetroBoot-Compatible Image Catalog

JSON: `http://<retronas-ip>:8118/catalog.json`

```
retronas-install-hub catalog --json
```

The catalog lists hosted Mac, Windows, and DOS disk images with `name`,
`os`, `arch`, `size`, `sha256` when the file can be hashed, and a
`downloadURL`. The same payload uses RetroBoot `schemaVersion: 1` and a
`machines` array so RetroBoot (`amcchord/RetroBoot`), emulators, and
thin clients can pull local images over HTTP. RetroBoot custom catalogs
prefer HTTPS; this hub serves HTTP/1.0 on the LAN.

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
RAM, EMS Gaming, Network + CD-ROM, and Clean Boot. Max Conventional, EMS
Gaming, and Network + CD-ROM load CuteMouse once from `AUTOEXEC.BAT` as
`CTMOUSE.EXE` (`LH` when the target has upper memory). Clean Boot loads no
mouse driver. `MEMAUDIT.BAT` runs `MEM /C /P` and lists conventional RAM hogs.

Win98SE profiles include `[vcache] MaxFileCache=524288` and
`[386Enh] MaxPhysPage=40000`. When `/opt/retronas/bin/retronas-ai-lookup`
is present, `optimize --lookup "<motherboard or hypervisor>"` can query it.

### VM Optimizer

Page: `http://<retronas-ip>:8118/optimize/vm`

```
retronas-install-hub vm --profile g5
```

Alongside the existing 86Box and QEMU DOS profiles, the VM Optimizer
includes Howard Spoelstra's `cat7/qemu` `G5-openbios` + `cat7/openbios`
Power Mac G5 (`PowerMac7,3`) recipe with an ATI Radeon 9800
(`ati-radeon9800`). The recipe uses `qemu-system-ppc64`, OpenBIOS, and
your own Mac OS X 10.3.9-10.5 DVD image. The Radeon Mac ROM is not
included.

## All-System NetBoot Matrix

Page: `http://<retronas-ip>:8118/netboot-matrix`

JSON catalog: `http://<retronas-ip>:8118/netboot-matrix/catalog.json`

```
retronas-install-hub netboot-matrix
retronas-install-hub netboot-matrix x86
retronas-install-hub netboot-matrix sgi --json
```

The matrix covers:

- **x86 PCs:** Pre-PXE (PLOP / Etherboot / gPXE floppy), Legacy BIOS PXE,
  Modern UEFI HTTP/iPXE, and `netboot.xyz` iPXE chainloading
  (`chain --autofree https://boot.netboot.xyz/menu.ipxe`) plus a local
  mirror at `/netboot/netbootxyz-local.ipxe`
- **UNIX workstations:** SGI IRIX (BOOTP/TFTP), Sun SPARC (RARP/TFTP/NFS),
  DEC VAX/Alpha (MOP/BOOTP), NeXT (`bootpd`/NFS), HP PA-RISC, IBM RS/6000,
  PDP-11 (`tu58fs`)
- **Home computers:** C64 (`NetBoot65`/Meatloaf), Amiga (`amiga-net`/Fizz),
  Acorn BBC/RISC OS (`PiEconetBridge`/AUN), Tandy CoCo (`DriveWire`),
  MSX (`MSXPi`/`GR8NET`), Apple II/IIgs (`ADTPro`/`FujiNet`),
  Atari 8-bit/ST (`FujiNet`/`SidecarTridge`)
- **Consoles and arcade:** PS2 (`OPL` SMB/UDPBD/iSCSI), GameCube
  (`Swiss`/FlippyDrive/ETH2GC), Wii, Original Xbox (`Stellar NetISO`),
  Dreamcast (`DreamShell`/W5500/DreamPi), PS3, MiSTer FPGA,
  Sega NAOMI/Chihiro/Triforce (`arcade-netboot`)

The generator writes iPXE chain scripts, BOOTP/TFTP/NFS snippets, and
console loader pointers. RetroNAS does not include boot ROMs or OS media.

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

## All-Era Mac NetBoot Matrix

Page: `http://<retronas-ip>:8118/mac-netboot`

JSON catalog: `http://<retronas-ip>:8118/mac-netboot/catalog.json`

```
retronas-install-hub mac-netboot
retronas-install-hub mac-netboot --json
```

The generator writes `.nbi` scaffolds, `NBImageInfo.plist`, dnsmasq/BSDP
snippets, and Open Firmware scripts. Drop your own `.dmg` / ISO / Mac OS ROM,
or link installers from the Mac OS Update Hub on TCP `8116`. RetroNAS does
not include Apple ROMs or disk images.

### NetBoot 1.0 (BOOTP + Option 221 `"Apple MacNC"`)

Early New World ROM Macs (1998-mid-1999): tray-loading iMac G3, Power Mac G3
Blue & White, PowerBook G3 Lombard, original Clamshell iBook. Use
`kea-mboot` or dnsmasq BOOTP. Snippet: `dnsmasq-macnc.conf`.

### NetBoot 2.0 (BSDP)

DHCP Option 43/60 `AAPLBSDPC/ppc` and `AAPLBSDPC/i386`, plus `.nbi` bundles
with `NBImageInfo.plist`. Snippet: `dnsmasq-bsdp.conf`.

- Official Mac OS 9 New World PPC Macs (1999-2002): slot-loading iMac G3,
  Power Mac G4 (PCI/AGP/Gigabit/Digital Audio/Quicksilver/Cube/MDD FW400),
  iBook G3, PowerBook G3 Pismo, PowerBook G4 Titanium, early eMac / iMac G4.
- Unsupported OS X-only G4 Macs booting patched Mac OS 9.2.2. The generator
  writes `EnabledSystemIdentifiers` so BSDP serves these machines, pairing
  with `Mac_OS_9.2.2_Unsupported_G4s`, patched Mac OS ROM 10.2.1, and CPU
  Software 5.9 (`os9forever` / `OS9 Helper`, MacOS9Lives Unsupported-G4s):
  - Power Mac G4 MDD FW800 (`PowerMac3,6`, 1.25 DP and 1.42 DP)
  - Mac mini G4 (`PowerMac10,1`, `PowerMac10,2`)
  - eMac G4 1.25 GHz / USB 2.0 (`PowerMac6,4`)
  - iMac G4 USB 2.0 (`PowerMac6,1`, `PowerMac6,3`)
  - iBook G4 (`PowerBook6,3`, `PowerBook6,5`, `PowerBook6,7`)
  - PowerBook G4 Aluminum (`PowerBook5,1`–`5,4`, `PowerBook6,1`, `6,2`,
    `6,4`, `6,8`). DDR2 DLSD `PowerBook5,8` / `5,9` remain unsupported.
- Optional Open Firmware `cpu-version` spoof:

```
dev /cpus/PowerPC,G4@0
80010201 encode-int " cpu-version" property
boot enet:0,tbxi
```

- PowerPC G5 Macs (2003-2005): Power Mac G5, iMac G5, Xserve G5. Mac OS X
  10.2-10.5 `.nbi` NetBoot.
- Pre-T2 Intel Macs (2006-2018): MacBook, MacBook Pro, MacBook Air, iMac,
  Mac mini, Mac Pro, Xserve. `AAPLBSDPC/i386` Mac OS X 10.4-10.15
  NetBoot/NetInstall/NetRestore `.nbi`. T2 and Apple Silicon Macs dropped
  Apple NetBoot.

### Old World ROM Power Macs (1994-1998)

Open Firmware 1.0.5-2.4: Power Mac 7200-9600, Beige G3, PowerBook
3400/Kanga/Wallstreet, clones. These machines have no official Apple
NetBoot. The kit includes:

- `OS9Forever` (`OS9 Helper`) 9.2.1 / 9.2.2 upgrade path, unlocking 9.2.2
  on Macs capped at 9.1
- Open Firmware BOOTP `boot enet:,ofwboot.xcf` for NetBSD / Linux
- LanDisc / AFP / BlueSCSI install bootstrap plus the Classic Mac launcher

## Settings

```
retronas_install_hub_path: "/data/retronas/install-media"
retronas_install_hub_http_port: 8118
retronas_install_hub_mode: "link"
retronas_install_hub_max_cache_mb: 2048
retronas_install_hub_landisc_http_port: 8080
```

Helper config: `/etc/retronas/install-hub.conf`.

Tests: `tests/test-install-hub.sh` and `scripts/test-install-media-hub.sh`.
