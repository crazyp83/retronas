# Classic Mac and Legacy macOS Software Update Server

The *Install* menu entry *mac-updates* (index `130`) turns RetroNAS into a
local Software Update server for every Macintosh OS era from System 1 through
macOS 10.15 Catalina. Apple's public update servers for these releases are
offline or unreachable from vintage clients. This module lists those
updaters and serves them with the tools those Macs already have. The default
storage mode is `link`, so online files are proxied and not stored on disk.

RetroNAS does **not** include, ship, or automatically download copyrighted
Apple software. Drop files you own into the repository, import them, or opt
in to `sync`.

## Lean storage

Default storage mode is `link`. Updaters that are still available online are
listed as `[ONLINE LINK]` and fetched through RetroNAS over plain HTTP/1.0.
Classic browsers, Mac OS 9 Software Update, and older OS X `.sucatalog`
clients never need the origin TLS, and the files are not stored on disk.

Set the mode globally in `/etc/retronas/mac-updates.conf` or per OS:

```
STORAGE_MODE=link
MAX_CACHE_MB=2048
#STORAGE_MODE_macos9=mirror
#STORAGE_MODE_system7=cache
```

| Mode | Behaviour |
| --- | --- |
| `link` | Default. Proxy or link online files. Zero extra disk use |
| `cache` | Download on first request into an LRU cache capped by `MAX_CACHE_MB`. Oldest unpinned files are evicted when the cap is reached |
| `mirror` | Host files locally, including on the `[Mac Updates]` AFP share |

You can always choose to download and host a specific era or updater:

```
retronas-mac-updates sync --os macos9 --max-mb 512
retronas-mac-updates pin macos922
retronas-mac-updates evict macos922
retronas-mac-updates storage
retronas-mac-updates prune
```

The portal and path planner badge every file as `[LOCAL]`, `[CACHED]`, or
`[ONLINE LINK]`.

## Repository layout

Under `{{ retronas_path }}/apple/updates` (default `/data/retronas/apple/updates`):

| Folder | Contents |
| --- | --- |
| `system1-5/` | System 1.x-5.x disk images and Finder updates. `numbered/` is the 68k / FloppyEmu drag-and-run folder |
| `system6/` | System 6.0.x through 6.0.8, MultiFinder, AppleShare. `numbered/` is the System 6 auto-order folder |
| `system7/` | 7.0.1, 7.1, 7.5, 7.5.3, 7.5.5, 7.6.1, Open Transport, AppleShare Client, StuffIt Expander |
| `macos8/` | 8.0, 8.1, 8.5, 8.5.1, 8.6, CarbonLib, QuickTime |
| `macos9/` | 9.0, 9.0.4, 9.1, 9.2.1, 9.2.2, Open Transport, CarbonLib, QuickTime, USB/FireWire |
| `macosx/` | Combined drop for Mac OS X 10.0-10.6 combo updaters and `.pkg` / `.dmg` files |
| `macosx-10.0/` … `macosx-10.5/` | Cheetah through Leopard combo, security, and TLS root updates |
| `macosx-10.6/` … `macosx-10.11/` | Snow Leopard through El Capitan |
| `macos-10.12/` … `macos-10.15/` | Sierra through Catalina |
| `catalogs/` | Generated Apple `.sucatalog` feeds |
| `clients/` | Auto-updater AppleScript, CatalogURL `.command` helpers, `rn-mac-update.sh` |

Accepted names include `.smi`, `.img`, `.sit`, `.bin`, `.hqx`, `.dmg`, and `.pkg`.

## AFP and HTTP

When Netatalk is installed, the installer adds a clean `[Mac Updates]` volume
that points at the repository and keeps resource forks / Type-Creator metadata
(`ea = ad` on Netatalk 3/4, `usedots` on Netatalk 2). Mount it from the
Chooser or AppleShare.

The lightweight server `retronas-mac-updates.service` speaks plain HTTP/1.0
on TCP **8116** by default (`retronas_mac_updates_port`). The portal at
`http://<retronas-ip>:8116/` is HTML 3.2 with no JavaScript, so Netscape, IE,
iCab, and Classilla on 68k and PPC Macs can browse and download.

HTTP strips Macintosh resource forks. Prefer AFP for `.smi` / installer
applications. If you must use HTTP, keep MacBinary (`.bin`) and unpack with
StuffIt Expander on the Mac. Pair Linux-side unpacking with ResFork so
Type/Creator and resource forks survive.

## Classic Mac OS updater chains

Install in this order. Do not skip a required combo/update step.

