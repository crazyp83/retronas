![logo](dist/retronas-logo.png)
# RetroNAS

## What's New in This Active Fork (`crazyp83/retronas`)

This repository is an **independent personal fork** of
[retronas/retronas](https://github.com/retronas/retronas). Upstream RetroNAS is
the original project; please credit and support those maintainers. This fork
keeps the same MIT license and menu-driven installer, and adds a large set of
modules for current retro LAN setups.

Project site: **[https://crazyp83.github.io/retronas/](https://crazyp83.github.io/retronas/)**
— searchable catalog of every Install menu module, Quick Start guides, and
companion tool links.

### Highlights

* **All-era update hubs** — Classic Mac / legacy macOS (`mac-updates`, TCP 8116),
  Legacy Windows Update Mirror (`legacy-winupdate`, TCP 8115), Universal Legacy
  OS Update Hub (`legacy-os-updates`, TCP 8117)
* **Install Media & Universal NetBoot Hub** — `install-hub` with Mac NetBoot
  Matrix and OS Media Finder, plus PXE bootstrap kits
* **Retro Web Proxy Hub** — PAC / WPAD setup for vintage browsers (`webproxy-hub`)
* **DOS FAT loop-mount & TrueNAS permissions doctor** — real FAT inside the VM
  for EtherDFS / NetMount (`dos-fat-image`)
* **MiSTer Cloud Saves** — USB/SD/CIFS save sync with backup history
  (`mister-autosync`)
* **ROM Manager & RomM Bridge** — DAT/igir ROM import plus the RomM CIFS layout
* **Cross-console save vault** — versioned history for memory cards, VMUs, flashcart and emulator saves (`save-vault`)
* **LanDisc** and **ResFork** — companion CraZyP tools for network CD-ROM images
  and Classic Mac resource forks
* **Classic computer servers** — C64, Amiga, MSX, Acorn, Tandy CoCo, Unix
  workstation, and Sega arcade NetBoot modules
* **FidoNet / fsxNet node** — binkd BinkP mailer, Husky hpt tosser, GoldED+
  share, optional dial-up (`fidonet`, TCP 24554)
* **Computer systems for RomM** — MS-DOS, Windows, Classic Mac OS, Mac OS X, OS/2, and network OS import (`computers-romm`)
* **DOS startup builder** — boot menus for FreeDOS, MS-DOS 6.22, and Windows 98 DOS mode (`dos-startup`, TCP 8128)
* **archive.org share** — hand-picked archive.org items as read-only files, fetched when read (`archive-org`, TCP 8129)
* **160+ Install menu modules** on the `testing` branch

### Comparison

| Capability | Upstream RetroNAS | This fork (`crazyp83/retronas`) |
| --- | --- | --- |
| Core retro NAS (Samba, AFP, NFS, FTP, MiSTer, RomM CIFS) | Yes | Yes, plus later module work on `testing` |
| All-era Mac / Windows / DOS / legacy OS update hubs | No | Yes (`mac-updates`, `legacy-winupdate`, `legacy-os-updates`) |
| Install media hub, Mac NetBoot Matrix, OS Media Finder | PXE basics | Yes (`install-hub`) |
| Vintage browser PAC / WPAD hub | Individual proxies | Yes (`webproxy-hub`) |
| In-VM DOS FAT loop-mount and TrueNAS permissions doctor | No | Yes (`dos-fat-image`) |
| MiSTer cloud saves and USB/SD auto-sync | MiSTer CIFS share | Yes (`mister-autosync`) |
| DAT ROM import and RomM folder bridge | ROM import / RomM CIFS | Yes, with igir DAT mode and RomM layout |
| LanDisc network CD-ROM and ResFork Mac forks | No | Yes, companion installers |
| C64 / Amiga / MSX / Acorn / CoCo / workstation / arcade NetBoot | Partial / community extras | Dedicated modules on `testing` |
| FidoNet / fsxNet mailer and tosser | No | Yes (`fidonet`, binkd + Husky hpt, TCP 24554) |
| Searchable public module catalog | Wiki | [GitHub Pages catalog](https://crazyp83.github.io/retronas/) |

### Quick Start (`testing`)

```bash
sudo apt update && sudo apt install -y git curl
curl -fsSL -o /tmp/install_retronas.sh \
  https://raw.githubusercontent.com/crazyp83/retronas/testing/install_retronas.sh
sudo bash /tmp/install_retronas.sh \
  -o https://github.com/crazyp83/retronas.git \
  -b testing
sudo retronas
```

On first launch, read the security terms and type `AGREE`. Docker hosts can
follow [DOCKER.md](DOCKER.md). TrueNAS, Unraid, Synology, and OpenMediaVault
setups are covered on the [project site](https://crazyp83.github.io/retronas/).

### Cockpit administration (port 9090)

Install the **cockpit** module from the RetroNAS menu. That playbook also
installs the RetroNAS Cockpit plugin, so the machine can be administered
from `https://retronas.local:9090` without the dialog menu.

The plugin pages are generated from `config/menu/*.json`:

* Dashboard — service status, `retronas_path` disk usage, versions, updates
* Modules — search and filter the catalog, install, reinstall, remove, live Ansible logs
* Services — start, stop, restart, enable, disable, journal
* Configuration — RetroNAS vars, firewalld zones, AI lookup env (secrets masked)
* Tools — helper scripts with form fields instead of dialog prompts
* Updates and logs

Refresh only the plugin with
`sudo ansible-playbook /opt/retronas/ansible/install_cockpit-retronas.yml`.
Details: [doc/cockpit-admin.md](doc/cockpit-admin.md) and
[the Cockpit docs page](https://crazyp83.github.io/retronas/cockpit.html).
Cockpit remains on the existing firewalld rules, including `retronas-mgmt`.

### Mobile apps and the RetroNAS API (port 8743)

Install the optional **retronas-api** module for native iOS and Android
apps. The service wraps the same helper as the Cockpit plugin and listens
on HTTPS 8743. Pair a phone from **Cockpit → RetroNAS → Mobile**.
firewalld opens the port in `retronas-modern` and `retronas-mgmt` only.

Details: [doc/retronas-api.md](doc/retronas-api.md) and
[doc/mobile-app-spec.md](doc/mobile-app-spec.md).

Companion repositories:

* [LanDisc](https://github.com/CraZyP-industries/landisc) — multi-slot network CD-ROM / ISO server
* [ResFork](https://github.com/CraZyP-industries/resfork) — Classic Mac resource forks and Type/Creator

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

## Optional: Munt (Roland MT-32 / CM-32L MIDI synth)

The *Install* menu entry *munt* (index 103) turns the RetroNAS machine into an MT-32 / CM-32L sound module
for retro computers. It builds the [Munt](https://github.com/munt/munt) daemon `mt32d` from a pinned source (2.8.4)
and runs it as `munt.service`. `munt-midi.service` brings in USB and serial MIDI. `retronas-munt-udp.service` is
the UDP Network-MIDI bridge: it listens for raw MIDI bytes and feeds them to Munt's ALSA sequencer port `MT-32:0`.
**The sound comes out of the sound card of the RetroNAS machine**, it is not sent back to the retro computer:
connect speakers, a mixer or the line-in of the retro PC.

**You need your own ROMs.** The Roland ROMs are copyrighted, RetroNAS does not include or download them. Copy dumps
of your own unit into `<retronas_path>/bios/mt32` (for example `/data/retronas/bios/mt32`):

| Synth | Control ROM | PCM ROM |
| --- | --- | --- |
| MT-32 | 64 KB (128 KB for v2.x) | 512 KB |
| CM-32L / LAPC-I | 64 KB | 1 MB |

File names do not matter, the files are recognised by checksum. Half dumps (as in MAME sets) must be merged first.
Then choose *munt > Start*. Without ROMs the installer still finishes and tells you what is missing, and
`munt.service` fails with the same message in *munt > Check* and `journalctl -u munt`. It does not restart in a loop.

**MIDI inputs** (all can be used at the same time)

| Input | Default | Use |
| --- | --- | --- |
| USB MIDI | on | Plug a USB MIDI interface into RetroNAS and connect MIDI OUT of the retro computer (PC with MPU-401 or a game port MIDI cable, Amiga, Atari ST) to its MIDI IN. Connected automatically, also when plugged in later. |
| Network | on, UDP port 1999 | Raw MIDI over UDP, the format [mt32-pi](https://github.com/dwhinham/mt32-pi) uses. Handled by `retronas-munt-udp.service`. Menu: *UDP Enable*, *UDP Disable*, *UDP Status*, *UDP Test Note*. |
| Serial | off | Null modem cable or USB serial adapter. For DOS games with [SoftMPU](https://github.com/bjt42/softmpu) in serial mode (`/OUTPUT:COM1`), set `SERIAL_DEVICE` and keep 38400 baud. 31250 also works if the adapter supports it. |

USB, serial and UDP can run at the same time. Stopping the UDP bridge leaves USB and serial MIDI in place.

**UDP Network-MIDI** speaks raw MIDI bytes in each datagram, UDP port **1999** by default. That is the same
protocol and port as mt32-pi UDP MIDI and MiSTer MidiLink. There is no handshake and no password. Optional SysEx
reassembly (`SYSEX_REASSEMBLY="yes"` in `/opt/retronas/etc/retronas-munt-udp.conf`) joins an `F0` … `F7` message
split across packets from the same sender.

| Client | Setup |
| --- | --- |
| [MiSTer MidiLink](https://github.com/bbond007/MiSTer_MidiLink) | In `MidiLink.INI` set `UDP_SERVER` to the RetroNAS address and leave `UDP_SERVER_PORT` at 1999. In the core OSD choose Connection: MIDI, MidiLink: Remote, Type: UDP. |
| mt32-pi clients | Point the client at the RetroNAS address, UDP port 1999. Example: `echo -ne "\x91\x3c\x40" \| nc -uw0 retronas 1999`. |
| DOSBox-X | DOSBox-X sends MIDI to a local device (`alsa`, `mt32`, …) and has no native raw-MIDI-over-UDP output. Use USB or serial MIDI from the DOSBox-X host, or run a small forwarder on that host that sends MPU-401 bytes to RetroNAS UDP 1999 (the mt32-pi wiki has a `python3-rtmidi` example). Built-in `mididevice=mt32` in DOSBox-X uses local Munt on that host. |
| Retro PC | Prefer a USB MIDI interface or SoftMPU serial MIDI. A PC that can already send mt32-pi UDP MIDI can send the same packets to RetroNAS. |

RTP-MIDI (AppleMIDI) is not supported. UDP MIDI has no password, use it on your own network only. With the firewalld
zones the port is opened in the `retronas-retro` zone only (`retronas-munt-udp`). If you set up the zones after
installing Munt, or change `UDP_PORT`, run the Munt installer again.

**Settings** are in `/opt/retronas/etc/munt.conf` (synth, USB, serial) and
`/opt/retronas/etc/retronas-munt-udp.conf` (UDP port, bind address, SysEx reassembly). Both are written once and
not overwritten. Defaults can also be set in `retronas_vars.yml` (`retronas_munt_udp_port`,
`retronas_munt_udp_bind`, `retronas_munt_udp_sysex_reassembly`). Restart with *munt > Start* after a change.
*munt > Test Sound* plays a chord, *munt > Check* shows the ROMs, sound devices, MIDI connections and log.

- No sound: check `PCM_DEVICE` against the list in *Check*, and the volume with `alsamixer`. The installer unmutes a sound
  card only if its volume was never saved. After replugging a USB sound card restart Munt.
- Debian **cloud** kernels have no sound support, install `linux-image-amd64` or `linux-image-arm64`.
- A VM needs a sound card or USB device passed through. Docker is not tested: it needs a Linux host with a sound card,
  and the default bridge setup does not publish UDP port 1999 (host networking does not need that).
- UDP Network-MIDI helper: `/opt/retronas/scripts/munt-udp.sh enable|disable|status|test-note`.
- `SERIAL_DEVICE` must not be a port that is also used as a Linux console.

Tested on Debian 13 in a VM with stand-in ROM files (install, start, reboot, sound, UDP, serial and a virtual MIDI
port). Not tested yet with real Roland ROMs or real retro hardware. Test script: `scripts/maint/tests/test-munt.sh`.
The UDP bridge dry-run feeds a real UDP MIDI packet on loopback without a sound card or Roland ROMs.

## Optional: UDP Network-MIDI Bridge for Munt

The *Install* menu entry *munt-netmidi* (index `124`) adds a dedicated UDP
Network-MIDI receiver for the Munt module. The daemon
`/opt/retronas/bin/munt-netmidi-bridge` accepts raw MIDI from mt32-pi,
`udpmidi`, DOSBox-X host forwarders and SoftMPU UDP helpers on port **1999**
and feeds the local `MT-32` ALSA port. SysEx split across packets is
reassembled, and the bridge reconnects if `mt32d` restarts.

Install *munt* first. Details, client setup and the helper CLI
(`status`, `list-ports`, `test-note`, `client-info`) are in
[doc/munt_netmidi.md](doc/munt_netmidi.md). Test script:
`tests/test-munt-netmidi.sh`.

## Optional: NFSv2 server for old Unix workstations

SunOS 4, NeXTSTEP, A/UX and other Unix systems from before about 1995 only speak **NFS version 2**. Debian's kernels
no longer have it on the server side (`CONFIG_NFSD_V2` is off, Debian 13 offers 3, 4, 4.1 and 4.2), so the normal NFS
server cannot serve them. *Install > nfs > NFSv2* adds an optional userspace server that can.

> **WARNING: NFSv2 is a legacy protocol and it is not secure.** There are no passwords and there is no encryption.
> Every machine that can reach the server can read, change and delete everything in the exported folder. Use it on a
> private retro network only, never on the internet or on a network you do not trust. Consider
> `retronas_nfsv2_readonly: true` or exporting one sub folder.

**Only one NFS server can run at a time.** Old clients have port 2049 hard coded and the kernel NFS server needs the
same port (and the same MOUNT entry in `rpcbind`), so moving one of them does not work. The normal NFS server has priority:

- The NFSv2 installer never stops it. When it is enabled or running, NFSv2 is installed but left off.
- *NFSv2 > Switch to NFSv2* turns the normal server off and NFSv2 on, *Switch to NFS 3/4* does the reverse. The choice
  survives a reboot. The same from a shell: `/opt/retronas/scripts/nfsv2-switch.sh nfsv2|kernel|status`.
- Starting or installing the normal NFS server stops NFSv2, and if both are enabled the normal one starts at boot.

The server is [go-nfs](https://github.com/PlakarKorp/go-nfs) v1.0.0 (ISC licence), pinned to a commit and built on your
machine with a pinned, checksum verified Go toolchain that is deleted afterwards (about 700 MB of temporary disk space). It was chosen over
[nfs-user-server](https://github.com/unread-attitude/nfs-user-server), the 1998 Linux user-space server, because it is
actively developed, has a test suite, is written in a memory safe language and runs without root. The old server is
designed to run as root and its build script fails on Debian 13. go-nfs is a young project though.

| What | Where |
| --- | --- |
| Export | your RetroNAS path (`/data/retronas`), sub folders can be mounted too |
| Access | private IPv4 networks only, all clients are mapped to the RetroNAS user |
| Service | `retronas-nfsv2.service`, runs as the RetroNAS user, logs: `journalctl -u retronas-nfsv2` |
| Ports | 2049 TCP and UDP (NFS and MOUNT), 111 TCP and UDP (`rpcbind`). With the firewalld zones they are opened in the retro zone only |
| Settings | `retronas_nfsv2_path`, `retronas_nfsv2_readonly`, `retronas_nfsv2_clients` in `retronas_vars.yml`, then run the installer again |

```
mount server:/data/retronas /mnt                                  # SunOS, NeXTSTEP, A/UX (as root)
mount_nfs -2 server:/data/retronas /mnt                           # BSD
mount -i -t nfs -o vers=2,proto=tcp,mountproto=tcp,mountvers=1,port=2049,mountport=2049,nolock,addr=IP,mountaddr=IP IP:/data/retronas /mnt    # Debian 13, for testing
```

The last one needs `-i` because the `mount.nfs` helper of Debian 13 refuses version 2, the kernel client still has it.

Good to know: NFSv2 cannot handle files of 4 GB and larger, many old clients stop at 2 GB. File locking over NFSv2 has
not been tested. The same server also answers NFS 3 and 4 on port 2049, only version 2 is registered with `rpcbind`. After a
restart the first access can be slow on a big collection, the server has to walk the folder to find the files old
clients still have open.

Tests: `scripts/maint/tests/test-nfsv2.sh`. As root on a scratch Debian machine `NFSV2_LIVE=1` also mounts the installed server.

## Optional: DOS XFS 1.91 (NFSv2 client)

MS-DOS can mount the RetroNAS share with **XFS 1.91**, a 1994 NFS client that speaks **NFS version 2**.
That client cannot use the kernel NFS server (NFS 3 and 4). Install NFSv2 first (*Install > nfs > NFSv2*)
and switch to it, then run *Install > dos-xfs*.

> **WARNING: NFSv2 is a legacy protocol and it is not secure.** Private retro network only.

The installer writes a staging folder at `<retronas_path>/dos/xfs-client/` with ready-to-copy
`HOSTS`, `INIT.BAT`, `XFS.BAT` and `XFSINIT` files, pre-filled with this machine's IP, subnet and
NFSv2 export path. RetroNAS does not download XFS. Copy your own `XFSKRNL.EXE`, `XFSTOOL.EXE`,
`WINPKT.COM` and packet driver into that folder.

```
/opt/retronas/bin/retronas-dos-xfs status
/opt/retronas/bin/retronas-dos-xfs generate-config 10.99.1.150 N
/opt/retronas/bin/retronas-dos-xfs check-nfsv2
/opt/retronas/bin/retronas-dos-xfs client-info
```

On the DOS PC put `LASTDRIVE=Z` in `CONFIG.SYS`, load a packet driver at `0x60`, then run `INIT.BAT`.
Keep DOS files in 8.3 form: XFS maps long Unix names. Full notes: [doc/dos_xfs.md](doc/dos_xfs.md).

Tests: `tests/test-dos-xfs.sh`.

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
included by default, copy your own MS-DOS or Windows 98 boot disk images into `pxe/images`, or use the extras below.

**Optional extras** (nothing here is needed for the base install, run them from *PXE boot* or call
`/opt/retronas/scripts/pxe-fetch-extras.sh <command>`):

| PXE menu entry | Command | What it does |
| --- | --- | --- |
| Install FreeDOS Boot Image | `freedos` | downloads `FD14-FloppyEdition.zip` from the official FreeDOS site ([ibiblio.org](https://www.ibiblio.org/pub/micro/pc-stuff/freedos/files/distributions/1.4/)), checks the SHA-256 that FreeDOS publishes, and installs the 1.44 MB boot floppy as `pxe/images/freedos-1.4-boot.img` (+ `.opts` with `floppy`). A file that is already there is never replaced. |
| Refresh FreeDOS Boot Image | `freedos -f` | the same, but replaces `freedos-1.4-boot.img` (your `.opts` file is kept) |
| Install / Update netboot.xyz | `netbootxyz` | downloads `netboot.xyz.kpxe` (BIOS) and `netboot.xyz.efi` (UEFI x64) from `https://boot.netboot.xyz/ipxe/`, checks them against `netboot.xyz-sha256-checksums.txt` and puts them in `pxe/netboot.xyz` |
| Remove netboot.xyz | `remove-netbootxyz` | deletes both files and the menu entries again |

The FreeDOS 1.4 boot floppy is the installer boot disk of the FreeDOS Floppy Edition. It starts FreeDOS and its
setup program, it does not need a disk drive in the client but the rest of the installation needs the FreeDOS
install media. Like every `memdisk` image it is BIOS only.

netboot.xyz opens the netboot.xyz menu of operating system installers and tools, it downloads those over the
internet when you pick one (the client needs internet access). *BIOS clients* get a `netboot.xyz` entry in the
PXELINUX menu (`PXE netboot.xyz/netboot.xyz.kpxe`). `syslinux.efi` cannot start other EFI programs, so for
*UEFI x64 clients* `pxe-rebuild-menu.sh` writes `/etc/dnsmasq.d/retronas-pxe.netbootxyz.conf` with a second
`pxe-service` boot choice (`pxe/netboot.xyz/netboot.xyz.efi`) and restarts dnsmasq. The PXE firmware of a UEFI
client then offers a choice between the RetroNAS menu and netboot.xyz, how that choice is shown depends on the
firmware. Both are removed again by *Remove netboot.xyz*, or by deleting the files and rebuilding the menu.

## Optional: MARS_NWE (Novell NetWare file server for DOS and Windows 9x)

The *Install* menu entry *mars-nwe* installs [MARS_NWE](https://github.com/geosone/mars-nwe) (a mirror of
[Mario Fetka's repository](https://gitea.disconnected-by-peer.at/mars_nwe/mars-nwe)), a free NetWare 3.x
emulator. DOS, Windows 3.x and Windows 9x PCs with a NetWare client can then log in and map RetroNAS folders as
network drives, the way they did with a real NetWare server.

**It needs a kernel module, this is the catch.** MARS_NWE only speaks IPX through the Linux *kernel* IPX stack
(`socket(AF_IPX)`), it has no userspace IPX transport. The Linux kernel dropped IPX in 4.18 and the Debian 12
and 13 kernels do not have it. The installer therefore builds the maintained out-of-tree
[IPX module](https://github.com/pasis/ipx) (a copy of the old kernel code, GPL-2.0) with **DKMS**, so it is rebuilt
for every Debian kernel update (it needs the matching `linux-headers` package and the `llc`/`psnap` modules that
the standard Debian kernels have). The installer loads the module and stops with an error if that does not work.

What this means for you:

- **Not in Docker or LXC.** Containers cannot load kernel modules, the installer refuses to run there. Use a
  Debian 12/13 machine or a full virtual machine.
- **Same Ethernet segment.** IPX is a layer 2 protocol and cannot be routed over IP. The VM needs a bridged
  network, the old PCs must be on the same switch or LAN. IPX is not IP traffic, so no firewalld ports are opened.
- **UEFI Secure Boot** refuses unsigned modules. Turn Secure Boot off or sign the DKMS module with an enrolled key.
- **Private network only.** NetWare 3.x and its protocol are from the 1990s, MARS_NWE has not had a security
  review in decades and runs as root. Do not put it on a network you do not trust.

The source is pinned to one commit and built with `cmake` (GCC 14 on Debian 13 compiles it, with many warnings but no errors). One fix is
applied on the way: `uint32` is declared as `unsigned long`, which is 8 bytes on 64-bit Linux and breaks the
bindery and the network structures. The DOS utility sub-repositories are not needed by the server and are left out.

| What | Where |
| --- | --- |
| Binaries | `/opt/retronas/bin/mars_nwe/sbin` (`nwserv`, `nwbind`, `ncpserv`, `nwconn`, ...) |
| Config | `/opt/retronas/bin/mars_nwe/etc/mars_nwe/nwserv.conf` (written once, never overwritten, root only) |
| Volumes | `SYS` (`/var/mars_nwe/SYS`: `LOGIN`, `PUBLIC`, `SYSTEM`, `MAIL`) and `DOS` (`<retronas_path>/dos`, long file names on) |
| Login script | `SYS/public/net$log.dat` (maps `DOS:` to `R:`, yours to edit, never overwritten) |
| Service | `mars-nwe.service` (`nwserv`), logs go to `journalctl -u mars-nwe` |
| Check | menu *mars-nwe > IPX Status* or `/opt/retronas/scripts/mars-nwe-status.sh` |

**Connecting.** The server is called `RETRONAS` and has a `GUEST` user without password that is mapped to the
RetroNAS Linux user, so files created from DOS belong to `retronas` and show up in Samba and the other shares.
The `SUPERVISOR` login stays disabled until you set `retronas_mars_nwe_supervisor_password`. Set
`retronas_mars_nwe_password` to protect the `GUEST` user. The server announces the frame types **802.2** (default of
NetWare 3.12+) and **802.3** (NetWare 3.11 and older) on the interface of your default route, change them with
`retronas_net_mars_nwe_interface` and `retronas_mars_nwe_frames` in `retronas_vars.yml` (see `retronas_vars.yml.default`).

- **DOS:** load your IPX/ODI or Novell NetWare client (LSL, your network card's ODI driver, IPXODI, and NETX or
  VLM) with the frame type on auto (or 802.2/802.3), then `LOGIN RETRONAS/GUEST`. DOS needs `LOGIN.EXE` and
  `MAP.EXE` in `SYS/login` and `SYS/public`: copy them from the NetWare DOS client kit (the freely available
  NetWare DOS client disks, files are not included here) into `/var/mars_nwe/SYS/login` and `/var/mars_nwe/SYS/public`.
- **Windows 95/98/ME:** add *Client for NetWare Networks* (Microsoft) and the *IPX/SPX-compatible Protocol*, set
  *Preferred server* to `RETRONAS`, log in as `GUEST`. Long file names work (OS/2 namespace).
- **Windows NT 4 / 2000 / XP:** *Client Service for NetWare* or Novell Client, bindery login (no tree, no context).

Volume flags are `kiO` (lower case file names, ignore case, long file names). Without the `o` flag every inode
number on the volume must be below 268435455, true for ext4 but not always on ZFS, btrfs, XFS or NFS, the installer
prints a note when your RetroNAS path is not on ext4. MARS_NWE does not make 8.3 aliases for long names, so plain DOS clients only see files
whose names are valid 8.3 names (keep DOS files in `dos/` in 8.3 form). **Test status:** the source build, the
DKMS module build against the Debian 13 kernel headers and the generated config are checked by
`scripts/maint/tests/test-mars-nwe.sh`. Loading the module and logging in from a retro PC needs a Debian machine
with a bridged network and has not been tried yet.
## Optional: NVMe-oF (NVMe over TCP) client

The *Install* menu entry *nvme-of* turns RetroNAS into an NVMe over TCP client, for example for an NVMe-oF
subsystem on TrueNAS SCALE 25.10 or newer (a zvol shared as a namespace), or any other standard NVMe/TCP target.
It installs `nvme-cli`, loads the `nvme-tcp` kernel module now and at every boot
(`/etc/modules-load.d/retronas-nvme-tcp.conf`), creates `/etc/nvme/hostnqn` and `/etc/nvme/hostid` if they are missing and installs
the helper `/opt/retronas/scripts/nvmeof-connect.sh` plus the boot service `retronas-nvmeof.service`.

**Setting it up with TrueNAS SCALE**
1. On TrueNAS create the subsystem (*Shares > NVMe-oF Subsystems > Add*), give it a zvol namespace and a TCP port
   (default 4420). Either allow any host or add the RetroNAS host NQN under *Hosts*.
2. On RetroNAS run *NVMe-oF client > Host NQN* to see the host NQN to paste into TrueNAS.
3. Run *NVMe-oF client > Configure & Connect*: target IP, port, optional subsystem NQN (pick one from the discovery list,
   empty = connect to every subsystem the target offers), optional filesystem UUID and mount point.
4. *List Namespaces* shows `nvme list` and the filesystems on the NVMe devices (UUIDs for step 3).

The settings are in `/etc/nvme/retronas-nvmeof.conf` (never overwritten by the installer, checked with
`nvmeof-connect.sh check`). One target is supported.

**Boot order.** `retronas-nvmeof.service` starts after `network-online.target` (with `Wants=`), but that target
can be reached before the link or DHCP lease is really usable, so the helper also waits until the target answers on its
TCP port, retries the connect (`NVMEOF_RETRIES` x `NVMEOF_RETRY_DELAY` seconds), runs `udevadm settle` and waits for the
filesystem UUID to appear before mounting. If the target is still not there (for example TrueNAS boots slower after a power
cut) the unit fails and systemd tries again every 60 seconds. Stopping the service unmounts the filesystem and disconnects
only the configured target (never `nvme disconnect-all`).

**Safe by design.** RetroNAS never formats anything: there is no `mkfs` anywhere in this module. Format the
namespace yourself, once, on purpose (for example `mkfs.ext4 /dev/nvme0n1` after checking `nvme list`), then give the
filesystem UUID to *Configure & Connect*. Connecting and mounting can be repeated safely. Needs a kernel with
`nvme-tcp` (Debian 12 and 13 have it), it cannot be loaded inside a container. Tests (no root, mock `nvme`):
`scripts/maint/tests/test-nvmeof.sh`.

## Optional: Samba + Netatalk interoperability

By default Netatalk 3/4 stores Mac metadata with `ea = sys`. To share the RetroNAS
volume over both AFP and SMB without clobbering Finder info and resource forks, use
*Install > smb-afp-interop* (index 116) after Samba and Netatalk 4 are installed.
The older flag `retronas_netatalk_samba_interop: true` still works and now loads
the same drop-in.

The preset writes `/etc/samba/retronas_smb_afp_interop.conf` and includes it from
the RetroNAS Samba share:

```
vfs objects = catia fruit streams_xattr
fruit:metadata = netatalk
fruit:resource = file
fruit:encoding = native
fruit:locking = netatalk
veto files = /.AppleDB/.AppleDesktop/.AppleDouble/
delete veto files = yes
```

Netatalk gets a volume preset with `multi protocol = yes`, `umask = 0002`,
matching veto names, and `appledouble = ea` on Netatalk 4.0/4.1 (4.2 removed
that option; `ea` alone selects the backend). The `ea` value is chosen by
`retronas_smb_afp_ea`, which defaults to `auto`.

**Default `auto`.** On a share that already has files and is still using
Netatalk `ea = sys`, the preset keeps `ea = sys`. That preserves existing
Netatalk 4 Finder metadata (`user.org.netatalk.Metadata` and
`user.org.netatalk.ResourceFork`). Finder info and `._` resource forks can
still line up with Samba `vfs_fruit`; generic xattrs may not match
`streams_xattr`. On an empty/fresh share, or when Netatalk already sets
`ea = samba`, `auto` uses `ea = samba`.

**Why not always `ea = samba`.** Samba `vfs_streams_xattr` stores a trailing
NUL on each xattr. Netatalk `ea = samba` writes that same format. The two
formats are not compatible and there is no automatic conversion. If you
explicitly set `retronas_smb_afp_ea: samba` on a populated `ea = sys` share,
the installer refuses that silent switch unless
`retronas_smb_afp_allow_ea_convert: true`. Migrate by copying files with an
AFP client onto an empty share. Set `retronas_smb_afp_ea: sys` to keep
AFP-style xattrs even on an empty share.

Global Samba settings used by DOS, Win9x, LANMAN and PS2 OPL are not changed
(`min protocol = CORE`, `lanman auth`, `ntlm auth`). The PS2 share keeps
`retronas_ps2.conf`. Do not export a Time Machine volume over both AFP and SMB.

Helper: `/opt/retronas/scripts/smb-afp-interop.sh` with `status`, `check`,
`audit` (read-only `.AppleDouble` / `._` scan) and `guide`.

See the [Samba vfs_fruit man page](https://www.samba.org/samba/docs/4.22/man-html/vfs_fruit.8.html)
and the [Netatalk interop notes](https://netatalk.io/manual/en/Configuration.html).
Tests: `scripts/maint/tests/test-smb-afp-interop.sh`.

## Optional: Netatalk 4 AppleTalk, Chooser zones, UniFi VLANs

Netatalk 4 can serve Classic Macs over AppleTalk (AFP-over-DDP) and over TCP
(AFP, TCP 548). AppleTalk needs a host kernel with `CONFIG_ATALK` (Debian 13
`retronas-vm` with `6.12.122+deb13-amd64` has `CONFIG_ATALK=m`). Many cloud
kernels omit the module.

The Netatalk 4 installer probes `modprobe appletalk` and `/proc/net/atalk` (or `/proc/net/appletalk` if a kernel uses that name):

* If AppleTalk **is** available, `afp.conf` gets `appletalk = yes` and
  `ddp zone = RetroNAS` (or your custom zone), and `atalkd` is started.
* If AppleTalk is **not** available, the installer sets `appletalk = no`, does
  **not** fail while starting `atalkd`, and keeps AFP-over-TCP on port 548
  running.

### Custom Chooser zone

Set the zone (and optional interface / net range) in `ansible/retronas_vars.yml`,
then re-run *Install > netatalk4*:

```
retronas_appletalk_zone: "RetroNAS"
retronas_appletalk_interface: ""     # empty = default-route interface
retronas_appletalk_seed: true
retronas_appletalk_net_start: 1
retronas_appletalk_net_end: 1
retronas_appletalk_node: 142
retronas_appletalk_vlans: []         # empty = single LAN, nothing extra
```

On a single LAN, `atalkd.conf` is one `-router -phase 2` line (`-seed` is for
two or more interfaces). `afp.conf` uses `ddp zone` so AFPServer registers in
that Chooser zone.

### UniFi multi-VLAN AppleTalk routing

AppleTalk is layer 2. Classic Macs on different UniFi VLANs need a trunk into
RetroNAS so `atalkd` can route between the VLAN interfaces.

1. Trunk the RetroNAS switch port with the retro VLANs tagged.
2. Create `eth0.10`, `eth0.20`, … on RetroNAS.
3. Set unique, non-overlapping net ranges:

```
retronas_appletalk_vlans:
  - { interface: "eth0",    zone: "RetroNAS",        net_start: 1,  net_end: 10, node: 142 }
  - { interface: "eth0.10", zone: "RetroNAS VLAN10", net_start: 11, net_end: 20, node: 142 }
  - { interface: "eth0.20", zone: "RetroNAS VLAN20", net_start: 21, net_end: 30, node: 142 }
```

Each VLAN line is written as
`-seed -phase 2 -net <start>-<end> -addr <net>.<node> -zone "<name>"`.
Re-run the Netatalk 4 installer after changing the list.

The Netatalk menu has *AppleTalk Status*, *AppleTalk Check*, *Preview atalkd.conf*
and *UniFi VLAN Guide* (`appletalk-routing.sh`). Check validates `atalkd.conf`,
overlapping net ranges, `ddp zone`, and `CONFIG_ATALK`.

If you cannot trunk VLANs, AURP (UDP 387) with experimental
[jrouter](https://github.com/erichelgeson/jrouter) is a fallback. **Do not run
jrouter and Netatalk on the same host** — zones have been reported to appear
and disappear. Prefer the VLAN trunk. Open firewalld service `retronas-aurp`
only if you actually run AURP (`retronas_appletalk_aurp: true`). AFP TCP 548
is opened as `retronas-netatalk`.

Tests (no root): `scripts/maint/tests/test-appletalk-routing.sh`.

## Optional: TimeLord / Tardis and MacIP Gateway

The *Install* menu entry *timelord-macip* adds two Netatalk 4 AppleTalk
daemons for Classic Mac OS (System 6/7/8/9):

* **TimeLord** (`timelord`) is an AppleTalk time server. Classic Macs with a
  dead PRAM battery boot to 1904 or 1956. The Tardis / TimeLord Chooser
  extension syncs the clock from RetroNAS at boot.
* **MacIP Gateway** (`macipgw`) carries TCP/IP inside AppleTalk DDP. Macs on
  LocalTalk or EtherTalk that have MacTCP or Open Transport can use the
  MacIP stack, take an address from a dedicated subnet, and reach the LAN
  or internet through a TUN interface plus IPv4 NAT. No Ethernet MacTCP
  card is required.

Netatalk 4 already builds both daemons when AppleTalk is enabled
(`-Dwith-appletalk=true`, prefix `/opt/retronas/bin/netatalk4`). This
installer reuses that prefix and only rebuilds Netatalk 4 when `timelord`
or `macipgw` is missing.

The installer probes `/proc/net/atalk` (or `/proc/net/appletalk`) and
`/dev/net/tun`:

* If AppleTalk **is** available, `atalkd` is started first, then TimeLord
  and/or MacIP according to the enable flags.
* If AppleTalk is **not** available, the installer **warns**, leaves
  `timelord` and `macipgw` stopped and disabled, and does **not** fail.
* If TUN is missing, MacIP stays stopped and disabled. TimeLord can still
  run when AppleTalk is present.

TimeLord and MacIP can be enabled independently in `ansible/retronas_vars.yml`:

```
retronas_timelord_enable: true
retronas_timelord_localtime: true
retronas_macip_enable: true
retronas_macip_network: "192.168.151.0"
retronas_macip_netmask: "255.255.255.0"
retronas_macip_nameserver: "8.8.8.8"
retronas_macip_zone: ""          # empty = retronas_appletalk_zone
retronas_macip_nat: true
```

The MacIP subnet must not overlap any other RetroNAS interface. The first
address (default `192.168.151.1`) is the gateway; remaining addresses are
leased to clients. MacIP traffic is AppleTalk DDP, so no extra TCP/UDP
firewalld port is opened. NAT uses IPv4 forwarding plus MASQUERADE, and
firewalld masquerade is enabled on the RetroNAS zones when those zones
exist.

systemd order is `atalkd` before `timelord` and `macipgw`. Linux kernels
before 6.7 may filter MacIP unless IPDDP is disabled; Debian 13 (6.12) is
fine.

On the Mac: install Tardis, pick TimeLord in the Chooser, and set the
clock. For TCP/IP, set MacTCP or Open Transport to AppleTalk (MacIP) and
let the server assign the address. The TimeLord / MacIP menu has *Status*,
*Check*, *Preview*, and *Classic Mac Guide*
(`/opt/retronas/scripts/timelord-macip.sh`).

Tests (no root): `scripts/maint/tests/test-timelord-macip.sh`.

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

## PS4 FPKGi

RetroNAS can host your own PlayStation 4 / PlayStation 5 `.pkg` files for [FPKGi](https://github.com/ItsJokerZz/FPKGi)
over HTTP. RetroNAS does not include, download, or generate any game content; it only serves `.pkg` files you place in
your RetroNAS share.

Install it from *Install* > *fpkgi* > *Install* (or run `ansible-playbook ansible/install_fpkgi.yml`). This installs a
lightweight Python 3 standard-library HTTP server (`/opt/retronas/bin/fpkgi/fpkgi-server.py`), enables `fpkgi.service`,
and opens TCP port `8098` in `firewalld` (configurable via `retronas_fpkgi_port` and `retronas_fpkgi_host` in
`ansible/retronas_vars.yml`).

### Folder Layout

Place your `.pkg` files in `roms/sony/playstation4/pkg` (also symlinked at `ps4/fpkgi`):

* `.pkg` files placed directly in `roms/sony/playstation4/pkg/` are served under `GAMES.json`.
* `.pkg` files placed in category subfolders (`games/`, `updates/`, `dlc/`, `apps/`, `demos/`, `homebrew/`,
  `emulators/`, `themes/`, `ps1/`, `ps2/`, `psp/`, `ps5/`) are served under the matching `<CATEGORY>.json` endpoint.
* Optional cover images (`.png`, `.jpg`, `.jpeg`) with the same base filename as a `.pkg` are automatically linked via
  `cover_url`.

### Configuring FPKGi on Your Console

1. Fetch `http://<retronas-ip>:8098/config.json` for a ready-to-use `content_urls` snippet, or edit
   `/user/data/FPKGi/config.json` on your console.
2. Enable `populateViaWeb` (`true`) and point the category URLs you use to your RetroNAS host, for example:

```json
"content_urls": {
  "games": "http://<retronas-ip>:8098/GAMES.json",
  "updates": "http://<retronas-ip>:8098/UPDATES.json",
  "dlc": "http://<retronas-ip>:8098/DLC.json",
  "homebrew": "http://<retronas-ip>:8098/HOMEBREW.json"
}
```

Package downloads support HTTP `HEAD` and `Range` (`206 Partial Content`) requests for resuming and background
downloads.

## Optional: Printing (CUPS, LPD, Raw 9100, Serial/Parallel)

The *Install* menu entry *printing* sets up a general-purpose print server for retro and modern clients
without requiring any physical printer or proprietary hardware:

* **CUPS + Virtual PDF printer (`RetroNAS-PDF`, TCP 631):** installs `cups`, `cups-bsd`, `cups-client` and
  `printer-driver-cups-pdf`, enables remote access and printer sharing, and configures `RetroNAS-PDF` as the
  default printer. PDFs are written to `<retronas_path>/print/pdf`. You can also add physical USB or network
  printers through the CUPS web UI at `http://<retronas-ip>:631`.
* **RetroNAS Print Capture Daemon (`retronas-print.service`):** accepts raw print jobs over:
  * **LPD / LPR (RFC 1179, TCP 515)** — for DOS `LPR`, Windows 95/98/NT TCP/IP Printing, Classic Mac OS,
    Amiga, Atari, and Unix/BSD clients.
  * **Raw TCP / JetDirect / AppSocket (TCP 9100)** — for retro TCP/IP stacks and emulators (DOSBox, 86Box, etc.).
  * **Serial (COM) and Parallel (LPT) capture (optional)** — set `CAPTURE_DEVICES` in
    `/etc/retronas/retronas-print.conf` (for example `CAPTURE_DEVICES="/dev/ttyUSB0:9600 /dev/lp0"`) and
    restart `retronas-print`. Incoming bytes are split into jobs after `CAPTURE_IDLE_SECONDS` of silence.

Every captured job is saved as a timestamped `.prn` file in `<retronas_path>/print/raw` and, when
`FORWARD_TO_CUPS=1` (the default), forwarded to `RetroNAS-PDF` so a PDF copy is also created in
`<retronas_path>/print/pdf`. With the RetroNAS firewalld zones, TCP 515, 631 and 9100 are opened in both
the `retro` and `modern` zones.

On Debian 13, `cups-pdf` runs under the AppArmor profile in `/etc/apparmor.d/usr.sbin.cupsd`, which only
allows PDF writes under `/var/spool/cups-pdf` and home directories. The printing installer writes
`/etc/apparmor.d/local/usr.lib.cups.backend.cups-pdf` so `cups-pdf` can create files in
`<retronas_path>/print/pdf`, and reloads the profile when AppArmor is active. Containers and chroots
without AppArmor skip the reload.

Tests: `scripts/maint/tests/test-printing.sh` (no root or physical printer required).

## Optional: AppleTalk Print Server (papd -> CUPS)

The *Install* menu entry *appletalk-print* (index `114`) shares CUPS
queues with Classic Mac OS over AppleTalk PAP. System 7, Mac OS 8 and Mac OS 9 print
from the **Chooser** with **LaserWriter 8**. Netatalk 4 `papd` registers each queue as
an NBP `LaserWriter` name and hands the job to CUPS.

Install **netatalk4** first so `atalkd` and `papd` exist under
`/opt/retronas/bin/netatalk4`. The print installer adds CUPS (same packages and
Debian 13 cups-pdf AppArmor override as the Printing module), writes
`papd.conf`, and installs `papd.service`. `cups` and `atalkd` start before `papd`.

PAP needs kernel AppleTalk. The installer probes `/proc/net/atalk` (or
`/proc/net/appletalk` if a kernel uses that name), matching Netatalk 4:

* If AppleTalk **is** available, `papd` is enabled and started.
* If AppleTalk is **not** available (typical cloud kernel), the installer warns,
  writes `papd.conf`, and leaves `papd` stopped and disabled. The playbook does
  not fail. AFP-over-TCP cannot carry Chooser LaserWriter jobs.

### Chooser / LaserWriter 8

1. On the Mac, open the Chooser and turn AppleTalk **On**.
2. Select **LaserWriter** (LaserWriter 8 on System 7.1 and later).
3. If zones are listed, pick the RetroNAS zone (default `RetroNAS`).
4. Select the printer. LaserWriter 8: click **Setup**.
5. Choose a PPD. **Generic** / LaserWriter is enough for RetroNAS-PDF. For a
   real printer, pick the PPD that matches the CUPS queue.
6. Print a test page.

With `cupsautoadd` (the default), `papd` uses the PPD already configured on the
CUPS queue unless you set `retronas_papd_ppd` or a per-printer `ppd`.

### papd.conf, cupsautoadd, custom zone

```
retronas_papd_cupsautoadd: true
retronas_papd_zone: ""              # empty = retronas_appletalk_zone
retronas_papd_nbp_type: "LaserWriter"
retronas_papd_operator: "root"
retronas_papd_ppd: ""               # optional global PPD path
retronas_papd_printers: []
```

`cupsautoadd` is the first `papd.conf` entry and exports every CUPS queue,
including `RetroNAS-PDF`. Optional `retronas_papd_printers` lines override a
single queue (Chooser name, zone, PPD). AFP and PAP should use the same zone
(`retronas_appletalk_zone`, default `RetroNAS`). Re-run *Install > appletalk-print*
after changing the vars.

The AppleTalk Print menu has *Print Status*, *Print Check*, *List Printers*,
*Preview papd.conf*, *Restart papd*, *Reload papd* and *Chooser Guide*
(`appletalk-print.sh`). *List Printers* shows `papd.conf` entries and NBP
`LaserWriter` registrations from `nbplkup`.

Tests (no root): `scripts/maint/tests/test-appletalk-print.sh`.

## Optional: Floppy Disk Manager

The *Install* menu entry *floppy manager* (index `104` on this branch) installs `mtools` and `dosfstools` and the
helper `floppy-manager.sh`. It builds standard **1.44 MB FAT12** floppy images (`512 x 18 x 80 x 2`, 1 474 560 bytes)
and works on the image files directly, so creating, listing and filling a disk does **not** need a loop mount or root.

Folders under `<retronas_path>/floppy` on RetroNAS storage. FlashFloppy export goes to `floppy/flashfloppy`:

| Folder | Use |
| --- | --- |
| `images` | 1.44 MB `.img` files |
| `files` | files to copy onto an image or a USB floppy |
| `floppy/flashfloppy` | FlashFloppy / Gotek export. Copy this folder to a **FAT32** USB stick |

*Create Image* writes a blank FAT12 volume with `mkfs.fat`. *Inspect Image* uses `mdir`. *Add Files* / *Extract Files* /
*Populate From Folder* use `mcopy`. Override the folder, FAT label and FlashFloppy host in `retronas_vars.yml`
(`retronas_floppy_path`, `retronas_floppy_label`, `retronas_floppy_flashfloppy_host`).

**FlashFloppy / Gotek.** *FlashFloppy Export* copies images under their own names (native navigation).
*FlashFloppy Indexed Export* writes `DSKA0000.IMG`, `DSKA0001.IMG`, ... and a `SLOTS.TXT` map. Both write `FF.CFG`
(`interface` / `host`, default `ibmpc`), `IMG.CFG` (1.44 MB geometry) and `IMAGE_A.CFG`. If the stick already has an
`FF/` folder, put the CFG files there.

**USB floppy drives.** *List USB Floppy Drives* accepts classic `/dev/fdN` devices and USB `sdX` drives that are
removable, floppy-sized (at most 2.88 MB) and not a system disk. *Read USB Floppy* dumps the disk to an image.
*Write USB Floppy*, *Copy Files To USB Floppy* and *Mount USB Floppy* run the same checks again immediately before
the operation, refuse a disk that is already mounted, and ask you to type the device name. *Mount USB Floppy* also
needs root and mounts the disk read-write on `/mnt/retronas-floppy`. A large USB stick, the root disk, NVMe, loop
and similar devices are rejected even if `--yes` is passed.

Tests: `scripts/maint/tests/test-floppy-manager.sh` (no root or physical floppy drive required).

## Optional: Wii U GamePad pipe (Vanilla, ALPHA)

The *Install* menu entry *vanilla-wiiu* turns a RetroNAS host into a headless **Vanilla pipe**: the Linux
helper that talks to a Wii U over the GamePad's 5 GHz Wi-Fi link and relays the session to Vanilla clients
(PC, Steam Deck, Android, and other Vanilla frontends). RetroNAS builds only `vanilla-pipe` from
[vanilla-wiiu/vanilla](https://github.com/vanilla-wiiu/vanilla), pinned to commit
`9f205694e2f940278ae335adb370c8b660aa7195` (the `continuous` tag of 2026-12-10). It does not install the
Vanilla GUI.

> **ALPHA:** Vanilla is a work-in-progress software clone of the Wii U GamePad. No warranty is provided
> and everything should be considered alpha at best.

**You need a compatible 5 GHz Wi-Fi adapter.** The Wii U GamePad uses 802.11n on 5 GHz with a small
protocol tweak that only a SoftMAC driver can apply. The adapter must:

* support **5 GHz 802.11n** (802.11ac/ax is fine if the radio can run at 5 GHz)
* use a **SoftMAC** driver so Linux, not the firmware, owns the 802.11 state
* be dedicated to the pipe if possible; do not take over the Wi-Fi that carries the RetroNAS LAN

These do **not** work: 2.4 GHz-only adapters, most FullMAC chipsets, most Broadcom radios, and the
Raspberry Pi onboard Wi-Fi (`CYW43455` / `brcmfmac`). On a Pi, plug in a compatible USB adapter.
See the [Vanilla wireless compatibility list](https://github.com/vanilla-wiiu/vanilla/wiki/Wireless-Compatibility).

Niche adapters (upstream [Discussion #151](https://github.com/vanilla-wiiu/vanilla/discussions/151)):
Realtek **RTL8812BU** (TP-Link Archer T4U Plus / T3U Plus) fails with the out-of-tree `88x2bu` driver
and works with **rtw88**. Other Realtek USB sticks in that discussion needed the same driver change.

After install:

1. List adapters with *vanilla-wiiu > List Wi-Fi* or `/opt/retronas/scripts/vanilla-pipe.sh list`.
2. Set `WIRELESS_INTERFACE` in `/etc/retronas/vanilla-pipe.conf` (written once, not overwritten).
3. Start with *vanilla-wiiu > Start*.
4. On the Vanilla client: *Settings > Connection > Via Server*, then this host's IP.

`retronas-vanilla-pipe.service` runs `vanilla-pipe -udp <interface>` as root. If no compatible interface
is configured or present, the helper exits **78** and systemd does not restart it in a loop. With the
RetroNAS firewalld zones, UDP 50110, 50120-50123 (GamePad streams) and 51000/51100 (Vanilla clients)
are opened in the retro and modern zones.

The pipe is not useful inside Docker unless a compatible USB Wi-Fi adapter is passed through to a
privileged container with host networking. A VM needs the same adapter passed through.

Tests: `scripts/maint/tests/test-vanilla-wiiu.sh`.

## Optional: USB CD-ROM emulator

The *Install* menu entry *usb-cdrom* lets a RetroNAS machine present `.iso` images as a **read-only USB CD-ROM drive**.
This is the same idea as community CD-berry setups (Raspberry Pi Zero as a solid-state CD-ROM), implemented with the
standard Linux USB gadget interfaces only: configfs `libcomposite` + `mass_storage` (`cdrom=1`, `ro=1`), with the
legacy `g_mass_storage cdrom=1 ro=1` module as a fallback. No third-party gadget scripts are included.

**Hardware:** the board must provide a USB Device Controller (`/sys/class/udc` is not empty). Known working layouts:

* Raspberry Pi Zero / Zero W / Zero 2 W: use the **data** USB port (not PWR) and enable `dtoverlay=dwc2` in `config.txt`.
* Raspberry Pi 4: the USB-C port can act as a device; `dwc2` (or the board's UDC driver) must be loaded.
* Other SBCs with a UDC (for example some Rock Pi boards).

Standard USB-A ports, most PCs and x86_64 virtual machines have **no UDC**. On those hosts the installer still
finishes, `retronas-usb-cdrom.service` does not crash-loop, and *usb-cdrom > UDC Status* prints a clear message.

Copy disc images into `<retronas_path>/cdrom` (default `/data/retronas/cdrom`, override with
`retronas_usb_cdrom_path` in `ansible/retronas_vars.yml`). Then use *usb-cdrom > Select ISO* to present a disc,
*Eject* to unload it, or *Swap ISO* to change discs. Only `.iso` files inside that folder are accepted; the helper
checks ISO9660 / UDF volume descriptors and rejects path tricks.

The existing *linux-gadgets* mass-storage menu is unchanged. Only one gadget can own the UDC at a time, so stop
the other gadget before starting the CD-ROM drive.

Tests: `scripts/maint/tests/test-usb-cdrom.sh` (no root or real UDC required).

## Optional: Disk Image Manager + iSCSI Target Mode

The *Install* menu entry *iscsi-target* (index `107`) adds two tools that share one folder,
`<retronas_path>/images` (for example `/data/retronas/images`):

1. **Disk Image Manager** (`disk-image-manager.sh`) creates, lists, inspects, grows and safely removes raw
   disk images (`.img`, and it will also list `.ima` / `.iso` files you copy in). Images are sparse by
   default so a 40 GiB file does not use 40 GiB until the client writes to it. `--full` allocates every
   byte. Names may only use letters, numbers, `.`, `_` and `-`. Create and grow refuse to fill the disk
   (64 MiB is kept free by default). Shrink needs `--shrink --yes`. Remove asks you to type `DELETE`.
   RetroNAS never formats, partitions or mounts an image.
2. **iSCSI Target Mode** (`iscsi-target.sh`) exports those images as LUNs with Debian's Linux LIO stack
   (`targetcli-fb` / `rtslib-fb`) on **TCP 3260**. Retro PCs (Windows iSCSI initiator), virtual machines
   and Linux `open-iscsi` clients attach an image as a local disk. The existing *open-iscsi* menu is the
   initiator side (RetroNAS connecting *to* a NAS). This module is the target side (clients connecting
   *to* RetroNAS).

Nothing is exported until you map an image. `retronas-iscsi-target.service` restores the saved map at boot.
With the RetroNAS firewalld zones, TCP 3260 is opened in the `retronas-retro` zone only.

Default IQN: `iqn.2026-12.local.retronas:<hostname>`. Demo mode is on by default: any initiator that can
reach the port can attach a mapped image. Use it on a private retro network only. To require an initiator
IQN list or CHAP, edit `/etc/retronas/retronas-iscsi-target.conf` (written once, never overwritten) and
run `iscsi-target.sh apply`.

Size presets cover niche media as well as PC disks: 360K/720K/1.2M/1.44M/2.88M floppies, Zip 100/250,
FAT16 2 GiB, original Xbox 8/10 GiB, Windows 98/XP disks, 32 GiB FAT32 (Wii / PS3 USB), and 40/80 GiB
PlayStation 2 HDD images (`ps2-40`, `ps2-80`). `.iso` and `.ima` files are exported read-only.

The image manager can run as the RetroNAS user when that user can write the images folder. Mapping a LUN
needs root (`targetcli`).

### USB gadget (optional, Pi Zero-class only)

The same raw images can be offered as a USB disk with Linux `g_mass_storage` on boards that have USB OTG
(Raspberry Pi Zero / Zero W / Zero 2 W, some Pi 4 ports, Rock Pi 4). That path stays in the existing
*linux-gadgets* module. This installer never loads `g_mass_storage`, so x86_64 PCs and virtual machines
are left alone.

On a Pi, enable the `dwc2` overlay yourself (RetroNAS does not edit `config.txt`), then either pick the
image in *linux-gadgets > Mass Storage* or run:

```
sudo modprobe g_mass_storage file=/data/retronas/images/NAME.img stall=0 ro=0 removable=1
```

`disk-image-manager.sh gadget NAME` prints the same notes and reports whether the module exists on this
kernel. Do not map an image over iSCSI and export it as a USB gadget at the same time.

Clients: point an iSCSI initiator at `<retronas-ip>:3260` and log in to the IQN from *Target Status*.
On Linux, *open-iscsi > Targets* can discover and log in. Windows 7 and later include an initiator;
Windows 2000/XP/Vista need Microsoft's iSCSI initiator package.

Tests: `scripts/maint/tests/test-iscsi-target.sh` (no root, no LIO kernel modules, mock `targetcli`).

## Optional: Per-console USB gadget + iSCSI storage presets

The *Install* menu entry *console-storage* builds curated disk images for consoles that expect a
particular filesystem and folder layout, then exports those images with the Linux USB Mass Storage
gadget or with the existing iSCSI Target (`targetcli` / LIO).

Presets: Wii / vWii (FAT32, 32 KB clusters, `/wbfs` + `/games`), PlayStation 2 OPL (`/DVD`, `/CD`,
`/ART`, `/VMC`, `/CFG`), PlayStation 3 (`/PS3ISO`, `/GAMES`, `/packages`), Xbox 360
(`/Content/0000000000000000`), mini/classic USB consoles, and Windows 9x / XP iSCSI LUNs.

Helper: `/opt/retronas/bin/retronas-console-storage` (`list-presets`, `create-image`, `export-usb`,
`export-iscsi`, `status`, `unexport`). `-n` is a dry run. USB export is skipped cleanly when the
host has no USB Device Controller (typical for x86_64 PCs and virtual machines).

See `doc/console_storage_presets.md`. Tests: `tests/test-console-storage-presets.sh`.

## Optional: WS-Discovery (wsdd2) for Windows 10/11

Windows 10 and 11 no longer use the SMBv1 Computer Browser, so a Samba server often does not show up under
**Network** in File Explorer. The *Install* menu entry *wsdd2* installs Debian 13's `wsdd2` daemon, which answers
WS-Discovery probes and LLMNR name lookups. Install *samba* as well: `wsdd2.service` is bound to `smbd`, and the
advertised workgroup and NetBIOS name are read from Samba (`testparm`) unless you override them.

| What Windows uses | Port | Who listens |
| --- | --- | --- |
| WS-Discovery multicast | UDP 3702 | `wsdd2` |
| WS-Discovery metadata | TCP 3702 | `wsdd2` (Debian 13). Python `wsdd` on older releases uses TCP 5357 instead; `wsdd2` does **not** listen on 5357, so RetroNAS does not open it |
| LLMNR | UDP 5355 and TCP 5355 | `wsdd2`. If `systemd-resolved` is installed, its LLMNR is turned off so the two daemons do not fight over 5355 |
| NetBIOS name / datagram / session | UDP 137, UDP 138, TCP 139 | Samba `nmbd`, not `wsdd2`. The Samba installer already opens the firewalld `samba` service on the retro zone |
| SMB | TCP 445 | Samba |

With the firewalld zones the `retronas-wsdd2` service is opened in both the `retronas-retro` and `retronas-modern`
zones, because Windows 10/11 PCs usually sit on the modern network. If you set up the zones after installing wsdd2,
the zones installer opens the ports again when `/usr/sbin/wsdd2` is present.

The names default to the Samba workgroup, the Samba NetBIOS name (RetroNAS sets `retrosmb` when Samba is installed
through its own menu) and the system host name. Override them in `retronas_vars.yml` with `retronas_wsdd2_workgroup`,
`retronas_wsdd2_netbios_name`, `retronas_wsdd2_hostname` and optionally `retronas_wsdd2_interface`, then run the
installer again. A reinstall always restarts `wsdd2`: SIGHUP rebinds interfaces but does not re-read the names.

On the Windows PC, turn on Network discovery and make sure the network is Private. Discovery is link-local multicast,
so a Docker bridge or a routed network between the PC and RetroNAS will hide the server. *wsdd2 > Check* shows the
service, the Samba names and the listening ports.

Test script: `scripts/maint/tests/test-wsdd2.sh`.

## Optional: Serial Mouse Emulator

The *Install* menu entry *serial-mouse* lets a USB mouse on the RetroNAS machine act as a classic
serial mouse for DOS and vintage PCs. The emulator reads the USB mouse and writes Microsoft,
Logitech, Microsoft wheel or Mouse Systems packets to a serial port. Protocol behaviour follows
[USB-Mouse-to-Serial](https://github.com/mborjesson/USB-Mouse-to-Serial) (GPL-2.0), pinned at
`1eb1688e2a018eed1353d46bbb6ec56df06e1839`. That upstream program builds on Debian 13, but a missing
serial port exits 1 (systemd would restart in a loop), a missing mouse waits forever, and PTY
devices have no modem-control ioctls. RetroNAS therefore builds `retronas-serial-mouse`, which
speaks the same protocols and exits 78 when hardware or config is missing.

**Hardware you need**

* A Raspberry Pi or other Linux RetroNAS host
* A USB mouse plugged into that host
* A serial port, or a USB-to-RS232 adapter (some cheap adapters mishandle 1200 baud 7N1)
* A null-modem cable from that port to COM1/COM2 of the vintage PC
* A DOS mouse driver (Microsoft Mouse, CuteMouse, or a Mouse Systems driver)

On a Raspberry Pi the GPIO UART (`/dev/serial0`) is often the Linux serial console. Prefer a USB
serial adapter, or disable the console before using the onboard UART. Do not share the port with
tcpser, Munt serial MIDI, or printing capture.

**Settings** are in `/etc/retronas/serial-mouse.conf` (written once, not overwritten). Default
protocol is Microsoft 2-button at 1200 baud. Restart with *serial-mouse > Start* after a change.
*serial-mouse > Devices* lists mice and serial ports.

Without a mouse or serial port the installer still finishes and tells you what is missing.
`retronas-serial-mouse.service` then exits 78 and does not restart in a loop. Plug the hardware in
and choose *Start*.

Tests: `scripts/maint/tests/test-serial-mouse.sh` (no physical mouse or serial adapter required).

## Optional: PXE extras (PLOP, iPXE, floppy images)

These extras sit on top of the existing *PXE boot* module. They do not change the FreeDOS or netboot.xyz
installers, and they stay inside the *PXE boot* submenu. Nothing here is needed for the base PXE install.
Run them from *PXE boot* or call `/opt/retronas/scripts/pxe-fetch-extras.sh <command>` /
`/opt/retronas/scripts/pxe-scan-floppies.sh`.

| PXE menu entry | Command | What it does |
| --- | --- | --- |
| Install PLOP Boot Manager | `plop` | downloads `plpbt-5.0.15.zip` from the official PLOP site ([download.plop.at](https://download.plop.at/files/bootmngr/plpbt-5.0.15.zip)), checks a pinned SHA-256, and installs `plop/plpbt.bin` plus the niche PCMCIA and USB 4K-sector builds. Also copies the 1.44 MB PLOP floppy images into `pxe/floppies` so they can boot through memdisk. A file that is already there is never replaced. |
| Refresh PLOP Boot Manager | `plop -f` | the same, but replaces the installed PLOP files |
| Remove PLOP Boot Manager | `remove-plop` | deletes the PLOP boot files and floppy images, then rebuilds the menu |
| Install / Update iPXE | `ipxe` | copies iPXE from the Debian `ipxe` package (`/usr/lib/ipxe`: `undionly.kpxe`, `undionly.kkpxe`, `ipxe.pxe`, `ipxe.lkrn`, `ipxe.efi`, `snponly.efi`) into `pxe/ipxe`, writes the HTTP/TFTP boot menu, and starts `retronas-pxe-http` |
| Remove iPXE | `remove-ipxe` | deletes the iPXE files and menu entries and stops the HTTP server |
| Refresh Floppy Images | `pxe-scan-floppies.sh` | scans `pxe/floppies` for `.img` / `.ima` files and rebuilds the PXE menu |

**PLOP Boot Manager** is for older PCs whose BIOS can PXE boot but cannot boot from USB or CD. After PXE
starts PLOP (`LINUX plop/plpbt.bin`), pick USB or CD in the PLOP menu. The PCMCIA build is for older
laptops, the experimental USB 4K-sector build is for later USB sticks. PLOP is BIOS only.

**iPXE** chainloads from the PXELINUX menu. The main BIOS entry uses `ipxe.lkrn` with `autoexec.ipxe`,
which loads `pxe/ipxe/menu.ipxe`. Extra BIOS entries chainload `undionly.kpxe` (NIC PXE stack),
`undionly.kkpxe` (keep PXE) and `ipxe.pxe` (iPXE native drivers). Clients that already run iPXE are
tagged by dnsmasq (`/etc/dnsmasq.d/retronas-pxe.ipxe.conf`) and offered the iPXE menu. UEFI x64 clients
get extra boot choices for `ipxe.efi` and `snponly.efi`, because `syslinux.efi` cannot start other EFI
programs. The iPXE menu tries HTTP first (`retronas-pxe-http`, TCP port 8099 by default, override with
`retronas_pxe_http_port`) and falls back to TFTP. The HTTP server only serves the `pxe` folder, with
Range requests for large images. With the RetroNAS firewalld zones, installing iPXE opens that TCP port
in the retro zone. When LanDisc is installed, the same iPXE menu also offers a LanDisc chainload to
`http://<retronas-ip>:<landisc-http-port>/boot/landisc.ipxe`.

**Floppy images:** drop user-provided `.img` or `.ima` files into `<retronas_path>/pxe/floppies` (also
inside the Samba share `pxe`) and run *Refresh Floppy Images* or *Rebuild Boot Menu*. Each image becomes
a memdisk entry. Known floppy sizes (160K, 180K, 320K, 360K, 720K, 1.2M, 1.44M, 1.68M DMF, 1.72M DMF,
2.88M) get the memdisk `floppy` option. A `<image>.opts` file next to an image overrides that. File names
follow the same rules as `pxe/images` (letters, numbers and `. _ - +` only). Like every memdisk image,
floppy boot is BIOS only. Images in `pxe/images` keep working as before.

Tests: `scripts/maint/tests/test-pxe-extras.sh` (also runs `test-pxe-menu.sh`). No root required.

## Optional: Mac OS 9 NetBoot

The *Install* menu entry *macos9-netboot* (index 110) lets New World ROM Macs
(tray-loading iMac G3, Power Mac G3/G4, early iBook and PowerBook) start Mac OS 9 from the network.
Hold **N** at boot.

The installer creates `<retronas_path>/apple/netboot` and leaves NetBoot **disabled**. PXE
(`dnsmasq` proxyDHCP + `tftpd-hpa`) and `dnsmasq-retro` keep their configs. Choose *Enable* when
you are ready: the module adds a dnsmasq drop-in if one of those DHCP servers already owns UDP 67,
otherwise it starts its own BOOTP/BSDP daemon. PXE proxyDHCP does not answer Apple NetBoot by itself,
so the drop-in adds a Mac-only tagged address range and leaves the PXE `dhcp-range=...,proxy` line
unchanged. The drop-in matches BSDP LIST (`option 43` type 1) and SELECT (type 2) separately, so
later Open Firmware Macs get an image list first and the boot file plus AFP/NFS root path after they
select an image. *Disable* removes the drop-in and stops that daemon.

**You need your own files.** Apple ROMs and disk images are copyrighted. RetroNAS does not include
or download them. Copy files from your Mac OS 9 / NetBoot media into `<retronas_path>/apple/netboot`:

| File | Required | Role |
| --- | --- | --- |
| `Mac OS ROM` | yes | Open Firmware loads this over TFTP |
| `MacROM` | created for you | same file, no spaces, the name advertised to the Mac |
| `NetBoot HD.img` | yes | boot disk image, mounted over AFP (or NFS) |
| `Applications HD.img` | recommended | applications disk image |
| `client/` | created | writable per-client shadow images |
| `*.nbi/` | optional | Mac OS X style NetBoot bundles |

*Check* (`macos9-netboot.sh status`) reports missing files and the BOOTP/BSDP, TFTP and AFP/NFS
service state. Install *netatalk4* so the Mac can mount the images. AFP user and password are set
in `/etc/retronas/macos9-netboot.conf` (or `retronas_macos9_*` in `retronas_vars.yml`) and are sent
in clear text in the BOOTP reply, as Mac OS 9 NetBoot requires.

**TFTP "Missing mode".** Upstream RetroNAS notes recorded `sending NAK (4, Missing mode)` from
`tftpd-hpa` while trying to NetBoot Mac OS 9. That NAK is what `tftpd-hpa` returns when the TFTP
RRQ has an **empty filename** or **no mode string**. Open Firmware uses the BOOTP `file` field as
the TFTP name, so a PXE-only dnsmasq reply with no Mac boot file makes the Mac send that bad RRQ
and then fall back to the local disk. A well-formed RRQ for `apple/netboot/MacROM` with mode
`octet` is served correctly by `tftpd-hpa`, including a name with spaces (`Mac OS ROM`).
`atftpd` is more lenient (it accepts a missing mode) but conflicts with the `tftpd-hpa` package
PXE already uses. `dnsmasq` TFTP would also fight `tftpd-hpa` for UDP 69. This module therefore
keeps `tftpd-hpa`, always advertises `apple/netboot/MacROM`, and while NetBoot is enabled adds a
systemd drop-in that refuses `blksize`/`tsize` so Open Firmware gets classic 512-byte DATA instead
of an OACK it may reject. `/etc/default/tftpd-hpa` is not rewritten.

Compatible firmware:

* NetBoot 1.0 (BOOTP, client id `Apple MacNC`): some tray-loading iMacs, Power Mac G3, Yikes G4, Lombard
* NetBoot 2.0 (BSDP, vendor class `AAPLBSDPC`): later Open Firmware Macs

Tests: `scripts/maint/tests/test-macos9-netboot.sh`.

## Optional: EmulatorJS

The *Install* menu entry *emulatorjs* (index `111`) starts a browser frontend so any
modern device on the LAN can play games from this RetroNAS ROM library. RetroNAS does
not include, download, or generate game ROMs or BIOS files.

Install it from *Install* > *emulatorjs* > *Install* (or run
`ansible-playbook ansible/install_emulatorjs.yml`). This installs a Python 3
standard-library HTTP server, enables `retronas-emulatorjs.service`, and opens TCP
port `8088` in the RetroNAS firewalld zones (configurable with
`retronas_emulatorjs_port` and `retronas_emulatorjs_host` in `retronas_vars.yml`).

Open `http://<retronas-ip>:8088/` in a browser. The library page lists systems that
map onto EmulatorJS cores, for example:

| RetroNAS folders | EmulatorJS core |
| --- | --- |
| `roms/nintendo/nes`, `roms/nintendo/famicom`, `roms/nes` | `nes` |
| `roms/nintendo/snes`, `roms/nintendo/superfamicom`, `roms/snes` | `snes` |
| `roms/nintendo/gameboy`, `roms/gb` | `gb` |
| `roms/nintendo/gameboycolor`, `roms/gbc` | `gb` |
| `roms/nintendo/gameboyadvance`, `roms/gba` | `gba` |
| `roms/nintendo/nintendo64`, `roms/n64` | `n64` |
| `roms/nintendo/ds`, `roms/nds` | `nds` |
| `roms/sega/megadrive`, `roms/sega/genesis`, `roms/genesis` | `segaMD` |
| `roms/sega/mastersystem`, `roms/sms` | `segaMS` |
| `roms/sega/gamegear` | `segaGG` |
| `roms/sony/playstation1`, `roms/psx` | `psx` |
| `roms/nec/pcengine`, `roms/pce` | `pce` |
| `roms/atari/2600`, `roms/atari2600` | `atari2600` |

Save states and SRAM work in the browser (EmulatorJS IndexedDB). The server also
accepts copies under `<retronas_path>/saves/emulatorjs`. BIOS files, when a core
needs them, are read from `<retronas_path>/bios` if you placed your own dumps there.

### Offline assets

Default asset mode is `local`. The installer tries to download the pinned EmulatorJS
release (`4.2.3`) into `/opt/retronas/share/emulatorjs/data`. After that download,
play works on an isolated retro LAN with no internet. If the machine is offline
during install, run *Sync Assets* (`emulatorjs.sh sync-assets`) later.

To load EmulatorJS from the official CDN instead, set
`retronas_emulatorjs_asset_mode: "cdn"` and run the installer again.

Helper commands: `emulatorjs.sh status`, `check`, `sync-assets`, `list-systems`.
Add `pause` when calling from a terminal if you want the menu-style wait.

Tests: `scripts/maint/tests/test-emulatorjs.sh`.

## Optional: Skyscraper (ROM artwork and metadata)

The *Install* menu entry *skyscraper* (index 112) builds [Skyscraper](https://github.com/Gemba/skyscraper),
the maintained Qt scraper originally written by Lars Muldjord. It gathers covers, screenshots and
game metadata into a local cache, then writes `gamelist.xml` and artwork for EmulationStation,
RetroPie, Pegasus and AttractMode.

On Debian 12 and 13 the installer prefers Qt6 (`qmake6`) and falls back to Qt5 only when Qt6 is
missing. The binary is installed under `<retronas_root>/bin/skyscraper`.

Default folders:

| Path | Role |
| --- | --- |
| `<retronas_path>/roms` | RetroNAS ROM tree (`roms/<manufacturer>/<system>`) |
| `<retronas_path>/skyscraper-cache` | Persistent Skyscraper resource cache |
| `/etc/retronas/skyscraper/config.ini` | Default Skyscraper config |
| `/etc/retronas/skyscraper/credentials.ini` | ScreenScraper / TheGamesDB / IGDB logins, mode **0600** |

RetroNAS stores ROMs as `roms/nintendo/snes`, while Skyscraper platform names are `snes`, `nes`,
`megadrive` and so on. *List Platforms* (`skyscraper.sh list-platforms`) prints that mapping.
`config.ini` points each platform at the matching RetroNAS folder and keeps the cache in
`skyscraper-cache`.

Helper commands (`<retronas_root>/scripts/skyscraper.sh`):

* `status` / `check` — binary, cache stats, configured platforms, and a credential check that
  never prints secrets
* `list-platforms` — RetroNAS folders mapped to Skyscraper names
* `scrape <platform> [source]` — gather metadata and artwork into the cache (`--dry-run` prints
  the planned command with credentials redacted)
* `generate <platform> [frontend]` — write `gamelist.xml` and artwork from the cache
* `set-credentials` — save scraper logins without echoing them

ScreenScraper, TheGamesDB and IGDB need accounts or API keys. Put them in with *Set Credentials*.
The credentials file is owned by the RetroNAS user and mode `0600`. It is not stored in
`retronas_vars.yml` and must never be committed.

Override the folders with `retronas_skyscraper_*` in `retronas_vars.yml`.

Tests: `scripts/maint/tests/test-skyscraper.sh`.

## Optional: NetMount (MS-DOS UDP/IP network drive)

The *Install* menu entries *netmount* (index 052) and *netmount-server* (index 113) build
[NetMount](https://github.com/jrohel/NetMount) `netmount-server` from a pinned source (1.8.1) and
run it as `retronas-netmount.service`. NetMount is a companion to EtherDFS: both give a DOS PC a
network drive. EtherDFS is Ethernet layer 2, so the PC must sit on the same LAN segment. NetMount
speaks UDP/IP (default port **12200**), so a client on another VLAN or routed subnet can mount the
share when that UDP port can reach this machine.

The installer shares `<retronas_path>/dos` as drive **R**. Settings live in
`/etc/retronas/netmount.conf` (`BIND_PORT`, `DRIVE_R=...`, extra `DRIVE_<letter>` lines). After a
change run *Start* or `netmount.sh restart`. `netmount.sh map R /path RETRONAS` rewrites a mapping.
The helper also prints DOS client steps (`netmount.sh client`).

On the DOS PC load a Packet Driver class 1, then:

    netmount install /IP:192.168.1.50 /MASK:255.255.255.0 /GW:192.168.1.1
    netmount mount 192.168.1.10:12200/R R

Set `/GW` to the router when the server is not on the same subnet. The protocol has no encryption
and no client login: use it on a trusted LAN or behind a VPN. UDP 12200 is opened in the retro and
modern firewalld zones. If you change the port, update the conf, the firewall, and the DOS
`mount` line.

The old RetroNAS installer downloaded a prebuilt binary into `/opt/netmount` and started
`netmount-drives-retronas.service`. This module builds from source, uses `retronas-netmount`, and
stops the old unit if it is still present.

Tests: `scripts/maint/tests/test-netmount.sh`.

## Optional: Apple II / IIGS NetBoot

The *Install* menu entry *apple2-netboot* (index 117) lets an Apple IIGS, or an
Apple IIe with an Apple II Workstation Card, NetBoot ProDOS or GS/OS over
AppleTalk. This is the same idea as classic A2SERVER: Netatalk `a2boot` serves
the boot blocks, and AFP (`afpd` / `netatalk`) serves the Apple II volumes.

Install *netatalk4* first (or let this installer rebuild Netatalk 4). `a2boot`
is produced only when Netatalk is built with `-Dwith-appletalk=true`. The
installer checks `/opt/retronas/bin/netatalk4` and rebuilds when `a2boot` is
missing.

The installer probes `/proc/net/atalk` (or `/proc/net/appletalk`). If the
kernel has no AppleTalk, it warns, leaves `a2boot` stopped and disabled, and
still creates the folders. systemd starts `atalkd`, then `netatalk`, then
`a2boot`.

**You need your own files.** Apple ROMs, ProDOS, GS/OS, and AppleShare boot
blocks are copyrighted. RetroNAS does not include or download them. Copy files
from media you own into `<retronas_path>/apple2`:

| Path | Required | Role |
| --- | --- | --- |
| `a2boot/ProDOS16 Boot Blocks` | IIGS | first-stage IIGS boot blocks |
| `a2boot/ProDOS16 Image` | IIGS | second-stage image (`Fizzy` and loaders) |
| `a2boot/Apple :2f:2fe Boot Blocks` | IIe | Workstation Card boot blocks (`//e` slash encoded as `:2f:`). `Apple IIe Boot Blocks` is accepted and renamed. |
| `A2BOOT/SYSTEM/` | GS/OS | Network Server Startup files, including `START.GS.OS` |
| `A2FILES/` | recommended | extra ProDOS / GS/OS files |

`a2boot` reads those three boot files from
`/opt/retronas/bin/netatalk4/etc/a2boot`, which the installer links to
`apple2/a2boot`. AFP volumes `A2FILES` and `A2BOOT` use `prodos = yes` and
`casefold = toupper`. `A2BOOT` is last in `afp.conf` so the IIGS sees it first.
Use ProDOS names: 15 characters, letters, digits, and period.

*Check* (`apple2-netboot.sh status`) reports `a2boot`, `atalkd`, `netatalk`,
boot-folder contents, and the AFP volumes. *Init folders* creates the layout
without adding Apple files. *Preview* prints the paths and AFP snippet.
*IIGS Guide* covers Control Panel -> Slots -> AppleTalk and Startup Slot.

On the IIGS: open the Control Panel, set the AppleTalk slot (built-in on ROM 3,
or Your Card for a Workstation / EtherTalk card), and set Startup Slot to that
same slot. Apple IIgs AFP passwords are limited to 8 characters; the installer
adds `uams_clrtxt.so` and `uams_randnum.so` if they are missing.

Tests: `scripts/maint/tests/test-apple2-netboot.sh`.

## Optional: 3DS CIAServer

The *Install* menu entry *3ds ciaserver* (index `118`) serves your own Nintendo 3DS / 2DS
`.cia` and `.3dsx` packages over the LAN so FBI, Boop, custom-install, or a phone browser
can install them without pulling the SD card. RetroNAS does not include, download, or
generate game packages.

This module complements *3DS QR Codes*. That older module still uses nginx on port **80**
and pre-generated PNG files under `3ds/qr`. CIAServer uses a dedicated Python HTTP server
on TCP **8100** by default, with a live web index and per-file QR codes. The two can run
together.

Install it from *Install* > *3ds ciaserver* > *Install* (or run
`ansible-playbook ansible/install_3ds_ciaserver.yml`). This installs
`retronas-3ds-ciaserver.service`, `qrencode`, and opens TCP 8100 in the RetroNAS firewalld
zones (configurable with `retronas_3ds_ciaserver_port`, `retronas_3ds_ciaserver_host`, and
`retronas_3ds_ciaserver_base_url` in `retronas_vars.yml`).

Copy packages to:

* `<retronas_path>/3ds/cia` for `.cia` files (same folder as 3DS QR Codes)
* `<retronas_path>/3ds/3dsx` for `.3dsx` files

Open `http://<retronas-ip>:8100/` on a phone or PC. Each package shows a QR code whose
payload is the exact LAN URL, for example `http://192.168.1.10:8100/files/cia/homebrew.cia`.
On the 3DS: FBI → Remote Install → Scan QR Code.

To push a URL instead of scanning:

1. On the 3DS open FBI → Remote Install → Receive URLs over the network (TCP 5000 on the console).
2. On RetroNAS run `/opt/retronas/scripts/3ds-ciaserver.sh push <3ds-ip> <file.cia>`.

The helper implements the FBI `servefiles` protocol: a 4-byte big-endian payload length
followed by the ASCII URL. Downloads support HTTP `HEAD` and `Range` (`206 Partial Content`).
Paths are confined to the 3DS package folder; `..` segments and symlinks that leave that
folder are rejected.

If the 3DS cannot guess the RetroNAS address, set
`retronas_3ds_ciaserver_base_url: "http://<lan-ip>:8100"` and run the installer again.

Helper commands: `3ds-ciaserver.sh status`, `check`, `list`, `push <3ds-ip> <file>`,
`restart`, `guide`. Add `pause` when calling from a terminal if you want the menu-style wait.

LAN only: there is no password. Do not expose this port to the internet.

Tests: `scripts/maint/tests/test-3ds-ciaserver.sh`.

## Optional: PS Vita PKGj custom repo

The *Install* menu entry *vita-pkgj* (index `119`) hosts a LAN custom repo for
[PKGj](https://github.com/blastrock/pkgj) and [Usagi PKGj](https://github.com/coelhomarcus/usagi-pkgj)
on a PS Vita or PSTV with HENkaku / Enso. PKGj reads TSV lists and downloads `.pkg` files over HTTP.
RetroNAS does not include, download, or generate game packages or zRIF licenses; it only indexes
and serves files you place on this machine.

Install it from *Install* > *vita-pkgj* > *Install* (or run
`ansible-playbook ansible/install_vita_pkgj.yml`). This installs a Python 3 TSV generator and a
standard-library HTTP server, enables `retronas-vita-pkgj.service`, and opens TCP port `8101` in
the RetroNAS firewalld zones (configurable with `retronas_vita_pkgj_port`,
`retronas_vita_pkgj_host`, `retronas_vita_pkgj_path`, and `retronas_vita_pkgj_advertise` in
`retronas_vars.yml`).

### Folder Layout

Default repo folder: `<retronas_path>/vita/pkgj`

* `psv/` PS Vita games → `PSV_GAMES.tsv` (`url_games`)
* `dlc/` PS Vita DLC → `PSV_DLCS.tsv` (`url_dlcs`)
* `psm/` PlayStation Mobile → `PSM_GAMES.tsv` (`url_psm_games`)
* `psx/` PS1 classics as PKG → `PSX_GAMES.tsv` (`url_psx_games`)
* `psp/` PSP games as PKG → `PSP_GAMES.tsv` (`url_psp_games`)

The scanner reads the PKG header Content ID (`\x7fPKG` at offset `0x30`) for Title ID and region.
If a header is missing, a Title ID in the filename is used. Optional zRIF sidecars (`Game.zrif` or
`Game.txt` next to `Game.pkg`) are copied into the PSV / DLC / PSM lists. Use zRIFs from your own
dumps. After adding files, run *Scan / Rebuild* (`vita-pkgj.sh scan`).

### Configuring PKGj on the console

1. Install PKGj or Usagi PKGj and enable unsafe homebrew in HENkaku settings.
2. Run *Config* (`vita-pkgj.sh config`) and paste the lines into `ux0:pkgj/config.txt`
   (or `ur0:pkgj/config.txt`), for example:

```
url_games http://<retronas-ip>:8101/PSV_GAMES.tsv
url_dlcs http://<retronas-ip>:8101/PSV_DLCS.tsv
url_psm_games http://<retronas-ip>:8101/PSM_GAMES.tsv
url_psx_games http://<retronas-ip>:8101/PSX_GAMES.tsv
url_psp_games http://<retronas-ip>:8101/PSP_GAMES.tsv
```

3. Refresh the PKGj database on the console. Package downloads support HTTP `HEAD` and `Range`
   (`206 Partial Content`).

Helper commands: `vita-pkgj.sh status`, `check`, `scan` / `rebuild`, `config`, `restart`, `guide`.

Tests: `scripts/maint/tests/test-vita-pkgj.sh`.

## Optional: Switch NUT / Tinfoil LAN Games Server

The *Install* menu entry *switch-nut* (index `120`) starts a LAN HTTP server so a
Nintendo Switch running custom firmware can install backups with Tinfoil or DBI.
RetroNAS does not include, download, or generate game files, title keys, or firmware.
Place dumps you are legally allowed to use in `<retronas_path>/roms/nintendo/switch`.

Install it from *Install* > *switch-nut* > *Install* (or run
`ansible-playbook ansible/install_switch_nut.yml`). This installs a Python 3
standard-library HTTP server, enables `retronas-switch-nut.service`, and opens TCP
port `9000` in the RetroNAS firewalld zones (configurable with
`retronas_switch_nut_port` and `retronas_switch_nut_host` in `retronas_vars.yml`).

Supported files: `.nsp`, `.nsz`, `.xci`, `.xcz`. The server rejects path traversal
and symlinks that escape the Switch folder, and it honours HTTP `Range` requests
so large XCI/NSP installs can resume.

| Client | URL |
| --- | --- |
| Tinfoil File Browser / NUT HTML listing | `http://<retronas-ip>:9000/` |
| Tinfoil custom shop index | `http://<retronas-ip>:9000/index.json` |
| DBI ApacheHTTP | `RetroNAS=ApacheHTTP\|http://<retronas-ip>:9000/` |
| DBI URLList | `RetroNAS=URLList\|http://<retronas-ip>:9000/?DBI` |

Optional HTTP Basic Auth: set `retronas_switch_nut_user` and
`retronas_switch_nut_pass` in `retronas_vars.yml`, then run the installer again.
Credentials are written to `/etc/retronas/switch-nut.env` (mode `0600`) and must
never be committed. DBI accepts `http://user:password@host:9000/` in `dbi.config`.

Helper commands (`<retronas_root>/scripts/switch-nut.sh`):

* `status` / `check` — URL, ROM folder, auth flag, and service state
* `scan` — indexed NSP/NSZ/XCI/XCZ count and size
* `tinfoil-config` — exact Tinfoil and DBI LAN setup lines
* `restart` — restart `retronas-switch-nut`
* `guide` — longer client notes

Tests: `scripts/maint/tests/test-switch-nut.sh`.

## Optional: PS3 PKGi / FPKGi+ / ezRemote

RetroNAS can host **your own** PlayStation 3 `.pkg` backups for
[PKGi PS3](https://github.com/bucanero/pkgi-ps3),
[FPKGi+](https://github.com/jw-notes/FPKGiPLUS-PS3) and
[ezRemote Client](https://github.com/cy33hc/ps3-ezremote-client) on CFW/HEN consoles.
RetroNAS does not include, download, or generate packages, `.rap` files, or licence keys.

Install it from *Install* > *ps3-pkg* > *Install* (index 121), or run
`ansible-playbook ansible/install_ps3_pkg.yml`. This installs a Python 3 HTTP server
(`/opt/retronas/bin/ps3_pkg/ps3-pkg-server.py`), enables `retronas-ps3-pkg.service`,
opens TCP port `8102` in the retro and modern firewalld zones (override with
`retronas_ps3_pkg_port` / `retronas_ps3_pkg_host`), and writes PKGi catalogs from the
packages already on disk.

### Folder layout

Place files under `roms/sony/playstation3/pkg` (also linked at `ps3/pkg`):

* `games/`, `updates/`, `dlc/`, `themes/` — categorised packages
* `rap/` — optional `.rap` files named after the Content ID or Title ID
* `.pkg` files in the top of the package folder are classified from the folder, the
  filename, then the PKG Content Type / Package Type fields

The scanner reads the public PS3 PKG header (`\x7fPKG`, Content ID at offset `0x30`)
and matches a 16-byte `.rap` when one is present. Catalog `rap` columns are filled
only from those local files. Scan output never prints RAP bytes.

After you add or remove packages:

```
/opt/retronas/scripts/ps3-pkg.sh rebuild
```

Helper commands: `status`, `check`, `scan`, `rebuild`, `config`, `restart`, `guide`.

### Console setup

`ps3-pkg.sh config` prints a ready `config.txt` for
`/dev_hdd0/game/NP00PKGI3/USRDIR/config.txt`:

```
url_games http://<retronas-ip>:8102/pkgi_games.txt
url_dlcs http://<retronas-ip>:8102/pkgi_dlcs.txt
url_updates http://<retronas-ip>:8102/pkgi_updates.txt
url_themes http://<retronas-ip>:8102/pkgi_themes.txt
```

In PKGi choose **Refresh**. FPKGi+ can use the same PKGi lists, or the
`GAMES.json` / `DLC.json` catalogs. In ezRemote Client connect to
`http://<retronas-ip>:8102/` (HTTP directory listing). RAP files next to a PKG, or
in `rap/`, are installed with the package.

Downloads support HTTP `HEAD` and `Range` (`206 Partial Content`). Paths that
leave the package folder, and symlinks that escape it, are rejected.

If RetroNAS nginx is installed, the same tree is also visible on the files vhost
at `http://<retronas-ip>/roms/sony/playstation3/pkg/`. Use the dedicated port
`8102` service for live catalogs and Range support. An optional nginx location
snippet is written to `/etc/nginx/retronas-ps3-pkg.conf` when `/etc/nginx` exists.

Tests: `scripts/maint/tests/test-ps3-pkg.sh`.

## Optional: LanDisc (multi-slot network CD-ROM / ISO server)

The *Install* menu entry *landisc* (index `122`) installs
[LanDisc](https://github.com/CraZyP-industries/landisc) (MIT), a multi-slot
network CD-ROM / ISO server for MS-DOS, Windows, Classic Mac OS, and macOS.
LanDisc reads ISO 9660, Joliet, Rock Ridge, UDF, BIN/CUE, and HFS/HFS+ images
and presents each loaded disc as a normal network folder. This installer uses
LanDisc v0.6.0. The same library also accepts MDS/MDF images, `.ima`, `.vfd`,
`.dsk`, and `.flp` floppy images, and audio-only CDs from BIN/CUE, CloneCD, or
Alcohol 120% images. No additional settings are needed for these formats.
Floppy images cannot be loaded into optical CD-ROM slots. Audio CDs emulate
playback controls; no sound is sent over iSCSI.
See [disk image formats](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/docs/formats.md),
[MDS/MDF limits](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/docs/protected-discs.md), and
[CD audio](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/docs/cd-audio.md).
RetroNAS does not include or download disc images.

Install Docker Engine and the Compose plugin first. The LanDisc installer
does not install Docker. On Debian you can use `docker.io` and
`docker-compose-v2`, or the official Docker Engine packages. Then run
*Install* > *landisc* > *Install* (or `ansible-playbook ansible/install_landisc.yml`).

By default the installer pulls the public multi-arch GHCR images
`ghcr.io/crazyp-industries/landisc:0.6.0` and
`ghcr.io/crazyp-industries/landisc-afp:0.6.0` (`linux/amd64` and
`linux/arm64`). Set `retronas_landisc_image_mode: "source"` to clone
`v0.6.0` into `/opt/retronas/bin/landisc` (override with
`retronas_landisc_install_path`) and build those images locally.
The installer creates `<retronas_path>/isos` for images and
`/var/lib/landisc` for slot views and cache, renders `landisc.yaml` plus a
RetroNAS Compose file, and starts `retronas-landisc.service`.

### Port-conflict safety

A RetroNAS VM may already run native Samba on TCP 139/445 and native Netatalk 4
on TCP 548. EmulatorJS uses TCP 8088 and Cockpit uses TCP 9090. LanDisc
therefore defaults to Docker **bridge** networking and remapped host ports:

| Setting | Default | Why |
| --- | --- | --- |
| `retronas_landisc_image_mode` | `ghcr` | Pull public GHCR images; `source` builds from the git tag |
| `retronas_landisc_image_tag` | `0.6.0` | GHCR tag for both `landisc` and `landisc-afp` |
| `retronas_landisc_network_mode` | `bridge` | Host mode would bind container ports on the VM |
| `retronas_landisc_http_port` | `8089` | Avoids EmulatorJS 8088 and Cockpit 9090; use 8080 if it is free |
| `retronas_landisc_telnet_port` | `2323` | LanDisc Telnet menu |
| `retronas_landisc_smb_enabled` | `true` | Set `false` to leave SMB to host Samba |
| `retronas_landisc_smb_port` | `4455` | Avoids native Samba on 445 |
| `retronas_landisc_afp_enabled` | `false` | Optional `--profile afp` sidecar |
| `retronas_landisc_afp_port` | `5480` | Avoids native Netatalk on 548 |
| `retronas_landisc_iscsi_enabled` | `true` | iPXE `sanboot` of the install slot needs the CD-ROM LUN |
| `retronas_landisc_iscsi_port` | `3260` | Remap if the RetroNAS iSCSI Target module also uses 3260 |
| `retronas_landisc_netdrive_enabled` | `false` | Set `true` to publish and open NetDrive UDP 2002 for `LANDRV.SYS`, `LANCDX.COM`, and the Classic Mac `.LanDiscCD` driver |

LanDisc Samba inside the container always listens on 445/139. Remapping the
host SMB port only works in bridge mode. Host networking (`network_mode: host`)
makes LanDisc Samba bind TCP 445 on the VM and collides with native Samba.
Bridge mode does not carry NetBIOS broadcasts, so connect by IP address.

If you want DOS / Win9x clients on TCP 445, set `retronas_landisc_smb_enabled: false`
and share `/var/lib/landisc` (the slot views) with host Samba. Leave the AFP
sidecar off while native Netatalk owns TCP 548, or enable it on port 5480.

LanDisc itself uses SMB TCP 445/139, NetBIOS UDP 137/138, HTTP 8080,
Telnet 2323, and iSCSI 3260. The optional AFP sidecar uses TCP 548.
NetDrive uses UDP 2002 by default. The separate RetroNAS mTCP NetDrive service
also uses UDP 2002, so do not run both on the same port.

Additional optional settings are listed, commented out, in
`ansible/retronas_vars.yml.default`:

| Setting | Default | Purpose |
| --- | --- | --- |
| `retronas_landisc_iscsi_advertise` | `""` | Host or host:port announced to iSCSI clients behind NAT or port forwarding |
| `retronas_landisc_iscsi_reproduce_read_errors` | `true` | Reproduce stored read errors in raw images |
| `retronas_landisc_iscsi_read_errors_off` | `[]` | Library image paths or file names for which read errors are not reproduced |
| `retronas_landisc_netdrive_listen` | `":2002"` | NetDrive UDP listen address |
| `retronas_landisc_apps_catalog_path` | `""` | Optional JSON or YAML app catalog path inside the container |
| `retronas_landisc_apps_lookup_enabled` | `false` | Live lookup for unknown programs, using the shared lookup settings |

`scripts/patch/update-retronas_vars.sh` moves existing LanDisc version and
image settings that copied the old v0.2.0 defaults to v0.6.0. Other custom
values are left unchanged. Run the installer again to apply the upgrade.

After changing `retronas_landisc_*` in `retronas_vars.yml`, run the installer
again so Compose, the firewalld service `retronas-landisc`, and the unit match.

### Using LanDisc

Put ISO / CUE / IMG / TOAST files, MDS/MDF pairs, audio CDs, or
`.ima` / `.vfd` / `.dsk` / `.flp` floppy images in `<retronas_path>/isos`. Then, with the
defaults:

* HTML 3.2 UI: `http://<retronas-ip>:8089/` or `/legacy`
* Modern UI: `http://<retronas-ip>:8089/app/` and `/ui/`
* Mac views: `http://<retronas-ip>:8089/mac/disc1/`
* iPXE menu: `http://<retronas-ip>:8089/boot/landisc.ipxe`
* iPXE load: `http://<retronas-ip>:8089/boot/ipxe-load`
* Mac NetBoot picker: `http://<retronas-ip>:8089/boot/mac`
* Telnet: `telnet <retronas-ip> 2323`
* SMB: `\\<retronas-ip>\disc1` on TCP 4455
* REST: `http://<retronas-ip>:8089/api/v1/slots`

LanDisc pins a dedicated `install` slot next to `disc1`–`disc8`.
Co-located host views live at `/var/lib/landisc/views/{disc1..disc4,install,_LANDISC}`
and `/var/lib/landisc/views-mac/<slot>`. Point host Samba or Netatalk at those
links if you want native ports 445/548.

When PXE iPXE is installed, `pxe-rebuild-menu.sh` adds a LanDisc chainload
to the RetroNAS iPXE menu if `/etc/retronas/landisc/pxe.env` or
`compose.yml` is present. PXE keeps working when LanDisc is not installed.

If `/etc/retronas/ai-lookup.env` exists, Compose (`env_file` with
`required: false`) and systemd (`EnvironmentFile=-/etc/retronas/ai-lookup.env`)
pass `RETRONAS_AI_LOOKUP_ENABLED`, `RETRONAS_SEARXNG_URL`, `RETRONAS_LLM_URL`,
`RETRONAS_LLM_API_KEY`, and `RETRONAS_LLM_MODEL` into LanDisc. A missing file
does not stop the service.

DOS clients can swap discs through the `_LANDISC` share (`COMMAND.TXT`) or
`LANDISC.BAT`. Windows 9x can use the HTML 3.2 UI. Classic Mac OS can use
HTTP, `/boot/mac`, or AFP after you enable the sidecar. Modern macOS can use
the UI, SMB, or `/mac/<slot>/`.

### LanDisc client drivers and newer systems

The native client drivers added in LanDisc v0.6.0 are experimental:

* [Windows NT 4.0, 2000 and XP driver (experimental)](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/docs/windows-nt-driver.md)
* [Windows 95, 98 and ME VxD driver (experimental)](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/docs/windows-9x-driver.md)
* [MS-DOS and Windows 3.x LANCDX.COM driver (experimental)](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/docs/windows-3x-driver.md)
* [Classic Mac OS .LanDiscCD driver (experimental)](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/drivers/classic-mac/landisccd/README.md)
* [Windows 10 and 11 iSCSI](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/docs/windows-iscsi.md)
* [Windows 10 and 11 SafeDiscShim](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/docs/safediscshim.md)
* [Modern macOS SMB](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/docs/clients.md#modern-macos)
* [Ripping discs with landisc-rip](https://github.com/CraZyP-industries/landisc/blob/v0.6.0/docs/disc-rip.md)

The Windows NT/2000/XP and Windows 9x drivers connect over iSCSI.
`LANCDX.COM` runs on top of `LANDRV.SYS` and needs NetDrive. A fix for
`LANCDX.COM` `/D:` device-name parsing
([LanDisc PR #49](https://github.com/CraZyP-industries/landisc/pull/49)) was merged after v0.6.0 and is not included in
this release. The Classic Mac `.LanDiscCD` driver also needs NetDrive, but it
does not mount discs yet in v0.6.0; use the AFP share on Classic Mac OS for now.

On Windows 11, turning off Smart App Control and restarting Windows stopped a
crash in SafeDiscShim's `drvmgt.dll` during testing. Turning it off reduces
Windows security; prefer a test VM with a snapshot and read the guide first.

Modern macOS should use SMB. macOS shows the share as a network disk, not a
CD-ROM drive. Refresh Finder or remount the share if an old listing remains
after a disc swap.

`landisc-rip` runs on a Linux or Windows client with a physical drive, not on
the RetroNAS server. Build it on that client, rip your own disc, and copy the
resulting image into the library.

Helper commands (`<retronas_root>/scripts/landisc.sh`): `status`, `check`,
`slots`, `logs`, `update`, `restart`, `guide`. Add `pause` when calling from
a terminal if you want the menu-style wait.

Tests: `scripts/maint/tests/test-landisc.sh` and the PXE scripts
`test-pxe-menu.sh` / `test-pxe-extras.sh`.

## Optional: BeigeBoot Share & Discovery

The *Install* menu entry *beigeboot* (index `123`) creates a
standardized folder layout for DOS and Windows 98 media, exports it as the
Samba share `[beigeboot]`, and writes two JSON indexes that a boot floppy or
companion tool can read.

RetroNAS does **not** download or include OS images, install media, or games.
Copy your own files into the share.

### Folder layout

Under `{{ retronas_path }}/beigeboot` (default `/data/retronas/beigeboot`),
owned by `retronas:retronas`:

| Folder | Contents |
| --- | --- |
| `installers/dos` | DOS install media you own (`.iso`, `.bin`/`.cue`, `.img`, `.ima`) |
| `installers/win98` | Windows 98 / 98 SE install media you own |
| `floppies` | Boot and utility floppy images (`.img`, `.ima`, `.vfd`, `.flp`) |
| `games/dos` | DOS games |
| `games/win98` | Windows 98 games |
| `saves` | Save games and configs |
| `templates` | Blank images, answer files, reusable templates |

`README.txt` in the share repeats this layout.

### Samba share

When Samba is installed, `/etc/samba/retronas_beigeboot.conf` is included from
`smb.conf` as `[beigeboot]`. Global RetroNAS Samba already allows SMB1
(`min protocol = CORE`, LANMAN / NTLM) for DOS and Windows 98; modern clients
negotiate SMB2/3. The share is guest-friendly by default
(`retronas_beigeboot_guest: true`) and still maps writes to the RetroNAS user.
Set `retronas_beigeboot_guest: false` to require the RetroNAS login.
`smbd` is reloaded only when it is present and running.

Connect from Windows 98 with `\\retrosmb\beigeboot` or `\\<server-ip>\beigeboot`.

### manifest.json

`/opt/retronas/scripts/beigeboot-tools.sh manifest` scans `installers/`
(`.iso`, `.bin`, `.cue`, `.img`, `.ima`) and `floppies/` (`.img`, `.ima`,
`.vfd`, `.flp`) and writes `manifest.json` (mode `0644`) atomically:

```json
{
  "schema_version": 1,
  "generated_at": "2026-12-28T00:00:00Z",
  "root": "beigeboot",
  "files": [
    {
      "path": "installers/win98/win98se.iso",
      "category": "installer",
      "os": "win98",
      "size": 650000000,
      "mtime": 1735344000,
      "sha256": "..."
    }
  ]
}
```

Re-runs reuse a cached `sha256` when `size` and `mtime` are unchanged, so
gigabyte ISOs are not hashed again. `--force` re-hashes every file.

### services.json

`beigeboot-tools.sh discovery` writes `services.json` (mode `0644`) with
companion RetroNAS services:

```json
{
  "schema_version": 1,
  "generated_at": "2026-12-28T00:00:00Z",
  "hostname": "...",
  "share": "beigeboot",
  "services": {
    "smb": { "installed": true, "enabled": true, "active": true, "ports": [445, 139] }
  }
}
```

Reported services: `smb` (TCP 445 / 139), `landisc` (HTTP 8080 / Telnet 2323 /
iSCSI 3260, or ports from `/etc/retronas/landisc.conf`), `pxe_http` (port from
`/etc/retronas/pxe.conf`, else the iPXE HTTP unit, else 8081), `floppy_manager`,
`mtcp_netdrive` (UDP 2002), `etherdfs`, `munt` (UDP 1999), `webone` (TCP 8080),
`waybackproxy` (TCP 8888). Each entry has `installed`, `enabled`, `active`,
and `ports`.

`beigeboot-tools.sh refresh` runs both `manifest` and `discovery`. The
installer runs `refresh` so both JSON files exist immediately.
`beigeboot-tools.sh status` prints the folders, indexes, and service summary.

Optional settings in `ansible/retronas_vars.yml`:

```
retronas_beigeboot_path: "/data/retronas/beigeboot"
retronas_beigeboot_guest: true
```

Helper settings also live in `/etc/retronas/beigeboot.conf`.

Tests: `scripts/maint/tests/test-beigeboot.sh`.

## Optional: Dial-in PPP (pi-isp / DreamPi-style)

The *Install* menu entry *dialin-ppp* (index 124) lets a Dreamcast, Sega Saturn,
PlayStation 2, MS-DOS / Windows 9x PC, or Classic Mac dial into RetroNAS and
get PPP IPv4, DNS, and NAT. Use a USB analog/voice modem (Conexant, USRobotics,
and similar) plus a DreamPi-style line voltage inducer for Dreamcast, or a
null-modem serial cable for machines that speak PPP without a modem.

This module is independent of *dreampi*. DreamPi still targets Dreamcast online
play with Kazade's stack. Dial-in PPP is a general PPP server.

The installer writes `/etc/ppp/options.retronas-isp` and merges a marked block
into `/etc/ppp/pap-secrets` without dropping existing accounts. Default pool:
`192.168.152.1` (RetroNAS) and `192.168.152.2` (client). NAT uses the same
comment-tagged iptables pattern as MacIP (`retronas-dialin-isp`) so other
forwarding rules stay in place.

If the USB modem is unplugged, the installer warns and still enables
`retronas-dialin-isp.service`. The daemon logs that the device is missing and
waits. It does not crash-loop.

Helper: `/opt/retronas/bin/retronas-isp` (`status`, `list-modems`, `configure`,
`test-loopback`, `lookup`, `start`, `stop`, `logs`). Optional AI lookup reads
`/etc/retronas/ai-lookup.env` when `RETRONAS_AI_LOOKUP_ENABLED=1`.

Full notes: [doc/dialin_ppp.md](doc/dialin_ppp.md). Tests: `scripts/test-dialin-ppp.sh`.


## Optional: PS2 OPL Artwork & Config Manager

The *Install* menu entry *ps2-opl-art* (index 125) scans Open PS2 Loader game
images on the RetroNAS PS2 share and manages artwork plus `CFG/`, `CHT/`,
`VMC/` and `THM/`.

The helper `<retronas_root>/bin/opl-art` reads Game IDs from ISO9660
`SYSTEM.CNF`, then the filename or `ul.cfg`. `scan` lists missing
`<GAMEID>_COV.jpg` and the other OPL art types. `fetch` downloads from a
configurable archive or local mirror. `import` resizes your own images to OPL
sizes. `audit` and `clean` report orphan art, create missing folders and fix
`retronas:retronas` permissions.

Optional AI lookup (`scan --ai-lookup` or `lookup`) uses
`/etc/retronas/ai-lookup.env` when `RETRONAS_AI_LOOKUP_ENABLED=1`, and stays
quiet when that file is missing or disabled.

`retronas-opl-art.timer` is installed disabled. Details: `doc/ps2_opl_art.md`.
Tests: `scripts/test-ps2-opl-art.sh`.

## Optional: Shared AI Lookup (SearXNG + LiteLLM)

The *Install* menu entry *ai-lookup* (index `126`) installs a shared online
lookup service for LanDisc, PS2 OPL Artwork, GameCube Swiss, Dial-in PPP,
and other RetroNAS tools. Consumers read `/etc/retronas/ai-lookup.env`
(mode `0640`, group `retronas`) or call:

```
/opt/retronas/bin/retronas-ai-lookup query "<prompt>" [--search "<searxng query>"] [--json]
```

The helper returns non-zero with a clear message when lookup is disabled or
unconfigured. Full contract: [doc/ai_lookup.md](doc/ai_lookup.md).

Two modes:

| Mode | What it does |
| --- | --- |
| `existing` | Point the env file at a LAN SearXNG and/or OpenAI-compatible / LiteLLM endpoint. Docker is not required. |
| `local-docker` | Run SearXNG on `127.0.0.1:8888` (JSON format enabled) and LiteLLM on `127.0.0.1:4000` with `retronas-ai-lookup.service`. Needs Docker Engine and `docker compose`. |

Default env values:

```
RETRONAS_AI_LOOKUP_ENABLED=1
RETRONAS_SEARXNG_URL=http://127.0.0.1:8888
RETRONAS_LLM_URL=http://127.0.0.1:4000/v1
RETRONAS_LLM_API_KEY=
RETRONAS_LLM_MODEL=gpt-4o-mini
```

Leave API keys empty in git. Put a real key in the env file or pass it to
`retronas-ai-lookup configure`. Local Docker secrets are generated once
under `/opt/retronas/etc/ai-lookup/secrets.env` (mode `0600`).

Helper: *Status*, *Configure*, *Test*, *Enable*, *Disable*, *Start*, *Stop*.
`test` checks SearXNG JSON search and LiteLLM `/v1/models` or `/health`.

Ansible defaults: `retronas_ai_lookup_*` in `ansible/retronas_vars.yml`.

Tests: `scripts/test-ai-lookup.sh`.

## Optional: GameCube Swiss Network Share & Boot

The *Install* menu entry *gamecube-swiss* (index `127`) prepares a
Swiss-friendly Samba share so a GameCube running Swiss can load disc images
and homebrew over the Broadband Adapter, ETH2GC, or Wii Ethernet.

RetroNAS stores GameCube images in `roms/nintendo/gamecube/iso`. The
installer links that folder as `gamecube/swiss/games`, matching the existing
FSP layout, and exports `[gamecube]`. Swiss 0.7+ uses libsmb2 (SMB2/SMB3).
Global Samba keeps `min protocol = CORE` for older consoles; SMB2 clients
still negotiate SMB2.

An optional Python HTTP index listens on TCP `8091`. FSP game boot remains
*Install > fsp* (UDP `2121`). `.rvz` is not directly playable by Swiss on
hardware.

Helper: `/opt/retronas/bin/swiss-share status|audit|generate-config`.

Full notes: `doc/gamecube_swiss.md`. Tests: `scripts/test-gamecube-swiss.sh`.


## Optional: IPXBox (DOS IPX/SPX LAN tunnel)

The *Install* menu entry *ipxbox* (index 128) builds
[ipxbox](https://github.com/fragglet/ipxbox) from a pinned source commit
(`217f386de1e451ad5a5cce608e142686e3fd81df`) and runs it as
`retronas-ipxbox.service` under the unprivileged `ipxbox` user. DOSBox clients
join over UDP (default port **10000**). Real MS-DOS and Windows 9x machines
can join the same IPX network when TAP or libpcap bridging is enabled.

On DOSBox:

    config -set ipx true
    IPXNET CONNECT 192.168.1.10 10000

Settings live in `/etc/retronas/ipxbox.conf`. Status and client notes:
`/opt/retronas/bin/ipxbox-ctl status`. Change the port, TAP interface, pcap
bridge, or packet dump with `ipxbox-ctl configure`. UDP-only mode needs no
extra capabilities. TAP / pcap add a systemd drop-in with `CAP_NET_ADMIN`
and `CAP_NET_RAW`.

The real upstream flags are `--port`, `--bridge=tap[:NAME]`,
`--bridge=pcap:IFACE`, and `--dump_packets`. There is no `--tap`, `--pcap`,
or `--qix` flag. DOSBox IPX has no encryption: use a trusted LAN or VPN.
UDP 10000 is opened in the retro and modern firewalld zones.

More detail: `doc/ipxbox.md`. Tests: `scripts/test-ipxbox.sh`.

## Optional: ResFork (Classic Mac resource forks)

The *Install* menu entry *resfork* (index 129) installs
[ResFork](https://github.com/CraZyP-industries/resfork) v0.8.1. ResFork reads
and writes Classic Mac OS data forks, resource forks, and Finder Type/Creator
codes. It unpacks MacBinary, BinHex, AppleSingle, and AppleDouble drops, audits
a share, and serves a web UI. The installer also installs `unar` so
`resfork unpack` and the `incoming/` watch daemon can extract StuffIt
(`.sit`/`.sitx`/`.sea`), Compact Pro (`.cpt`), DiskDoubler, PackIt, and ZIP archives.

v0.4.0 adds `POST /api/upload` and a Web UI **Upload File** button, pure-Go
Bonjour/mDNS advertising of `_resfork._tcp.local.`, and pure-Go UDIF `.dmg`
and Disk Copy 6 NDIF decompression.

v0.5.0 adds `POST /api/fetch` and `resfork fetch` (direct URL download into
the share, with optional unpack and auto-fix), BlueSCSI / ZuluSCSI
`.hda` / `.iso` image prep, Fix Icons on shares and inside HFS disk
images, a Finder Labels & Flags editor, and `snd ` WAV audio and MacRoman
`TEXT` resource previews in the Web UI.

On amd64 and arm64 the installer downloads the static Linux tarball from the
v0.8.1 release and checks its SHA-256. Other architectures, or
`retronas_resfork_build_from_source: true`, build the pinned commit
`b3a82e94b201f790ca388e0bfbaacc93ccc51d07` with Go. The binary is installed at
`/opt/retronas/bin/resfork` with a symlink at `/usr/local/bin/resfork`.

`resfork.service` runs as the RetroNAS user and listens on TCP **8480**
(`retronas_resfork_port`). The unit starts only after `GET /healthz` returns
HTTP 200. Config is `/etc/retronas/resfork/config.yaml`:

```
listen: 0.0.0.0:8480
watch: <retronas_path>/macintosh/incoming
root: <retronas_path>/macintosh
backend: xattr
auto_fix_tc: true
poll_interval: 5s
mdns: true
mdns_name: ResFork
max_upload_mb: 512
allow_private_fetch: false
```

Existing generated config files from earlier ResFork versions keep working.
v0.8.1 stops with an error if config.yaml contains an unknown key. Internet
Archive integration is off by default. Optional v0.3.0 keys
`read_only`, `auth_token`, and `unar` may be added when needed; they are
commented in the generated file and are not required. Leave `auth_token`
unset unless you want Bearer/Basic auth on `/api/*` (`GET /healthz` stays
open). `unar` defaults to the `unar` binary on `PATH`. Optional v0.4.0 keys
`mdns` (`retronas_resfork_mdns`, default true), `mdns_name`
(`retronas_resfork_mdns_name`, default `ResFork`), and `max_upload_mb`
(`retronas_resfork_max_upload_mb`, default 512) are written with those
defaults and may be omitted. The optional v0.5.0 key `allow_private_fetch`
(`retronas_resfork_allow_private_fetch`, default false) is written with that
default and may be omitted. While it is false, `POST /api/fetch` refuses
loopback, private, link-local, unique-local, and CGNAT addresses, including
across redirects. Set it to true only if you want ResFork to download from
servers on your own LAN.

The default backend `xattr` stores Finder info in `user.org.netatalk.Metadata`
and the resource fork in `user.org.netatalk.ResourceFork`. That matches
Netatalk 4 `ea = sys` and Samba `vfs_fruit` (`fruit:metadata = netatalk`).
If the macintosh folder cannot store user extended attributes, the installer
falls back to `appledouble`. Drop files into
`<retronas_path>/macintosh/incoming`, or use the Web UI **Upload File**
button / `POST /api/upload`. Open `http://<retronas-ip>:8480/` on the
LAN. Companion apps can also find the service as `_resfork._tcp.local.`.
TCP 8480 is opened in the retro and modern firewalld zones when those
zones are active.

Helper: `/opt/retronas/scripts/resfork.sh` with `status`, `check`, `audit`,
`fix-tc` (dry-run unless `--apply`), `restart`, and `guide`.
*Install > resfork* has the same actions.

Tests: `scripts/maint/tests/test-resfork.sh`.
## Optional: Browservice (vintage browser rendering proxy)

The *Install* menu entry *browservice* (index `130`) runs
[Browservice](https://github.com/ttalvitie/browservice) so Win9x and other
classic browsers can view the modern web. Chromium renders each page on
RetroNAS and the client shows the viewport as images.

**Upstream Browservice was marked unmaintained on 2026-09-11.** RetroNAS
provides this module as-is for vintage LAN browsing. Full notes, RAM/CPU
tips, and IE / Netscape / Classilla setup are in
[doc/browservice.md](doc/browservice.md).

Install Docker Engine and `docker compose` first. Then run *Install* >
*browservice* > *Install* (or `ansible-playbook ansible/install_browservice.yml`).
The default listen port is TCP **8088**, which avoids WebOne / WRP on 8080.
EmulatorJS also defaults to 8088; change one of the ports if both modules run.

Open `http://<retronas-ip>:8088/` in the vintage browser. Browservice is not
an HTTP CONNECT proxy, so do not point a PAC `PROXY` rule at port 8088.
Helper: `/opt/retronas/bin/retronas-browservice` (`status`, `start`, `stop`,
`logs`, `client-info`).

Tests: `scripts/maint/tests/test-browservice.sh`.

## Optional: mergerfs storage pooling

The *Install* menu entry *mergerfs* (index 124) pools two or more existing
directories into one mountpoint. The default mountpoint is
`/mnt/retronas-pool`, so `retronas_path` is left unchanged. Typical branches
are extra local disks, TrueNAS NFS mounts, or virtiofs shares.

Set `retronas_mergerfs_branches` in `ansible/retronas_vars.yml`, then run
the installer. Defaults are `category.create=epmfs`, `minfreespace=4G`,
`ignorepponrename=true`, `cache.files=partial`, `dropcacheonclose=true`,
and `allow_other`. The installer enables `user_allow_other` in
`/etc/fuse.conf` without rewriting the rest of the file, and persists the
pool with a systemd `.mount` unit (or a managed `/etc/fstab` block).

Helper: `/opt/retronas/bin/retronas-mergerfs` (`status`, `branches`,
`add-branch`, `remove-branch`, `remount`, `check-space`).
Docs: `doc/mergerfs.md`. Tests: `tests/test-mergerfs.sh`.

## Optional: Flash-Cart Packs

The *Install* menu entry *flashcart-packs* (index `124`) creates curated
folder and pack-builder layouts for popular flash cartridges and optical
drive emulators under `<retronas_path>/flashcarts`. Original ROM and
disc-image files stay in `<retronas_path>/roms`. Pack folders use symbolic
links. Export copies files onto an SD card or other destination.

RetroNAS does **not** download or include ROM, BIOS, firmware, or
disc-image files. Only add dumps you already own and are allowed to use.

Supported profiles: EverDrive N8, FXPAK Pro / SD2SNES, Mega EverDrive,
EverDrive-64, EverDrive GBA, EverDrive GB, EZ-Flash, R4 / TwilightMenu++,
Saroo, Terraonion MODE, Fenrir, and GDEMU.

Helper commands (`<retronas_root>/bin/retronas-flashcart`):
`list-profiles`, `build <profile>`, `export <profile> <dest>`,
`verify <profile>`, `ai-curate <profile>`.

`ai-curate` can use the shared AI lookup service (RET-78) when
`/etc/retronas/ai-lookup.env` or `retronas-ai-lookup` is configured, and
writes a local filename list when lookup is unavailable.

Full notes: `doc/flashcart_packs.md`.
Tests: `tests/test-flashcart-packs.sh`.

## Optional: Retro IRC (ngIRCd)

The *Install* menu entry *retro-irc* (index `124`) starts a local IRC server
with [ngIRCd](https://ngircd.barton.de/) for LAN chat from retro clients:
mIRC on Windows 3.x / 9x, Ircle on Classic Mac OS, BitchX / irssi on DOS and
Linux, and AmIRC on Amiga.

Install it from *Install* > *retro-irc* > *Install/Configure* (or run
`ansible-playbook ansible/install_retro_irc.yml`). The Debian/Ubuntu `ngircd`
package is used, including Debian 13 (trixie). The service is `ngircd.service`.

Defaults: plain TCP **6667**, optional TLS TCP **6697**, channels `#lobby` and
`#retro`, nickname length 9, IPv4 listen. `DNS = no`, `Ident = no`, and
`PAM = no` so old clients do not stall on lookups. An optional server password
comes from `retronas_retro_irc_password` in `retronas_vars.yml`; leave it empty
unless every client should send `PASS`. Do not commit a real password.

Helper: `/opt/retronas/bin/retro-irc status|channels|motd|test|client-info`.
Client notes: `doc/retro_irc.md`.

When firewalld zones are enabled, TCP 6667 is opened on the retro and modern
zones (and TCP 6697 when TLS is on), including multi-NIC / VLAN layouts.

Tests: `scripts/maint/tests/test-retro-irc.sh`.

## Optional: AOL P3OL Revival Server

The *Install* menu entry *aol-p3ol* (index `124`) runs a self-hosted
America Online P3 revival server for classic AOL 2.x–4.x clients on
Windows 3.1 / 95 / 98 and Classic Mac OS over TCP/IP. The default port is
**TCP 5190**. RetroNAS does not include AOL client software.

The default runtime is native Python
(`/opt/retronas/bin/aol_p3ol/aol-p3ol-server.py`). Docker Compose is
optional (`retronas_aol_p3ol_runtime: docker`) and needs Docker Engine
plus `docker compose` already installed. You may set
`retronas_aol_p3ol_image` to a P3OL / ReAOL / Dialtone image you supply.

Open OSCAR Server and Retro Aim Server also use TCP 5190. Run only one of
those listeners on 5190, or change `retronas_aol_p3ol_port`.

Helper: `/opt/retronas/bin/retronas-aol` (`status`, `start`, `stop`,
`logs`, `client-info`). Client setup for AOL 3.0 / 4.0 is in
[doc/aol_p3ol.md](doc/aol_p3ol.md).

Tests: `scripts/maint/tests/test-aol-p3ol.sh`.
## Optional: Local Web Exploit Host

The *Install* menu entry *web-exploits* (index `124`) serves **your own**
console browser pages from a dedicated LAN HTTP server. RetroNAS does not
include, download, or generate exploit payloads. See `doc/web_exploits.md`
for the folder layout, cache populate steps, and console browser URLs.

Install it from *Install* > *web-exploits* > *Install*, or run
`ansible-playbook ansible/install_web_exploits.yml`. Default URL:
`http://<retronas-ip>:8110/`. Helper:
`/opt/retronas/bin/retronas-exploits status|list|add|rebuild-index|client-info`.

Tests: `scripts/maint/tests/test-web-exploits.sh`.
## Optional: Local Usenet (WendzelNNTPd)

The *Install* menu entry *retro-usenet* (index `124`) installs a private
NNTP / Usenet server for vintage newsreaders. The daemon is
[WendzelNNTPd](https://github.com/cdpxe/WendzelNNTPd) with the SQLite
backend. This is a LAN news spool. It is not a public Usenet feed and
RetroNAS does not download articles from the internet.

*Install* > *retro-usenet* > *Install* (or
`ansible-playbook ansible/install_retro_usenet.yml`).

The installer uses the Debian package `wendzelnntpd` when apt can see it.
Otherwise it builds WendzelNNTPd 2.1.3 from a pinned, checksum-verified
source tarball with MySQL disabled and SQLite enabled. The server listens
on TCP **119** by default (`retronas_retro_usenet_port`, or `1119` if 119
is already taken). Starter groups are `retro.general`, `retro.pc`,
`retro.mac`, `retro.consoles` and `retro.binaries`. An optional welcome
article is posted to `retro.general`.

Point newsreaders at the RetroNAS LAN address, port 119, with SSL off and
no login. Outlook Express, Netscape Collabra, NewsWatcher on Classic Mac,
and slrn/tin on DOS or Linux are documented in `doc/retro_usenet.md`.

Helper commands (`/opt/retronas/bin/retro-usenet`): `status`,
`list-groups`, `add-group`, `post`, `client-info`.

NNTP on a LAN is unencrypted. Keep this service on a private retro
network. Leave `retronas_retro_usenet_auth` false for vintage readers.

Tests: `scripts/maint/tests/test-retro-usenet.sh`.
## Optional: In-VM DOS FAT Loop-Mount & Storage Permissions Doctor

The *Install* menu entry *dos-fat-image* (index `124`) creates a local sparse
FAT image and loop-mounts it **inside** the RetroNAS VM at the `dos` folder.
EtherDFS (`ethersrv-linux`) and NetMount then see a real `vfat` / `msdos`
filesystem, and the mount uses `uid`/`gid` of the RetroNAS user with
`umask=0002`.

This exists because re-exporting a TrueNAS host-mounted FAT image over NFS
hides the FAT type from EtherDFS and often leaves `dos` as `root:root` `755`.
NFSv4-ACL exports also cause `root`-ownership drift under the RetroNAS path.

Defaults: FAT16 `2047M` at `/var/lib/retronas/dos-fat.img` (MS-DOS 6.22 /
EtherDFS 2 GiB limit). Set `retronas_dos_fat_type: fat32` for larger Win9x /
DOS 7.1 images. The installer never overwrites an existing image.

Helpers:

```
/opt/retronas/bin/retronas-dos-image status|create|mount|unmount|check
/opt/retronas/bin/retronas-storage-doctor check|mount-guide
/opt/retronas/bin/retronas-storage-doctor fix-ownership [--dry-run|--apply]
```

`fix-ownership` is a dry-run unless `--apply` is passed. Full TrueNAS notes
(VirtIO zvol vs POSIX-ACL dataset with NFS `mapall`) are in
[doc/dos_fat_image.md](doc/dos_fat_image.md).

Tests: `tests/test-dos-fat-image.sh`.

## Optional: Web Proxy Hub

The *Install* menu entry *webproxy-hub* (index `124`) installs a small
HTTP/1.0 setup service for vintage browsers. It does not proxy traffic.
It shows live status for the RetroNAS web proxies, publishes one PAC/WPAD
URL, and prints the manual host and port for browsers that cannot load PAC.

Default hub URL: `http://<retronas-ip>:8085/`

* Landing page: `/` (HTML 3.2, no JavaScript)
* PAC: `/proxy.pac` and `/wpad.dat` (`application/x-ns-proxy-autoconfig`)
* Default proxy form: `/switch` (read-only unless `retronas_webproxy_hub_switch` is true)
* WPAD setup: `/wpad-setup` (UniFi, pfSense, OpenWrt, Pi-hole, and fallback PAC URL)

Known RetroNAS proxies:

| Proxy | Service | Port | Role |
| --- | --- | --- | --- |
| MacProxy Classic | `macproxy` | TCP 5001 | HTTP proxy |
| Wayback Proxy | `waybackproxy` | TCP 8888 | HTTP proxy |
| WebOne | `webone` | TCP 8080 | HTTP proxy |
| WRP | `wrp` | TCP 64888 | Web portal |
| FrogFind | `nginx` | TCP 80 | Web portal |

The PAC file sends RFC1918 and other LAN addresses DIRECT and sends other
requests to the chosen default HTTP proxy. Point IE, Netscape, Classilla,
or iCab at `http://<retronas-ip>:8085/proxy.pac`. Manual fallback is the
RetroNAS IP plus the default proxy port.

Helper: `/opt/retronas/bin/retronas-webproxy` with `status`, `set-default`,
`pac`, `test`, `client-info`, `wpad-info`, `enable-wpad`, and `disable-wpad`.

Optional port-80 WPAD is off by default. `enable-wpad` serves
`http://wpad/wpad.dat` when TCP 80 is free, or adds a nginx/lighttpd
snippet when one of those already owns port 80. It never replaces an
existing port-80 site.

Step-by-step Windows 3.1/95/98, Classic Mac OS 7-9, Linux, and DOS notes
are in `doc/webproxy_hub.md`. The installer also copies that guide to
`/opt/retronas/doc/webproxy_hub.md`.
## Optional: Original Xbox Project Stellar NetISO

The *Install* menu entry *xbox-stellar-netiso* (index `124`) prepares an
Original Xbox library for MakeMHz Project Stellar firmware 1.6.0+ NetISO.
Stellar streams `.iso` / `.xiso.iso` images over **SMB2** (TCP 445). This
module creates `{{ retronas_path }}/xbox/netiso/`, exports Samba share
`[xbox-netiso]` when Samba is installed, and starts
`retronas-stellar-netiso.service`, an HTTP catalog and ISO/XISO validator on
TCP `8103`.

RetroNAS does **not** download or include game images.

Install Samba first, then *Install* > *xbox-stellar-netiso* > *Install*
(or run `ansible-playbook ansible/install_xbox_stellar_netiso.yml`).

On the Xbox: StellarOS > Enhancements > enable **SMB Filesystem Driver -
NetISO**, reboot, then File Explorer > add a share with Network URL
`retronas@<retronas-ip>/xbox-netiso` and the RetroNAS Samba password.

Helper: `/opt/retronas/bin/retronas-stellar-netiso status|list|validate|client-info`.

Full notes, including XISO preparation with extract-xiso:
`doc/xbox_stellar_netiso.md`.

Optional settings in `ansible/retronas_vars.yml`:

```
retronas_webproxy_hub_port: 8085
retronas_webproxy_hub_default: "auto"
retronas_webproxy_hub_switch: false
retronas_webproxy_wpad_port80: false
```

Tests: `scripts/maint/tests/test-webproxy-hub.sh`.
## Optional: Sega CD Transfer Suite

The *Install* menu entry *segacd-transfer* (index `124`) creates a
Sega CD / Mega-CD Transfer Suite workspace at
`{{ retronas_path }}/sega/segacd-transfer` for BRAM (`.brm`) and RAM
cartridge backups, Transfer Suite client tools, and CHD/CUE+BIN
staging. The helper `/opt/retronas/bin/retronas-segacd-transfer`
supports `status`, `list-saves`, `backup-bram`, `serial-bridge`,
`stage-iso`, and `client-info`. A Samba share `[segacd-transfer]` lets
Windows/DOS Transfer Suite PCs open saves directly.

USB-to-serial / Genesis Link Cable dumpers use 115200 8N1. The
serial-bridge systemd unit is installed disabled until a serial device
is configured. A VM without an adapter is reported cleanly.

Hardware, BRAM layout, and the share map are in
[doc/segacd_transfer.md](doc/segacd_transfer.md). Test script:
`tests/test-segacd-transfer.sh`.

## Optional: WFC-pi Wi-Fi Revival AP

The *Install* menu entry *wfc-pi* (index `124`) builds a headless Nintendo
WFC revival access point for DS, Wii, and Wii U vWii. It installs
`hostapd`, `dnsmasq`, and `iw`, then runs a dedicated 2.4 GHz open/WEP AP
on `retronas_wfc_wifi_iface` with DHCP and Kaeru / Wiimmfi DNS forwarding.

Nintendo DS Wi-Fi is open or WEP only. Keep that radio isolated: use a
dedicated USB dongle, never the LAN Wi-Fi NIC, and never bridge the AP
onto the main LAN. The installer refuses a reserved retro/modern/mgmt
interface. On a VM with no Wi-Fi, configs and the helper still install
and `hostapd` stays stopped.

Default DNS is Kaeru WFC `178.62.43.212` (`retronas_wfc_dns_primary`),
secondary Wiimmfi `95.217.77.181`. Change it with
`/opt/retronas/bin/retronas-wfc-pi set-dns`.

Full notes: `doc/wfc_pi.md`.

```
retronas_wfc_wifi_iface: ""                 # example: wlan1 USB dongle
retronas_wfc_dns_primary: "178.62.43.212"
retronas_wfc_dns_secondary: "95.217.77.181"
```

Helper: `/opt/retronas/bin/retronas-wfc-pi status|start|stop|list-ifaces|set-dns|client-info`.

Tests: `scripts/maint/tests/test-wfc-pi.sh`.
#retronas_xbox_stellar_netiso_path: "/data/retronas/xbox/netiso"
#retronas_xbox_stellar_netiso_http_port: 8103
#retronas_xbox_stellar_netiso_share: "xbox-netiso"
```

Tests: `tests/test-xbox-stellar-netiso.sh`.

## Optional: Self-hosted 3DS / Wii U community servers (ALPHA)

The *Install* menu entry *nintendo-community* (index `124`) installs two
unofficial Docker Compose stacks: [fbf-3ds-servers](https://github.com/FreakyBigFoot/fbf-3ds-servers)
for local 3DS community game servers, and
[pretendo-docker](https://github.com/MatthewL246/pretendo-docker) for a local
Pretendo Network. Both are **ALPHA / niche**. RetroNAS does not include game
files, tickets, or Nintendo certificates.

Install Docker Engine and the Compose plugin first. This module does not
install Docker. Data lives under `<retronas_path>/nintendo-community/` and
`/var/lib/retronas/nintendo-community/`. Secrets are generated on the host
and must never be committed.

Default ports are remapped so RetroNAS HTTP 80, HTTPS 443, and DNS 53 stay
free: 3DS HTTP `8181`, 3DS NASC `8444`, Pretendo proxy `8180`, Pretendo HTTP
`8183`, Pretendo HTTPS `8443`, Pretendo DNS `5354`. Game UDP stays on
61001/61002 (Final Fantasy Explorers) and 61021/61022 (Fantasy Life), plus
Pretendo UDP 6000-6011.

Helper: `/opt/retronas/bin/retronas-nintendo-servers` (`status`, `start`,
`stop`, `logs`, `client-info`). `client-info` documents Luma3DS / Nimbus,
Wii U Inkay / DNS, and that **local 3DS Pretendo requires system-save
edits**. Make a NAND backup first.

Full notes: `doc/nintendo_community_servers.md`.

Tests: `scripts/maint/tests/test-nintendo-community-servers.sh`.

## Optional: RetroBridgeBBS (Classic Mac serial / telnet file downloader)

The *Install* menu entry *retrobridgebbs* (index `130`) runs a lightweight
Python pseudo-BBS so a Classic Macintosh can download files over a serial
null-modem cable or optional telnet. It is inspired by equant's
RetroBridgeBBS project on 68kMLA. RetroNAS does **not** download software
from the internet and does **not** include copyrighted files. Copy your own
`.sit`, `.hqx`, `.bin`, `.img`, `.dsk`, and `.sea` files into
`<retronas_path>/apple/mac-bbs`.

Install it from *Install* > *retrobridgebbs* > *Install* (or run
`ansible-playbook ansible/install_retrobridgebbs.yml`). This installs
`python3`, `python3-serial`, and `lrzsz`, the server
`/opt/retronas/bin/retrobridgebbs-server`, the helper
`/opt/retronas/bin/retronas-retrobridgebbs`, and
`retronas-retrobridgebbs.service`. A VM with no serial adapter still
installs: the service stays up and telnet on TCP `2323` remains available.

Serial defaults: `/dev/ttyUSB0` at 9600 baud (9600–57600). Telnet defaults
to TCP `2323`. LanDisc also defaults its telnet UI to 2323; change one port
if both modules run. Firewalld opens the telnet port on the retro and
modern zones, including multi-NIC layouts.

On the Mac, use ZTerm, White Knight, Red Ryder, MacTerminal, or ClarisWorks.
ZTerm ZMODEM is the usual path. Full cabling, client, MacBinary, and BinHex
notes are in [doc/retrobridgebbs.md](doc/retrobridgebbs.md).

Helper commands: `status`, `list-files`, `list-serial`, `test-menu`,
`client-info`.

Tests: `tests/test-retrobridgebbs.sh` and `tests/test-firewalld-multinic.sh`.

## Optional: TashTalk & TashRouter LocalTalk Bridge

The *Install* menu entry *tashtalk-router* (index `130` on this branch)
bridges serial LocalTalk to EtherTalk and LToUDP with
[TashRouter](https://github.com/lampmerchant/tashrouter) and a
[TashTalk](https://github.com/lampmerchant/tashtalk) HAT or USB adapter.
LocalTalk Macs, LaserWriters, and Apple II machines can then use the same
Chooser zone as Netatalk, papd, TimeLord, and MacIP.

See [doc/tashtalk_router.md](doc/tashtalk_router.md) for hardware
(`/dev/ttyUSB0`, `/dev/serial0`), zone and network-range settings, UniFi
VLAN notes, and pairing with Netatalk. A VM with no TashTalk serial device
still installs `tashrouter.yaml` and `retronas-tashrouter.service`. LToUDP
uses UDP `1954` (firewalld service `retronas-tashtalk`).

Helper: `/opt/retronas/bin/retronas-tashtalk` (`status`, `list-serial`,
`check-config`, `start`, `stop`, `client-info`).

Tests (no root): `scripts/maint/tests/test-tashtalk-router.sh`.

## Optional: PLIP (IP over Parallel Port)

The *Install* menu entry *plip* (index `130`) gives a DOS or Linux laptop
without Ethernet an IPv4 link to RetroNAS over a **LapLink parallel cable**.
The installer loads the Linux `parport_pc` and `plip` modules, brings up
point-to-point `plip0` (default `192.168.77.1` peer `192.168.77.2`), and
enables IPv4 forwarding plus NAT masquerade so the laptop can reach RetroNAS
shares and LAN services.

You need a bidirectional parallel port and a LapLink / InterLink cable. A
straight-through printer cable will not work. Most VMs have no `parport0`;
the installer still writes configs, `/opt/retronas/bin/retronas-plip`, and
`retronas-plip.service`, leaves the service disabled, and does not fail.

DOS clients use Crynwr `PLIP.COM` plus mTCP. Print the exact packet-driver
and `MTCP.CFG` settings with `retronas-plip dos-config`. Full cable pinout,
DOS, and Linux client notes are in [doc/plip.md](doc/plip.md).

```
retronas_plip_local_ip: "192.168.77.1"
retronas_plip_peer_ip: "192.168.77.2"
retronas_plip_nat: true
```

Tests: `tests/test-plip.sh` (no root or physical parallel port required).

## Optional: Universal Legacy OS Update & Package Hub

The *Install* menu entry *legacy-os-updates* (index 130) serves a plain
HTTP/1.0 portal on TCP **8117** for network-aware vintage operating systems:
Debian Woody through Stretch, Ubuntu 4.10 through 18.04, Red Hat 6-9,
Fedora Core 1-10, CentOS 3-7, FreeBSD, NetBSD, OpenBSD, OS/2, AmigaOS,
BeOS/Haiku, NeXTSTEP/OPENSTEP, IRIX, Solaris, and RISC OS.

Default storage mode is **link**. Files that are still available from public
archives are proxied over plain HTTP so vintage `apt`, `yum`, browsers, and
scripts can fetch them without storing the files on RetroNAS. **cache** keeps
an on-demand LRU set under `retronas_legacy_os_updates_max_cache_mb` (default
2048). **mirror**, `sync`, `import`, and `pin` host selected files locally.

Open `http://<retronas-ip>:8117/` from Lynx, Netscape, Mosaic, IBrowse, or
NetPositive. `/paths` shows the ordered upgrade path. `/apps` lists required
utilities and recommended everyday and maintenance apps. `/clients/` has
`sources.list`, `.repo`, REXX, ARexx, and POSIX helpers.

Helper: `/opt/retronas/bin/retronas-legacy-os-updates` with `status`, `list`,
`path`, `apps`, `import`, `sync`, `rebuild-index`, `client-info`, `storage`,
`prune`, `pin`, and `evict`. Config: `/etc/retronas/legacy-os-updates.conf`.

RetroNAS does not include copyrighted OS binaries.

Docs: `doc/legacy_os_updates.md`.
Tests: `tests/test-legacy-os-updates.sh`.

## Optional: PiEconetBridge / AUN file server

The *Install* menu entry *econet-aun* (index 130) builds
[PiEconetBridge](https://github.com/cr12925/PiEconetBridge) `econet-hpbridge`
from tag `v2.1.1` and runs it as `retronas-econet-aun.service`. BBC Micro,
BBC Master, Archimedes, and RISC OS clients use AUN over UDP (default
**32768**). The file server station is **1.254**. The share is
`<retronas_path>/acorn/econet/` and holds `.ssd`, `.dsd`, `.adf`, `.inf`,
and RISC OS files.

LAN AUN works with BeebEm, B-Em, RPCEmu, and Acorn Ethernet cards. If
optional PiEconetBridge hardware is present (`/dev/econet-gpio`), the same
file server is also reachable from a real Econet wire. BBC Master logon:

    *I AM 254 SYST

Settings and station maps live in `/etc/retronas/econet-aun.conf`. Helper:
`/opt/retronas/bin/retronas-econet status|stations|add-station|list|client-info`.
UDP 32768 is opened in the retro and modern firewalld zones.

More detail: `doc/econet_aun.md`. Tests: `scripts/test-econet-aun.sh`.

## Optional: Workstation NetBoot (SGI IRIX, Sun SPARC, DEC VAX)

The *Install* menu entry *workstation-netboot* (index 130) prepares RetroNAS
as a Unix workstation NetBoot server:

- **SGI IRIX** (`irixboot`): bootp / TFTP plus an `inst` distribution folder
- **Sun SPARC**: `rarpd` (`/etc/ethers`), `rpc.bootparamd` (`/etc/bootparams`),
  and TFTP hex-IP names such as `C0A80164.SUN4M`
- **DEC VAX / Alpha**: `mopd` (`netbsd-mopd`) serving `/tftpboot/mop`

Drop YOUR OWN OS media into `<retronas_path>/workstations/{sgi-irix,sun-sparc,dec-vax}`.
RetroNAS does not include IRIX, SunOS, Solaris, VMS, Ultrix, or NetBSD files.

Helper: `/opt/retronas/bin/retronas-workstation-netboot` with `status`,
`add-host`, `list-hosts`, `remove-host`, `rebuild`, and `client-info`.

SGI PROM: `bootp():`. Sun OpenBoot: `boot net`. VAX console: `>>> B ESA0`.

Older SGI PROMs need `net.ipv4.ip_no_pmtu_disc=1` and
`net.ipv4.ip_local_port_range=2048 32767` (the installer writes
`/etc/sysctl.d/99-retronas-workstation-netboot.conf`).

Firewalld service `retronas-workstation-netboot` opens UDP 67, 69, 111, and
635 in the retro and modern zones.

See `doc/workstation_netboot.md`. Tests: `scripts/test-workstation-netboot.sh`.

## Optional: Arcade NetBoot (Sega NAOMI / Chihiro / Triforce)

The *Install* menu entry *arcade-netboot* (index 130) creates
`arcade/netboot/{naomi,naomi2,atomiswave,chihiro,triforce}` for decrypted
`.bin` / `.dat` NetDIMM images and starts a plain-HTML launcher on TCP
**8124**. Pick a game from a phone or browser and RetroNAS pushes it to
the cabinet with a triforcetools-compatible sender on TCP **10703**.

A zero-key PIC lets the sender disconnect after the transfer. Without
that PIC, keep-alive holds the session and refreshes the DIMM time limit
so the cabinet does not raise Gateway Error 33. TCP 8124 is opened in
the retro and modern firewalld zones. Outbound TCP 10703 is allowed by
the `rn-arcade-out` policy.

Helper: `/opt/retronas/bin/retronas-arcade-netboot` with `status`,
`list`, `add-cabinet`, `send`, and `client-info`.

Full notes: `doc/arcade_netboot.md`. Tests: `scripts/test-arcade-netboot.sh`.




## Optional: Install Media & Hardware/VM Optimizer Hub

The *Install* menu entry *install-hub* (index `130`) creates
`{{ retronas_path }}/install-media` for DOS, Windows, Classic Mac, Linux/BSD,
OS/2, AmigaOS, and UNIX workstation installers. Media is served over HTTP/1.0
on TCP **8118** (HTML 3.2, no JavaScript) and through Samba `install-media`,
AFP `[Install Media]`, NFS, FTP, and LanDisc catalog pointers.

Default storage is `link` (symlinks). `cache` is on-demand LRU with
`retronas_install_hub_max_cache_mb`. `mirror` is opt-in.

The same helper generates DOS `CONFIG.SYS` / `AUTOEXEC.BAT` conventional
memory profiles, Windows/Mac/UNIX tuning notes, Universal NetBoot
bootstrap kits for machines without PXE or Open Firmware NetBoot, and an
All-Era Mac NetBoot Matrix (`/mac-netboot`, `retronas-install-hub mac-netboot`)
covering NetBoot 1.0 BOOTP, BSDP `.nbi` images, unsupported G4 Mac OS 9.2.2
machines, G5, pre-T2 Intel, and Old World ROM bootstrap. An All-System
NetBoot Matrix (`/netboot-matrix`, `retronas-install-hub netboot-matrix`)
covers x86 PXE/iPXE/`netboot.xyz`, UNIX workstations, home computers, and
consoles. `/catalog.json` publishes a RetroBoot-compatible image catalog.
The VM Optimizer includes a `cat7/qemu` Power Mac G5 + Radeon 9800 recipe.
The same hub also offers an OS Media Finder (`/os-finder`, `find-os` /
`fetch` / `import`) that downloads official freely redistributable media
and points at archival sources for commercial vintage systems, including
Joel Lagace's DOS95 as an external link.
`/` and `/optimize` also link Post-Install Essentials to each Update Hub
`/apps` page (`:8115`, `:8116`, `:8117`).
LanDisc v0.2.1 endpoints (`/boot/landisc.ipxe`, `/boot/ipxe-load`,
`/boot/mac`, iSCSI install IQN, Telnet 2323, `_LANDISC`) are wired into
those kits.

Full notes: `doc/install_hub.md`. Tests: `tests/test-install-hub.sh`.

## Optional: Classic Mac and legacy macOS Software Update

The *Install* menu entry *mac-updates* (index `130`) serves a local Apple
updater cache for System 1 through macOS 10.15. Vintage Macs can browse a
plain HTTP/1.0 portal on TCP **8116**, mount the `[Mac Updates]` AFP volume,
or point built-in Software Update at RetroNAS.

RetroNAS does **not** include Apple updaters. Drop files you own into
`<retronas_path>/apple/updates`, or opt in to `retronas-mac-updates sync`.
The default storage mode is `link`: online updaters are proxied over plain
HTTP and are not stored locally. Use `cache` or `mirror`, `pin`, and
`sync --max-mb` when you want files hosted on disk or AFP.

Mac OS X 10.2-10.6:

```
sudo defaults write /Library/Preferences/com.apple.SoftwareUpdate CatalogURL http://<retronas-ip>:8116/content/catalogs/index.sucatalog
```

Mac OS 9 Software Update can use the `swscan.apple.com` / `swquery.apple.com`
responders after LAN DNS or a proxy points those names at RetroNAS.
System 6/7 and Mac OS 8 use the numbered AFP folders or
`RetroNAS-Auto-Updater.applescript`. Each era also lists required utilities, recommended everyday apps, and
modern-hardware drivers at `http://<retronas-ip>:8116/apps` or
`retronas-mac-updates apps <os>`. `retronas-mac-updates ai-discover`
prints suggested manifest entries from forum search and never downloads
files. Prefer `.bin` / `.sit` or ResFork-unpacked Netatalk 4 shares so
resource forks stay intact. For G4 MDD FW800 and other unsupported G4s,
use patched Mac OS ROMs. Do not use the irreversible FW400 BootROM
downgrade. `OS9Forever` (`OS9 Helper`) unlocks Mac OS 9.2.1/9.2.2 on
Old World PCI Power Macs that otherwise stop at 9.1.

Full notes: [doc/mac_updates.md](doc/mac_updates.md).
Helper: `/opt/retronas/bin/retronas-mac-updates`.
Tests: `scripts/maint/tests/test-mac-updates.sh`.


## Optional: Legacy Windows Update Mirror

The *Install* menu entry *legacy-winupdate* (index `130`) creates a local
HTTP/1.0 patch cache for MS-DOS, Windows 3.x, 95, 98/98SE, ME, NT 4.0, 2000,
XP, Vista, 7 and 8.1. Vintage clients can browse
`http://<retronas-ip>:8115/`, the Samba share `[win-updates]`, or FTP
`windows/updates/` without modern TLS.

RetroNAS does **not** include Microsoft binaries. Copy licensed service packs,
root cert updates, Legacy Update / Windows Update Restored helpers, and
WSUS Offline CE repositories into the per-OS folders. Optional
`retronas-win-updates sync` downloads only URLs you add to
`/etc/retronas/win-updates-sources.json`.

Folders: `dos/`, `win3x/`, `win95/`, `win98/`, `winme/`, `winnt4/`,
`win2000/`, `winxp/`, `winvista/`, `win7/`, `win81/`, `wsusoffline/`,
`legacyupdate/`, `wur/`, `certs/`, `clients/`.

Windows 2000–8.1 clients import `/clients/retronas-wu.reg` (`WUServer`,
`WUStatusServer`, `UseWUServer=1`) after root certs and Legacy Update.
Windows 9x / NT 4.0 clients append `/clients/hosts` so the built-in
Windows Update tool reaches RetroNAS / Windows Update Restored.
DOS and Windows 3.x can run `RNUPDATE.BAT`; later Windows can run
`rnupdate.bat`. Manifests are at `/api/manifest/<os>.txt`.
The Upgrade Path Planner is `retronas-win-updates path <os>` and `/paths`.
Required utilities and recommended everyday apps are `retronas-win-updates apps <os>` and `/apps`.
Modern Hardware Compatibility patches are listed there too. `retronas-win-updates ai-discover` suggests new manifest entries from VOGONS, MSFN, Reddit, GitHub, and X and never downloads files. `/watchlist` lists experimental Glass9x / AuroraCsm, Glass XP, Glass 7, Marcos Saraiva, and ReBIOS modern-hardware projects as links and status only.
Default storage mode is `link`: online files are proxied over HTTP/1.0 and
not stored. Use `cache` (LRU, `max_cache_mb`) or `mirror` / `pin` to host
files locally. `/` and `/paths` show `[LOCAL]`, `[CACHED]`, and `[ONLINE LINK]`.

Full notes: `doc/legacy_winupdate.md`.

CLI: `/opt/retronas/bin/retronas-win-updates` (`status`, `list`, `import`,
`rebuild-index`, `verify-checksums`, `client-info`, `path`, `sync`,
`storage`, `prune`, `pin`, `evict`, `apps`, `ai-discover`, `watchlist`).

Tests: `tests/test-win-updates.sh`.

## Optional: Meatloaf HTTP Disk Server

The *Install* menu entry *meatloaf* (index 130) starts a lightweight
HTTP/1.0 disk and PRG server for Commodore 64, 128, VIC-20, and Plus/4
machines that use Meatloaf ESP32 firmware. The server listens on TCP
**8120** (`retronas_meatloaf_port`) and serves files from
`<retronas_path>/commodore/meatloaf`.

Copy your own `.d64`, `.d71`, `.d81`, `.t64`, `.prg`, `.crt`, `.tap`,
`.g64`, and `.zip` files. RetroNAS does not include disk images or
programs. Directory requests return a BASIC listing for Meatloaf, JSON,
plain text, or HTML. Disk-image contents can be listed with VICE `c1541`
when it is installed, otherwise with a built-in Python parser.

On the Commodore:

```
LOAD"HTTP://<retronas-ip>:8120/",8
LOAD"HTTP://<retronas-ip>:8120/GAME.PRG",8
LOAD"HTTP://<retronas-ip>:8120/DISK.D64/*",8
```

Helper: `/opt/retronas/bin/retronas-meatloaf` with `status`, `list`,
`inspect <d64>`, and `client-info`. TCP 8120 is opened in the retro and
modern firewalld zones when those zones are active.

Full notes: `doc/meatloaf.md`. Tests: `scripts/test-meatloaf.sh`.


## Optional: C64 Network-Boot & Drive Servers

The *Install* menu entry *c64-netboot* (index 130) prepares
`commodore/netboot` for Commodore 64/128 LAN boot and drive use:

- NetBoot65 TFTP catalog (UDP 69) for RR-Net / 64NIC+ / ETH64
- UDPSlave / TNDP disk image server (UDP 6502)
- 64net/2 staging folders and config
- Chat64 PETSCII LAN chat (TCP 6464)

Helper: `/opt/retronas/bin/retronas-c64-netboot` with `status`, `list`,
`set-boot`, and `client-info`. Ultimate-II+ Ethernet is not RR-Net
compatible. See [doc/c64_netboot.md](doc/c64_netboot.md).

Tests: `scripts/test-c64-netboot.sh`.


## Optional: CBM Tape Pi & Cassette Audio Tools

The *Install* menu entry *cbm-tape* (index 130) stores Commodore Datasette
and other 8-bit cassette images and plays them through the RetroNAS audio
jack or a USB DAC. Folders are `<retronas_path>/commodore/tapes` (C64,
VIC-20, C16, Plus/4, PET) and `<retronas_path>/cassette` (ZX Spectrum, MSX,
Atari, BBC, Apple II). Accepted files are `.tap`, `.t64`, `.tzx`, `.cas`,
`.wav`, and `.mp3`.

The installer adds `sox`, `alsa-utils`, and a Python helper that converts
TAP / T64 / TZX / CAS images to WAV. Play with
`/opt/retronas/bin/retronas-cassette play FILE --device default`. A 3.5 mm
cassette adapter feeds the vintage computer's EAR / READ line.

An optional HTTP/1.0 browser listens on TCP **8121** so a phone can trigger
playback. TCP 8121 is opened in the retro and modern firewalld zones.
CBM Tape Pi v1.7.0 itself is bare-metal firmware; this module documents the
Datasette wiring and can watch a GPIO motor line when that interface is
fitted. RetroNAS does not include commercial tape dumps.

Helper: `/opt/retronas/bin/retronas-cassette status|list|to-wav|play|web-info`.

Full notes: `doc/cbm_tape.md`. Tests: `scripts/test-cbm-tape.sh`.


## Optional: MSX GR8NET & MSXPi

The *Install* menu entry *msx-net* (index `130`) creates
`{{ retronas_path }}/msx/` with `dsk/`, `rom/`, `cas/`, `msxpi/`, and
`gr8net/`. A Python HTTP/1.0 and FTP server (`retronas-msx-net.service`)
lists those folders as plain text or HTML 3.2 and serves `.dsk`, `.rom`,
and `.com` files. Default HTTP is TCP **8122**; FTP is TCP **2122** with
PASV **21220-21229**.

GR8NET can browse with `CALL NETBROWSE`, load a RAM disk with
`CALL DSKSETIMG` / `CALL DSKLDIMG`, and fetch files with HTTP, FTP, or
the optional Samba share `[msx]`. Nextor / MSX-DOS 2 can use `HGET` or
FTP. MSXPi staging lives in `msx/msxpi/` with `/etc/retronas/msx-net.conf`
and the `msxpi-server` wrapper for GPIO, serial, or network / openMSX
(TCP 5000). Copy a matching `msxpi-server.py` from the MSXPi project;
RetroNAS does not include MSX software, GR8NET firmware, or MSXPi ROMs.

Helper: `/opt/retronas/bin/retronas-msx status|list|client-info`.

Full notes: `doc/msx_net.md`. Tests: `scripts/test-msx-net.sh`.

## Optional: DriveWire (Tandy CoCo and Dragon)

The *Install* menu entry *drivewire* (index 130) installs a DriveWire 3/4
server for Tandy Color Computer 1/2/3 and Dragon 32/64. The installer
creates a Python venv, clones pinned pyDriveWire v0.6, and runs a Python 3
DriveWire server because upstream pyDriveWire still requires Python 2.
drivewire-rs can be built when cargo is available.

Images live in `<retronas_path>/coco/drivewire` (`.dsk`, `.os9`, `.cas`,
`.rom`). The service `retronas-drivewire.service` listens on TCP **65504**
(DriveWire / BECKER) for XRoar, VCC, CoCoSDC and FujiNet, and optionally
on TCP **6809** for the Web UI / telnet console. Real CoCos use a serial
cable to `/dev/ttyUSB*` or `/dev/ttyACM*`.

Helper: `/opt/retronas/bin/retronas-drivewire` with `status`, `list`,
`mount <drive> <image>`, `unmount <drive>`, `config`, and `client-info`.

Full notes: `doc/drivewire.md`. Tests: `scripts/test-drivewire.sh`.
## Optional: NeXT bootpd and PDP-11 TU58FS

The *Install* menu entry *next-pdp11* (index 130) prepares two related
legacy services.

**NeXTcube / NeXTstation** NetBoot uses RFC 951 BOOTP, TFTP, and NFSv2.
The installer writes `bootptab`, a dnsmasq BOOTP drop-in, TFTP staging
under `<retronas_path>/next/netboot/private/tftpboot`, and an NFSv2 root
export snippet. Copy your own `mach` kernel into that TFTP folder.
At the ROM monitor (`Command-~`) type `ben`. Previous can use the same
BOOTP/TFTP/NFS paths. NeXT BOOTP stays off until Enable so PXE keeps
UDP 67.

**PDP-11** TU58 DECtape II images (`.dsk` / `.tap`) are served by
`retronas-tu58fs.service` over TCP **8125** (configurable) or a serial
adapter such as `/dev/ttyUSB0`. RT-11 and RSX see the drives as `DD0:`.
SimH can attach a native `tdc` image, or a serial/TCP bridge can speak
TU58 RSP to this host.

Helper: `/opt/retronas/bin/retronas-next-pdp11` with `status`,
`next-add-host`, `next-list`, `tu58-list`, `tu58-mount`, and `client-info`.

UDP 67/69 and TCP 8125 are opened in the retro and modern firewalld zones
when those zones are active, including multi-NIC / VLAN layouts.

More detail: `doc/next_pdp11.md`. Tests: `scripts/test-next-pdp11.sh`.


## Optional: Amiga Fizz and amiga-smbfs

The *Install* menu entry *amiga-net* (index 130) prepares
`{{ retronas_path }}/amiga/` with `adf/`, `whdload/`, `lha/`, `hdf/` and
`clients/` for real Amigas, FS-UAE, and WinUAE.

**Fizz** (upstream name Fitz) is a lightweight TCP file server for 68000
machines with little RAM. RetroNAS builds the pinned Fitz 2.3 `fitz-serve`
and runs `retronas-amiga-fizz.service` on TCP **8123**. On the Amiga:
`fitz mount <retronas-ip>:8123 RETRONAS:`

**amiga-smbfs** mounts the Samba share `[amiga]`. That client speaks SMBv1.
Global Samba keeps `min protocol = CORE`; SMB2 clients still negotiate SMB2.
Ready-to-run scripts for Roadshow, AmiTCP, and MiamiDX are written to
`amiga/clients/`.

Helper: `/opt/retronas/bin/retronas-amiga-net status|list|client-script|client-info`.

Full notes: `doc/amiga_net.md`. Tests: `scripts/test-amiga-net.sh`.


## Optional: ROM Manager and RomM bridge

The *Install* menu entry *rom-manager* adds a NAS-agnostic ROM Manager and
external RomM bridge. RetroNAS `roms/` and `bios/` folders are mapped onto
a RomM library (`roms/<platform>/`, `bios/<platform>/`) with hardlinks on
the same filesystem, or symlink/bind/copy on a different dataset. Existing
*romm* CIFS support and Hasheous DAT lookup are unchanged.

Web UI default TCP **8126**. CLI: `/opt/retronas/bin/retronas-rom-manager`.
Secrets stay in `/etc/retronas/rom-manager.conf` (mode 0600).

Full notes: `doc/rom_manager.md`. Tests: `scripts/test-rom-manager.sh`.


## Optional: Standalone RomM Docker stack

The *Install* menu entry *romm-standalone* writes a Compose stack for
non-NAS users: `ghcr.io/rommapp/romm:latest` (v5.5.2+), MariaDB, and
Valkey/Redis, wired to the ROM Manager library path. Host-generated
secrets go in `/etc/retronas/romm-standalone.env` (mode 0600).

Full notes: `doc/romm_standalone.md`. Tests: `scripts/test-romm-standalone.sh`.


## Optional: Japanese disk bridge (PC-98, X68000, FM Towns)

The *Install* menu entry *jp-disk-bridge* (index `166`) stores and converts
disk images for NEC PC-98, Sharp X68000, and Fujitsu FM Towns. Folders are
created under `{{ retronas_path }}`: `pc98/`, `x68000/`, and `fmtowns/`.

The helper `/opt/retronas/bin/retronas-jp-disk` inspects and converts
`.hdm` `.fdi` `.d88` `.nfd` `.hdi` `.nhd` `.xdf` `.dim` `.hdf` `.hds` and
FM Towns `.cue` / `.bin` / `.iso` images, including niche PC-98 sizes.
It reuses dosfstools / mtools, loop-mounts FAT / Human68k payloads for
SMB browsing, exports FlashFloppy / Gotek raw images, and can write HxC
`.hfe` when Greaseweazle or hxcfe is available. Shift-JIS names use
`iconv` / CP932; Samba can set `dos charset = CP932`. Optional AI title
lookup is off by default.

Copy your own images. RetroNAS does not include copyrighted OS or games.

Full notes: `doc/jp_disk_bridge.md`. Tests: `tests/test-jp-disk-bridge.sh`.


## Optional: FidoNet / fsxNet node

The *Install* menu entry *fidonet* (index `168`) runs a FidoNet Technology
Network node or point. **binkd** is the BinkP mailer (Debian 13 package).
**Husky hpt** is the tosser, built from the pinned 2026-11-27 source because
Debian 13 does not ship hpt. JAM netmail and echomail areas are exported on
`<retronas_path>/fidonet` for GoldED+ and other DOS, Amiga, and Mac readers.

Install it from *Install* > *fidonet* > *Install* (or run
`ansible-playbook ansible/install_fidonet.yml`). Then run the non-interactive
wizard:

```
/opt/retronas/bin/retronas-fidonet setup \
  --address 21:1/123 --uplink 21:1/100 \
  --uplink-host net1.fsxnet.nz --domain fsxnet \
  --password-file /root/ftn.pass
```

The session password is stored in `/etc/retronas/fidonet/session.password`
(mode 0600) and is never written to `retronas_vars.yml`. BinkP TCP `24554`
opens on the firewalld **modern** zone. The **retro** zone is optional.
Dial-up nodes can use *dialin-ppp* and then BinkP, or enable the optional
ifcico modem path on a dedicated serial port. A VM with no serial adapter
still installs.

Full notes, fsxNet / FidoNet onboarding sources, and GoldED+ tips:
[doc/fidonet.md](doc/fidonet.md). Tests: `tests/test-fidonet.sh`.


## Optional: Cross-console save vault

The *Install* menu entry *save-vault* (index `169`) keeps versioned history
for memory cards, Dreamcast VMUs, flashcart saves, and emulator saves under
`<retronas_path>/saves/vault`. Snapshots use restic or borgbackup, with a
copy fallback. systemd path units snapshot on change; a timer is the
fallback.

Converters cover PS1 MemcardRex-compatible cards and singles (`.mcr` `.mcd`
`.gme` `.vmp` and others), DexDrive images, PS2 `.psu` `.max` `.cbs`
(mymc / mymcplusplus when installed), N64 `.mpk` `.eep`, and Dreamcast
`.vmi` `.vms` `.dci`. Niche wrappers are detected rather than ignored.

Helper: `/opt/retronas/bin/retronas-save-vault` (`--json` for Cockpit).
Optional AI title lookup is off by default and uses
`/opt/retronas/bin/retronas-ai-lookup` when enabled.

RetroNAS does **not** download game saves.

Full notes: `doc/save_vault.md`.
Tests: `tests/test-save-vault.sh` and `tests/test_save_vault.py`.


## Optional: Dreamcast Broadband Adapter / LAN adapter helper

The *Install* menu entry *dreamcast-bba* (index 170) prepares RetroNAS for a
Dreamcast with a Broadband Adapter (HIT-0400 / HIT-0401) or the Japanese LAN
Adapter (HIT-0300). It is independent of *dreampi* and *dialin-ppp*.

The installer writes DNS drop-ins for dnsmasq, dnsmasq-retro, and unbound so
BBA games can resolve revival servers (DreamPi DNS `46.101.91.123`, Sylverant
PSO, DCNet, Toy Racer). Drop-ins never steal UDP 53 or DHCP. Dedicated DNS
starts only when port 53 is free. firewalld opens DNS in the retronas-retro
zone.

The helper `/opt/retronas/bin/retronas-dreamcast-bba` is non-interactive:
`status`, `render`, `test-servers`, `client-info`, `dhcp-reserve`,
`prepare-netboot`, `browser-info`. dcload-ip / homebrew files are staged under
`{{ retronas_path }}/dreamcast/bba` and can be fetched over HTTP TCP 8127,
TFTP, or CIFS.

Full notes: [doc/dreamcast_bba.md](doc/dreamcast_bba.md). Tests: `scripts/test-dreamcast-bba.sh`.


## Optional: Computer systems for RomM

The *Install* menu entry *computers-romm* (index 171) imports MS-DOS,
Windows 3.x / 9x / NT-XP+, Classic Mac OS, Mac OS X, Apple II, OS/2, and
network OS images into the RetroNAS `roms/` layout so RomM can scan them.

Native RomM slugs are used where they exist (`dos`, `win`, `win3x`, `win9x`,
`mac`, `os2`, `appleii`). `winnt`, `macosx`, and `network-os` are custom
platforms. The helper `retronas-computers-import` is dry-run by default and
hardlinks from a `Computers/` tree. RomM CIFS now installs a RetroNAS-owned
flattener instead of downloading a third-party script.

Full notes: [doc/computers_romm.md](doc/computers_romm.md). Tests: `tests/test-computers-romm.sh`.


## Optional: DOS startup menu builder

The *Install* menu entry *dos-startup* (index 172) builds CONFIG.SYS /
AUTOEXEC.BAT boot menus for FreeDOS, your own MS-DOS 6.22, and Windows 98
DOS mode. Enter the PC details on the web page at TCP **8128** or with a
JSON profile. Generated folders, floppy images, and disk images go under
`{{ retronas_path }}/dos-startup`. Existing files are not overwritten
unless you pass `--force`.

The DOS installer keeps the first original startup files and can restore
either those originals or the last working setup. MEM reports can be fed
back for load-order suggestions. The builder does not invent free-memory
figures.

MS-DOS and Windows files must come from your own media.

Full notes: [doc/dos_startup.md](doc/dos_startup.md). Tests: `tests/test-dos-startup.sh`.


## Optional: archive.org share

The *Install* menu entry *archive-org* (index 173) shows a short list of
archive.org items as read-only files. Clients do not download a separate
copy first. The server fetches data when a file is read. A small cache
keeps recently read parts.

The web page is on TCP **8129**. Modern clients can open
`\\<retronas-ip>\archive-org` and sign in with a RetroNAS user. A
dedicated SMB2 guest share also listens on TCP **4456**. DOS and
Windows 9x support is off by default. RomM view is off by default and
does not change an existing RomM library.

Full notes: [doc/archive_org.md](doc/archive_org.md). Tests: `tests/test-archive-org.sh`.






