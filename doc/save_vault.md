# Cross-console save vault

The *Install* menu entry *save-vault* keeps versioned history for memory
cards, Dreamcast VMUs, flashcart saves, and emulator saves under
`<retronas_path>/saves/vault`.

RetroNAS does **not** download game saves. Only store dumps you already own.

## Install

*Install* > *save-vault* > *Install/Configure*, or:

```
ansible-playbook ansible/install_save_vault.yml
```

The installer:

- creates `<retronas_path>/saves/vault` with `incoming/`, `library/`, `repo/`,
  `snapshots/`, and `restore/`
- installs `/opt/retronas/bin/retronas-save-vault` and
  `/opt/retronas/bin/retronas-save-convert`
- writes `/etc/retronas/save-vault.conf` once (`force: no`)
- generates `/etc/retronas/save-vault.secret` (mode `0600`) for restic/borg
- enables `retronas-save-vault.path` (snapshot on change) and
  `retronas-save-vault.timer` (periodic fallback)

Override folders and backend with `retronas_save_vault_*` in
`ansible/retronas_vars.yml`.

## Snapshot backends

| Backend | When it is used |
| --- | --- |
| `restic` | Default when the `restic` binary is installed |
| `borg` | Used when restic is missing and `borg` is installed |
| `copy` | Offline fallback: timestamped tar archives under `snapshots/` |

`retronas_save_vault_backend` can force `auto`, `restic`, `borg`, or `copy`.

## CLI (Cockpit-friendly)

The helper is non-interactive unless `pause` is passed by the terminal menu.
Add `--json` for Cockpit and scripts:

```
retronas-save-vault --json status
retronas-save-vault init
retronas-save-vault ingest [PATH]
retronas-save-vault snapshot --message "manual"
retronas-save-vault list
retronas-save-vault browse [SNAPSHOT]
retronas-save-vault restore SNAPSHOT [--path REL] [--dest DIR]
retronas-save-vault convert SRC DST [--from FMT] [--to FMT]
retronas-save-vault identify FILE [--ai]
retronas-save-vault formats
retronas-save-vault ps2-export CARD DIRNAME DEST [--format psu|max]
retronas-save-vault ps2-import CARD SAVEFILE
```

## Converters

PS1 memory cards (MemcardRex-compatible):

- raw: `.mcr` `.mcd` `.mc` `.srm` `.sav` `.bin` `.ddf` `.ps` `.psm` `.mci` `.mem` `.vm1` `.vmc`
- DexDrive `.gme` (3904-byte `123-456-STD` header)
- VGS `.vgs`
- PSP/PS3 `.vmp`
- PocketStation / Vita `.mcx`
- singles: `.mcs` `.psx` `.ps1` `.psv` `.mcb` `.pda`

PS2:

- card images `.ps2` `.mc2` `.bin`
- export/import `.psu` `.max` `.cbs` with the built-in converters
- card import/export uses `mymc` or `mymcplusplus` when those tools are installed
- niche: SharkPort `.sps` / X-Port `.xps`, PS3 `.psv`

N64: `.mpk` `.eep` `.sra` `.fla` `.srm`, plus DexDrive-style 64-byte headers.

Dreamcast VMU: raw `.vmu` / Nexus `.dcm`, singles `.vms`, metadata `.vmi`, Nexus `.dci`.

Also detected: GameCube `.gci` / `.gcp`, Saturn `.bkr` / `.bcr`, flashcart and
emulator `.sav` / `.srm`.

## Optional AI identify

Game-title identification is **off by default**
(`retronas_save_vault_ai_identify: false`). When enabled, `identify --ai`
calls:

```
/opt/retronas/bin/retronas-ai-lookup query "<prompt>" --json
```

and reads `/etc/retronas/ai-lookup.env`. If lookup is disabled or missing,
the helper keeps the local filename / product-code guess.

## Tests

```
python3 tests/test_save_vault.py
bash tests/test-save-vault.sh
```

Fixtures are tiny synthetic images. They contain no copyrighted game data.
