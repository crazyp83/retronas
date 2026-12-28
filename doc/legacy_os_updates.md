# Universal Legacy OS Update & Package Hub

The *Install* menu entry *legacy-os-updates* (index `130`) runs a plain
HTTP/1.0 server on TCP `8117` for vintage machines that still need updates
and packages. The portal is HTML 3.2 with no JavaScript, so Lynx, Netscape,
Mosaic, IBrowse, and NetPositive can browse it.

This hub complements a Windows Update Mirror on TCP `8115` and Mac Software
Update on TCP `8116` when those services are running on the same host. The
front page links to them only if those ports answer.

RetroNAS does **not** include copyrighted OS binaries, FixPaks, Boing Bags,
or distribution ISOs. Import media you own, or let the hub proxy public
archives.

## Lean storage

Default mode is `link`. Update files that are still online stay on the
public archive. The hub fetches them over HTTP or HTTPS and serves plain
HTTP to the vintage client. That keeps RetroNAS disk use near zero.

You can always download and host files locally.

| Mode | What is stored | How to choose it |
| --- | --- | --- |
| `link` (default) | Nothing for files that are still online | `/etc/retronas/legacy-os-updates.conf` or `retronas_legacy_os_updates_storage_mode` |
| `cache` | On-demand LRU cache, capped by `max_cache_mb` (default 2048) | Same config file, globally or per OS |
| `mirror` | Local copies after `sync`, `import`, or `pin` | Same config, or pin individual files |

Per-OS overrides go in the `[os_modes]` section of
`/etc/retronas/legacy-os-updates.conf`.

```
storage_mode = link
max_cache_mb = 2048

[os_modes]
amigaos = mirror
linux-debian = link
```

Status badges on `/` and `/paths`:

- `[LOCAL]` hosted on RetroNAS (mirror, import, or pin)
- `[CACHED]` stored by the LRU cache
- `[ONLINE LINK]` available through the hub proxy, not stored
- `[MISSING]` no local file and no known online URL

```
/opt/retronas/bin/retronas-legacy-os-updates storage
/opt/retronas/bin/retronas-legacy-os-updates prune
/opt/retronas/bin/retronas-legacy-os-updates pin os39-bb1
/opt/retronas/bin/retronas-legacy-os-updates evict os39-bb1
/opt/retronas/bin/retronas-legacy-os-updates sync --os amigaos --max-mb 512
/opt/retronas/bin/retronas-legacy-os-updates sync --os linux-debian --dry-run
```

`sync` reads `/etc/retronas/legacy-os-updates-sources.json`, resumes with
`curl -C -`, checks SHA-256 when a hash is set, and can call
`retronas-ai-lookup` when that helper is installed and a URL is missing.

## Layout

```
{{ retronas_path }}/legacy-os-updates/
  linux-debian/     Woody, Sarge, Etch, Lenny, Squeeze, Wheezy, Jessie, Stretch
  linux-ubuntu/     4.10 Warty through 18.04 Bionic
  linux-redhat/     Red Hat 6-9, Fedora Core 1-10, CentOS 3-7
  bsd-freebsd/  bsd-netbsd/  bsd-openbsd/
  os2/  amigaos/  beos-haiku/  nextstep/  irix/  solaris/  riscos/
  clients/          sources.list, .repo, and native updater scripts
```

In `link` mode the Debian, Ubuntu, and CentOS trees are a plain-HTTP
passthrough to `archive.debian.org`, `old-releases.ubuntu.com`, and
`vault.centos.org`.

## Portal

- `/` OS family index
- `/paths` ordered upgrade planner
- `/apps` required utilities and recommended everyday / maintenance apps
- `/apps/<os>` the same catalog for one OS family
- `/api/manifest/<os>.txt` lines of `STEP|ID|FILENAME|BYTES|SHA256|TITLE|TIER`
- `/clients/` ready-to-run configs and scripts
- `/storage` current mode and cache use

Each OS family lists **required** tools first (archivers, network stack,
certificates, package helpers) and **recommended** everyday and maintenance
apps after that. Status uses the same `[LOCAL]`, `[CACHED]`, `[ONLINE LINK]`,
and `[MISSING]` badges. Default `link` mode does not store app files.

```
/opt/retronas/bin/retronas-legacy-os-updates apps amigaos
/opt/retronas/bin/retronas-legacy-os-updates apps linux-debian
```

If `retronas-ai-lookup` is installed, `apps <os> --ai` can fill a missing
description or URL.

