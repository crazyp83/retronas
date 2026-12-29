# RetroNAS native mobile apps

This is the plan for native iOS and Android apps that control and configure
RetroNAS. The first deliverable is the server API in the `retronas-api`
module. The apps themselves are a later phase.

## Why native SwiftUI and Jetpack Compose

Use **SwiftUI** on iOS and **Kotlin / Jetpack Compose** on Android.

* Pairing depends on the camera, local network permission, and certificate
  pinning. Native APIs handle those better than a WebView wrapper around
  Cockpit.
* Live Ansible logs need a long-lived WebSocket and a screen that stays
  usable while a playbook runs. Native navigation and background handling
  fit that.
* Push alerts go through ntfy. Both platforms already have solid clients
  and notification permission flows.
* Cockpit remains the browser admin UI. The phone apps are a companion, not
  a second web frontend.

A shared Kotlin Multiplatform UI is a reasonable later experiment. It is not
the first cut: certificate pinning, Bonjour/`NsdManager`, and camera QR
scanning still need platform code, and two native apps keep the first
release smaller.

Do not ship a Cordova/Ionic wrap of Cockpit. Cockpit expects a Linux login
and `sudo`, which is the wrong auth model for a phone.

## Server contract

Base URL after pairing: `https://<host>:8743`

| Area | Method | Path |
| --- | --- | --- |
| Health | GET | `/health` |
| OpenAPI | GET | `/openapi.json` |
| Pair | POST | `/api/v1/pair` |
| Dashboard | GET | `/api/v1/dashboard` |
| Catalog | GET | `/api/v1/catalog` |
| Modules | GET | `/api/v1/modules` |
| Module menu | GET | `/api/v1/modules/{id}/menu` |
| Install / reinstall / remove | POST | `/api/v1/modules/{id}/install` (same for reinstall, remove) |
| Job snapshot | GET | `/api/v1/jobs/{job_id}` |
| Job log stream | WS | `/api/v1/jobs/{job_id}/stream` |
| Services | GET | `/api/v1/services` |
| Service action | POST | `/api/v1/services/{unit}/{action}` |
| Journal | GET | `/api/v1/services/{unit}/journal` |
| Config | GET/PUT | `/api/v1/config` |
| AI lookup env | GET/PUT | `/api/v1/config/ai` |
| Tools | GET | `/api/v1/tools` |
| Run tool | POST | `/api/v1/tools/run` |
| Updates | GET | `/api/v1/updates` |
| Apply update | POST | `/api/v1/updates/apply` |
| Logs | GET | `/api/v1/logs` |
| Menu | GET | `/api/v1/menus/{menu}` |
| Tokens | GET/POST/DELETE | `/api/v1/tokens` |

Auth: `Authorization: Bearer <device-token>`. WebSocket may also pass
`?token=`.

Install, reinstall, remove, tool runs, and updates return
`{ "job_id", "stream" }`. The app opens the WebSocket and appends lines
until `{"event":"done"}`.

Secrets in config and AI env reads are `********`. The app must not PUT
that placeholder back.

## Screens mapped to the API

1. **Welcome / servers** — discovered `_retronas._tcp` hosts plus manually
   added hosts. Empty state explains installing `retronas-api`.
2. **Pair** — camera QR scan, or paste `retronas://pair?...`. Shows host,
   port, and fingerprint for confirmation.
3. **Dashboard** — `GET /dashboard`: branch, commit, disk, update flag,
   service summary, installed module count.
4. **Modules** — `GET /modules` with search and category. Detail uses
   `GET /modules/{id}/menu`. Install / reinstall / remove start a job and
   open the log screen.
5. **Job log** — WebSocket stream, copy, share. Survives rotation by
   reloading `GET /jobs/{id}` then reattaching.
6. **Services** — list, start, stop, restart, enable, disable, journal.
7. **Configuration** — `retronas_*` keys. Secret fields stay masked until
   the user types a replacement.
