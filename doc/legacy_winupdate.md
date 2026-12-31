# Legacy Windows Update Mirror

Local patch cache for machines whose Microsoft update servers are gone or now
require TLS those clients cannot speak. RetroNAS serves the cache over plain
HTTP/1.0 on TCP **8115**, Samba `[win-updates]`, and FTP under
`windows/updates/` (ProFTPD `DefaultRoot` is the RetroNAS data path).

RetroNAS does **not** ship Microsoft binaries. Copy licensed installers into
the folders below, or opt in to `retronas-win-updates sync` after you add URLs
to `/etc/retronas/win-updates-sources.json`.

## Install

Menu: **Install → legacy-winupdate** (index `130` until merge renumbering).

```
ansible-playbook ansible/install_legacy_winupdate.yml
```

Service: `retronas-winupdate.service`  
CLI: `/opt/retronas/bin/retronas-win-updates` (alias `retronas-winupdate`)

```
retronas-win-updates status
retronas-win-updates list
retronas-win-updates import winxp /path/to/files
retronas-win-updates rebuild-index
retronas-win-updates verify-checksums
retronas-win-updates client-info
retronas-win-updates path winxp
retronas-win-updates apps win98
retronas-win-updates ai-discover --os win98
retronas-win-updates watchlist
retronas-win-updates sync --os winxp --dry-run
retronas-win-updates sync --os all
retronas-win-updates storage
retronas-win-updates prune
retronas-win-updates pin IE8XP
retronas-win-updates evict IE8XP
retronas-win-updates slipstream tools-status
retronas-win-slipstream identify /path/to/your.iso
```

## Folder layout

Under `{{ retronas_path }}/windows/updates/` (default `/data/retronas/windows/updates`):

| Folder | Contents |
| --- | --- |
| `dos/` | MS-DOS 6.22 Step-Up, Y2K, HIMEMX, JEMM, mTCP, EtherDFS, packet drivers, CuteMouse |
| `win3x/` | Windows 3.1 → 3.11, TCP/IP-32b, Win32s 1.30c, Video for Windows 1.1e, Y2K File Manager |
| `win95/` `win98/` `winme/` `winnt4/` | Service packs, IE, Y2K, Windows Update Restored helpers |
| `win2000/` `winxp/` `win2003/` `winvista/` `win7/` `win8/` `win81/` `win10/` | Service packs, IE, Legacy Update, WSUS Offline |
| `drivers/` | Driver share: Graphics, Sound, Network, Chipset, Runtimes, Game wrappers |
| `wsusoffline/` | WSUS Offline CE repository / `UpdateInstaller.exe` |
| `legacyupdate/` | Legacy Update installers |
| `wur/` | Windows Update Restored helpers |
| `certs/` | `ROOTSUPD.EXE` and other root certificate updates |
| `clients/` | `.reg`, hosts snippet, PAC, auto-updater scripts |

Keep **8.3 filenames** for DOS and Windows 3.x (`MTCP.ZIP`, `WIN32S.EXE`, `CTMOUSE.EXE`).
Those clients can fetch with mTCP `HTGET` / `FTP`, Netscape, or IE 3.

## HTTP/1.0 landing page

Open `http://<retronas-ip>:8115/` in IE 4/5/6. The page is HTML 3.2, no JavaScript,
and lists cached files per OS with direct download links.

- Upgrade Path Planner: `http://<retronas-ip>:8115/paths`
- Manifests: `http://<retronas-ip>:8115/api/manifest/<os>.txt`  
  line format: `STEP|ID|FILENAME|BYTES|SHA256|TITLE`

## Built-in Windows Update clients

### Windows 2000 / XP / Server 2003 / Vista / 7 / 8 / 8.1 / 10

