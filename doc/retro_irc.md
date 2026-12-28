# Local Retro IRC Server (ngIRCd)

The *Install* menu entry *retro-irc* runs a LAN IRC server with
[ngIRCd](https://ngircd.barton.de/). Retro computers on the same network can
chat with mIRC, Ircle, BitchX, irssi, AmIRC, and other RFC 1459 / RFC 2812
clients.

This is a **local** server. It does not link to public IRC networks.

## Install

From the RetroNAS menu: *Install* > *retro-irc* > *Install/Configure*.

Or from a shell on the RetroNAS machine:

```
ansible-playbook /opt/retronas/ansible/install_retro_irc.yml
```

The installer uses the Debian/Ubuntu `ngircd` package, including Debian 13
(trixie). It writes `/etc/ngircd/ngircd.conf`, enables `ngircd.service`, and
opens the firewall on the retro and modern zones.

## Defaults

| Setting | Default |
| --- | --- |
| Plain IRC | TCP **6667** |
| TLS IRC | off; TCP **6697** when enabled |
| Server name | `irc.retronas.local` |
| Network | `RetroNAS` |
| Channels | `#lobby`, `#retro` |
| DNS / Ident / PAM | off |
| Nickname length | 9 |
| Listen | IPv4 `0.0.0.0` |
| Server password | none |

DNS, Ident, and PAM lookups are disabled so a Windows 3.x, Mac OS 8, DOS, or
Amiga client does not sit waiting for a reverse lookup or identd reply.

Optional settings in `ansible/retronas_vars.yml` (re-run the installer after
changing them):

```
#retronas_retro_irc_port: 6667
#retronas_retro_irc_tls: false
#retronas_retro_irc_tls_port: 6697
#retronas_retro_irc_password: ""
#retronas_retro_irc_server_name: "irc.retronas.local"
#retronas_retro_irc_network: "RetroNAS"
```

Leave `retronas_retro_irc_password` empty unless you want every client to send
`PASS` before registering. Do not commit a real password.

TLS uses the RetroNAS self-signed certificate
(`/etc/ssl/private/retronas.crt`). Most retro clients should stay on plain
port 6667.

## Helper

```
/opt/retronas/bin/retro-irc status
/opt/retronas/bin/retro-irc channels
/opt/retronas/bin/retro-irc motd
/opt/retronas/bin/retro-irc test
/opt/retronas/bin/retro-irc client-info
```

The RetroNAS menu runs the same commands through `scripts/retro-irc.sh`.

## Client setup

Use the RetroNAS LAN IP (for example `10.99.1.1` or the address shown by
`retro-irc status`). Nickname: 9 characters or fewer. Identd: off.

### Windows 3.x / 9x mIRC

1. Install a TCP/IP stack (Trumpet Winsock on Windows 3.x, built-in Winsock on
   Windows 95/98/ME).
2. Start mIRC. If the Connect dialog appears, enter:
   - Description: `RetroNAS`
   - IRC Server: the RetroNAS IP
   - Port: `6667`
3. Pick a nickname of 9 characters or fewer.
4. Connect, then `/join #lobby` or `/join #retro`.
5. Turn Identd off: *File > Options > Connect > Identd* (mIRC 5.x/6.x) or the
   equivalent Ident checkbox. The server does not query Ident, but a local
   identd is unnecessary.
6. Command line form: `/server 10.99.1.1 6667`

mIRC 5.91 and 6.03 on Windows 98 are a good match. Windows 3.x needs a 16-bit
mIRC build and Winsock.

TLS on port 6697 needs a later mIRC plus SSL libraries. Prefer plain 6667 on
Win9x.

### Classic Mac OS Ircle

1. MacTCP, Open Transport, or MacIP must already reach the RetroNAS IP.
2. Open Ircle. *File > New Connection* (Ircle 3) or the Connections window.
3. Server: RetroNAS IP. Port: `6667`.
4. Nickname: 9 characters or fewer. Real name can be anything.
5. Connect, then `/join #lobby`.
6. If Ircle offers Ident, disable it.

Ircle 3.0 / 3.1 on System 7.5 through Mac OS 9 uses plain IRC. TLS is not
required.

### DOS and Linux (BitchX / irssi)

Linux:

```
irssi -c 10.99.1.1 -p 6667
BitchX 10.99.1.1 6667
```

Then `/join #retro`.

DOS: use a DOS IRC client that speaks plain TCP, with a packet driver and
mTCP or a similar stack. Point the client at the RetroNAS IP, port `6667`,
and skip Ident. After connect: `/join #lobby`.

### Amiga AmIRC

1. AmiTCP, Miami, or Roadshow must be online.
2. AmIRC *Settings > Server*: RetroNAS IP, port `6667`.
3. Nickname 9 characters or fewer. Disable Ident lookups.
4. Connect and `/join #lobby` or `/join #retro`.

AmIRC 2.x / 3.x on AmigaOS 3 is enough for plain IRC.

## Firewall

When RetroNAS firewalld zones are enabled, the installer opens TCP 6667 on
`retronas-retro` and `retronas-modern`. TCP 6697 is opened only when TLS is
enabled. Multi-NIC / VLAN layouts use the same service name
`retronas-retro-irc`.

## Tests

```
scripts/maint/tests/test-retro-irc.sh
scripts/maint/tests/test-firewalld-multinic.sh
```
