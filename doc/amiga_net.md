# Amiga Fizz and amiga-smbfs

The *Install* menu entry *amiga-net* (index `130`) prepares RetroNAS so a
real Amiga, FS-UAE, or WinUAE can reach ADF, WHDLoad, LHA, and HDF files
over the LAN.

Two protocols are set up together:

- **Fizz** (current upstream name **Fitz**) — a lightweight TCP file server
  for 68000 machines with little RAM. RetroNAS default port is TCP **8123**.
- **amiga-smbfs** — Olaf Barthel's SMBv1/CIFS client, using the Samba share
  `[amiga]`. SMB2 stays available for newer clients.

RetroNAS does **not** include AmigaOS, Kickstart ROMs, or copyrighted disk
images. Copy files from media you own. Install the Amiga `fitz` and `smbfs`
binaries from Aminet yourself.

## Folder layout

```
{{ retronas_path }}/amiga/adf       floppy images
{{ retronas_path }}/amiga/whdload   WHDLoad installs
{{ retronas_path }}/amiga/lha       archives
{{ retronas_path }}/amiga/hdf       hardfiles
{{ retronas_path }}/amiga/clients   Amiga mount scripts
```

If *Install > amiga samba* (SMBMounter) previously made
`{{ retronas_path }}/amiga` a symlink to `roms/commodore/amiga`, this
installer turns that into a real directory and points `adf/` at the old ROM
folder. An empty `adf/` is linked to `roms/commodore/amiga` on a fresh
install.

## Fizz / Fitz

Fizz is a small TCP/IP network filesystem for Amiga and Unix. The project
was later renamed Fitz because of a naming clash. The protocol hello is
still `FIZZ`. Amiga requirements are OS 2.04+ (v37), `bsdsocket.library`,
and a 68000.

The installer downloads the pinned Fitz 2.3 source zip from
`https://home.sm41.de/projects/fitz/Fitz.zip`, checks SHA-256
`12b92296384dcfcf48455f52cefb806c5a434c1f4cc8187c3500e322af1a05cc`, builds
`fitz-serve`, and starts `retronas-amiga-fizz.service`.

Upstream Fitz defaults to TCP **17711**. RetroNAS uses **8123** so the
service is easy to spot and change (`retronas_amiga_net_fizz_port`). Fitz
LAN discovery still uses UDP **17710**.

On the Amiga:

```
fitz mount 192.168.1.50:8123 RETRONAS:
```

Older Fizz builds used the same style of `serve` / `mount` commands. Prefer
current Fitz from Aminet `comm/tcp/Fitz`.

Set `retronas_amiga_net_fizz_enable: false` to skip the Fizz service.
Set `retronas_amiga_net_fizz_readonly: true` to reject writes.

Fitz has no user database. Anyone who can reach TCP 8123 can read the
share. Keep it on a trusted LAN. Optional Fitz passwords are not enabled
by default.

## Samba share `[amiga]` and amiga-smbfs

When Samba is installed, `/etc/samba/retronas_amiga.conf` is included from
`smb.conf` as `[amiga]`. The share path is `{{ retronas_path }}/amiga`.

amiga-smbfs speaks **SMBv1 / CIFS**. Global RetroNAS Samba already sets
`min protocol = CORE`, LANMAN, and NTLM so DOS, Win9x, and Amiga clients
can connect. This preset does **not** raise that minimum. SMB2 clients
still negotiate SMB2.

Share options aimed at Amiga clients:

- `guest ok = no` (set `retronas_amiga_net_guest: true` only if you really
  want guest access)
- `oplocks = no` and `smb encrypt = off`
- `follow symlinks` / `wide links` so `adf/` can point at the ROM folder
- NetBIOS name `retrosmb` (smbfs server names must be 16 characters or fewer)

`smbfs` is a program, not a DOSDriver. Do not use the Amiga `Mount`
command. Typical start:

```
smbfs user=retronas password=YOURPASSWORD service=//retrosmb/amiga volume=RetroNAS
```

If the Amiga cannot resolve `retrosmb`, add the RetroNAS IP to the TCP/IP
hosts file.

Ready-to-run scripts are written to `amiga/clients/`:

| Script | Use |
| --- | --- |
| `Mount-RetroNAS` | Tries Fitz, then smbfs |
| `Mount-RetroNAS-smbfs` | Generic smbfs mount |
| `Mount-RetroNAS-Roadshow` | Roadshow on AmigaOS 3.1 / 3.2 / 3.9 |
| `Mount-RetroNAS-AmiTCP` | AmiTCP 3 / 4 |
| `Mount-RetroNAS-MiamiDX` | Miami Deluxe |
| `Mount-RetroNAS-fizz` | Fitz/Fizz mount on TCP 8123 |

Edit `YOURPASSWORD` before the first run. Copy the script to `S:` or
`SYS:WBStartup`.

## TCP/IP stacks

**Roadshow** (AmigaOS 3.1.4 / 3.2, also used on 3.9) is started from
`S:Network-Startup` with `AddNetInterface`. Fitz notes that Roadshow
service discovery is incomplete; mount by IP:port if `fitz query` does not
list the share.

**AmiTCP** 3.0 / 4.x is the reference stack for both smbfs and Fitz. Start
it with `startnet` before mounting.

**MiamiDX** (Miami Deluxe) provides the AmiTCP V3 API that smbfs expects.
Go online in MiamiDX first.

All three stacks work with the scripts above. smbfs needs the AmiTCP V3
API; Genesis and the original Miami also provide it.

## FS-UAE and WinUAE

Either map the host folder `{{ retronas_path }}/amiga` in the emulator, or
give the guest a network:

- Enable **bsdsocket.library** emulation and point smbfs or Fitz at the
  host IP.
- Or use a TAP / bridged Ethernet device so the guest sits on the same LAN
  as RetroNAS.

WinUAE "bsdsocket.library" is enough for TCP clients. A real Ethernet
adapter in the guest is closer to a physical Amiga.

## Helper

```
/opt/retronas/bin/retronas-amiga-net status
/opt/retronas/bin/retronas-amiga-net list
/opt/retronas/bin/retronas-amiga-net client-script smbfs
/opt/retronas/bin/retronas-amiga-net client-script smbfs roadshow
/opt/retronas/bin/retronas-amiga-net client-script fizz
/opt/retronas/bin/retronas-amiga-net client-info
```

`status` reports the share path, Samba include, Fizz port, and service
state. `list` shows the five folders. `client-script` prints a ready-to-run
Amiga script. `client-info` prints connection notes for the current IP.

## Firewall

TCP 8123 (or the configured Fizz port) and UDP 17710 are opened in the
retro and modern firewalld zones when those zones exist. Multi-NIC and
VLAN layouts use the same `retronas.role.firewalld.port` path as the other
modules. Samba ports stay with the Samba installer.

## Ansible defaults

```
retronas_amiga_net_path: "/data/retronas/amiga"
retronas_amiga_net_roms: "/data/retronas/roms/commodore/amiga"
retronas_amiga_net_share: "amiga"
retronas_amiga_net_guest: false
retronas_amiga_net_smb_server: "retrosmb"
retronas_amiga_net_workgroup: "WORKGROUP"
retronas_amiga_net_fizz_enable: true
retronas_amiga_net_fizz_port: 8123
retronas_amiga_net_fizz_readonly: false
```

Tests: `scripts/test-amiga-net.sh`.
