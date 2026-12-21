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
