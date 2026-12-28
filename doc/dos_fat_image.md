# In-VM DOS FAT Loop-Mount & Storage Permissions Doctor

EtherDFS (`ethersrv-linux`) and NetMount serve the RetroNAS `dos` folder to
MS-DOS and Windows 9x clients. Those servers need to see a **real local FAT
filesystem**. A common TrueNAS layout breaks that:

1. The NAS host mounts a FAT image.
2. The host exports `.../dos` over NFS.
3. The RetroNAS VM mounts that export at `/mnt/retronas/dos` or
   `{{ retronas_path }}/dos`.

Inside the VM the mount type is `nfs` / `nfs4`, not `vfat` / `msdos`.
`ethersrv-linux` cannot apply FAT semantics, and the directory is often
`root:root` mode `755`, so the RetroNAS user cannot write DOS files.

NFSv4-ACL TrueNAS exports add a second failure: files under
`{{ retronas_path }}` drift to `root` ownership even after a permissions fix.

This module keeps a sparse FAT image on the **VM disk** and loop-mounts it
**inside** the guest.

## Install

From the RetroNAS menu: **Install > dos-fat-image > Install/Configure**.

Or:

```
ansible-playbook /opt/retronas/ansible/install_dos_fat_image.yml
```

The installer:

- installs `dosfstools` on Debian / Ubuntu (including Debian 13 trixie)
- creates the image only when it does not already exist
- enables `retronas-dos-fat.service`
- installs `/opt/retronas/bin/retronas-dos-image` and
  `/opt/retronas/bin/retronas-storage-doctor`

If `dos` is currently an NFS mount, unmount that export first, then re-run
the installer.

## Defaults

| Setting | Default | Notes |
| --- | --- | --- |
| Image | `/var/lib/retronas/dos-fat.img` | Sparse file on the VM disk |
| Optional image | `{{ retronas_path }}/vhd/etherdfs.img` | Set `retronas_dos_use_vhd: true` |
| Mount | `{{ retronas_path }}/dos` | Override with `retronas_dos_mount_path` |
| Type | `fat16` | `fat32` for larger Win9x / DOS 7.1 images |
| Size | `2047M` | FAT16 maximum for MS-DOS 6.22 / EtherDFS 2 GiB |
| Mount fs | `vfat` | `msdos` is also allowed |
| Mount options | `uid={{ retronas_user }},gid={{ retronas_group }},umask=0002` | RetroNAS user has full read/write |

Optional `ansible/retronas_vars.yml` keys:

```
retronas_dos_image_path: "/var/lib/retronas/dos-fat.img"
retronas_dos_use_vhd: false
retronas_dos_mount_path: "/data/retronas/dos"
retronas_dos_fat_type: "fat16"
retronas_dos_fat_size: "2047M"
retronas_dos_fat_fstype: "vfat"
retronas_dos_fat_label: "RETRONAS"
```

FAT16 images must stay between `16M` and `2047M`. Use `fat32` when you need a
larger volume.

The installer never overwrites an existing image. To rebuild, unmount, move
the old file aside, then run `retronas-dos-image create`.

## Helpers

```
retronas-dos-image status|create|mount|unmount|check
retronas-storage-doctor check
retronas-storage-doctor mount-guide
retronas-storage-doctor fix-ownership            # dry-run
retronas-storage-doctor fix-ownership --dry-run
retronas-storage-doctor fix-ownership --apply
```

`fix-ownership` defaults to `--dry-run`. It changes ownership only when
`--apply` is passed. It skips `dos` (FAT uid/gid come from the loop-mount
options), `s3`, and read-only mounts.

## TrueNAS: VirtIO zvol (preferred)

A VirtIO disk attached to the RetroNAS VM keeps POSIX ownership and extended
attributes inside the guest. NFS is not involved.

1. On TrueNAS create a zvol large enough for the RetroNAS library.
2. Attach the zvol to the RetroNAS VM as a VirtIO disk (`virtio-blk` or
   `virtio-scsi`).
