# GameCube Swiss Network Share & Boot (SMB2 / FSP / HTTP)

The *Install* menu entry *gamecube-swiss* (index `124`) prepares RetroNAS so a
Nintendo GameCube running Swiss can browse and boot games from the network.
Supported adapters are the Broadband Adapter (DOL-015), ETH2GC, and Wii
Ethernet when Swiss is running on a Wii in GameCube mode.

RetroNAS does **not** include GameCube disc images, BIOS files, or Swiss
itself. Copy files from media you own.

## ROM path

RetroNAS stores GameCube disc images in the standard system folder:

```
{{ retronas_path }}/roms/nintendo/gamecube/iso
```

The installer also creates:

```
{{ retronas_path }}/gamecube/swiss/games     -> roms/nintendo/gamecube/iso
{{ retronas_path }}/gamecube/swiss/homebrew  homebrew .dol files
```

The existing *Install > fsp* module already uses `gamecube/swiss` and links
`games` the same way. This module reuses that layout.

## Samba share `[gamecube]`

When Samba is installed, `/etc/samba/retronas_gamecube.conf` is included from
`smb.conf` as `[gamecube]`. The share path is the Swiss folder above.

Swiss 0.7 replaced TinySMB with libsmb2, so current Swiss speaks SMB2/SMB3.
Global RetroNAS Samba keeps `min protocol = CORE` so DOS, PS2, and other
older clients still work. SMB2 clients negotiate SMB2; Swiss does not need
SMB1.

The share follows the usual RetroNAS Samba pattern:

- `guest ok = no` (set `retronas_gamecube_swiss_guest: true` only if you
  really want guest access)
- `valid users` / `write list` = the RetroNAS user
- `follow symlinks` and `wide links` so `games` can point at the ROM folder
- username and password are required by Swiss

On the GameCube, open Swiss Network Settings and set SMB Host IP, Share
(`gamecube`), Username, and Password. Then pick the SMB device.

Older Swiss 0.6 builds only spoke SMB1. Those builds can still connect
because RetroNAS leaves SMB1 available globally. Prefer Swiss 0.7 or newer
for SMB2.

## HTTP index

A small Python 3 HTTP server (`retronas-gamecube-swiss-http.service`) lists
the Swiss share on TCP `8091` by default. It uses only the Python standard
library (no extra Debian package). Directory listings and Range requests
are supported so large images can be fetched in pieces.

Debian 12/13 already ship `python3`. There is no packaged `fspd` in Debian;
FSP is still built by the existing FSP installer.

Set `retronas_gamecube_swiss_http_enable: false` to skip the HTTP service.

## FSP

FSP remains the protocol Swiss uses for **game boot** over the Broadband
Adapter. Install *fsp* if you want `fspd` on UDP `2121`. This module reports
FSP state in `swiss-share status`. Set `retronas_gamecube_swiss_fsp_enable:
true` to start an already-installed `fspd`. ETH2GC is often too slow for FSP
game boot; SMB2 or HTTP browsing still works for file management.

## Helper

```
/opt/retronas/bin/swiss-share status
/opt/retronas/bin/swiss-share audit
/opt/retronas/bin/swiss-share generate-config
```

The same helper is installed as `/opt/retronas/scripts/swiss-share.sh` for
the RetroNAS menu.

- `status` checks share paths, Samba SMB2 compatibility, HTTP/FSP service
  state, and the count of GameCube images.
- `audit` scans the GameCube directory, accepts `.iso`, `.gcm`, `.ciso`,
  `.nkit.iso`, and `.dol`, warns on `.rvz` (not directly playable by Swiss
  on hardware), and checks multi-disc names such as `(Disc 1)` / `(Disc 2)`.
- `generate-config` prints a ready-to-copy `swiss/settings/global.ini`
  (and the older `swiss.ini` keys) with server IP, share name, username,
  and ports. Fill in `SMBPassword` yourself.

## Settings

In `ansible/retronas_vars.yml`:

```
retronas_gamecube_swiss_share: "gamecube"
retronas_gamecube_swiss_path: "/data/retronas/gamecube/swiss"
retronas_gamecube_swiss_roms: "/data/retronas/roms/nintendo/gamecube/iso"
retronas_gamecube_swiss_guest: false
retronas_gamecube_swiss_http_enable: true
retronas_gamecube_swiss_http_host: "0.0.0.0"
retronas_gamecube_swiss_http_port: 8091
retronas_gamecube_swiss_fsp_enable: false
retronas_gamecube_swiss_fsp_port: 2121
```

Helper settings also live in `/etc/retronas/gamecube-swiss.conf`.

## Swiss formats

| Extension | Swiss on hardware |
| --- | --- |
| `.iso` `.gcm` | playable |
| `.nkit.iso` | playable |
| `.ciso` | listed by this module; support depends on the Swiss build |
| `.dol` | homebrew executable |
| `.rvz` | not directly playable; convert to `.iso` / `.gcm` |

Multi-disc games should use matching names, for example
`Game Title (USA) (Disc 1).iso` and `Game Title (USA) (Disc 2).iso`.

Tests: `scripts/test-gamecube-swiss.sh`.