| Start | Chain |
| --- | --- |
| System 1-5 | Latest System 5 disk, then System 6.0.8 |
| System 6.0 | 6.0.8, MultiFinder, AppleShare |
| System 7.5 | 7.5.3, then 7.5.5. 7.5.3 is a full install; 7.5.5 is an update on top of 7.5.3 or 7.5.4 |
| System 7.5.3 | 7.5.5 |
| Mac OS 8.0 | 8.1 |
| Mac OS 8.5 | 8.5.1, then 8.6 |
| Mac OS 9.0 | 9.0.4, then 9.1, then 9.2.1, then 9.2.2 |

68k Macs max out at Mac OS 8.1. PowerPC is required for 8.5 and later.
PowerPC G3/G4 machines should apply the machine firmware update before
Mac OS 9.2 or Mac OS X.

Recommended add-ons, when you have them:

- Open Transport on System 7.5.x
- AppleShare Client and StuffIt Expander on System 7
- CarbonLib and QuickTime on Mac OS 8.6-9.2.2
- USB Adapter Card Support and FireWire Support on early USB/FireWire Macs

The Upgrade Path Planner prints the same chain:

```
retronas-mac-updates path 7.5 --arch 68k
retronas-mac-updates path 9.0 --arch ppc
retronas-mac-updates path 10.4 --arch ppc
```

The HTML 3.2 page `http://<retronas-ip>:8116/paths` lists every starting
version with `[LOCAL]`, `[CACHED]`, `[ONLINE LINK]`, or `[MISSING]` badges
and download links.

## Required utilities and recommended apps

Each OS era has a curated catalog:

```
retronas-mac-updates apps macos9
retronas-mac-updates apps 10.4
retronas-mac-updates apps system6 --lookup
```

`http://<retronas-ip>:8116/apps` is the HTML 3.2 catalog. Required utilities
are part of the auto-updater. Recommended everyday and maintenance apps are
listed with a short description and a `[LOCAL]`, `[CACHED]`, or
`[ONLINE LINK]` badge. Lean storage still applies: `link` proxies the file,
`cache` stores it on first request, and `pin` / `sync` host it locally.
When a catalog URL is empty and `/opt/retronas/bin/retronas-ai-lookup` is
installed, `apps --lookup` asks that helper for a public archive URL.

| Era | Required | Recommended |
| --- | --- | --- |
| System 1-6 | Disk Copy 4.2, StuffIt Expander 4, AppleShare | ResEdit, TeachText / MacWrite, Disinfectant, SCSIProbe |
| System 7 / Mac OS 8 / 9 | StuffIt Expander, Disk Copy 6.3.3, ShrinkWrap, Open Transport, CarbonLib, QuickTime, USB/FireWire | Classilla / iCab, Fetch / Anarchie, BBEdit Lite, GraphicConverter, SoundJam MP / Audion, ResEdit, Conflict Catcher / Extension Overload, TechTool / Disk First Aid, ClarisWorks |
| Mac OS X 10.0-10.15 | The Unarchiver, root/TLS certificate updates, Command Line Tools | OnyX for that release, Carbon Copy Cloner, VLC, TenFourFox / AquaFox / InterWebPPC, Cyberduck, AppCleaner, CoconutBattery, MacPorts / Tigerbrew |

## Modern Hardware Compatibility

These catalog entries use category `modern-hardware` and default to lean
`link` mode. Cache, pin, or mirror them only when you want a local copy.
`/apps` and `/paths` list them with `[LOCAL]`, `[CACHED]`, or `[ONLINE LINK]`.

Mac OS 9 on Power Mac G4 MDD / FW800, Mac mini G4, G3 B&W, and G4 Sawtooth:

