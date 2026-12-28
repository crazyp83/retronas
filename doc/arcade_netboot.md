# Arcade NetBoot Servers (Sega NAOMI / Chihiro / Triforce)

The *Install* menu entry *arcade-netboot* (index `130`) turns RetroNAS into a
WiPi Netbooter / PiForce-style NetDIMM sender. A phone or browser opens a
plain-HTML launcher, picks a decrypted `.bin` or `.dat` image, and RetroNAS
pushes it to the cabinet over the public triforcetools protocol.

RetroNAS does **not** include arcade ROM images, BIOS files, or security
PICs. Copy files from media you own.

This module sits beside the existing *netn00t* installer. netn00t is a
separate Naomi/Triforce netboot server. Arcade NetBoot is the
triforcetools / PiForce / WiPi workflow: TCP **10703** to the NetDIMM, plus
a launcher on TCP **8124**.

## Hardware

You need:

- A NAOMI, NAOMI 2, Atomiswave (Darksoft conversion), Chihiro, or Triforce
- A NetDIMM with firmware **3.03** or newer (Type-3 Chihiro and Triforce
  boards already include the Ethernet DIMM)
- A security PIC in the DIMM board. A PIC must be present even when the
  keycode is zeros
- Ethernet from RetroNAS to the NetDIMM. A straight cable is fine on a
  modern switch

512 MB of DIMM RAM covers the NAOMI catalog and almost every Chihiro title.
1 GB sticks cause some games to fail. Prefer 512 MB.

## ROM folders

```
{{ retronas_path }}/arcade/netboot/naomi
{{ retronas_path }}/arcade/netboot/naomi2
{{ retronas_path }}/arcade/netboot/atomiswave
{{ retronas_path }}/arcade/netboot/chihiro
{{ retronas_path }}/arcade/netboot/triforce
```

Only `.bin` and `.dat` files are listed. Use decrypted NetDIMM images
(the usual `GAMEID.dat` dumps). Encrypted cartridge dumps will not boot
after a zero-key transfer.

## NetDIMM IP setup

On the cabinet, open the service menu and then **NETWORK SETTING**:

1. Set **NETWORK TYPE** to **ETHER**
2. Set **REMOTE** to **DISABLE**
3. Enter a static IP on the same LAN as RetroNAS, for example `10.0.0.3`
4. Set the subnet mask, for example `255.255.255.0`
5. Set the gateway to the RetroNAS address on that LAN if the menu asks

PiForce Tools historically used `192.168.1.2`. WiPi Netbooter often uses
`10.0.0.3`. Any free address on the RetroNAS LAN is fine.

Then register the cabinet:

```
/opt/retronas/bin/retronas-arcade-netboot add-cabinet naomi1 10.0.0.3 naomi
```

The same form is on the web launcher.

### Triforce satellite mode

TCP 10703 is open when the board waits for a network transfer:

- Type-3 Triforce: DIP SW1 **ON ON** so the board shows a network wait
  instead of looking for a GD-ROM
- Older DIMM boards: jumpers JP1–JP3 near the GD-ROM connector in the
  satellite position

NAOMI and Chihiro NetDIMM boards listen on 10703 once the network settings
above are saved and the cabinet is power-cycled.

## Zero-key PIC vs keep-alive

The sender always writes keycode `00 00 00 00 00 00 00 00` before the
upload. That magic value disables DIMM decryption so a decrypted image
runs. A PIC still has to be plugged in.

Two ways to keep the cabinet from raising **Gateway Error 33**:

| Mode | When to use | What RetroNAS does |
| --- | --- | --- |
| Zero-key PIC (`--zero-key`) | The DIMM has a zero-key security PIC | Upload, restart the host, disconnect |
| Keep-alive (default) | Any working PIC, including a game PIC | Upload, restart, hold TCP 10703 and send `TIME_SetLimit` every 5 seconds |

Keep-alive is the PiForce / triforcetools loop. If that process dies, many
games later show Error 33. A zero-key PIC lets you walk away after the
transfer.

Default keep-alive is controlled by `retronas_arcade_netboot_keepalive`.
The web form has a **Zero-key PIC** checkbox.

## Web launcher

`retronas-arcade-netboot.service` serves plain HTML on TCP **8124**
(`retronas_arcade_netboot_port`). No JavaScript is required.

```
http://<retronas-ip>:8124/
```

The page lists cabinets and images, accepts a new cabinet, and posts a
send. `GET /healthz` returns `ok`.

## Helper

```
/opt/retronas/bin/retronas-arcade-netboot status
/opt/retronas/bin/retronas-arcade-netboot list
/opt/retronas/bin/retronas-arcade-netboot add-cabinet <name> <ip> <system>
/opt/retronas/bin/retronas-arcade-netboot send <cabinet-or-ip> <rom> [--zero-key] [--dry-run]
/opt/retronas/bin/retronas-arcade-netboot client-info
```

`<system>` is one of `naomi`, `naomi2`, `atomiswave`, `chihiro`, `triforce`.
`<rom>` may be a path or a file name from `list`. `--dry-run` prints the
CRC and size and sends nothing.

Settings live in `/etc/retronas/arcade-netboot.conf`. Cabinets live in
`/var/lib/retronas/arcade-netboot/cabinets.json`.

## Firewall

When the RetroNAS firewalld zones exist, the installer opens TCP **8124**
in `retronas-retro` and `retronas-modern` (and the management zone when
that zone is present). Multi-NIC and VLAN layouts use the same service
file that `install_firewalld-zones.yml` reinstalls.

Transfers are **outbound** from RetroNAS to the cabinet on TCP **10703**.
The installer adds the firewalld policy `retronas-arcade-netboot-out`
(HOST to ANY, TCP 10703) so a later egress filter still allows the push.

## Transfer sequence

1. Connect to the cabinet on TCP 10703
2. `HOST_SetMode(0, 1)` so the cabinet shows NOW LOADING
3. `SECURITY_SetKeycode` with eight zero bytes
4. Upload the image in 32 KiB chunks, then the end mark
5. `DIMM_SetInformation` with CRC32 and length
6. `HOST_Restart`
7. Keep-alive: `TIME_SetLimit(10*60*1000)` every 5 seconds, unless
   `--zero-key` was requested

## See also

- Existing *Install > netn00t* module
- Tests: `scripts/test-arcade-netboot.sh`
- Multi-NIC firewalld: `scripts/maint/tests/test-firewalld-multinic.sh`
