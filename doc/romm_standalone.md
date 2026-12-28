# Standalone RomM Docker installer

The *Install* menu entry *romm-standalone* is optional. It is meant for
non-NAS users and the `retronas-os` appliance. NAS users who already run
RomM from TrueNAS Apps, Unraid CA, Synology, or another store should keep
that install and use the ROM Manager bridge instead.

## What it writes

- `docker-compose.yml` using `ghcr.io/rommapp/romm:latest` (v5.5.2+),
  MariaDB, and embedded Valkey (optional external Valkey/Redis container)
- `/etc/retronas/romm-standalone.env` mode 0600 with host-generated secrets
- `romm-standalone.env.example` with `CHANGE_ME` placeholders (safe to read)
- `retronas-romm-standalone.service`

The library volume is `retronas_romm_library_path` (default
`{{ retronas_path }}/library`) mounted at `/romm/library`. Run
*rom-manager* sync first so that folder contains RomM platform names.

Default host port: TCP **8097**.

Docker Engine and the Compose plugin must already be installed. The
service stays disabled until you start it from the menu, so a machine
without Docker can still generate the files.

Never commit a filled-in env file. The example template is the only env
file stored in git.
