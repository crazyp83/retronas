# ROM Manager and RomM Bridge

The *Install* menu entry *rom-manager* installs a NAS-agnostic ROM Manager
and an external RomM bridge. It does **not** replace the existing *romm*
CIFS helper or the Hasheous lookup in ROM Import DAT mode.

Web UI default: TCP **8126**. CLI: `retronas-rom-manager`.

RetroNAS does not include game ROMs or BIOS files. Copy dumps you own.

## Library layout

RomM expects a library root with:

```
<library>/roms/<platform>/
<library>/bios/<platform>/
```

RetroNAS stores files per console:

```
{{ retronas_path }}/roms/<manufacturer>/<system>/
{{ retronas_path }}/bios/<manufacturer>/<system>/
```

Set `retronas_romm_library_path` (or `ROMM_LIBRARY_PATH`) to the folder
RomM mounts. The default is `{{ retronas_path }}/library`. Paths are never
hardcoded to TrueNAS, Unraid, or any other NAS layout.

Platform names come from the `romm` key in `ansible/retronas_systems.yml`.

## Smart links

`retronas-rom-manager sync` auto-detects whether the RetroNAS tree and the
RomM library share a filesystem:

- same filesystem: **hardlinks** (no extra space; Docker bind mounts still
  see the files, unlike symlinks that escape the mount)
- different dataset or mount: fallback from `LINK_STRATEGY`
  (`symlink`, `bind`, or `copy`). Copy is verified with MD5 and SHA-256.

Existing destination files are never overwritten unless `--replace` is
passed. Case-insensitive clashes such as `fmt_dic.rom` vs `FMT_DIC.ROM`
are skipped and logged. Every real sync writes a CSV and an executable
`revert.sh` under `<library>/.rom-manager/runs/<id>/`.

## Verification, 1G1R, conversion

- `verify` hashes ROMs against local No-Intro, Redump, TOSEC, Hasheous,
  and other DAT files. `igir` is used when the DAT import module installed
  it. Hasheous online lookup stays in the existing DAT import helper.
- `1g1r` reports One Game One ROM picks (USA, World, Europe, Japan) and
  does not delete files.
- `convert --format chd|rvz|cso|zso|xiso` wraps `chdman`, `dolphin-tool`,
  CSO/ZSO tools, and `extract-xiso`. Dry-run is the default unless the
  tool is present and you pass a live convert. Originals stay unless
  `--replace` archives them.
- `m3u` writes multi-disc playlists.

## BIOS doctor

`bios-doctor` reads libretro `System.dat` (or another DAT) and checks
MD5 plus SHA-256 for BIOS files in both RetroNAS `bios/` and RomM
`bios/<platform>/`. Missing, 0-byte, and mismatched files are reported.

## External RomM API

Optional `ROMM_URL` plus token or username/password live in
`/etc/retronas/rom-manager.conf` (mode 0640, readable by root and the retronas group). `romm-scan --dry-run`
prints the `POST /api/tasks/scan` request with the token redacted.

Uncommon extensions such as Lynx `.o`, ColecoVision `.ce0`/`.cf0`, and
Jaguar `.abs`/`.bjl` are listed by `ext-check`.

## Saves, RetroAchievements, Syncthing

`saves` summarises `saves/` and `savestates/`, notes that RetroAchievements
hashes original dumps, and points Syncthing at those folders. The existing
Syncthing module can host the shares.

## NAS setup guides

The web UI and `retronas-rom-manager guides` cover TrueNAS (`truenas/apps`),
Unraid Community Applications, Synology Container Manager, OpenMediaVault
Compose, CasaOS, ZimaOS, Umbrel, Runtipi, and a local disk.

## Optional AI helper

`ai-discover` calls `/opt/retronas/bin/retronas-ai-lookup` when that shared
LiteLLM/OpenAI-compatible helper is installed. Otherwise it prints local
DAT and format recommendations.
