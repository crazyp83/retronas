# C64 Network-Boot & Drive Servers (NetBoot65, UDPSlave, 64net/2, Chat64)

The *Install* menu entry *c64-netboot* (index `130`) prepares RetroNAS as a
Commodore 64/128 LAN boot and drive host. The suite lives under:

```
{{ retronas_path }}/commodore/netboot/
  boot/       NetBoot65 TFTP catalog (.prg)
  images/     UDPSlave / TNDP disk images (.d64 .d71 .d81)
  64net2/     64net/2 drive-server staging
```

RetroNAS does **not** include Commodore ROMs, NetBoot65 cartridge images, or
copyrighted PRG / disk files. Copy files from media you own.

## What gets installed

| Piece | Role | Default port |
| --- | --- | --- |
| NetBoot65 TFTP | Boot catalog and `$/*.prg` directory listing | UDP 69 |
| UDPSlave / TNDP | Disk image server for C64 network disk clients | UDP 6502 |
| 64net/2 staging | Folders and config for a 64net/2 drive server | (staging) |
| Chat64 | Local LAN PETSCII chat | TCP 6464 |

Systemd units:

- `retronas-c64-tftp.service`
- `retronas-c64-udpslave.service`
- `retronas-chat64.service`

Helper:

```
/opt/retronas/bin/retronas-c64-netboot status
/opt/retronas/bin/retronas-c64-netboot list
/opt/retronas/bin/retronas-c64-netboot set-boot GAME.PRG
/opt/retronas/bin/retronas-c64-netboot client-info
```

The same helper is installed as `/opt/retronas/scripts/c64-netboot.sh` for the
RetroNAS menu.

## Hardware and emulators

### RR-Net

RR-Net (Individual Computers) plugs into the clock port of a Retro Replay,
MMC64, MMC Replay, or IDE64. NetBoot65, IP65, UDPSlave, and 64net/2-rrnet
expect the RR-Net CS8900A register map. Connect the card to the same LAN as
RetroNAS. A DHCP server is recommended (*Install > dnsmasq* or your existing
LAN DHCP).

### 64NIC+

64NIC+ is an RR-Net / TFE compatible Ethernet cartridge with an optional boot
ROM socket. Set the switches for RR-Net register mapping (`$DE00` is the usual
choice). A NetBoot65 cartridge image can be burned to the onboard EPROM.

### ETH64

ETH64 is supported by the IP65 stack that NetBoot65 uses. Confirm the card is
in a mode the NetBoot65 build you burned expects.

### Ultimate-II+ / Ultimate 64

The Ultimate-II+ and Ultimate 64 Ethernet port is **not** RR-Net compatible.
NetBoot65, classic UDPSlave, and 64net/2-rrnet need an RR-Net compatible
cartridge. Ultimate FTP and Telnet can still copy files to USB or SD storage.
If a later firmware build adds RR-Net emulation, treat it like RR-Net and
confirm the register map before relying on NetBoot65.

### VICE Ethernet

1. Settings → Peripheral devices → Ethernet → enable.
2. Cartridge → Ethernet cartridge → **RR-Net** (or 64NIC+ in RR-Net mode).
3. Give the host a TAP or pcap interface on the same LAN as RetroNAS.
4. Load a NetBoot65 cartridge or `netboot.prg`, or attach a disk and run a
   TNDP / 64net/2 client.

VICE needs permission to use the host packet interface. On Linux that is
usually a TAP device or libpcap.

## NetBoot65 TFTP catalog

NetBoot65 clients broadcast a TFTP read of `$/*.prg`. The RetroNAS TFTP
server answers with a null-separated filename list, then serves the chosen
single-load PRG. If the listing fails, the cart falls back to `BOOTC64.PRG`.

Rules from the NetBoot65 documentation:

- Files must be PRG format (first two bytes are the load address).
- Put them in `commodore/netboot/boot/`.
- The cart menu shows at most the first 128 PRG files.
- `set-boot GAME.PRG` copies that file to `BOOTC64.PRG`.

Stock `tftpd-hpa` cannot answer the `$/*.prg` listing. This module runs its
own TFTP server. If *Install > tftpd-hpa* (PXE) already holds UDP 69, stop
that service or set `retronas_c64_tftp_port` to a free port. C64 NetBoot65
cartridges expect port 69.

## UDPSlave / TNDP

UDP 6502 is the netboot65 Trivial Network Disk Protocol (TNDP) port. The
RetroNAS `retronas-c64-udpslave` service catalogs `.d64` / `.d71` / `.d81`
images in `commodore/netboot/images/` and serves 256-byte sectors.

Classic MagerValp UDPSlave is a different tool: the C64 listens and a PC
`sendudp` client pushes a PRG. This module's UDPSlave service is the host
disk server on the same well-known C64 port 6502.

Change the port with `retronas_c64_udpslave_port`.

## 64net/2

64net/2 lets a PC act as a CBM drive. The original link is a user-port to
parallel cable. The 2007 RR-Net build serves several C64 clients over
Ethernet and can mount `.d64` / `.d71` / `.d81` images.

This installer creates staging folders and `64net2/64net2.conf`. It does not
download or build the 64net/2 binaries. Copy images into `64net2/images` and
point your 64net/2 server at `64net2.conf`.

## Chat64

`retronas-chat64.service` is a local LAN chat server on TCP **6464**. It
speaks PETSCII, 40 columns, with `/nick`, `/who`, `/help`, and `/quit`.
Connect with KipperTerm in PETSCII mode, CCGMS, or SyncTerm in C64 mode.
This is a RetroNAS LAN service. It is not the chat64.nl cartridge protocol.

Change the port with `retronas_c64_chat64_port`.

## Firewall

When RetroNAS firewalld zones are active, the installer opens
`retronas-c64-netboot` in the retro and modern zones:

- UDP 69 (TFTP, or the configured TFTP port)
- UDP 6502 (UDPSlave / TNDP)
- TCP 6464 (Chat64)

Multi-NIC and VLAN layouts use the same zone rules as the other RetroNAS
modules.

## Settings

In `ansible/retronas_vars.yml`:

```
retronas_c64_netboot_path: "/data/retronas/commodore/netboot"
retronas_c64_tftp_port: 69
retronas_c64_udpslave_port: 6502
retronas_c64_chat64_port: 6464
retronas_c64_default_boot: "BOOTC64.PRG"
```

Runtime settings also live in `/etc/retronas/c64-netboot.conf`.

Tests: `scripts/test-c64-netboot.sh`.
