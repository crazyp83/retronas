# RetroNAS API

The optional **retronas-api** module installs an authenticated HTTPS and
WebSocket service so a phone or another admin client can do the same work as
the Cockpit plugin. The service calls `scripts/cockpit/retronas_cockpit.py`.
It does not keep a second copy of install, service, or config logic.

Default port: **TCP 8743**. TLS uses a self-signed certificate under
`/etc/retronas/api/`.

## Install on Debian 13

```bash
sudo apt update && sudo apt install -y git curl
# RetroNAS itself should already be installed on the testing branch.
sudo ansible-playbook /opt/retronas/ansible/install_retronas_api.yml
```

Or from the terminal menu: **Install → retronas-api → Install/Configure**.

Cockpit is optional for day-to-day API use. Pairing is easiest from
**Cockpit → RetroNAS → Mobile**. The same actions exist in the retronas-api
menu: create token, list tokens, show pairing QR.

## What the API covers

* Dashboard, catalog, and modules
* Install, reinstall, and remove with Ansible logs streamed over WebSocket
* Services: status, start, stop, restart, enable, disable, journal
* Config get/set with secrets masked
* Tools, updates, and logs

OpenAPI schema: `https://retronas.local:8743/openapi.json`

Unauthenticated health: `GET /health`

Every other `/api/v1/*` route needs `Authorization: Bearer <device-token>`,
except `POST /api/v1/pair`.

## Tokens and pairing

Device tokens are created in Cockpit or with:

```bash
sudo /opt/retronas/scripts/retronas-api.sh token-create
sudo /opt/retronas/scripts/retronas-api.sh tokens
sudo /opt/retronas/scripts/retronas-api.sh token-revoke <id>
```

Plaintext is shown once. Disk storage is a SHA-256 hash in
`/var/lib/retronas-api/tokens.json`.

Pairing:

1. Create a one-time pairing token (Cockpit Mobile page or
   `retronas-api.sh pairing`).
2. The QR / `retronas://pair?...` URI contains host, port, certificate
   fingerprint, and the pairing token.
3. The app pins the certificate fingerprint, posts the pairing token to
   `/api/v1/pair`, and stores the returned device token.

Pairing tokens expire after 10 minutes and work once.

## Discovery and firewall

Avahi advertises `_retronas._tcp` with TXT records `tls=1`, `path=/api/v1`,
and `proto=https`.

firewalld opens `retronas-api` in **retronas-modern** and **retronas-mgmt**
only. The retro zone stays closed. mDNS is also allowed on modern and mgmt
so phones on the LAN can find the service.

## Native apps

The phone apps are specified in [mobile-app-spec.md](mobile-app-spec.md).
This module is the server half of that plan.
