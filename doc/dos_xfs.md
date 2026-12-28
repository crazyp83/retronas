# DOS XFS 1.91 (NFSv2 client) Guide & Helper

XFS is Robert Juhasz's 1994 Network File System client for MS-DOS. Version 1.91
(`xfs191.zip`) mounts a remote folder as a DOS drive letter. It speaks **NFS
version 2 over UDP** and finds the server through **rpcbind** (port mapper,
UDP/TCP 111) and **MOUNT** (mountd).

RetroNAS already has an optional NFSv2 userspace server for old Unix
workstations. DOS XFS uses that same server. This module does not replace
NFSv2, does not start or stop either NFS server, and does not download XFS.

> **WARNING: NFSv2 is a legacy protocol and it is not secure.** There are no
> passwords and there is no encryption. Every machine that can reach the
> server can read, change and delete everything in the exported folder. Use
> it on a private retro network only.

## Why NFSv2, not the kernel NFS server

Debian 12 and newer kernels are built without `CONFIG_NFSD_V2`. The normal
RetroNAS NFS server (*Install > nfs*) speaks NFS 3 and 4. XFS 1.91 cannot
mount those versions.

| Piece | Role for XFS |
| --- | --- |
| *Install > nfs > NFSv2* | Userspace NFSv2 server (`retronas-nfsv2.service`) |
| *NFSv2 > Switch to NFSv2* | Turns the kernel NFS server off so port 2049 is free |
| rpcbind | Old clients look up NFS and MOUNT here |
| This module | Staging folder, DOS templates, readiness helper |

Only one NFS server can run at a time. Both need port 2049. The kernel
server always wins until you switch.

RetroNAS NFSv2 registers:

- NFS program 100003 version 2, UDP and TCP, port 2049
- MOUNT program 100005 version 1, UDP and TCP, port 2049
- rpcbind on port 111

XFS is a UDP client. TCP registration is still checked because other old
clients and the helper use it.

All NFSv2 clients are mapped to the RetroNAS user. XFS `pcnfsd` / `login`
are **not** required for this server. The generated `XFSINIT` leaves those
lines commented out.

## What this module installs

*Install > dos-xfs* creates:

| Path | Purpose |
| --- | --- |
| `{{ retronas_path }}/dos/xfs-client/` | Ready-to-copy DOS files |
| `HOSTS` | XFS host database, CRLF |
| `INIT.BAT` | Starter batch file |
| `XFS.BAT` | Loads WINPKT / XFSKRNL and runs `xfstool @XFSINIT` |
| `XFSINIT` | XFS command script (`init`, `mount`, `show`) |
| `INIT` | Same script as `XFSINIT`, for the original `xfstool @init` |
| `/opt/retronas/bin/retronas-dos-xfs` | Helper CLI |
| `/etc/retronas/dos-xfs.conf` | Detected server IP, subnet, export path |

The templates are pre-filled with the RetroNAS host IP, subnet mask,
gateway, broadcast address, and the NFSv2 export path (default: your
RetroNAS share, or `retronas_nfsv2_path` when that is set).

RetroNAS does **not** download XFS. Copy your own `XFSKRNL.EXE`,
`XFSTOOL.EXE`, `WINPKT.COM` and a Crynwr packet driver into the staging
folder. XFS is shareware.

## Helper

```
/opt/retronas/bin/retronas-dos-xfs status
/opt/retronas/bin/retronas-dos-xfs generate-config <client-ip> [drive]
/opt/retronas/bin/retronas-dos-xfs check-nfsv2
/opt/retronas/bin/retronas-dos-xfs client-info
```

- `status` prints the staging folder, export, and a NFSv2 readiness summary.
- `generate-config` writes `HOSTS`, `INIT.BAT`, `XFS.BAT` and `XFSINIT` for
  one DOS PC. Drive defaults to `N`. Files are also stored under
  `clients/<client-ip>/`.
- `check-nfsv2` verifies rpcbind, NFS version 2 UDP/TCP, MOUNT/mountd, and
  that UDP 2049 is listening. It fails if the kernel NFS 3/4 server is the
  one holding port 2049.
- `client-info` prints the exact `CONFIG.SYS`, `AUTOEXEC.BAT`, packet
  driver and `XFSTOOL` mount commands.

The RetroNAS menu runs the same helper through
`/opt/retronas/scripts/retronas-dos-xfs.sh`.

## MS-DOS packet driver + XFS 1.91 setup

XFS needs a Crynwr / FTP Software **packet driver** for the Ethernet card.
The interrupt must match `XFSKRNL`. The usual choice is `0x60`. Do not use
`0x65`–`0x67` if EMM386 or Windows is loaded (`0x67` is hooked by EMM386).

1. Install and switch on NFSv2 on RetroNAS.
2. Run *Install > dos-xfs*.
3. On RetroNAS, generate files for the DOS PC:

   ```
   /opt/retronas/bin/retronas-dos-xfs generate-config 10.99.1.150 N
   /opt/retronas/bin/retronas-dos-xfs check-nfsv2
   ```

4. Copy the staging folder to the DOS PC, for example `C:\XFS`, together
   with your XFS programs and packet driver.
5. Edit `CONFIG.SYS` and reboot:

   ```
   LASTDRIVE=Z
   ```

6. Edit `AUTOEXEC.BAT` (replace `NE2000` with the driver for your NIC):

   ```
   NE2000 0x60
   CD \XFS
   INIT.BAT
   ```

   `INIT.BAT` calls `XFS.BAT`, which loads `WINPKT` (if present),
   `XFSKRNL 0x60`, then `XFSTOOL @XFSINIT`.

7. After a successful mount, `N:` is the RetroNAS export.

Manual commands, if you prefer not to use the batch files:

