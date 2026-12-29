# FidoNet / fsxNet node (binkd + Husky hpt)

RetroNAS can run a FidoNet Technology Network (FTN) node or point:
**binkd** as the BinkP mailer and **Husky hpt** as the tosser. Echomail
and netmail land in JAM areas on a share that GoldED+ and other classic
readers can open from DOS, Amiga, and Mac machines.

This module does not apply for a node number on your behalf. Use the
onboarding notes below, then run the setup wizard.

## Why these programs

| Role | Choice | Why |
| --- | --- | --- |
| Mailer | **binkd** (Debian 13 package `binkd` 1.1a-115) | Current BinkP mailer, packaged for trixie on amd64/arm64 and other RetroNAS arches. |
| Tosser | **Husky hpt** 1.9-20261127, built from pinned source | Best-maintained Linux FTN tosser: GitHub releases in April and November 2026, JAM/Squish/MSG, Areafix. Debian 13 does **not** ship hpt. The old Husky `.deb` files on SourceForge are woody/sarge i386 packages. |
| Classic modem | **ifcico** (Debian `ifcico`, optional) | Packaged FTS/EMSI mailer for a dedicated serial port or modem. |

CrashMail, FastEcho, and FMail are DOS/Windows tossers. SBBSecho belongs
to Synchronet. ifmail is a gateway, not a full tosser.

## Install

*Install* > *fidonet* > *Install*

or:

```
ansible-playbook ansible/install_fidonet.yml
```

The installer:

1. Installs the Debian `binkd` package and build tools.
2. Builds Husky hpt from `husky-all-1.9-source-20261127.zip` (SHA-256 pinned).
3. Creates `{{ retronas_path }}/fidonet` with inbound, outbound, JAM areas, and a GoldED+ snippet.
4. Writes `/etc/retronas/fidonet/` configs. The session password file is mode **0600**.
5. Opens firewalld service `retronas-fidonet` (TCP **24554**) on the **modern** zone.
6. Leaves the **retro** zone closed unless `retronas_fidonet_retro_zone` or dial-up is enabled.
7. Starts `retronas-binkd.service` and `retronas-fidonet-poll.timer`.
8. Disables the distro `binkd.service` so the two units do not fight over the port.

A VM with no serial adapter still installs. BinkP over IP stays up.

## Setup wizard (non-interactive)

```
# password file must already exist; it is never committed
umask 077
printf '%s\n' 'your-session-password' > /root/ftn.pass
chmod 0600 /root/ftn.pass

/opt/retronas/bin/retronas-fidonet setup \
  --address 21:1/123 \
  --uplink 21:1/100 \
  --uplink-host net1.fsxnet.nz \
  --uplink-port 24554 \
  --domain fsxnet \
  --sysop "Your Name" \
  --password-file /root/ftn.pass
```

Point address example: `--address 21:1/100.4`.

The wizard writes:

| Path | Mode | Contents |
| --- | --- | --- |
| `/etc/retronas/fidonet/session.password` | 0600 | Session password only |
| `/etc/retronas/fidonet/binkd.cfg` | 0600 | binkd config (includes the password) |
| `/etc/retronas/fidonet/config` | 0600 | hpt / fidoconfig |
| `/etc/retronas/fidonet/fidonet.conf` | 0644 | Non-secret node settings |

Do not put the password in `retronas_vars.yml`.

Other helper commands: `status`, `render`, `poll`, `toss`, `bbs-link`,
`list-serial`, `client-info`, `onboard`, `check-config`.

## Share layout for classic readers

Default share: `/data/retronas/fidonet` (Samba / AFP / FTP as usual).

```
fidonet/
  netmail/          JAM netmail
  echomail/         JAM areas (RETRONAS, LOCAL, ...)
  golded/golded.cfg GoldED+ snippet
  inbound/ outbound/
  bbs-drop/         optional FTN-to-BBS export
```

* **DOS:** GoldED+, GoldED/2, or TimEd. Map the share and open `golded/golded.cfg`.
* **Amiga:** GoldED or Spot. JAM areas sit in `netmail/` and `echomail/`.
* **Classic Mac:** Copernicus, Alice, or GoldED Mac over AFP/SMB.

