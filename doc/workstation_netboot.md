# Workstation NetBoot Servers (SGI IRIX, Sun SPARC, DEC VAX)

The *Install* menu entry *workstation-netboot* (index `130`) turns RetroNAS
into a Unix workstation NetBoot server for three classic families:

| Family | Services | Client firmware |
| --- | --- | --- |
| SGI IRIX | bootp / TFTP, `inst` distribution, `irixboot` | PROM `bootp():` |
| Sun SPARC | `rarpd`, `rpc.bootparamd`, hex-IP TFTP names | OpenBoot `boot net` |
| DEC VAX / Alpha | `mopd` (`netbsd-mopd` / `linux-mopd`) | `>>> B ESA0` |

RetroNAS does **not** include IRIX, SunOS, Solaris, VMS, Ultrix, or NetBSD
media. Copy boot files from media you own.

## Layout

```
{{ retronas_path }}/workstations/
  sgi-irix/boot/     sash, fx, unix
  sgi-irix/inst/     IRIX inst distribution
  sun-sparc/tftpboot inetboot and kernels
  sun-sparc/<host>/  optional NFS root
  dec-vax/mop/       MOP boot images
/tftpboot/mop/       mopd staging (lowercase MAC + .SYS)
```

TFTP is the existing RetroNAS `tftpd-hpa`, rooted at `{{ retronas_path }}`.

## Install

*Install* -> *workstation-netboot* -> *Install*.

The playbook:

- installs `bootp`, `rarpd`, `bootparamd`, `rpcbind`, `nfs-kernel-server`, and `tftpd-hpa`
- builds [dreamlayers/netbsd-mopd](https://github.com/dreamlayers/netbsd-mopd)
  at commit `90674cf227217e85aae00298d0f87e5264ec585c` when Debian has no mopd package
  (the build guards the port's `strlcpy` so it compiles against glibc 2.38+)
- writes `/etc/retronas/workstation-netboot.conf`
- installs `/opt/retronas/bin/retronas-workstation-netboot` and `/opt/retronas/bin/irixboot`
- opens UDP 67, 69, 111, and 635 through the `retronas-workstation-netboot` firewalld service
- applies the SGI PROM sysctls below

`bootpd` starts only when UDP 67 is free, so PXE / dnsmasq keep their listener.
The helper still writes `/etc/bootptab` and a dnsmasq drop-in.

## Helper

```
/opt/retronas/bin/retronas-workstation-netboot status
/opt/retronas/bin/retronas-workstation-netboot add-host sgi indy 08:00:69:12:34:56 192.168.1.50 sash
/opt/retronas/bin/retronas-workstation-netboot add-host sun ss20 08:00:20:12:34:56 192.168.1.51 inetboot
/opt/retronas/bin/retronas-workstation-netboot add-host vax vax4000 08:00:2b:12:34:56 192.168.1.52 boot.mop
/opt/retronas/bin/retronas-workstation-netboot list-hosts
/opt/retronas/bin/retronas-workstation-netboot remove-host indy
/opt/retronas/bin/retronas-workstation-netboot rebuild
/opt/retronas/bin/retronas-workstation-netboot client-info
```

`rebuild` writes:

- `/etc/bootptab` and `/etc/dnsmasq.d/retronas-workstation-netboot.conf` (SGI)
- `/etc/ethers`, `/etc/hosts`, and `/etc/bootparams` (Sun)
- TFTP names `C0A80164` and `C0A80164.SUN4M` for `192.168.1.100`
- `/tftpboot/mop/08002b123456.SYS` for a VAX MAC `08:00:2b:12:34:56`

## SGI IRIX PROM

Older Indy / Indigo / Challenge PROMs speak BOOTP, then TFTP.

```
setenv netaddr 192.168.1.50
bootp():
```

Boot a specific file:

```
boot -f bootp():workstations/sgi-irix/boot/sash
```

Network install uses the `inst` tree in `workstations/sgi-irix/inst`.

### SGI PROM sysctl note

Older MIPS PROMs fail TFTP when the Linux server uses Path MTU Discovery or
high ephemeral ports. The installer writes
`/etc/sysctl.d/99-retronas-workstation-netboot.conf`:

```
net.ipv4.ip_no_pmtu_disc = 1
net.ipv4.ip_local_port_range = 2048 32767
```

The same values by hand:

```
echo 1 > /proc/sys/net/ipv4/ip_no_pmtu_disc
echo "2048 32767" > /proc/sys/net/ipv4/ip_local_port_range
```

## Sun SPARC OpenBoot

Sun diskless boot is RARP, then TFTP, then bootparams / NFS.

1. `rarpd` maps the MAC in `/etc/ethers` to a hostname, then `/etc/hosts` to an IP
2. OpenBoot TFTPs the hex IP, for example `C0A80164.SUN4M`
3. `rpc.bootparamd` answers from `/etc/bootparams`
4. The client mounts its NFS root

At the OpenBoot prompt:

```
boot net
```

`192.168.1.100` becomes `C0A80164`. The default architecture suffix is `SUN4M`.
Pass a sixth `add-host` argument for `SUN4U`, `SUN4C`, or `SUN4V`.

NFSv2 clients also need the existing *nfs* / NFSv2 module. Port 635 is the
legacy mountd port those clients still probe.

## DEC VAX / Alpha

`mopd` listens for MOP load requests and serves `/tftpboot/mop`. The helper
stages `dec-vax/mop` there and creates `08002b….SYS` names.

VAXstation console:

```
>>> B ESA0
```

MicroVAX and some Q-bus machines:

```
>>> B XQA0
```

Alpha SRM (MOP or BOOTP depending on firmware):

```
>>> b eza0
```

If you do not know the MAC, run `moptrace -a` and watch the console boot.

Some VAX models start a broken 802.3 transfer. The unit starts `mopd -a -4`
to stay on Ethernet framing.

After MOP, NetBSD/VAX and Ultrix still need bootparams / NFS, the same as Sun.

## Firewall

When the RetroNAS firewalld zones exist, `retronas-workstation-netboot` is
enabled in **retronas-retro** and **retronas-modern** (multi-NIC / VLAN lists
included):

| Port | Protocol | Role |
| --- | --- | --- |
| 67 | UDP | bootp |
| 69 | UDP | TFTP |
| 111 | UDP/TCP | rpcbind (bootparams) |
| 635 | UDP/TCP | legacy mountd |

RARP and MOP are Ethernet protocols, not IP ports.

## Tests

```
scripts/test-workstation-netboot.sh
scripts/maint/tests/test-firewalld-multinic.sh
```
