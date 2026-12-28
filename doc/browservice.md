# Browservice vintage browser proxy

Browservice is a server-side rendering proxy for Win9x and other classic
browsers. RetroNAS runs it in Docker Compose, publishes a configurable TCP
port (default **8088**), and opens that port in the RetroNAS firewalld zones.

## Upstream unmaintained notice (September 2026)

Upstream [ttalvitie/browservice](https://github.com/ttalvitie/browservice) was
marked **unmaintained on 2026-09-11**. The original author will not publish
new releases, update the bundled Chromium, or review issues.

RetroNAS provides this module **as-is for vintage LAN browsing**. There is no
RetroNAS guarantee of Chromium security updates. Keep the service on a trusted
LAN, do not port-forward TCP 8088, and do not log into important accounts
through a vintage client.

The original project never published an official Docker image. This module
pulls `ghcr.io/alex-286/browservice` (a maintained fork that kept the
Browservice name, CLI, and MIT license) so Compose can start a container.
Override the image with `retronas_browservice_image` if you pin another tag.

## What it is (and is not)

Browservice runs Chromium on RetroNAS, draws the page, and sends the viewport
to the client as images. The vintage browser only needs to show those images
and send mouse and keyboard events back.

It is **not** an HTTP CONNECT proxy. WebOne and WRP listen on TCP 8080 and
speak the classic proxy protocol. Browservice does not. Point the vintage
browser at:

```
http://<retronas-ip>:8088/
```

Do **not** set the HTTP proxy host to RetroNAS port 8088.

## Install

1. Install Docker Engine and the Compose plugin. This module does not install
   Docker. On Debian: `apt-get install docker.io docker-compose-v2`.
2. RetroNAS menu: *Install* > *browservice* > *Install*.
3. Or run `ansible-playbook ansible/install_browservice.yml`.

The installer writes:

| Path | Purpose |
| --- | --- |
| `/etc/retronas/browservice/compose.yml` | Compose file |
| `/etc/retronas/browservice/proxy.pac` | DIRECT PAC (see below) |
| `/var/lib/retronas/browservice` | Bookmarks and Chromium data |
| `/etc/systemd/system/retronas-browservice.service` | systemd unit |
| `/opt/retronas/bin/retronas-browservice` | Helper CLI |

Helper commands:

```
/opt/retronas/bin/retronas-browservice status
/opt/retronas/bin/retronas-browservice start
/opt/retronas/bin/retronas-browservice stop
/opt/retronas/bin/retronas-browservice logs
/opt/retronas/bin/retronas-browservice client-info
```

## Ports

| Setting | Default | Why |
| --- | --- | --- |
| `retronas_browservice_port` | `8088` | Avoids WebOne / WRP on 8080, MacProxy on 5001 |
| container listen | `8080` | Image default; Compose publishes the host port |

EmulatorJS also defaults to TCP **8088**. If both modules are installed, change
`retronas_browservice_port` or `retronas_emulatorjs_port` and re-run the
installer so Compose and firewalld match.

LanDisc HTTP defaults to 8089. Cockpit uses 9090.

After changing `retronas_browservice_*` in `retronas_vars.yml`, run the
installer again.

## RAM and CPU tips

Chromium is the heavy part. A Raspberry Pi 4 with 4 GB RAM can work for one
or two windows; a small PC or VM is more comfortable.

| Setting | Default | Tip |
| --- | --- | --- |
| `retronas_browservice_shm_size` | `2gb` | Chromium needs a large `/dev/shm`; do not drop below `1gb` |
| `retronas_browservice_mem_limit` | `4g` | Raise to `6g` if downloads or many windows fail |
| `retronas_browservice_window_limit` | `4` | Lower to `1` or `2` on small boards |
| JPEG quality | client control bar | Lower JPEG quality on slow CPUs and 10 Mbit links |

Close unused Browservice windows. Each window is another Chromium renderer.
Audio plays on the RetroNAS host, not on the vintage client, unless you add
extra routing yourself.

The Compose file sets `read_only`, drops Linux capabilities, and stores
downloads in a 1 GB `/tmp` tmpfs. A download larger than that tmpfs fails.

## Vintage browser setup

Use the newest browser the machine can run. Browservice needs late-90s
JavaScript. WRP remains the better choice for Mosaic, IE 3, and Netscape 4.

### Internet Explorer 3

IE 3 cannot run the Browservice client. Use WRP or FrogFind.

### Internet Explorer 4, 5, and 6

1. Open `http://<retronas-ip>:8088/`.
2. Set that URL as the home page.
3. Leave **Use a proxy server** unchecked.
4. After the page loads, type addresses into the Browservice Address field.
5. Direct jump: `http://<retronas-ip>:8088/goto/example.com`.

IE 4 works with limitations (cursor flicker, weaker PNG support). IE 5.5 and
IE 6 on Windows 98 / NT 4 / XP are the usual clients.

If several windows lag, raise
`HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings`
DWORD `MaxConnectionsPerServer` to 10 or more.

### Netscape Navigator 4

Netscape 4 cannot run the Browservice client. Do not set its HTTP proxy to
port 8088. Netscape 7 or 9 on Windows 98 can open the Browservice URL.

### Classilla (Mac OS 9)

Open `http://<retronas-ip>:8088/` in Classilla and leave the HTTP proxy empty
unless you are using WebOne or WRP for other sites. The Docker image used by
this module includes a Classilla compatibility fix.

## PAC integration

A PAC file cannot send traffic to Browservice with `PROXY host:8088`, because
Browservice is not an HTTP proxy.

RetroNAS writes `/etc/retronas/browservice/proxy.pac`. That file returns
`DIRECT` for every URL so LAN shares keep working. Set the vintage browser
home page to the Browservice URL. If you also run WebOne or WRP, those
services remain the right target for a classic `PROXY host:8080` PAC rule.

`retronas-browservice client-info` prints the same notes, including IE 3-6,
Netscape 4, Classilla, and the PAC warning.

## Security notes

- Anyone who can reach TCP 8088 can drive the Chromium session.
- Client traffic is plain HTTP. Vintage browsers cannot use current TLS.
- Pages load from the RetroNAS host, so the session can reach other LAN
  devices (router, NAS, printers).
- Chromium in the container runs with `--no-sandbox`. Keep the Compose
  hardening options. Do not set `privileged: true` or mount the Docker socket.

## Tests

```
scripts/maint/tests/test-browservice.sh
scripts/maint/tests/test-firewalld-multinic.sh
```

The same suites are also available as `tests/test-browservice.sh` and
`tests/test-firewalld-multinic.sh`.
