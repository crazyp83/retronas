# Local Usenet Server (WendzelNNTPd)

RetroNAS can run a private NNTP / Usenet server for vintage newsreaders.
The daemon is [WendzelNNTPd](https://github.com/cdpxe/WendzelNNTPd) with the
SQLite backend. This is a LAN news spool. It is not a public Usenet feed and
RetroNAS does not download articles from the internet.

## Install

*Install* > *retro-usenet* > *Install*

or:

```
ansible-playbook ansible/install_retro_usenet.yml
```

The installer:

1. Installs the Debian package `wendzelnntpd` when apt can see it.
2. Otherwise builds WendzelNNTPd 2.1.3 from a pinned, checksum-verified
   source tarball with MySQL disabled and SQLite enabled.
3. Writes `/etc/retronas/wendzelnntpd/wendzelnntpd.conf` so the server
   listens on `0.0.0.0` TCP `119` by default.
4. Creates starter groups: `retro.general`, `retro.pc`, `retro.mac`,
   `retro.consoles`, `retro.binaries`.
5. Optionally posts a welcome article to `retro.general`.
6. Opens firewalld service `retronas-retro-usenet` on the retro and modern
   zones (including multi-NIC / VLAN layouts).
7. Starts `retronas-retro-usenet.service`.

Default port is **119**. If something else already owns 119, set
`retronas_retro_usenet_port: 1119` in `retronas_vars.yml` and run the
installer again.

## Helper

```
/opt/retronas/bin/retro-usenet status
/opt/retronas/bin/retro-usenet list-groups
/opt/retronas/bin/retro-usenet add-group retro.amiga y
/opt/retronas/bin/retro-usenet post retro.general "Hello" "First post"
/opt/retronas/bin/retro-usenet client-info
```

## Vintage newsreader tips

Use the RetroNAS LAN address, port 119 (or the port you configured),
**no SSL**, and **no login** unless you enabled AUTHINFO yourself.

### Outlook Express (Windows 98 / ME / XP)

1. Tools > Accounts > News > Add.
2. Display name and email can be anything on a private LAN
   (`retro@retronas.local` is fine).
3. News server: RetroNAS IP. Uncheck "My news server requires me to log on".
4. Finish, then subscribe to `retro.general`.
5. If OE insists on port 119 and you moved the server to 1119, set the
   advanced port on the account Properties > Advanced tab.

Outlook Express uses plain NNTP. Leave STARTTLS / SSL off.

### Netscape Collabra / Netscape Communicator 4

1. Edit > Preferences > Mail & Newsgroups > Newsgroup Servers.
2. Add the RetroNAS IP, port 119.
3. Set Secure to Never. Collabra 4 does not speak modern TLS.
4. File > Subscribe to Newsgroups, then pick `retro.pc` or `retro.mac`.

### NewsWatcher (Classic Mac OS)

1. MacTCP or Open Transport TCP/IP must already reach RetroNAS.
2. NewsWatcher Preferences: news server = RetroNAS IP.
3. Port 119. Authentication off.
4. Subscribe to `retro.mac`. NewsWatcher 2.x expects a traditional LIST
   response, which WendzelNNTPd provides.

### slrn and tin (DOS / Linux / Unix)

```
export NNTPSERVER=<retronas-ip>
slrn -h <retronas-ip> -p 119
tin -r -g <retronas-ip>
```

For tin, `-r` is read news from NNTP. DOS slrn builds often ignore a custom
port and assume 119, so keep the default port for those clients.

### Other clients

Any NNTP reader that can set a hostname and port works: Gravity, Xnews,
Forte Agent, Gnus, Thunderbird (plain NNTP, connection security None).

## Settings

In `ansible/retronas_vars.yml`:

```
retronas_retro_usenet_port: 119
retronas_retro_usenet_bind: "0.0.0.0"
retronas_retro_usenet_welcome: true
retronas_retro_usenet_auth: false
retronas_retro_usenet_groups:
  - retro.general
  - retro.pc
  - retro.mac
  - retro.consoles
  - retro.binaries
```

Leave authentication off for vintage readers. If you enable it, create users
with `wendzelnntpadm adduser` and do not commit passwords.

NNTP on a LAN is unencrypted. Keep this service on a private retro network.

## Files

| Path | Purpose |
| --- | --- |
| `/opt/retronas/bin/wendzelnntpd/sbin/wendzelnntpd` | WendzelNNTPd daemon |
| `/opt/retronas/bin/wendzelnntpd/sbin/wendzelnntpadm` | newsgroup admin tool |
| `/etc/retronas/wendzelnntpd/wendzelnntpd.conf` | daemon config |
| `/var/spool/news/wendzelnntpd` | SQLite database and article bodies |
| `/etc/systemd/system/retronas-retro-usenet.service` | systemd unit |
| `/opt/retronas/bin/retro-usenet` | helper CLI |

Tests: `scripts/maint/tests/test-retro-usenet.sh`.