## Dial-up and serial

Two vintage paths are supported.

1. **BinkP after PPP.** Install *dialin-ppp*. The vintage machine dials in,
   gets `192.168.152.2`, then runs a BinkP mailer to `192.168.152.1:24554`.
   Set `retronas_fidonet_dialup_enable: true` so the retro zone also opens 24554.
2. **Classic modem / null-modem FTN.** Set `retronas_fidonet_modem_enable: true`
   and a dedicated `retronas_fidonet_serial_device`. The playbook installs
   `ifcico`. A missing port is logged and the installer continues.

Do not share that serial port with dialin-ppp, tcpser, serial mouse, or
RetroBridgeBBS.

## Firewalld

* Modern zone: TCP 24554 is opened. Uplinks on the LAN or Internet reach binkd here.
* Retro zone: optional. Enable with `retronas_fidonet_retro_zone: true` or dial-up.
* Multi-NIC layouts re-apply the modern rule from `install_firewalld-zones.yml`.
  The retro rule is re-applied only when `/etc/retronas/fidonet/retro-zone.enabled` exists.

## Optional FTN-to-BBS link

```
/opt/retronas/bin/retronas-fidonet bbs-link --enable mysticbbs
/opt/retronas/bin/retronas-fidonet bbs-link --enable retrobridgebbs
/opt/retronas/bin/retronas-fidonet bbs-link --enable generic
```

The helper exports JAM paths and writes notes. It does not rewrite an
existing Mystic or RetroBridgeBBS config. Mystic can import the JAM areas.
RetroBridgeBBS is a Classic Mac file downloader; use the drop folder only
when you want file pickup. Telnet remains the plain BBS login path.

## Polling

`retronas-fidonet-poll.timer` runs every 30 minutes by default
(`retronas_fidonet_poll_minutes`). Each run tosses, scans, packs, links,
then `binkd -p -P uplink@domain`.

## fsxNet onboarding

Sources:

* https://fsxnet.nz/
* https://fsxnet.nz/fsxnet/join
* https://github.com/fsxnet/infopack

1. Download the fsxNet infopack.
2. Fill in the application (`FSXNET.TXT` / join form). Use `NA` where a field does not apply.
3. Email the form to the coordinator named on the join page (historically `avon@bbs.nz`).
4. After you receive `21:net/node`, run the setup wizard with `--domain fsxnet`.
5. Typical hubs: net 1 `21:1/100` at `net1.fsxnet.nz:24554`; other nets publish their own host and port.

As of late 2026 the fsxNet coordinator has been catching up on applications.
The fsxNet home page has suggested `clrghouz.bbs.dege.au` when a node number is needed quickly.

## FidoNet onboarding

Sources:

* https://www.fidonet.org/joinfido.html
* https://www.fidonet.org/policy4.txt
* http://shibboleths.org/fidonet-latest.txt

1. Read Policy 4. A node is expected to run an FTS-0001 / BinkP mailer during Zone Mail Hour.
2. Get a current nodelist and find your net or region.
3. Start as a **point** of an existing node if you can. Otherwise use a temporary address such as `net/9999` as Policy 4 describes.
4. Send the node request as **netmail** to node 0 of that net or region. Include name, system name, location, mailer, and hours.
5. After the address appears in the nodelist, run the setup wizard with `--domain fidonet`.

Zone coordinators change. Confirm the current ZC and NC in the nodelist
rather than relying on a copied name.

## Defaults (`retronas_vars.yml`)

```
retronas_fidonet_path: "/data/retronas/fidonet"
retronas_fidonet_address: "2:2/0.0"
retronas_fidonet_domain: "fidonet"
retronas_fidonet_port: 24554
retronas_fidonet_poll_minutes: 30
retronas_fidonet_retro_zone: false
retronas_fidonet_dialup_enable: false
retronas_fidonet_modem_enable: false
```

`2:2/0.0` is a local placeholder until the wizard sets your real address.

## Tests

```
tests/test-fidonet.sh
```

The suite renders configs, checks playbook syntax, runs the CLI wizard
against a temporary tree, and confirms the password file is mode 0600.
No uplink, modem, or root is required.
