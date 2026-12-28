# Flash-Cart Packs

The *Install* menu entry *flashcart-packs* (index `124`) creates curated
folder and pack-builder layouts for popular flash cartridges and optical
drive emulators.

Original ROM and disc-image files stay in `<retronas_path>/roms`. Pack
folders under `<retronas_path>/flashcarts` use symbolic links. Export
copies files onto an SD card or other destination so the card receives
real dumps.

RetroNAS does **not** download, generate, or include ROM, BIOS, firmware,
or disc-image files. Only add dumps you already own and are allowed to use.

## Install

*Install* > *flashcart-packs* > *Install/Configure*, or:

```
ansible-playbook ansible/install_flashcart_packs.yml
```

The installer:

- creates `<retronas_path>/flashcarts` and one folder per profile
- writes `profiles.json` and `README.txt`
- installs `/opt/retronas/bin/retronas-flashcart`
- installs the menu wrapper `/opt/retronas/scripts/flashcart-packs.sh`
- writes `/etc/retronas/flashcart-packs.conf` once (`force: no`)

Override the folders with `retronas_flashcart_path` and
`retronas_flashcart_roms` in `ansible/retronas_vars.yml`.

## Folder layout

Under `{{ retronas_path }}/flashcarts` (default `/data/retronas/flashcarts`),
owned by `retronas:retronas`:

| Path | Contents |
| --- | --- |
| `profiles.json` | Profile definitions: source ROM folders, extensions, pack layout |
| `README.txt` | Share notes |
| `<profile>/pack` | Current symlink pack built from the ROM library |
| `<profile>/curated` | Optional top-games / genre lists from `ai-curate` |
| `<profile>/README.txt` | Profile notes |

`<profile>` is one of the ids below.

## Profiles

| Profile | Device | Source folders under `roms/` |
| --- | --- | --- |
| `everdrive-n8` | EverDrive N8 | `nintendo/famicom`, `nintendo/nes`, `nintendo/famicom/disk` |
| `fxpak` | FXPAK Pro / SD2SNES | `nintendo/superfamicom`, `nintendo/snes`, Satellaview, Sufami, MSU-1 |
| `mega-everdrive` | Mega EverDrive | `sega/megadrive`, `sega/genesis`, `sega/32x`, Master System, Game Gear, SG-1000 |
| `everdrive-64` | EverDrive-64 | `nintendo/nintendo64` |
| `everdrive-gba` | EverDrive GBA | `nintendo/gameboyadvance` |
| `everdrive-gb` | EverDrive GB | `nintendo/gameboy`, `nintendo/gameboycolor`, Super Game Boy |
| `ez-flash` | EZ-Flash Omega / Jr | GBA, GB, GBC |
| `r4-twilight` | R4 / TwilightMenu++ | `nintendo/ds`, `nintendo/dsi` |
| `saroo` | Saroo | `sega/saturn` |
| `mode` | Terraonion MODE | Saturn, Dreamcast, PlayStation |
| `fenrir` | Fenrir | `sega/saturn` |
| `gdemu` | GDEMU | `sega/dreamcast` (numbered folders `01`, `02`, …) |

Saroo, MODE, Fenrir, and GDEMU firmware or menu files stay user-supplied.
This module only builds game-image packs.

## Helper commands

```
/opt/retronas/bin/retronas-flashcart list-profiles
/opt/retronas/bin/retronas-flashcart build <profile> [--dry-run]
/opt/retronas/bin/retronas-flashcart export <profile> <dest> [--symlink]
/opt/retronas/bin/retronas-flashcart verify <profile>
/opt/retronas/bin/retronas-flashcart ai-curate <profile>
/opt/retronas/bin/retronas-flashcart status
```

Add `pause` when calling from the RetroNAS menu.

### build

Scans the profile source folders, then creates symbolic links in
`<profile>/pack`. Existing pack links are refreshed. Files in the ROM
library are left unchanged.

`--dry-run` prints the links that would be created and writes nothing.

### export

Copies the matched original files to `<dest>` by default
(copy-on-export). Use `--symlink` to recreate the symlink tree instead.
The destination must sit outside the ROM library.

### verify

Checks that every pack entry exists, that broken links are reported, and
that linked originals still live under the ROM library.

## Optional AI lookup (RET-78)

`ai-curate <profile>` can suggest top-games and genre pack lists when
shared AI lookup is configured. The helper looks for:

1. `/opt/retronas/bin/retronas-ai-lookup` (`query … --json`)
2. `/etc/retronas/ai-lookup.env`

Accepted env names (either the shared RetroNAS contract or the short
aliases):

| Shared contract | Alias |
| --- | --- |
| `RETRONAS_AI_LOOKUP_ENABLED` | `AI_LOOKUP_ENABLED` |
| `RETRONAS_LLM_URL` | `LITELLM_URL` |
| `RETRONAS_SEARXNG_URL` | `SEARXNG_URL` |
| `RETRONAS_LLM_API_KEY` | `LITELLM_API_KEY` |
| `RETRONAS_LLM_MODEL` | `LITELLM_MODEL` |

If lookup is missing, disabled, or returns an unusable answer,
`ai-curate` writes a local list from ROM filenames already in the library
and exits successfully. API keys are never printed.

Suggestions land in `<profile>/curated/`:

- `top-games.txt`
- `genres.txt`
- `suggestions.json`
- `matched.txt` (when AI titles match local filenames)

## Safety

- Original ROMs are never moved or deleted.
- `build` only refreshes generated pack links under `flashcarts/`.
- `export` refuses a destination inside the ROM library.
- The module does not fetch games from the network.

## Tests

```
tests/test-flashcart-packs.sh
```

The suite is offline: it lists profiles, dry-runs a pack build with
temporary ROM files, checks symlink and copy export, and confirms that
`ai-curate` falls back cleanly when AI lookup is not configured.
