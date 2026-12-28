# AOL P3OL Revival Server

The *Install* menu entry *aol-p3ol* runs a self-hosted America Online P3
revival server on RetroNAS. Classic AOL 2.x–4.x clients on Windows 3.1,
Windows 95/98, and Classic Mac OS connect over TCP/IP. The default listen
port is **TCP 5190**.

This module is an independent LAN service. It is not affiliated with AOL,
Yahoo, Project P3OL, or ReAOL. RetroNAS does not include or download AOL
client software. Use clients you already own.

P3OL / ReAOL is the community name for reverse-engineered AOL 3.0 servers.
The RetroNAS module ships a native Python P3 listener. You can also run
that listener under Docker Compose, or point Compose at a P3OL / ReAOL /
Dialtone image you supply.

## What the installer does

`ansible/install_aol_p3ol.yml`:

* installs the Python P3 server at `/opt/retronas/bin/aol_p3ol/aol-p3ol-server.py`
* installs the helper `/opt/retronas/bin/retronas-aol`
* writes `/etc/retronas/aol-p3ol/` (config, Compose file, Dockerfile)
* stores local accounts in `/var/lib/retronas-aol/accounts.json`
* enables `retronas-aol-p3ol.service`
* opens firewalld service `retronas-aol-p3ol` on the retro and modern zones

Default runtime is **native** Python. Docker is optional.

## Settings

In `ansible/retronas_vars.yml`:

```
#retronas_aol_p3ol_runtime: "native"     # native or docker
#retronas_aol_p3ol_host: "0.0.0.0"
#retronas_aol_p3ol_port: 5190
#retronas_aol_p3ol_guest: true
#retronas_aol_p3ol_data_dir: "/var/lib/retronas-aol"
#retronas_aol_p3ol_conf_dir: "/etc/retronas/aol-p3ol"
#retronas_aol_p3ol_image: ""             # optional P3OL / ReAOL / Dialtone image
#retronas_aol_p3ol_network_mode: "bridge"
```

After changing these values, run the installer again.

### Docker runtime

Set `retronas_aol_p3ol_runtime: "docker"`. Docker Engine and
`docker compose` must already be installed. The playbook does not install
Docker. If they are missing, a real install stops with guidance;
`--check` stays usable.

Leave `retronas_aol_p3ol_image` empty to build the bundled Python server.
Set it to a local P3OL, ReAOL, or other open P3 image if you already have
one. RetroNAS does not download closed-source P3OL / ReAOL builds.

### Port 5190

Classic AOL TCP/IP clients expect port 5190. Open OSCAR Server and Retro
Aim Server on RetroNAS also use 5190. Run only one of those listeners on
that port, or set `retronas_aol_p3ol_port` and point the client CCL at the
new port.

## Helper

```
/opt/retronas/bin/retronas-aol status
/opt/retronas/bin/retronas-aol start
/opt/retronas/bin/retronas-aol stop
/opt/retronas/bin/retronas-aol logs
/opt/retronas/bin/retronas-aol client-info
```

`client-info` prints the TCP/IP settings for AOL 3.0 and 4.0.

Guest sign-on is enabled by default (`Guest`). The first LAN sign-on with
a new screen name creates a local account. No passwords are stored in the
RetroNAS repository.

## Windows 3.1 / 95 / 98: AOL 3.0 and 4.0 TCP/IP

1. Install TCP/IP on the PC and confirm it can reach the RetroNAS address.
2. Install your own AOL 3.0 (16-bit for Windows 3.1, 32-bit for Windows
   95/98) or AOL 4.0 client.
3. Create a Location whose connect method is **TCP/IP**, not a modem.
4. Edit the TCP CCL file. Typical paths:
   * `C:\AOL30\CCL\TCP.CCL`
   * `C:\AOL\CCL\TCP.CCL`
   * `C:\AOL40\CCL\TCP.CCL`
5. Change the `NetConnect` line from:

   ```
   NetConnect 1 5190 10 americaonline.aol.com
   ```

   to the RetroNAS address and port, for example:

   ```
   NetConnect 1 5190 10 10.99.1.1
   ```

6. Optional Win9x hosts file (`C:\WINDOWS\HOSTS`):

   ```
   10.99.1.1 AmericaOnline.aol.com
   10.99.1.1 americaonline.aol.com
   ```

7. Sign on with `Guest`, or any new local screen name.

AOL 3.0 for Windows 95/98 can install an "AOL Adapter". For a LAN TCP/IP
Location you do not need that adapter to dial the original service. Keep
the PC on the RetroNAS LAN.

Windows 3.1 needs a Winsock stack (for example Trumpet Winsock or a
vendor TCP/IP stack) before the 16-bit AOL 3.0 client can use TCP/IP.

## Classic Mac OS: AOL 3.0 / 3.0.1 TCP/IP

1. Install MacTCP on System 7.5, or Open Transport TCP/IP on 7.5.3 and
   later. Mac OS 8 and 9 use the TCP/IP control panel.
2. Give the Mac an IP address on the same LAN as RetroNAS (manual,
   BOOTP, DHCP, or MacIP).
3. Install your own AOL 3.0 for Macintosh.
4. If the installer asks whether AOL is the exclusive provider, choose
   **ISP/LAN** so AOL does not replace your TCP/IP settings.
5. On the Sign On & Setup screen choose **SETUP**, set **CONNECT METHOD**
   to **TCP**, click **SAVE**, then **SIGN ON**. Leave the phone numbers
   blank. The location is often named `TCP (for LAN or ISP)`.
6. Point the Mac client at RetroNAS. The Macintosh CCL is often named
   `TCPack` in the AOL Online Files folder. Set the host to the RetroNAS
   IP and keep port 5190. If the client only accepts a host name, add a
   local DNS or hosts entry for `AmericaOnline.aol.com`.

AOL 2.6 and later for Macintosh can sign on over TCP/IP. AOL 4.0 for Mac
uses the same TCP Location idea; later AOL 5.x clients moved toward OSCAR
and are outside this module.

## Protocol notes

P3 frames start with `0x5A` and end with `0x0D`. The header carries a
CRC-16/ARC, length, transmit sequence, receive sequence, and packet type.
INIT, ACK, DATA, NAK, and HEARTBEAT are handled. Sequence numbers wrap
from `0x7F` to `0x10`.

The bundled server accepts INIT, completes a local sign-on, and provides
a Lobby chat room plus instant messages. Original 1990s FDO form
libraries are not included. For a full community P3OL experience, run a
compatible image you supply through the Docker runtime.

## Tests

`scripts/maint/tests/test-aol-p3ol.sh`
