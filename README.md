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
