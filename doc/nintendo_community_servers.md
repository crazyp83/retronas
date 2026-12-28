# Self-hosted 3DS / Wii U community servers

The *Install* menu entry *nintendo-community* (index `124`) installs two
optional, unofficial Docker Compose stacks:

* [fbf-3ds-servers](https://github.com/FreakyBigFoot/fbf-3ds-servers) — local
  3DS community game servers (currently Final Fantasy Explorers and Fantasy
  Life) that sit on top of Pretendo and proxy every other title through.
* [pretendo-docker](https://github.com/MatthewL246/pretendo-docker) —
  unofficial local Pretendo Network for Wii U and 3DS. The original project
  is archived; a later community fork exists if you override the repo URL.

> **ALPHA / niche.** These projects are experimental, unofficial, and not
> affiliated with Nintendo or Pretendo Network. Expect breakage. RetroNAS
> provides no warranty.

RetroNAS does **not** include game files, tickets, encryption keys, or
Nintendo certificates. You must own the games you use.

## Docker prerequisite

Install Docker Engine and the Compose plugin first. This module does not
install Docker. On Debian you can use `docker.io` and `docker-compose-v2`,
or the official Docker Engine packages. Then run *Install* >
*nintendo-community* > *Install* (or
`ansible-playbook ansible/install_nintendo_community_servers.yml`).

A real install stops with guidance if `docker` or `docker compose` is
missing. `--check` and `--syntax-check` stay usable without Docker.

## Layout

| Path | Purpose |
| --- | --- |
| `{{ retronas_path }}/nintendo-community/` | Operator notes (`README.txt`) and optional console files |
| `/var/lib/retronas/nintendo-community/` | Databases, TLS material, Pretendo volumes |
| `/var/lib/retronas/nintendo-community/secrets/` | Generated passwords (mode `0700` / `0600`) |
| `/etc/retronas/nintendo-community/` | Compose files, env, helper scripts |
| `/opt/retronas/bin/fbf-3ds-servers` | 3DS server checkout |
| `/opt/retronas/bin/pretendo-docker` | Pretendo checkout (git submodules) |
| `/opt/retronas/bin/retronas-nintendo-servers` | Helper CLI |

Secrets are generated on the host at install time. They are not stored in
git and must never be committed.

## Port-conflict safety

A RetroNAS VM may already run nginx / 3DS QR codes on TCP 80, HTTPS on
TCP 443, and dnsmasq on UDP/TCP 53. Defaults therefore remap:

| Setting | Default | Why |
| --- | --- | --- |
| `retronas_nintendo_community_3ds_http_port` | `8181` | Avoids host HTTP 80 |
| `retronas_nintendo_community_3ds_https_port` | `8444` | Avoids host HTTPS 443 |
| `retronas_nintendo_community_3ds_ffe_auth_port` | `61001` | FF Explorers auth |
| `retronas_nintendo_community_3ds_ffe_secure_port` | `61002` | FF Explorers secure |
| `retronas_nintendo_community_3ds_fl_auth_port` | `61021` | Fantasy Life auth |
| `retronas_nintendo_community_3ds_fl_secure_port` | `61022` | Fantasy Life secure |
| `retronas_nintendo_community_pretendo_proxy_port` | `8180` | Console HTTP proxy |
| `retronas_nintendo_community_pretendo_http_port` | `8183` | Avoids host HTTP 80 |
| `retronas_nintendo_community_pretendo_https_port` | `8443` | Avoids host HTTPS 443 |
| `retronas_nintendo_community_pretendo_dns_port` | `5354` | Avoids dnsmasq 53 |

The 3DS relay also needs the UDP ephemeral range (default `49152-60999`).
firewalld opens that range when `retronas_nintendo_community_3ds_relay_range`
is true.

Wii U DNS settings can only name a server, not a port. Consoles always
query DNS on port 53. Because RetroNAS keeps dnsmasq on 53, point a LAN
forwarder at `5354`, or change `retronas_nintendo_community_pretendo_dns_port`
only if port 53 is free.

After changing `retronas_nintendo_community_*` in `retronas_vars.yml`, run
the installer again so Compose, the firewalld service
`retronas-nintendo-community`, and the unit match.

Enable either stack independently:

```
retronas_nintendo_community_3ds_enabled: true
retronas_nintendo_community_pretendo_enabled: true
```

At least one must stay enabled.

## Helper CLI

`/opt/retronas/bin/retronas-nintendo-servers`:

* `status` — stacks, ports, Docker, systemd
* `start` / `stop` — `retronas-nintendo-community.service`
* `logs` — unit and Compose logs
* `client-info` — ALPHA notes and console setup

The Install menu also wraps the same helper as
`/opt/retronas/scripts/nintendo-community.sh`. Add `pause` when calling
from a terminal if you want the menu-style wait.

`retronas-nintendo-community.service` starts the enabled Compose stacks
after `docker.service`. With the RetroNAS firewalld zones, the remapped
ports are opened in both the retro and modern zones, including multi-NIC
and VLAN layouts.

## Client setup

Read `retronas-nintendo-servers client-info` before touching a console.
Make a NAND backup first.

### 3DS / 2DS — Luma3DS and Nimbus

1. Homebrew the console and install Luma3DS 13 or newer.
2. Hold SELECT at boot. Enable **loading external FIRMS and modules** and
   **game patching**.
3. Install Nimbus (Universal-Updater, or the Nimbus CIA/3DSX plus IPS
   patches).
4. For public Pretendo, choose Pretendo in Nimbus and sign in online once.

fbf-3ds-servers currently hosts a few titles. The public Connect app is
built for the FreakyBigFoot host; a local server needs that app rebuilt
with your `SERVER_HOST` / `SERVER_IP`. Join hosted games with the in-game
search and a passcode. Friends-list join does not see these sessions.

### 3DS / 2DS — local Pretendo needs system-save edits

Local Pretendo on a 3DS is **not** the same as public Pretendo. Nimbus
creates a second Friends account in the test environment. A local server
needs another identity, which Nimbus cannot create by itself.

You **must** edit 3DS system save data (Friends / account modules). That
is potentially dangerous. Typical pretendo-docker flow:

1. Install Nimbus as for public Pretendo.
2. Set the connection proxy to this host and
   `retronas_nintendo_community_pretendo_proxy_port` (default `8180`).
3. Upload the local Juxt certificate and reset the Nimbus test account so
   the console can create a `local_server` Friends account. That reset is
   a system-save edit.

A Friends List message that online services are "restricted by Nintendo"
is expected until the local account exists. The console is not banned.

### Wii U — Inkay and DNS

* **Inkay (Aroma, recommended for homebrew):** install Inkay from Aroma
  Updater. A local Pretendo stack also needs a custom Inkay build that
  trusts this server's mitmproxy certificate, plus proxy
  `<retronas-ip>:8180`. Create a **new** local PNID. Local accounts do
  not exist on the public Pretendo Network.
* **DNS / SSSL (hackless):** set Primary DNS to this host. Because DNS is
  published on `5354` by default, use a LAN forwarder to port 53 or free
  port 53 first. SSSL also expects HTTPS on 443; the default host port is
  `8443`.

Do not mix a local PNID with public Pretendo.

## Optional vars

See the commented `retronas_nintendo_community_*` block in
`ansible/retronas_vars.yml.default`. Override the Pretendo repo if you
want a maintained fork of the archived pretendo-docker project.

Tests: `scripts/maint/tests/test-nintendo-community-servers.sh`.
