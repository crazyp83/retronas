# Dial-in PPP (pi-isp / DreamPi-style)

RetroNAS can act as a small dial-up ISP. A retro console or computer with a
modem dials in over a USB analog/voice modem or a null-modem serial cable and
receives PPP IPv4, DNS, and NAT onto the LAN.

This module is independent of the existing **dreampi** installer. DreamPi still
targets Dreamcast online play with Kazade's stack. Dial-in PPP is a general
PPP server for Dreamcast, Sega Saturn, PlayStation 2, MS-DOS / Windows 9x, and
Classic Mac clients.

## Hardware

* USB analog/voice modem (Conexant, USRobotics, and similar), usually
  `/dev/ttyACM0` or `/dev/ttyUSB0`
* DreamPi-style **line voltage inducer** when the client is a Dreamcast (the
  Dreamcast modem expects telephone line voltage)
* Or a null-modem serial cable for PCs and Macs that can speak PPP without a
  modem (`MODE=null-modem`)

Do not share the serial port with tcpser, the serial mouse emulator, Munt
serial MIDI, or printing capture.

## Install

*Install* menu index **124** (`dialin-ppp`). The playbook installs `ppp`,
`python3-serial`, `iptables` / `nftables`, and `dnsmasq`, then writes:

| Path | Role |
| --- | --- |
| `/etc/retronas/dialin-isp.conf` | Mode, device, baud, PPP pool, DNS (kept on reinstall) |
| `/etc/ppp/options.retronas-isp` | pppd options for classic clients |
| `/etc/ppp/pap-secrets` | PAP entries merged; existing users stay |
| `/opt/retronas/bin/retronas-dialin-isp.py` | Answer daemon |
| `/opt/retronas/bin/retronas-isp` | Helper CLI |
| `retronas-dialin-isp.service` | systemd unit |

If the USB modem is unplugged, the installer warns and still enables the
service. The daemon logs that the device is missing and **waits**. It does not
crash-loop.

## Defaults

* Mode: `modem`
* Device: `/dev/ttyACM0`
* Baud: `57600` (try `115200` for many USB modems and Dreamcast)
* Local / remote: `192.168.152.1` / `192.168.152.2`
* DNS: `retronas_net_upstream_dns1` (usually `8.8.8.8`)
* Optional Dreamcast DNS override: `retronas_dialin_dreamcast_dns`
* NAT: IPv4 forward + MASQUERADE, tagged `retronas-dialin-isp` so MacIP and
  other rules stay in place

The PPP subnet must not overlap the LAN, the retro NIC, or MacIP
(`192.168.151.0/24`).

Change values in `ansible/retronas_vars.yml` (`retronas_dialin_*`) or in
`/etc/retronas/dialin-isp.conf`, then re-run Install or restart the service.

## Helper CLI

```
/opt/retronas/bin/retronas-isp status
/opt/retronas/bin/retronas-isp list-modems
/opt/retronas/bin/retronas-isp configure
/opt/retronas/bin/retronas-isp test-loopback
/opt/retronas/bin/retronas-isp lookup "Dreamcast Conexant"
/opt/retronas/bin/retronas-isp start
/opt/retronas/bin/retronas-isp stop
/opt/retronas/bin/retronas-isp logs
```

`apply-net` / `teardown-net` are used by systemd ExecStartPre / ExecStopPost.

## Modem answer flow

1. Open the serial device and send the AT init string (`ATZ;ATE0` by default).
2. Wait for `RING`, or for off-hook / line-voltage change (RI, DCD, DSR) used
   with a DreamPi-style inducer.
3. Send `ATA` and wait for `CONNECT`.
4. Close the port and start `pppd` on the same device.
5. After hangup, return to waiting.

Null-modem mode skips AT commands and starts PPP when the serial peer is
present.

## Client notes

* **Dreamcast**: line voltage inducer + USB modem. Dial any number. PAP user
  and password are often blank, or `dream` / `dreamcast`. Browse box or
  homebrew PPP settings: obtain IP and DNS automatically.
* **Saturn**: NetLink / modem; 57600 is a safe start.
* **PS2**: PPP with DNS from the server.
* **MS-DOS / Win9x**: Trumpet Winsock or Dial-Up Networking. Null-modem works
  for a direct serial cable.
* **Classic Mac**: MacPPP, FreePPP, or Open Transport PPP.

PAP is optional (`noauth`). The installer adds a marked block to
`/etc/ppp/pap-secrets` and leaves other accounts untouched.

## Optional AI lookup

If `/etc/retronas/ai-lookup.env` exists and contains
`RETRONAS_AI_LOOKUP_ENABLED=1`, `retronas-isp lookup "<modem-or-console>"`
queries `RETRONAS_SEARXNG_URL` and/or `RETRONAS_LLM_URL` (OpenAI-compatible
`/chat/completions`, optional `RETRONAS_LLM_API_KEY` and `RETRONAS_LLM_MODEL`)
for AT init strings, baud rates, and DNS notes.

When the file is missing or lookup is disabled, the command prints a clear
message and falls back to built-in hints. `configure --suggest <query>` uses
the same lookup.

Example env file:

```
RETRONAS_AI_LOOKUP_ENABLED=1
RETRONAS_SEARXNG_URL=http://127.0.0.1:8080
RETRONAS_LLM_URL=http://127.0.0.1:11434/v1
RETRONAS_LLM_MODEL=llama3
RETRONAS_LLM_API_KEY=
```

## Tests

`scripts/test-dialin-ppp.sh` runs PTY modem RING/ATA/CONNECT and null-modem
state-machine checks, AI lookup disabled/enabled mocks, config rendering,
shellcheck, Python syntax/unit tests, and `ansible-playbook --syntax-check`.
No USB modem is required.