TCP 8117 is opened in the retro and modern firewalld zones, including
multi-NIC layouts.

## Client setup

Replace `retronas` with the RetroNAS address. All URLs are plain HTTP.

### Debian Woody through Stretch

1. Copy `http://retronas:8117/clients/sources.list.debian-woody` (or the
   matching release) to `/etc/apt/sources.list`.
2. `apt-get update && apt-get upgrade`
3. Or run `clients/rn-linux-update.sh debian woody`

Do not skip a Debian major release.

### Ubuntu 4.10 through 18.04

1. Copy `http://retronas:8117/clients/sources.list.ubuntu-warty` (or the
   matching release) to `/etc/apt/sources.list`.
2. `apt-get update && apt-get upgrade`
3. Or run `clients/rn-linux-update.sh ubuntu warty`

### Red Hat 6-9, Fedora Core 1-10, CentOS 3-7

1. Copy the matching `.repo` from `http://retronas:8117/clients/` to
   `/etc/yum.repos.d/` (or the up2date equivalent).
2. `yum update` or `up2date -u`
3. Or run `clients/rn-linux-update.sh redhat`

### FreeBSD, NetBSD, OpenBSD

1. Point `PACKAGESITE`, `PKG_PATH`, or `pkg_add` at
   `http://retronas:8117/bsd-freebsd/`, `bsd-netbsd/`, or `bsd-openbsd/`.
2. Run `clients/rn-bsd-update.sh freebsd 8.4` (adjust OS and release).

### OS/2 Warp 3, Warp 4, eComStation

1. Open `http://retronas:8117/paths#os2` and install FixPaks in order.
2. Refresh MPTS / TCP-IP after the FixPak or Convenience Pack that needs it.
3. Run `RNUPDATE.CMD` from `clients/` under REXX.

### AmigaOS 3.1 / 3.5 / 3.9 / 3.2

1. Install Boing Bags in order: 3.5 bags 1-2, then 3.9 bags 1-4, then the
   3.2 update set.
2. Install Roadshow or AmiTCP after the matching Boing Bag.
3. Run `RNUpdate.rexx` from `clients/` under ARexx.
4. IBrowse can download from `http://retronas:8117/amigaos/`.

### BeOS 5 and Haiku

1. Install the BeOS 5 PE or Pro update, then BONE / net_server if you use it.
2. Haiku: `pkgman add-repo http://retronas:8117/beos-haiku/haiku`
3. NetPositive can browse the portal. `rn-unix-update.sh beos-haiku` prints
   the same steps.

### NeXTSTEP 3.3 and OPENSTEP 4.2

1. Apply the Y2K patch, then the networking patches, with Installer.app.
2. Fetch files from `http://retronas:8117/nextstep/`.
3. `rn-unix-update.sh nextstep`

### SGI IRIX 6.5

1. Serve `irix/6.5/dist` over HTTP or NFS.
2. `inst -f http://retronas:8117/irix/6.5/dist` or open the NFS export in
   Software Manager (`swmgr`).
3. Apply maintenance streams in order (6.5.22, then 6.5.30, and so on).
4. `rn-unix-update.sh irix`

### Solaris 2.6 / 7 / 8 / 9 / 10

1. Download the Recommended Patch Cluster for the installed release.
2. Unzip it and run `install_cluster`, or `patchadd` the listed patches.
3. `rn-unix-update.sh solaris`

### RISC OS PackMan

1. Point PackMan at `http://retronas:8117/riscos/` as the package feed.
2. Refresh the package list and install System updates.

## Helper

```
/opt/retronas/bin/retronas-legacy-os-updates status
/opt/retronas/bin/retronas-legacy-os-updates list
/opt/retronas/bin/retronas-legacy-os-updates path amigaos
/opt/retronas/bin/retronas-legacy-os-updates apps amigaos
/opt/retronas/bin/retronas-legacy-os-updates import os2 /path/to/fixpaks
/opt/retronas/bin/retronas-legacy-os-updates sync --os linux-debian --dry-run
/opt/retronas/bin/retronas-legacy-os-updates rebuild-index
/opt/retronas/bin/retronas-legacy-os-updates client-info
/opt/retronas/bin/retronas-legacy-os-updates storage
/opt/retronas/bin/retronas-legacy-os-updates prune
```

## Tests

```
tests/test-legacy-os-updates.sh
scripts/maint/tests/test-firewalld-multinic.sh
```