- `MacOS9-USB2-EHCI` — UnexpectedBomb USB 2.0 Hi-Speed mass storage, including built-in USB 2.0 ports on G4 MDD FW800 with no PCI card. Includes `USB2_MDD_G4_FW800_ROM.hqx` and `MDD_G4_EHCI_Ext.bin`, plus Mac mini G4, MDD+PCI, and B&W G3 ROM variants
- `MacOS9-Airport-Extreme` — 802.11g AirPort Extreme with WPA2 on G4 MDD FW800 / BCM4306
- `MacOS9-Bluetooth` — Bluetooth HID keyboards and mice on Mac OS 9.2.2
- MacOS9Lives Universal 9.2.2 and `Mac_OS_9.2.2_Unsupported_G4s.iso` (CPU Software 5.9 + iMic modified Mac OS ROM 10.2.1). Unsupported G4 Model IDs: `PowerMac3,6` FW800 MDD; `PowerMac10,1`/`10,2` Mac mini G4; `PowerMac6,4` eMac; `PowerMac6,1`/`6,3` iMac G4; `PowerBook6,3`/`6,5`/`6,7` iBook G4; `PowerBook5,1`–`5,4` and `6,1`/`6,2`/`6,4`/`6,8` PowerBook G4 Al
- `OS9Forever` (`OS9 Helper`) — unlocks Mac OS 9.2.1/9.2.2 on Old World PCI Power Macs capped at 9.1 (Power Mac 7200–9600, Beige G3, PowerBook Wallstreet, and clones)
- Mac mini G4 ROM (ELN / MacOS9Lives v9) and iBook G4 ROM (darthnVader + Mobility Radeon 9200)
- UnexpectedBomb: `MacOS9-FW800-FireWire`, `MacOS9-Sleep-Assistant`, `MacOS9-G4-CPU-Temp`, `MacOS9-SiI3512-eSATA`, `G4-Mac-Mini-Audio`, `G4-Mac-Mini-VBL-Fix`
- SpeedTools ATA Hi-Cap for IDE disks larger than 128 GB
- SATA PCI drivers for Sil3112 / Sil3132, Sonnet Tempo SATA, and FirmTek SeriTek/1S2
- BlueSCSI / ZuluSCSI utilities
- OpenGL 1.2.4, Apple USB Adapter Card Support 1.4.1
- ATI Displays / Radeon 9000/9200 and NVIDIA GeForce4 MX/Ti drivers

Do **not** use the irreversible FW400 BootROM downgrade. Use patched Mac OS
ROMs instead.

68k System 6 / 7: Clarice, plus the BlueSCSI / ZuluSCSI toolbox.

Mac OS 9 also lists AppleShare Client 3.9.2 for AFP over TCP/IP with
Netatalk 4, Drive Setup 1.9.2 for FireWire disks, Drive Setup 2.0.7 for
internal ATA, Disk Copy 6.5b13, Virtual CD/DVD-ROM Utility, Thursby DAVE
for SMB alongside AFP, QuickTime 6.0.3, Lido 7.56, Roxio Toast Titanium
5.2.1, FileTyper, Snitch, DiskWarrior 2.1.1, TomeViewer, and SoundApp 2.7.3.

Keep resource forks intact: prefer `.bin` / `.sit` archives, or
ResFork-unpacked files on a Netatalk 4 share.

## AI discover

```
retronas-mac-updates ai-discover --os macos9
```

When `/opt/retronas/bin/retronas-ai-lookup` is installed, this queries
LiteLLM + SearXNG across 68kMLA, MacOS9Lives, TinkerDifferent, Macintosh
Garden, and Reddit `r/VintageApple`. It prints suggested manifest JSON
entries and never downloads files. `/apps` notes the same helper.

## Machines with no Software Update control panel

System 6, System 7, and Mac OS 8.0-8.6 never had a working Software Update
control panel. RetroNAS serves ordered plain-text manifests:

```
http://<retronas-ip>:8116/api/manifest/system7.txt
```

Line format:

```
STEP|ID|FILENAME|BYTES|SHA256|TITLE|TIER|CATEGORY
```

`TIER` is `required` or `recommended`. `CATEGORY` is `system-update`,
`utility`, `everyday`, or `maintenance`. Auto-updater manifests include
required system updates and required utilities. Recommended apps stay on
the `/apps` page so they are not forced onto every Mac.

### System 7.5+ and Mac OS 8

Copy `RetroNAS-Auto-Updater.applescript` from the AFP volume root or
`/clients/`. The script:

1. Reads `system attribute "sysv"`
2. Loads `/manifests/<os>.txt` from the `[Mac Updates]` volume
3. On Mac OS 8.6+, can fall back to HTTP via URL Access Scripting
4. Compares against the `RetroNAS Installed Updates` receipt in Preferences
5. Copies missing updaters to `Desktop:RetroNAS Updates`
6. Opens the next updater

Run it again after each reboot until the chain is complete.

### System 6 and earlier

System 6 predates AppleScript. Mount `[Mac Updates]`, read
`READ_ME_SYSTEM6.txt`, and run the numbered folder in order:

```
system6/numbered/01_...
system6/numbered/02_...
system1-5/numbered/01_...
```

## Mac OS 9 built-in Software Update

Mac OS 9's Software Update control panel talks HTTP to Apple hosts such as
`swscan.apple.com` and `swquery.apple.com`. RetroNAS answers those
scan/query paths on the same HTTP/1.0 server:

- `/scanningpoints/scanningpoint.xml`
- `/scanningpoints/scanningpointX.xml`
- `/WebObjects/SoftwareUpdatesServer` (GET and POST)
- `/content/scan/`
- `/content/catalogs/macos9.sucatalog`

To make **Update Now** reach RetroNAS:

1. Point LAN DNS for `swscan.apple.com` and `swquery.apple.com` at the
   RetroNAS IP (UniFi: Settings → Networks → DHCP → DNS, or a local DNS
   host override).
