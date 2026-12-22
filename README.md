![logo](dist/retronas-logo.png)
# RetroNAS

## Project Information
* [Status](https://github.com/retronas/retronas/wiki/Status)
* [About](https://github.com/retronas/retronas/wiki/About)
* [HowTo](https://github.com/retronas/retronas/wiki)
* [Contributing](https://github.com/retronas/retronas/wiki/Contributing)
* [Thanks and Credits](https://github.com/retronas/retronas/wiki/Credits)

## WARNINGS
* [SECURITY](https://github.com/retronas/retronas/wiki/SECURITY-WARNING)
* [FILENAMES](https://github.com/retronas/retronas/wiki/Filenames)

## Community
* [Guides](https://github.com/retronas/retronas/wiki/Guides)
* [Coverage](https://github.com/retronas/retronas/wiki/Coverage)
* [Other Projects](https://github.com/retronas/retronas/wiki/Other-projects-and-sites)

## Docker
This fork can run RetroNAS in Docker on macOS, Linux, Windows, and NAS hosts. See [DOCKER.md](DOCKER.md) for Compose quick start, volumes, networking, and limitations.

## Optional: ROM import clean up

The ROM Import tool (`romimport`) never deletes anything by default. After an import you can
opt in to removing only the source files that were verified as imported, from the ROM Import menu
(*Preview Clean Up*, *Clean Up Imported Files*, *Import All and Clean Up*) or with
`romimport.sh -c` (import, then clean up), `-C` (clean up only) and `-n` (preview, delete nothing).
A file is only removed when its SHA256 (or, for a zip, every file inside it) matches the database
**and** the imported copy in the ROM folders exists with identical content. Anything unmatched,
partly matched or failed is kept, symlinks and empty files are never touched, and you must type
`DELETE` to confirm. Re-run the ROM Import *Install* option on an existing install to get the new options.

## Optional: ReplayOS

[ReplayOS](https://www.replayos.com/folders/) uses `roms/<system>`, `saves/<system>` and a flat `bios`
folder with its own system names (for example `nintendo_snes`, `sega_smd`, `arcade_fbneo`). The *Install*
menu entry *replayos* creates `<retronas_path>/replayos/{roms,saves,bios}` and a Samba share. Point ReplayOS
at the `replayos` folder over NFS (install the NFS server) or Samba.

NFS clients cannot follow symlinks that leave the mounted folder, so `replayos/roms/<system>` is not symlinked
to `roms/`. The files are **hardlinked** instead (no extra space, `roms` and `replayos` must be on the same
filesystem), by a daily timer or the *Run* menu option. Links are only added, a ROM you delete from `roms/`
stays in `replayos/roms` until you delete it there too. BIOS files go straight into `replayos/bios`. System
names come from the ReplayOS folder documentation. ReplayOS has no RetroNAS equivalent for `alpha_player` and
`native_games`, and its Naomi/Atomiswave (`arcade_dc`), NES/FDS, MSX/MSX2 and Neo Geo Pocket/Color systems
share a folder. Not tested on ReplayOS hardware yet.

## Optional: Multi-NIC / VLAN firewalld zones

The zoned networking preset (*Network > manual > firewalld-zoning*) was written for a Raspberry Pi with two NICs:
`eth0` is the `retronas-retro` zone and `wlan0` is the `retronas-modern` zone, and retro devices cannot reach the
modern LAN. On a VM or a box with more NICs (Proxmox / TrueNAS VMs with `ens18`, `ens19`, VLAN interfaces such as
`eth0.20`) you can now put **any number of interfaces in each zone** and add an optional management zone.

Nothing changes if you do not set anything: with the lists below left empty the two legacy variables
`retronas_net_retro_interface` and `retronas_net_modern_interface` are used exactly like before.

| Variable in `retronas_vars.yml` | Meaning |
| --- | --- |
| `retronas_net_retro_interfaces` | list of NICs / VLANs for `retronas-retro`, for example `["ens19", "ens19.20"]` |
| `retronas_net_modern_interfaces` | list of NICs / VLANs for `retronas-modern` |
| `retronas_net_mgmt_interfaces` | list of NICs / VLANs for the optional `retronas-mgmt` zone. A non-empty list enables the zone |
| `retronas_net_mgmt_exclusive` | `true`: `ssh` and `cockpit` are **only** open in `retronas-mgmt`, closed in retro and modern (default `false`) |

* `retronas-mgmt` allows `ssh` and `cockpit` only, and there is a `DROP` policy from `retronas-retro` to
  `retronas-mgmt` next to the existing retro to modern one, so retro devices can reach neither.
* With `retronas_net_mgmt_exclusive: false` (default) `ssh` and `cockpit` stay open in retro and modern as well, the
  management zone is simply one more place to reach them. Installers that open `ssh`/`cockpit` (OpenSSH, Cockpit)
  honour the setting when they are run later.
* An interface can only be in one zone. Names are checked (max 15 characters, `eth0`, `ens19`, `eth0.20`).
* DHCP and DNS (`dnsmasq-retro`, `dhcpcd`, the NetworkManager retro connection) still serve the **first** retro
  interface, it is copied to `retronas_net_retro_interface`. Other retro interfaces only get the firewall zone, give
  them their own DHCP if you need it.
* When the lists change, interfaces that are no longer configured are moved out of the retronas zones (firewalld puts
  them in its default zone).

The easy way is the menu item *Network > config > firewalld-zones* (`scripts/static/firewalld-zones-config.sh`). It
lists the live interfaces with their IP addresses, asks for the interfaces of each zone, writes the variables and
re-runs the firewalld zones playbook, which also re-applies the firewall rules of the services you already installed.
It **refuses to lock you out**: with exclusive ssh it checks that the interface of your current ssh session is a
management interface and that a management interface exists with an IP address. Use `--allow-lockout` only with
console access.

```
firewalld-zones-config.sh list
firewalld-zones-config.sh check --retro "ens19 ens19.20" --modern ens18 --mgmt ens20 --exclusive
firewalld-zones-config.sh set   --retro "ens19 ens19.20" --modern ens18 --mgmt ens20 --apply
firewalld-zones-config.sh reset --apply    # back to the classic two NIC layout
```

Tests: `PATH=/workspace/rnvenv/bin:$PATH scripts/maint/tests/test-firewalld-multinic.sh` (needs `ansible-playbook`).

## Optional: PXE boot

The *Install* menu entry *pxe* turns RetroNAS into a network boot server (PXE) for old PCs that have no
working disk. It installs `pxelinux`, `syslinux-common`, `syslinux-efi` and `dnsmasq` (same package names on
Debian 12 and 13), sets up `tftpd-hpa` if it is not there yet, and creates `<retronas_path>/pxe`.

**proxyDHCP, your router stays in charge.** `dnsmasq` runs with `dhcp-range=<your network>,proxy` and
`port=0`. It never hands out IP addresses and has no DNS server, so it cannot fight with your router,
`systemd-resolved` or another DHCP server. The PC gets its address from your router as usual and `dnsmasq`
only adds "boot file `pxe/pxelinux.0` from this server" (BIOS) or `pxe/efi64/syslinux.efi` (UEFI x64). The
settings are in `/etc/dnsmasq.d/retronas-pxe.conf` (it is not overwritten when you run the installer again).
The network is detected from the default route, set `retronas_pxe_network` in `retronas_vars.yml` to override it.
This cannot run next to *dnsmasq-retro* (both need UDP 67), the installer stops with a message if that is installed.
With the RetroNAS firewalld zones, UDP 67, 69 and 4011 are opened in the retro zone only.

| Folder (under your RetroNAS path) | What it is for |
| --- | --- |
| `pxe/images` | drop your boot disks here: `.img` / `.ima` floppy or disk images, `.iso` CD images |
| `pxe/pxelinux.cfg/default` | the boot menu, yours to edit (never overwritten) |
| `pxe/pxelinux.cfg/images.cfg` | generated entries for `pxe/images` |
| `pxe/` and `pxe/efi64/` | PXELINUX, `memdisk`, `syslinux.efi` and the menu modules, copied from the Debian packages |

The images folder is the Samba share `pxe` (and is also inside the main `retronas` share), so you can copy
files to it from a Mac or PC. After adding or removing images run *PXE boot > Rebuild Boot Menu*
(or `/opt/retronas/scripts/pxe-rebuild-menu.sh`). It writes one menu entry per file, sub folders are fine.
File names may only use letters, numbers and `. _ - +` (PXELINUX cannot handle spaces), other files are skipped
with a warning. An optional `<image>.opts` file next to an image holds extra `memdisk` options such as `floppy`,
`harddisk` or `raw`. The menu boots the local disk after 10 seconds.

Notes: `memdisk` loads the whole image into RAM and only works on BIOS (legacy) PCs, so an ISO must fit in the
memory of the client. UEFI clients get the menu too but cannot boot `memdisk` images. No boot images are
included, copy your own FreeDOS, MS-DOS or Windows 98 boot disk images into `pxe/images`.

## Optional: Samba + Netatalk interoperability

By default Netatalk 3/4 stores Mac metadata with `ea = sys`. To share the RetroNAS
volume over both AFP and SMB without clobbering Finder info and resource forks, set
`retronas_netatalk_samba_interop: true` in `ansible/retronas_vars.yml` (default
`false`) and re-run the Samba and Netatalk installers. It sets `ea = samba` in
Netatalk and enables `vfs objects = catia fruit streams_xattr` (plus matching
`fruit:`/`streams_xattr:` options) in the Samba RetroNAS share.

**Warning:** `ea = sys` and `ea = samba` metadata are not compatible and there is no
automatic conversion. Enable this before putting data on the volume, or migrate by
copying files between volumes with an AFP client. See the
[Netatalk manual](https://netatalk.io/manual/en/Configuration.html).

## Optional: ROM import, DAT mode (igir)

The classic ROM Import tool matches ROMs against the SmokeMonster SMDB files. Those are no longer
updated (most were last touched in 2024), so there is a second, optional mode built on
[igir](https://igir.io/) and the standard No-Intro, Redump and TOSEC DATs. It lives in the ROM Import
menu as *DAT Mode (igir)*. Both modes can be used side by side, they do not share any files.

Install it from *DAT Mode (igir)* > *Install*. This downloads the igir release binary (pinned version,
checksum verified, no Node.js needed) into `/opt/retronas/bin/igir`, creates the folders below and
installs `/opt/retronas/scripts/romimport-dat.sh`.

| Folder (under your RetroNAS path) | What it is for |
| --- | --- |
| `romimport/input` | drop your ROMs here (archives, loose files, subfolders are fine) |
| `romimport-dat/dats/libretro` | DATs downloaded from [libretro-database](https://github.com/libretro/libretro-database), cached so later runs work offline |
| `romimport-dat/dats/custom` | your own DATs (see below) |
| `romimport-dat/reports` | CSV reports from the dry run and the Hasheous lookup |
| `roms/<system>` | output, one folder per RetroNAS system |

The DAT cache is kept outside `romimport/` on purpose: the SMDB tool scans that folder recursively and
would hash every DAT.

```
romimport-dat.sh                 # copy matching ROMs for every system
romimport-dat.sh -s sega/saturn  # one system (ids from -l)
romimport-dat.sh -1              # 1G1R: one game per title (USA, World, Europe, Japan; English)
romimport-dat.sh -m link         # hardlink instead of copy (same filesystem only)
romimport-dat.sh -t              # test: check the input folder against the DATs, writes nothing
romimport-dat.sh -n              # dry run: found/missing CSV report per system, writes no ROMs
romimport-dat.sh -u              # refresh the DATs first (-U: refresh only, -O: never use the network)
romimport-dat.sh -a              # use every mapped DAT (adds TOSEC and libretro DATs) not just the best one
romimport-dat.sh -V              # re-read written files and verify them
```

Source files are never deleted or changed, there is no clean up option in this mode. DATs are downloaded
the first time a system needs them. By default each system uses No-Intro plus Redump, falling back to TOSEC,
then to the libretro curated DATs. `ansible/retronas_romimport_dat.yml` maps 134 RetroNAS systems to 160
libretro-database DATs (every file name verified against the repository).

**Your own DATs.** Put `.dat`/`.xml`/`.zip` DATs in `romimport-dat/dats/custom`:

* `custom/<system id>/*.dat` is used for that system, for example `custom/nintendo/switch/` or
  `custom/mame/mame/`. This works for systems that have no libretro DAT.
* `custom/*.dat` named like a libretro DAT replaces it (a trailing date such as
  `(20260101-000000)` is ignored), for example a fresh No-Intro "Nintendo - Game Boy (20260101-000000).dat".
* any other DAT in `custom/` is sorted by igir's own console detection into the matching `roms/<system>`
  folder. If nothing is written, move it into `custom/<system id>/`.

**Identify unknown files online (Hasheous, optional).** Homebrew, ROM hacks, translations and niche systems are
often in no local DAT. `romimport-dat.sh -H` looks the files in `romimport/input` up in
[Hasheous](https://hasheous.org), the free hash database RomM uses too (no account, no API key).

* **Strictly opt-in and online only.** RetroNAS never calls Hasheous unless you run this. `-H` needs the internet
  and cannot be combined with `-O`. The menu item (*DAT Mode (igir)* > *Identify Unmatched (Hasheous)*) explains
  what is sent and asks before it starts.
* **Only checksums leave your box.** MD5, SHA1 and CRC32 of each file are sent, never file names or the files themselves.
  Single-file `.zip` and `.gz` archives are hashed on the inside. Multi-file zips, 7z/rar, empty files and
  non-ROM files (`.cue`, `.txt`, `.dat`, images...) are skipped.
* **Only unmatched files by default.** Files that a local DAT (cached libretro DATs and your `dats/custom`) already
  matches are not looked up. `-A` looks up everything.
* **Polite.** One request per second by default, a cap of 500 lookups per run, timeouts, retries, and it stops cleanly
  when Hasheous is rate limiting or unreachable. Tune with `HASHEOUS_DELAY`, `HASHEOUS_TIMEOUT`, `HASHEOUS_MAX_LOOKUPS`;
  `HASHEOUS_API_URL` points it at another Hasheous server (default `https://hasheous.org`).
* **Read only.** Source files are never moved, changed or deleted and nothing is written to `roms/`. The result is
  printed and written to `romimport-dat/reports/hasheous-lookup.csv` (file, hashes, game title, platform, DAT sources
  such as No-Intro, Redump, TOSEC or RetroAchievements, and the suggested RetroNAS system folder when the platform maps).
  To import what was identified, add its DAT to `dats/custom` and run the normal import.

```
romimport-dat.sh -H              # look up the files no local DAT matches (online, opt-in)
romimport-dat.sh -H -A           # look up every file
HASHEOUS_DELAY=2 romimport-dat.sh -H
```

Notes:

* The libretro DATs have no parent/clone data, igir works titles out from the names for 1G1R. DATs with
  real parent/clone data (No-Intro "Parent-Clone" DATs) in `custom/` give better results.
* libretro Redump DATs list the data tracks only, without `.cue`/`.gdi` sheets. For complete disc sets put an
  official Redump DAT in `custom/`.
* Arcade (MAME, FBNeo, HBMAME, Neo Geo) is not mapped: the libretro MAME and FBNeo DATs are old and arcade sets
  have to match your emulator version. Use a current DAT in `custom/`.
* RomM verifies and fetches metadata on its own. Keep Hasheous, IGDB, SteamGridDB and RetroAchievements enabled
  in RomM, the *RomM* Install menu entry exposes `roms/` to it. Importing with DATs first just means the files
  RomM scans already carry their verified No-Intro/Redump names.
