# PLIP (IP over Parallel Port)

PLIP carries IPv4 over a **LapLink parallel cable**. It is meant for DOS or
Linux laptops that have a parallel port and no Ethernet adapter. RetroNAS
loads the Linux `parport_pc` and `plip` kernel modules, creates the
point-to-point interface `plip0`, and NATs that link onto the LAN so the
laptop can reach RetroNAS shares and other LAN services.

Default addresses (a `/30` point-to-point pair):

| End | Address |
| --- | --- |
| RetroNAS (`plip0`) | `192.168.77.1` |
| Laptop / DOS PC | `192.168.77.2` |
| Netmask | `255.255.255.252` |

Change them in `ansible/retronas_vars.yml` (`retronas_plip_local_ip`,
`retronas_plip_peer_ip`, `retronas_plip_prefix`) or in `/etc/retronas/plip.conf`,
then run `retronas-plip down` and `retronas-plip up`.

The *Install* menu entry *plip* installs this module. After install:

```
/opt/retronas/bin/retronas-plip status
/opt/retronas/bin/retronas-plip check-hw
/opt/retronas/bin/retronas-plip up
/opt/retronas/bin/retronas-plip down
/opt/retronas/bin/retronas-plip dos-config
```

`retronas-plip.service` is a oneshot unit. The installer leaves it **disabled**
when no parallel port is present (typical of a VM). Configs and the helper
CLI are still installed, and the playbook does not fail.

## Hardware and cable

You need:

- A **bidirectional** parallel port on RetroNAS (onboard LPT, PCI parallel
  card, or a USB-to-parallel adapter that creates `parport0`).
- A matching port on the laptop.
- A **LapLink / InterLink / null-printer** cable, DB-25 male to DB-25 male.

A straight-through printer cable will **not** work. PLIP and a printer cannot
share the same port: stop CUPS / the RetroNAS printing module on that LPT
before bringing PLIP up.

USB parallel adapters vary. The adapter must expose a real `parport` device
(`parport0` under `/sys/class/parport`). Many cheap USB printer dongles only
speak USB printer class and will not work.

Virtual machines usually have no `parport0`. `retronas-plip check-hw` reports
that clearly. Pass a parallel port through to the VM, or run RetroNAS on
hardware that has LPT.

### LapLink / InterLink pinout (DB-25)

PLIP uses nibble-mode transfers. The standard InterLink cable crosses the
data lines to the status lines:

| RetroNAS DB-25 | Signal | Peer DB-25 | Signal |
| --- | --- | --- | --- |
| 2 | D0 | 15 | ERROR |
| 3 | D1 | 13 | SELECT |
| 4 | D2 | 12 | PE |
| 5 | D3 | 10 | ACK |
| 6 | D4 | 11 | BUSY |
| 10 | ACK | 5 | D3 |
| 11 | BUSY | 6 | D4 |
| 12 | PE | 4 | D2 |
| 13 | SELECT | 3 | D1 |
| 15 | ERROR | 2 | D0 |
| 25 | GND | 25 | GND |

Pins 1, 14, 16, and 17 are unused. Both shells should be connected. Keep the
cable short (a few metres). Do not use a LapLink **serial** cable; that is a
different connector and protocol.

## RetroNAS side

The installer writes `/etc/retronas/plip.conf` once (later installs do not
overwrite it) and installs:

- `/opt/retronas/bin/retronas-plip`
- `/etc/systemd/system/retronas-plip.service`
- `/etc/sysctl.d/retronas-plip-sysctl.conf` (`net.ipv4.ip_forward`)

On `up` the helper:

1. `modprobe parport_pc` and `modprobe plip`
2. Assigns `LOCAL_IP/PREFIX peer PEER_IP` on `plip0`
3. Adds iptables MASQUERADE for the PLIP subnet and FORWARD accepts on `plip0`

If firewalld RetroNAS zones exist, the installer also enables masquerade on
those zones.

Bring the link up after the cable is connected:

```
sudo /opt/retronas/bin/retronas-plip up
sudo systemctl enable --now retronas-plip.service
```

Samba, NFS, FTP, and SSH listen on every interface by default, so the laptop
can use `192.168.77.1` for RetroNAS itself, or a LAN address after NAT.

## DOS: Crynwr PLIP.COM and mTCP

DOS needs a **packet driver** plus a TCP/IP stack. RetroNAS documents the
Crynwr `PLIP.COM` driver and [mTCP](https://www.brutman.com/mTCP/). RetroNAS
does not ship those binaries; copy your own `PLIP.COM` and mTCP files onto
the DOS machine.

Print the exact settings for the current RetroNAS config:

```
/opt/retronas/bin/retronas-plip dos-config
```

Typical LPT1 values (IRQ 7, I/O `0x378`, packet interrupt `0x60`):

```
PLIP.COM 0x60 7 0x378
```

`MTCP.CFG`:

```
PACKETINT 0x60
HOSTNAME PLIPDOS
IPADDR 192.168.77.2
NETMASK 255.255.255.252
GATEWAY 192.168.77.1
NAMESERVER 8.8.8.8
MTU 1500
```

Then:

```
SET MTCPCFG=C:\MTCP\MTCP.CFG
```

DHCP is not used on the PLIP link; the addresses are static. Load `PLIP.COM`
**before** any mTCP program (`FTP.EXE`, `HTGET`, `PING`, `SNTP`, and so on).
If the packet driver times out, the cable is usually a printer cable, the
peer is not running PLIP, or the IRQ / I/O address does not match LPT1.

mTCP is a TCP/IP suite, not an SMB redirector. Use FTP (install RetroNAS
ProFTPD) or HTTP to move files. For SMB from DOS, use a stack that includes
an SMB client on top of the same packet driver.

Windows 9x **Direct Cable Connection** is a different protocol. It will not
talk to Linux PLIP.

## Linux PLIP client

On a Linux laptop with a parallel port:

```
sudo modprobe parport_pc
sudo modprobe plip
sudo ip addr add 192.168.77.2/30 peer 192.168.77.1 dev plip0
sudo ip link set plip0 up
sudo ip route add default via 192.168.77.1
ping 192.168.77.1
```

`/opt/retronas/bin/retronas-plip linux-config` prints the same commands using
the addresses in `/etc/retronas/plip.conf`.

Then mount RetroNAS as usual, for example:

```
sudo mount -t cifs //192.168.77.1/retronas /mnt -o user=retronas
```

or NFS / SSH to `192.168.77.1`. With NAT enabled, the laptop can also reach
the rest of the LAN through RetroNAS.

Some kernels want a trigger timeout:

```
echo 1000 | sudo tee /proc/sys/dev/plip/plip0/trigger
```

The default is usually fine.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| `check-hw` says no `parport0` | VM with no LPT; USB adapter that is not a parport; `parport_pc` not loaded |
| `plip0` missing after `up` | Cable unplugged, peer powered off, or `plip` module missing from the kernel |
| Packet driver timeout on DOS | Printer cable instead of LapLink; IRQ/I/O mismatch; RetroNAS `plip0` down |
| Ping works, LAN does not | NAT disabled (`NAT="no"`), `ip_forward` off, or firewalld masquerade off |
| Printer stopped working | PLIP owns the parallel port; `retronas-plip down` before using CUPS on that LPT |

Tests: `tests/test-plip.sh` (no root or physical parallel port required).
