# Original Xbox Project Stellar NetISO

RetroNAS module for MakeMHz Project Stellar **NetISO** on the original Xbox.
Stellar firmware **1.6.0** and newer mounts a network folder as a virtual
optical drive and streams disc images over **SMB2**. No custom Xbox server
protocol is required.

RetroNAS does **not** download or include game images. Copy dumps you are
legally allowed to use into the library.

## What this module installs

| Piece | Location / value |
| --- | --- |
| Library | `{{ retronas_path }}/xbox/netiso/` (default `/data/retronas/xbox/netiso`) |
| Samba share | `[xbox-netiso]` from `/etc/samba/retronas_xbox_stellar_netiso.conf` |
| Stellar protocol | SMB2, TCP **445** (TCP 139 also opened) |
| HTTP catalog | TCP **8103** (`retronas-stellar-netiso.service`) |
| Helper | `/opt/retronas/bin/retronas-stellar-netiso` |
| Menu | *Install* > *xbox-stellar-netiso* (index `124`) |

Install Samba first (*Install* > *samba*) so the Xbox can mount the share.
The HTTP catalog still starts without Samba; StellarOS itself uses SMB2.

## Project Stellar NetISO setup

1. Update Project Stellar to firmware 1.6.0 or newer.
2. On RetroNAS, install *samba*, then *xbox-stellar-netiso*.
3. Copy images into `/data/retronas/xbox/netiso/` (subfolders are fine).
4. On the Xbox, open **StellarOS**:
   - **Enhancements**: enable **SMB Filesystem Driver - NetISO**, save, reboot.
   - **File Explorer**: add a network share.

| Setting | Value |
| --- | --- |
| Share Name | any label, for example `RetroNAS` |
| Network URL | `retronas@<retronas-ip>/xbox-netiso` |
| Password | the RetroNAS Samba password for that user |

The default RetroNAS Samba user is `retronas` unless you changed
*Global Configuration* > *Configure RetroNAS User*. Set the Samba password
with *Configure RetroNAS Password*.

Print the same values on the server:

```
/opt/retronas/bin/retronas-stellar-netiso client-info
```

Stellar can launch ISO / XISO / CSO / Redump images from File Explorer.
Splitting large images is not required on firmware 1.6.0+.

### Legacy dashboards (attach.xbe)

Download [stellar-attach](https://github.com/MakeMHz/stellar-attach) and place
`attach.xbe` plus `attach.ini` on the Xbox. After the share is mounted,
StellarOS File Explorer shows the device path. Example:

```
VIRTUAL_IMAGE_FILE_PATH=\Device\Network\net0\Halo (USA).xiso.iso
```

Browse the mounted share in StellarOS and copy the exact path shown there.

## XISO image preparation

Xbox discs use **XDVDFS**. The volume descriptor sits at offset `0x10000` and
starts with the magic `MICROSOFT*XBOX*MEDIA`.

| File | What it is |
| --- | --- |
| `.iso` | Often a Redump / full DVD image. ISO9660 `CD001` is at `0x8001`; a valid Xbox dump also carries XDVDFS at `0x10000`. |
| `.xiso.iso` | Trimmed XISO produced by extract-xiso. XDVDFS starts at the beginning of the file (descriptor still at `0x10000`). |
| `.cso` | Optional CISO compressed image. Stellar NetISO can stream CSO. |

Recommended workflow:

1. Dump or obtain a Redump-style `.iso` of a disc you own.
2. Optionally convert it with RetroNAS *Install* > *extract-xiso*:

   ```
   extract-xiso -c "Halo (USA).iso"
   ```

   Name the result `Halo (USA).xiso.iso` so the validator and listing stay clear.
3. Copy the file to `/data/retronas/xbox/netiso/`.
4. Validate:

   ```
   /opt/retronas/bin/retronas-stellar-netiso validate
   /opt/retronas/bin/retronas-stellar-netiso validate "Halo (USA).xiso.iso"
   ```

The validator accepts `.iso` and `.xiso.iso` (and `.cso`). It checks:

- the file stays inside the library
- the name uses a supported suffix
- XISO files contain `MICROSOFT*XBOX*MEDIA` at `0x10000`
- Redump / ISO9660 images contain `CD001` at `0x8001`
- CSO files start with `CISO`

A random file renamed to `.iso` fails validation.

## HTTP catalog

The systemd service `retronas-stellar-netiso.service` serves:

- `http://<retronas-ip>:8103/` HTML listing
- `http://<retronas-ip>:8103/index.json` machine-readable catalog
- `http://<retronas-ip>:8103/files/` Range-capable downloads
- `http://<retronas-ip>:8103/client-info` Stellar share settings

Stellar NetISO clients do **not** speak this HTTP API. Use it to list,
validate, and copy images from a PC. Override the port with
`retronas_xbox_stellar_netiso_http_port` in `retronas_vars.yml`, then run the
installer again.

## Helper CLI

```
/opt/retronas/bin/retronas-stellar-netiso status
/opt/retronas/bin/retronas-stellar-netiso list
/opt/retronas/bin/retronas-stellar-netiso validate
/opt/retronas/bin/retronas-stellar-netiso client-info
```

The RetroNAS menu calls `scripts/retronas-stellar-netiso.sh`, which execs the
same helper.

## Firewalld and multi-NIC

The installer opens firewalld service `retronas-xbox-stellar-netiso` on the
retro and modern zones (TCP 445, 139, and the HTTP catalog port). When
multi-NIC / VLAN lists are set, those zones bind every configured interface.
Re-run *Network* > *firewalld-zones* after changing NIC layout so the service
XML is present.

## Optional settings

```
#retronas_xbox_stellar_netiso_path: "/data/retronas/xbox/netiso"
#retronas_xbox_stellar_netiso_host: "0.0.0.0"
#retronas_xbox_stellar_netiso_http_port: 8103
#retronas_xbox_stellar_netiso_share: "xbox-netiso"
```

## Tests

```
tests/test-xbox-stellar-netiso.sh
scripts/maint/tests/test-firewalld-multinic.sh
```

## References

- [MakeMHz NetISO overview](https://support.makemhz.com/project-stellar/user-guide/netiso/overview)
- [StellarOS NetISO configuration](https://support.makemhz.com/project-stellar/user-guide/netiso/configuration)
- [Firmware 1.6.0 notes](https://makemhz.com/blogs/news/project-stellar-firmware-update-1-6-0)
- [stellar-attach](https://github.com/MakeMHz/stellar-attach)