1. Install root certificates from `certs/ROOTSUPD.EXE`.
2. Install **Legacy Update** from `legacyupdate/` or from
   [legacyupdate.net](https://legacyupdate.net/). That is the supported way
   to get Windows Update working again on these systems. Windows 95, 98, Me
   and NT 4.0 use Windows Update Restored instead.
3. Download and import `http://<retronas-ip>:8115/clients/retronas-wu.reg`.
   It sets:
   - `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate`
     `WUServer` and `WUStatusServer` to `http://<retronas-ip>:8115`
   - `...\WindowsUpdate\AU\UseWUServer=1`
4. Reboot, then run Windows Update / Automatic Updates.
5. Optional offline install: WSUS Offline CE `UpdateInstaller.exe` from the share.

The HTTP server answers WSUS-style SOAP on
`/ClientWebService/client.asmx` and `/SimpleAuthWebService/SimpleAuth.asmx`
over plain HTTP so the client is not forced onto HTTPS.

### Windows 95 / 98 / 98SE / ME / NT 4.0

1. Download `http://<retronas-ip>:8115/clients/hosts` and append it to:
   - 9x: `C:\WINDOWS\HOSTS`
   - NT 4.0: `C:\WINNT\SYSTEM32\DRIVERS\ETC\HOSTS`
2. The snippet maps `windowsupdate.microsoft.com`,
   `v4.windowsupdate.microsoft.com`, and `download.windowsupdate.com` to RetroNAS.
3. Optional Retro Web Proxy Hub PAC: `/clients/retronas-wu.pac`
   (WebOne on TCP 8080 for the rest of the web).
4. Start Menu → Windows Update in IE 4/5/6.
5. **Windows Update Restored**: v3.1 for 95 / NT 4.0 / 98 / ME; v4 for 98 / ME / 2000.
   Cache helpers in `wur/`.

## Auto-updater clients (no built-in WU)

OSes without a usable update agent can pull the manifest and install in order:

| Client | Script | Receipts |
| --- | --- | --- |
| MS-DOS, FreeDOS, Windows 3.x | `RNUPDATE.BAT` | `C:\RNUPDATE.LOG` |
| Windows 95 / 98 / ME / NT 4.0 / 2000+ | `rnupdate.bat` + `rnupdate.vbs` | `%WINDIR%\rnupdate.log` |

`RNUPDATE.BAT` uses mTCP `HTGET` (or a mapped EtherDFS/SMB drive), downloads
`/api/manifest/dos.txt` or `win3x.txt`, skips IDs already in the receipt file,
and stages files under `C:\RNUPDATE`.

`rnupdate.bat /AUTO` asks `rnupdate.vbs` to launch installers with `/quiet`
when the package supports it.

Scripts are served at `/clients/` and copied into the SMB/FTP share.

## Upgrade Path Planner

```
retronas-win-updates path dos
retronas-win-updates path win3x
retronas-win-updates path win95
...
retronas-win-updates path win81
```

The same order is on `/paths` and `/paths/<os>` with live `[CACHED]` /
`[MISSING]` badges and download links.

## Required Utilities and Recommended Apps

Every OS catalog lists **Required Utilities** (included in the auto-updater
when a local file or online URL exists) and **Recommended Everyday &
Maintenance Apps**.

```
retronas-win-updates apps dos
retronas-win-updates apps win98
retronas-win-updates apps winxp --lookup
```

The same lists are on `/apps` and `/apps/<os>` as HTML 3.2. Status badges
follow the lean storage mode: `[LOCAL]`, `[CACHED]`, `[ONLINE LINK]`, or
`[MISSING]`. Default `link` mode does not copy recommended apps onto disk.
`--lookup` asks optional `retronas-ai-lookup` for a missing archived URL
and never downloads by itself.

Manifest lines are tagged `TIER|CATEGORY`:
`required|recommended` and `system-update|runtime|utility|everyday|maintenance|modern-hardware`.

## Modern Hardware Compatibility

DOS, Windows 3.11, 95, 98SE and ME catalogs include drivers and patches for
modern boards and VMs: PATCHER9X, Velocity9x, SoftGPU, FIX95CPU, rloew
SATA/AHCI/NVMe/LBA patches, HDA2.DLL, NUSB 3.6, and DOS helpers such as
XMGR, BURNMEM, SBEMU, UHDD and USBDOS. These entries default to lean
`link` mode. Cache or mirror remains opt-in.

`/apps`, `/apps/<os>`, `/paths/<os>` and `retronas-win-updates path <os>`
show the Modern Hardware Compatibility section.

```
retronas-win-updates ai-discover --os win98
retronas-win-updates watchlist
```

`ai-discover` calls `retronas-ai-lookup` (LiteLLM + SearXNG) across VOGONS,
MSFN, Reddit (`r/retrobattlestations`, `r/dosgaming`,
`r/vintagecomputing`), GitHub, and X, and prints suggested manifest JSON.
It never downloads files.

## Modern-Hardware Experimental Watchlist

Page: `http://<retronas-ip>:8115/watchlist`

JSON: `http://<retronas-ip>:8115/watchlist.json`

```
retronas-win-updates watchlist
retronas-win-updates watchlist --os win98
```

Watchlist entries are marked `experimental` and store links/status only:

- `aurora-silicon/Glass9x` + `AuroraCsm`: native Windows 95 / 98 SE / ME
  on Apple Silicon
- `Glass XP` and `Glass 7` sibling watchlist entries
- Marcos Saraiva (`@msaraivaf` / `github.com/mrsaraiva`):
  `MS-DOS 6.22 on aarch64` and `Mindows`
- `ReBIOS` (`github.com/ReBIOS-Project/ReBIOS`): GPL-2.0 CSMWrap
  replacement for regular x86 PCs. Recreates a legacy BIOS so DOS,
  Windows 3.x, 98, ME, NT 4.0, 2000, and XP can boot on 64-bit
  UEFI-only machines.

RetroNAS never bundles these projects and never links leaked OS source.

### ReBIOS setup notes

Links only. Get the current files from the
[ReBIOS repository](https://github.com/ReBIOS-Project/ReBIOS) and the
[releases page](https://github.com/ReBIOS-Project/ReBIOS/releases).
RetroNAS does not download, bundle, or mirror ReBIOS, and has not
tested it on real hardware. The project is young and changing quickly.

- License: GPL-2.0. Drop-in replacement for CSMWrap.
- Firmware: 64-bit x86 UEFI only. There is no 32-bit EFI build.
- CPU: Intel VT-x with EPT and unrestricted guest, or AMD-V with
  nested paging. Enable virtualization in firmware.
- IOMMU: Intel VT-d or AMD-Vi must be enabled.
- Secure Boot: leave it off unless you self-sign the EFI application.
- Ventoy is not supported.
- Deploy: copy `rebios.efi` to `/EFI/BOOT/BOOTX64.EFI` on a FAT
  partition of the OS drive, or write `rebios-usb.img` to its own USB
  stick and boot that stick in UEFI mode.
- Graphics: does not run with Intel Broadwell integrated graphics, or
  with some Ironlake-era ones (Arrandale, and Clarkdale when firmware
  sets up no shadow GTT for VT-d). Sandy Bridge integrated graphics
  can start, but Linux i915 / Xorg may crash because ReBIOS hides
  VT-d from the OS.
- Windows NT 4.0 may need `cpuid_limit = true` in `rebios.ini`.
- Old Windows may still need its own drivers after it boots.

Typical order: service pack → IE / TCP-IP stack → root certs →
Legacy Update or Windows Update Restored → optional WSUS Offline.

## Opt-in sync

```
retronas-win-updates sync --os win95 --dry-run
retronas-win-updates sync --os all
```

Reads `/etc/retronas/win-updates-sources.json`. Each item may set `url`,
`sha256`, and `dest`. Downloads use `curl -C -` (resume). Empty URLs are
skipped. Those entries say **supply your own file**. Copy a licensed file into
the OS folder. If `retronas-ai-lookup` is installed, sync can ask it for a missing
archived URL. After a real sync the landing page, manifests, and share are
refreshed.

Menu: **legacy-winupdate → Sync Updates**.

## Slipstream an install disc

This makes a new bootable ISO from a Windows disc you already own.
The original image is never changed.

Supported targets: Windows XP and Windows 2000, 32-bit only.
Windows Server 2003 is experimental. Use `--experimental` for that.

What an earlier hand test proved on Debian 13 amd64, in QEMU:

- XP Professional volume license, no service pack, plus SP3, integrated and booted.
- AHCI and NVMe text-mode drivers on that SP3 disc. Setup then saw a disk it could not see before.

A later check used real XP, 2000 and 2003 discs for driver insertion and ISO rebuild.
That check is not the same as running this tool's Wine step.

The tool's own Wine service pack step has not yet been run on a real disc.

Still untested:

- A full install to the desktop
- A full NVMe install
- Real hardware
- Wired network drivers on the disc

The disc gets a service pack and install-critical drivers only:
storage (AHCI, NVMe), wired network, and optional setup blockers such as xHCI.
Graphics, sound, and Wi-Fi stay on the driver share.
Single hotfixes are not integrated. They crashed under Wine.

You supply the service pack and driver packages.
RetroNAS does not bundle Microsoft or vendor files.
Driver links show the license and an unofficial, unsigned label.
Default is link mode.

Proven storage packages, unofficial and unsigned:
- AHCINT 1.8: https://github.com/Retro-Driver-Consortium/rdc-ahciwin/releases/download/v1.8/AHCINT-v1.8.zip
  SHA-256 `97b543180ab806b651b44238642f4cce2eebca9d121d3cd990bc88959715edb4`
- RDC NVMe 3.6: https://github.com/Retro-Driver-Consortium/rdc-nvmewin/releases/download/v3.6/rdc-nvmewin-3.6.zip
  SHA-256 `4a1ca32eaa58d3513d050591cf2111aaa8b5e5fbe8169383a1e92fb245e56776`

Unpack the package and point `--driver` at the folder that contains `txtsetup.oem`.

Menu: **legacy-winupdate → Slipstream Status**.
Turn tools on with **legacy-winupdate → Enable Slipstream**.
That installs Wine, 32-bit Wine, xorriso and 7z. It is not installed by default.
ARM and other non-x86 machines cannot run this. Wine is not run as root.

```
retronas-win-slipstream enable-tools
retronas-win-slipstream identify /path/to/your.iso
retronas-win-slipstream build /path/to/your.iso --sp /path/to/sp.exe --driver /path/to/ahci --out /path/to/updated.iso --dry-run
retronas-win-slipstream build /path/to/your.iso --sp /path/to/sp.exe --driver /path/to/ahci --out /path/to/updated.iso
```

The tool refuses a disc that is 64-bit, the wrong language for the service pack,
already at that service pack, or not Windows 2000 / XP.
It also refuses a service pack for a different Windows version, a file whose
Windows version cannot be identified, and a file that is not a service pack.
The Windows 2000 Update Rollup is not a service pack.
It never looks for, prints, or inserts a product key.
Stock discs often carry an `I386/UNATTEND.TXT` template.
If that template or a `WINNT.SIF` answer file is present, the contents are not shown.
If a known driver zip does not match the recorded SHA-256, the tool warns and continues.

The rebuilt ISO keeps the disc volume label, marker files, hyphens in names,
and the disc's own boot image and load size.
It uses plain ISO 9660, with no version suffixes.

## Driver share

After Windows is installed, use the driver share.

```
windows/updates/drivers/
  DOS/ WIN3X/     8.3 folders: GRAPHICS SOUND NETWORK CHIPSET RUNTIME WRAPPERS
  WIN9X/ WINNT4/ WIN2000/ WINXP/ WIN2003/ VISTA/ WIN7/ WIN8/ WIN10/
                  Graphics, Sound, Network, Chipset, Runtimes, Game wrappers
```

Each OS folder has a short README with install order.
Default is a link file, not a stored copy.
You can add a local copy if the license allows it.

R. Loew PATCHMEM, PATCH137 and TRIM are link only.
Those licenses forbid shared-network copies.

Old clients can use HTTP on port 8115, FTP, or the existing `win-updates` share.
This module does not change Samba security for the rest of the NAS.
Stock XP and 2000 need SMB1. RetroNAS Samba already allows that on this share.

Menu: **legacy-winupdate → Driver Share**.

HTTP: `http://<retronas-ip>:8115/drivers/`

## Sharing

- HTTP/1.0 `:8115` (firewalld service `retronas-winupdate`, retro + modern zones)
- Samba `[win-updates]` (guest-friendly by default, 8.3 mangling on)
- FTP: `ftp://<retronas-ip>/windows/updates/` when ProFTPD is installed

## Options

```
retronas_win_updates_host: "0.0.0.0"
retronas_win_updates_port: 8115
retronas_win_updates_path: "/data/retronas/windows/updates"
retronas_win_updates_advertise: ""
retronas_win_updates_guest: true
retronas_win_updates_sources: "/etc/retronas/win-updates-sources.json"
```

## Lean storage

Default mode is **`link`**: files that are still available online are not copied
onto the RetroNAS disk. The HTTP/1.0 server offers `/proxy/<id>` (and the usual
`/<os>/<filename>` path) and fetches the upstream URL, including HTTPS, then
returns plain HTTP to vintage clients.

| Mode | Behaviour |
| --- | --- |
| `link` | Default. Serve `[ONLINE LINK]` via HTTP passthrough. No local copy. |
| `cache` | On-demand LRU cache. `max_cache_mb` (default 2048) evicts oldest unpinned files. |
| `mirror` | Keep synced files locally. |

```
# /etc/retronas/win-updates.conf
WIN_UPDATES_STORAGE="link"
WIN_UPDATES_MAX_CACHE_MB="2048"
# WIN_UPDATES_STORAGE_WINXP="mirror"
```

```
retronas-win-updates storage
retronas-win-updates prune
retronas-win-updates sync --os winxp --link-only
retronas-win-updates sync --os winxp --mirror --max-mb 512
retronas-win-updates pin IE8XP
retronas-win-updates evict IE8XP
```

`/` and `/paths` label each step `[LOCAL]`, `[CACHED]`, `[ONLINE LINK]`, or `[MISSING]`.
You can always download and host a pack locally with `sync --mirror` or `pin`.

Tests: `tests/test-win-updates.sh`, `tests/test-win-slipstream.sh`, and `scripts/maint/tests/test-firewalld-multinic.sh`.