8. **Tools** — catalog tools with the same field metadata Cockpit uses.
9. **Updates** — check, changelog, apply with streamed output.
10. **Logs** — Ansible and RetroNAS logs.
11. **Devices** — list and revoke tokens for this server. Creating a token
    on the phone is optional; pairing is the normal path.
12. **Settings** — ntfy topic, biometric lock, forget server.

## Pairing flow

1. Admin opens Cockpit **RetroNAS → Mobile** or runs
   `retronas-api.sh pairing`.
2. Server creates a one-time pairing token (10 minute TTL) and a QR that
   encodes:
   * host
   * port
   * SHA-256 certificate fingerprint
   * pairing token
   * `retronas://pair?v=1&host=...&port=...&fp=SHA256:...&pair=...&tls=1`
3. App scans the QR, opens TLS, and **pins** the fingerprint. A mismatch
   stops the flow.
4. App `POST /api/v1/pair` with `{ "pair_token", "name" }`.
5. Server consumes the pairing token and returns a device token.
6. App stores the device token in the iOS Keychain or Android Keystore,
   plus host, port, and fingerprint.
7. Later launches use the stored token. Revoking the token in Cockpit
   forces the phone to pair again.

Manual pairing: user types host and port, the app fetches the certificate,
shows the fingerprint, and asks the user to compare it with Cockpit before
accepting a pairing token typed by hand.

mDNS: iOS Bonjour `_retronas._tcp`, Android `NsdManager` with the same
type. Discovery is a convenience. Pairing still pins the certificate.

## Push alerts via ntfy

RetroNAS already sits on a LAN. ntfy is a better first push path than
building APNs/FCM infrastructure.

* User picks an ntfy server (default `https://ntfy.sh`) and a private topic.
* A later API or systemd timer can publish to that topic. Until then the
  app can poll `/dashboard` and `/updates` while open, and the spec still
  reserves the ntfy settings screen.
* Suggested events: playbook finished or failed, update available, disk
  above 90%, `retronas-api` certificate rotated, service entered failed
  state.
* Payloads contain no tokens, passwords, or ROM paths beyond a module id.
* The phone app never puts the RetroNAS device token in an ntfy message.

Self-hosted ntfy on the RetroNAS box is optional and out of scope for the
API module.

## Offline behaviour

* Cache the last dashboard, module list, service list, and config snapshot
  per server.
* Show cached data with a "last updated" timestamp when the API is
  unreachable.
* Queue nothing that mutates the NAS. Install, config writes, and service
  actions require a live connection.
* Job logs already received stay on the phone after disconnect. Reconnect
  reloads the job snapshot.
* If the certificate fingerprint changes, refuse the connection and ask
  the user to pair again.
* Token revoke or HTTP 401 clears the stored token and returns to Pair.

## Security notes for the apps

* TLS only. No HTTP fallback.
* Pin the paired fingerprint. Do not trust the system store for the
  self-signed RetroNAS cert.
* Store tokens in Keychain / Keystore, not in plain preferences.
* Optional biometric unlock before showing tokens or writing config.
* Clipboard copies of device tokens expire or require a confirm.
* The retro Wi-Fi network cannot reach TCP 8743. The apps should say so
  when a user is on that SSID.

## Phased plan

**Phase 0 — server (this change)**  
`retronas-api` module, Cockpit Mobile page, hashed tokens, QR pairing,
mDNS, firewalld modern/mgmt, OpenAPI, offline tests.

**Phase 1 — read-only apps**  
Pair, dashboard, modules, services, logs. Cache last snapshot. No writes.

**Phase 2 — control**  
Service actions, config set with masked secrets, module install with live
logs, updates.

**Phase 3 — tools and polish**  
Menu tools, device revoke, ntfy alerts, widgets for disk and failed units.

**Phase 4 — optional**  
Shared business logic, Apple Watch / Wear status, multiple RetroNAS hosts
in one list.

Each phase ships iOS and Android together against the same OpenAPI schema.