```
NE2000 0x60
WINPKT 0x60
XFSKRNL 0x60
XFSTOOL init dosxfs sm=255.255.254.0 gw=10.99.1.1 csum=off
XFSTOOL mount n: retronas:/data/retronas
XFSTOOL show
```

`init` takes the **HOSTS name** of the DOS PC, not its IP address. The
generated `HOSTS` file maps:

```
<gateway>         gateway
<broadcast>       broadcast
<netmask>         netmask
<retronas-ip>     retronas    nfs-server
<client-ip>       dosxfs
```

Keep `HOSTS` in DOS (CRLF) format. Unix LF-only files confuse XFS.

`csum=off` skips UDP checksums and is the usual LAN setting. Turn checksums
back on (`csum=on`) if the mount crosses a router.

If the packet driver is already loaded from `AUTOEXEC.BAT`, `XFS.BAT` only
needs `XFSKRNL` and `XFSTOOL`.

### Sample generated files

`HOSTS`:

```
10.99.1.1         gateway
10.99.1.255       broadcast
255.255.254.0     netmask
10.99.1.1         retronas    nfs-server
10.99.1.150       dosxfs
```

`XFSINIT`:

```
init dosxfs sm=255.255.254.0 gw=10.99.1.1 csum=off
mount    n: retronas:/data/retronas
show
```

`XFS.BAT`:

```
@echo off
if exist WINPKT.COM loadhigh winpkt 0x60
loadhigh xfskrnl 0x60
xfstool @XFSINIT
```

The real templates use the addresses detected on your RetroNAS machine.

## 8.3 filename behaviour

MS-DOS only understands 8.3 names. NFSv2 stores the Unix names. XFS maps
names that DOS cannot show:

- Long names are shortened.
- Lower-case Unix names usually appear in upper case.
- Characters DOS rejects (`+`, space, and similar) are replaced.
- Two Unix names can collide on one 8.3 name.

Keep files that a DOS program must open in 8.3 form, especially under
`dos/`. The XFS tools `LS.EXE` and `MV.EXE` show or rename the original
server names. `LS -M` writes a mapping list.

Mount options that change mapping:

| Option | Effect |
| --- | --- |
| `map=none` | Do not map server names into DOS names |
| `map=upper` | Treat the server as an upper-case filesystem |
| `map=dots` | Strip `.` from names (CD-ROM style) |

NFSv2 itself cannot handle files of 4 GB and larger. Many DOS programs stop
at 2 GB. Do not put huge disc images on an XFS drive if the DOS tool cannot
read them.

## Troubleshooting against RetroNAS NFSv2

Start with:

```
/opt/retronas/bin/retronas-dos-xfs check-nfsv2
/opt/retronas/scripts/nfsv2-switch.sh status
rpcinfo -p
```

| Symptom | What to check |
| --- | --- |
| `check-nfsv2` fails, kernel `nfs-server` is active | *NFSv2 > Switch to NFSv2*. XFS cannot use NFS 3/4. |
| rpcbind does not answer | `systemctl status rpcbind`. NFSv2 needs port 111. |
| NFS v2 UDP missing from `rpcinfo -p` | NFSv2 is not running, or the kernel server replaced it. |
| MOUNT / mountd missing | Same as above. RetroNAS NFSv2 serves MOUNT on 2049. |
| Packet driver not found | Load the Crynwr driver **before** `XFSKRNL`, same interrupt. |
| `init` fails, unknown host | `HOSTS` must list the DOS PC name used on the `init` line. |
| Mount hangs | Firewall: UDP 111 and UDP 2049 in the retro zone. Client and server on the same LAN, or a working gateway. |
| Mount fails, server not found | `HOSTS` still has a sample IP. Run `generate-config` with the real client IP. Re-copy `HOSTS`. |
| Runtime error 200 | Unpatched Turbo Pascal XFS binaries on a fast CPU. Patch `XFSKRNL.EXE` and `XFSTOOL.EXE`, or run under a slowed machine / emulator. |
| Drive letter invalid | `LASTDRIVE=Z` in `CONFIG.SYS`, then reboot. |
| Files missing or renamed | 8.3 mapping. Use `LS.EXE` or rename the Unix files. |
| Writes fail | NFSv2 export is read-only (`retronas_nfsv2_readonly`), or the RetroNAS path permissions. |
| Works, then dies after another TSR | XFS uses INT 8, 17h, 2Fh and three interrupts from the packet driver base. Unload conflicting TSRs. |
| mTCP and XFS together | Load the packet driver, then PKTMUX, then XFS on a free interrupt. See the XFS manual multiplexor notes. |

`XPING.EXE` from the XFS package pings the NFS server from DOS. From
RetroNAS, `rpcinfo -u 127.0.0.1 100003 2` and
`rpcinfo -u 127.0.0.1 100005 1` must both succeed.

## Settings

Optional keys in `ansible/retronas_vars.yml`. Run the installer again after
a change.

```
retronas_dos_xfs_path: "/data/retronas/dos/xfs-client"
retronas_dos_xfs_export: "/data/retronas"
retronas_dos_xfs_server_ip: ""
retronas_dos_xfs_netmask: ""
retronas_dos_xfs_gateway: ""
retronas_dos_xfs_client_ip: ""
retronas_dos_xfs_drive: "N"
retronas_dos_xfs_server_name: "retronas"
retronas_dos_xfs_client_name: "dosxfs"
retronas_dos_xfs_packet_int: "0x60"
```

Empty IP fields are detected from the running system, then from the retro
network settings.

## Tests

```
tests/test-dos-xfs.sh
```

The suite is offline: it renders templates, checks the playbook and menus,
and runs the helper against mock `rpcinfo` / `systemctl` / `ss`.