3. Inside the VM, identify the new disk (`lsblk`), create a filesystem, and
   mount it at `{{ retronas_path }}` (commonly `/data/retronas` or
   `/mnt/retronas`).

```
lsblk
sudo mkfs.ext4 -L retronas /dev/vdb
sudo mkdir -p /data/retronas
sudo mount /dev/vdb /data/retronas
```

Add a matching `/etc/fstab` line, then set the RetroNAS top-level directory
if needed. Format **ext4** or **XFS**, not FAT, for the main library. FAT is
only for the DOS loop image.

4. Install this module. The FAT image lives on the VM (default
   `/var/lib/retronas/dos-fat.img`) and is mounted at `{{ retronas_path }}/dos`.

Netatalk resource forks and Samba `vfs_fruit` metadata work on ext4/XFS user
xattrs. They do not work reliably through a typical NFS export.

## TrueNAS: POSIX-ACL dataset with NFS mapall

Use this only when a VirtIO zvol is not possible.

1. Create a dataset whose **ACL type is POSIX**, not NFSv4.
2. Create an NFS share for that dataset.
3. Set **Maproot** / **Mapall User** to the RetroNAS user (`retronas`) and
   **Mapall Group** to `retronas`. Without mapall, the VM often sees
   `root:root`.
4. Mount the export inside the VM at `{{ retronas_path }}`.
5. Still loop-mount the DOS FAT image **inside** the VM. Do not mount a
   host-side FAT image and re-export `dos` over NFS.

NFSv4 ACL mode is the usual cause of ownership drift. If
`retronas-storage-doctor check` reports NFSv4 ACLs, switch the dataset to
POSIX ACLs or move the library onto a VirtIO zvol.

## EtherDFS and NetMount

After the image is mounted:

```
findmnt {{ retronas_path }}/dos
# TARGET                  SOURCE                         FSTYPE OPTIONS
# /data/retronas/dos      /dev/loopN                     vfat   ...uid=...,gid=...,umask=0002
```

Then install or restart EtherDFS and/or NetMount. Both should use the same
`dos` folder. Copy DOS games into that folder as the RetroNAS user (Samba,
SFTP, or the local shell). The files land on the FAT image.

MS-DOS 6.22 clients should stay on FAT16 at or below 2047M. Windows 98 /
DOS 7.1 can use a FAT32 image.

## Troubleshooting dataset permissions

Run:

```
/opt/retronas/bin/retronas-storage-doctor check
```

Typical findings:

| Symptom | Cause | What to do |
| --- | --- | --- |
| `dos` is `nfs` / `nfs4` | Host FAT image re-exported over NFS | Unmount the NFS `dos` export; loop-mount the image in the VM |
| `dos` is `root:root` `755` | NFS mapall missing, or a plain directory on an NFS dataset | Use the in-VM loop mount; fix the parent share with mapall or a VirtIO zvol |
| Many `root`-owned files under `{{ retronas_path }}` | NFSv4 ACL export, or copies done as root | Prefer VirtIO or POSIX + mapall; then `fix-ownership --dry-run` and `--apply` |
| Netatalk xattr probe fails | NFS without xattr support, or `nouser_xattr` | Put the library on a local filesystem |
| RetroNAS user cannot write `dos` | Image not mounted, or mounted without `uid=`/`gid=` | `retronas-dos-image check` and restart `retronas-dos-fat` |
| Installer refuses to mount | `dos` is not empty | Move files aside, or `retronas-dos-image mount --migrate` |

`fix-ownership --apply` runs `chown retronas:retronas` on root-owned paths
outside `dos` and `s3`. Review the dry-run list first. It does not rewrite
FAT files; remount the image if `dos` ownership is wrong.

## Tests

```
tests/test-dos-fat-image.sh
```

The suite is offline: template / YAML / JSON syntax, `ansible-playbook
--syntax-check`, doctor dry-run checks, ownership-drift detection in a
temporary directory, and FAT image option validation. Loop-mounting is not
required.
