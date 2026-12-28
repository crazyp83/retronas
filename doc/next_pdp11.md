# NeXT Legacy bootpd / NFSv2 NetBoot and PDP-11 TU58FS

The *Install* menu entry *next-pdp11* (index `130`) prepares RetroNAS for
two related machines:

- **NeXTcube / NeXTstation** diskless or NetBoot installs using RFC 951
  BOOTP, TFTP, and NFS version 2
- **DEC PDP-11** systems that talk to a TU58 DECtape II over serial or a
  serial-to-Ethernet adapter

RetroNAS does **not** include NeXT kernels, NeXTSTEP / OPENSTEP disk
images, or PDP-11 tape images. Copy files from media you own.

## Folders

```
<retronas_path>/next/netboot/
  mach                         optional copy of your kernel
  private/tftpboot/mach        TFTP staging (NeXT default layout)
  Clients/<hostname>/          NFS root for that client
  bootptab                     NeXT / RFC 951 bootpd database
  dnsmasq-next.conf            dnsmasq BOOTP + TFTP drop-in
  exports.nfsv2                NFSv2 root export snippet
  hosts.db                     registered clients

<retronas_path>/pdp11/tu58/
  images/                      .dsk and .tap images
  drives.conf                  drive -> image map
```

## NeXT NetBoot

A NeXT ROM asks for an address with BOOTP, downloads a file with TFTP,
then mounts an NFS root. Classic NeXT `bootpd` wants `vm=auto`: the
reply stays classic BOOTP unless the client sent a DHCP magic cookie.

### Register a host

```
/opt/retronas/bin/retronas-next-pdp11 next-add-host nextcube1 00:00:0f:01:02:03 192.168.1.50 mach
/opt/retronas/bin/retronas-next-pdp11 next-list
```

That rewrites `bootptab`, `dnsmasq-next.conf`, and `exports.nfsv2`, and
creates `Clients/nextcube1`.

`bootptab` starts with the two required NeXT lines (TFTP directory, then
default boot file `mach`) and then lists each client. The same file also
contains ISC / CMU `bootpd` stanzas with `vm=auto`.

### TFTP staging

Copy your kernel to:

```
<retronas_path>/next/netboot/private/tftpboot/mach
```

RetroNAS `tftpd-hpa` serves `<retronas_path>`, so a PXE TFTP client can
also fetch `next/netboot/private/tftpboot/mach`. The generated dnsmasq
drop-in sets `tftp-root` to `private/tftpboot` and `dhcp-boot=mach`.

### ROM monitor `ben`

1. Power on the NeXT.
2. After the self test, hold **Command-~** (right Command and `~`) to
   reach the ROM monitor.
3. Boot from Ethernet:

```
NeXT> ben
NeXT> ben()mach
```

`ben` uses the BOOTP boot file. `ben()mach` names the kernel explicitly.
The path is relative to the TFTP root (`private/tftpboot`).

To make network boot the default, use the monitor `p` command and set
the boot command to `en()mach`.

### Previous emulator

Previous can emulate a NeXTcube or NeXTstation with Ethernet. Point its
network at the RetroNAS LAN, register the emulated MAC with
`next-add-host`, and use the same `ben` command in the Previous ROM
monitor. Give Previous a bridged or TAP interface on the retro network
so BOOTP broadcasts reach this host.

### NFSv2 root

NeXTSTEP and OPENSTEP speak NFS version 2. Debian kernels no longer
offer NFSv2 on the server side. Use *Install > nfs > NFSv2* when the
kernel NFS server cannot serve the client.

The generated snippet looks like:

```
<retronas_path>/next/netboot/Clients *(rw,no_root_squash,insecure,sync,no_subtree_check)
```

On the NeXT, as root:

```
mount retronas:<retronas_path>/next/netboot/Clients/nextcube1 /mnt
```

NFSv2 has no passwords. Use a private retro network only.

### Enable BOOTP

Install leaves `retronas-next-bootpd.service` stopped. PXE and
dnsmasq-retro may already own UDP 67. When that port is free:

```
retronas-next-pdp11 enable
```

The responder only answers MACs listed in `hosts.db`. Disable with
`retronas-next-pdp11 disable`.

If you already run dnsmasq as a full DHCP server, you can include
`dnsmasq-next.conf` instead of starting the dedicated responder. Do not
run two DHCP/BOOTP servers on the same interface.

## PDP-11 TU58 DECtape II

`retronas-tu58fs.service` runs a Python TU58 Radial Serial Protocol
bridge. It serves `.dsk` and `.tap` images from
`<retronas_path>/pdp11/tu58/images`.

Default listen address: TCP **8125** (`retronas_tu58_port`). Optional
serial device: `retronas_tu58_serial` (for example `/dev/ttyUSB0`) at
`retronas_tu58_baud` (default 38400 8N1).

### Mount an image

```
retronas-next-pdp11 tu58-list
retronas-next-pdp11 tu58-mount 0 rt11.dsk
```

Drive numbers are 0-7. RT-11 and RSX use `DD0:` for drive 0 and `DD1:`
for drive 1. A classic TU58 cartridge is 262144 bytes.

### Real PDP-11

Connect the TU58 serial port to a USB-serial adapter on RetroNAS, or to
a serial-to-Ethernet adapter pointed at `<retronas-ip>:8125`. The PDP-11
DD driver does not need to know the image lives on the network.

Typical RT-11 checks:

```
INIT DD0:
DIR DD0:
```

### SimH

SimH can attach a native TU58 image without this service:

```
set tdc enable
attach tdc0 rt11.dsk
boot tdc0
```

To use the RetroNAS RSP bridge instead, attach a SimH serial line to a
TCP socket, or point a serial-to-Ethernet adapter at port 8125. The
guest still sees `DD0:`.

## Helper

```
/opt/retronas/bin/retronas-next-pdp11 status
/opt/retronas/bin/retronas-next-pdp11 next-add-host <name> <mac> <ip> <bootfile>
/opt/retronas/bin/retronas-next-pdp11 next-list
/opt/retronas/bin/retronas-next-pdp11 tu58-list
/opt/retronas/bin/retronas-next-pdp11 tu58-mount <drive> <image>
/opt/retronas/bin/retronas-next-pdp11 client-info
```

*Install > next-pdp11* exposes the same status and list commands.

## Firewall

When the RetroNAS firewalld zones exist, the installer opens UDP 67
(BOOTP), UDP 69 (TFTP), and TCP 8125 (TU58FS) with the
`retronas-next-pdp11` service. Multi-NIC and VLAN layouts bind every
configured retro and modern interface to those zones, so the same ports
are reachable on each NIC in the zone.

## Settings

Override in `retronas_vars.yml`, then run the installer again:

| Variable | Default |
| --- | --- |
| `retronas_next_netboot_path` | `<retronas_path>/next/netboot` |
| `retronas_pdp11_tu58_path` | `<retronas_path>/pdp11/tu58` |
| `retronas_next_server_ip` | detect |
| `retronas_next_bootfile` | `mach` |
| `retronas_tu58_port` | `8125` |
| `retronas_tu58_serial` | empty |
| `retronas_tu58_baud` | `38400` |

Runtime copies of the listen port and paths also live in
`/etc/retronas/next-pdp11.conf`.

## Tests

```
scripts/test-next-pdp11.sh
scripts/maint/tests/test-firewalld-multinic.sh
```

The offline suite renders templates, registers a NeXT host, mounts a
stand-in TU58 image, and speaks INIT / READ / WRITE over TCP. It does
not need a NeXT, a PDP-11, or copyrighted boot files.