2. Mac OS 9 URL Access uses TCP 80. Either set
   `retronas_mac_updates_port: 80` if port 80 is free, or redirect TCP 80
   to 8116, or set `retronas_mac_updates_port80: true` to open TCP 80 in
   firewalld and put a reverse proxy in front.
3. Retro Web Proxy Hub / MacProxy can rewrite those Apple hostnames to
   `http://<retronas-ip>:8116/`.

If the control panel still cannot parse a modern catalog, download the
cached 9.x updater from the portal or AFP volume and run it by hand.
Macintosh Garden and Apple Legacy Recovery mirrors are the usual sources
for the original packages.

## Mac OS X 10.2-10.6 Software Update

RetroNAS writes standard Apple plist `.sucatalog` files from the local
cache:

- `/content/catalogs/index.sucatalog` (unified)
- `/content/catalogs/10.2.sucatalog` … `10.6.sucatalog`
- `/content/catalogs/others/index-leopard.merged-1.sucatalog` (10.5)
- `/content/catalogs/others/index-leopard-snowleopard.merged-1.sucatalog` (10.6)

On the Mac:

```
sudo defaults write /Library/Preferences/com.apple.SoftwareUpdate CatalogURL http://<retronas-ip>:8116/content/catalogs/index.sucatalog
```

Then open Apple Menu → Software Update, or run `sudo softwareupdate -l`.

Downloadable helpers:

- `http://<retronas-ip>:8116/clients/set-catalog.command`
- `http://<retronas-ip>:8116/clients/reset-catalog.command`

`client-info` prints the same one-line Terminal command with the detected
RetroNAS IP.

10.5 and 10.6 can also use the matching `others/` catalog names if you
prefer the historical Apple paths.

## Mac OS X 10.0-10.1 and 10.7-10.15

10.0 and 10.1 predate reliable CatalogURL support. Use AFP or HTTP to copy
the combo updater, or run `rn-mac-update.sh`.

10.7 through 10.15 can still use CatalogURL on many installs. Apple
deprecated custom CatalogURL in macOS 11 Big Sur and later. The helper

```
http://<retronas-ip>:8116/clients/rn-mac-update.sh
```

detects `sw_vers`, optionally sets CatalogURL, downloads the matching
manifest, and installs cached `.pkg` files with `installer` or mounts
`.dmg` combo updaters. That path works across 10.0-10.15.

Per-version catalogs also exist for 10.7-10.15:

```
/content/catalogs/10.7.sucatalog
...
/content/catalogs/10.15.sucatalog
```

## Sync

`sync` is opt-in. It reads `/etc/retronas/mac-updates-sources.json`,
downloads with `curl -C -` (resume), checks `sha256` when the manifest
lists one, and runs `rebuild-catalog` afterwards.

```
retronas-mac-updates sync --os all --dry-run
retronas-mac-updates sync --os macos9
retronas-mac-updates sync --os macosx-10.4
retronas-mac-updates sync --os macos-10.15
retronas-mac-updates sync --os macos9 --max-mb 512
```

`--os` accepts every repository folder name plus `all`. Edit the JSON to
add mirrors or `file://` URLs. When a URL is missing and
`/opt/retronas/bin/retronas-ai-lookup` is installed, sync asks the shared
AI lookup helper for archived Apple updater URLs.

*Install > mac-updates > Sync Updates* runs the same helper interactively.

## Helper CLI

```
/opt/retronas/bin/retronas-mac-updates status
/opt/retronas/bin/retronas-mac-updates list
/opt/retronas/bin/retronas-mac-updates import macos9 /path/to/Mac_OS_9.2.2_Update.smi.bin
/opt/retronas/bin/retronas-mac-updates rebuild-catalog
/opt/retronas/bin/retronas-mac-updates verify
/opt/retronas/bin/retronas-mac-updates client-info
/opt/retronas/bin/retronas-mac-updates storage
/opt/retronas/bin/retronas-mac-updates prune
/opt/retronas/bin/retronas-mac-updates pin macos922
/opt/retronas/bin/retronas-mac-updates evict macos922
/opt/retronas/bin/retronas-mac-updates apps macos9
/opt/retronas/bin/retronas-mac-updates ai-discover --os macos9
```

Menu wrapper: `/opt/retronas/scripts/mac-updates.sh`.

## Firewall

TCP 8116 is opened in the retronas-retro and retronas-modern firewalld
zones when those zones exist, including multi-NIC / VLAN layouts.

## Tests

```
scripts/maint/tests/test-mac-updates.sh
tests/test-mac-updates.sh
scripts/maint/tests/test-firewalld-multinic.sh
```
