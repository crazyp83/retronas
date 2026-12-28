# PS2 OPL Artwork & Config Manager

The *Install* menu entry *ps2-opl-art* (index 124) manages Open PS2 Loader
artwork and companion folders on the RetroNAS PS2 share.

OPL reads games from `DVD/`, `CD/` and USBExtreme `ul.cfg`, then looks for
artwork in `ART/` named after the disc Game ID. This module scans those
images, fills in missing art, and audits `CFG/`, `CHT/`, `VMC/` and `THM/`.

## Folders

| Path | Role |
| --- | --- |
| `<retronas_path>/ps2/OpenPS2Loader` | OPL SMB share root |
| `.../DVD` and `.../CD` | ISO / ZSO / BIN images |
| `.../ul.cfg` | USBExtreme game list |
| `.../ART` | `<GAMEID>_COV.jpg`, `_COV2`, `_BG`, `_ICO`, `_LGO`, `_SCR`, `_SCR2` |
| `.../CFG` | per-game OPL configs (`<GAMEID>.cfg`) |
| `.../CHT` | cheats |
| `.../VMC` | virtual memory cards |
| `.../THM` | OPL themes |

The helper also scans `<retronas_path>/roms/sony/playstation2/dvd` and `.../cd`
when those folders exist. `DVD` and `CD` on the OPL share are often symlinks
to those ROM folders after the *ps2* OpenPS2Loader installer has run.

## Game IDs

IDs look like `SLUS_200.02`, `SLES_123.45`, `SCUS_973.99` or `SLPS_250.01`.
The helper reads ISO9660 `SYSTEM.CNF` (`BOOT2 = cdrom0:\SLUS_200.02;1`) first,
then falls back to the filename or the `ul.cfg` image field.

## Helper

`<retronas_root>/bin/opl-art` and the menu wrapper
`<retronas_root>/scripts/opl-art.sh`:

* `status` — paths, game counts, AI lookup state
* `scan` — titles, Game IDs, missing `_COV` `_COV2` `_BG` `_ICO` `_LGO` `_SCR` `_SCR2`
* `fetch` — download from a configurable base URL or local mirror (`--dry-run`, skip existing, rate limit)
* `import` — convert local images with Pillow or ImageMagick to OPL sizes
* `audit` / `clean` — missing folders, orphan artwork, `retronas:retronas` permissions
* `lookup <gameid-or-title>` — local match plus optional AI lookup

Default artwork sizes follow OPL Manager:

| Type | Size | Format |
| --- | --- | --- |
| COV | 140×200 | JPG |
| COV2 | 242×344 | JPG |
| BG | 640×480 | JPG |
| ICO | 64×64 | PNG |
| LGO | 300×125 | PNG |
| SCR / SCR2 | 250×188 | JPG |

The default archive base URL points at a public GitHub dump of the OPL Manager
art database. Override it with `retronas_opl_art_base_url` or
`OPL_ART_BASE_URL` if you host a local mirror (`ART/<GAMEID>_COV.jpg` or
`PS2/<GAMEID>/<GAMEID>_COV.png` layouts both work).

Artwork files belong to the games you already own. RetroNAS does not ship
game images.

## Optional AI lookup

If RetroNAS shared AI lookup is installed, `scan --ai-lookup`, `fetch --ai-lookup`
and `lookup` can ask it for missing titles, OPL CFG compatibility/mode flags,
or alternate artwork sources.

The helper reads `/etc/retronas/ai-lookup.env`:

* `RETRONAS_AI_LOOKUP_ENABLED=1`
* `RETRONAS_SEARXNG_URL`
* `RETRONAS_LLM_URL`
* `RETRONAS_LLM_API_KEY`
* `RETRONAS_LLM_MODEL`

When `/opt/retronas/bin/retronas-ai-lookup` is present it is called as
`retronas-ai-lookup query <prompt>`. If the env file is missing or lookup is
disabled, the helper prints a skip message and continues. API keys are never
printed.

## Timer

`retronas-opl-art.timer` / `retronas-opl-art.service` can run `opl-art fetch`
on a schedule. Both units are installed disabled. Set
`retronas_opl_art_timer_enabled: true` in `retronas_vars.yml` to enable the
timer.

## Config

Defaults live in `ansible/retronas_vars.yml.default` as `retronas_opl_art_*`.
The installer writes `<retronas_root>/etc/opl-art.conf` once.

Tests: `scripts/test-ps2-opl-art.sh`.
