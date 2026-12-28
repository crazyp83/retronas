# mergerfs storage pooling

RetroNAS can pool two or more existing directories into one mountpoint with
[mergerfs](https://github.com/trapexit/mergerfs). Clients then see a single
tree. New files land on one branch according to the create policy. Existing
files stay on the branch that already holds them.

The default pool mountpoint is `/mnt/retronas-pool`. The installer does not
change `retronas_path` (usually `/data/retronas`) and refuses to mount over
that path unless you set `retronas_mergerfs_allow_retronas_path: true`.

## Install

1. Mount or create each source branch first. A branch is a normal directory
   on a local disk, an NFS export, or a virtiofs share.
2. Set the branch list in `ansible/retronas_vars.yml`:

```yaml
retronas_mergerfs_branches:
  - /mnt/disk1
  - /mnt/disk2
retronas_mergerfs_mountpoint: "/mnt/retronas-pool"
```

3. Run **Install > mergerfs > Install**.
4. Point Samba, NFS, or other RetroNAS modules at the pool only after the
   pool is mounted and you have copied or moved the data you want to share.

Debian 13 (trixie) and current Ubuntu releases ship the `mergerfs` package.
The installer also installs `fuse3` and enables `user_allow_other` in
`/etc/fuse.conf` without rewriting unrelated lines.

## Defaults

| Setting | Default | Why |
| --- | --- | --- |
| `category.create` | `epmfs` | Existing path, most free space. A directory stays on one branch when it can. |
| `minfreespace` | `4G` | Create policies skip a branch with less than 4G free. |
| `ignorepponrename` | `true` | Rename stays on the same branch when path preservation would otherwise fail. |
| `cache.files` | `partial` | Usable page cache for mmap readers. |
| `dropcacheonclose` | `true` | Drop cached pages when the last writer closes the file. |
| `allow_other` | enabled | Other users, including the RetroNAS share user, can read the pool. |

Persistence defaults to a systemd `.mount` unit named from the mountpoint
(`retronas_mergerfs_persist: systemd`). Set `fstab` to write a managed block
in `/etc/fstab` instead. The installer replaces only that block
(`# BEGIN retronas-mergerfs` … `# END retronas-mergerfs`) and leaves every
other fstab line alone.

## Helper

```
/opt/retronas/bin/retronas-mergerfs status
/opt/retronas/bin/retronas-mergerfs branches
/opt/retronas/bin/retronas-mergerfs add-branch /mnt/disk3
/opt/retronas/bin/retronas-mergerfs remove-branch /mnt/disk3
/opt/retronas/bin/retronas-mergerfs remount
/opt/retronas/bin/retronas-mergerfs check-space
```

`validate` checks that every branch exists and that the pool cannot recurse
into its own mountpoint. The menu wrapper is
`/opt/retronas/scripts/retronas-mergerfs.sh`.

## Multi-drive and multi-dataset pools

- One branch per filesystem. Two directories on the same disk do not add
  capacity; mergerfs reports the shared free space once.
- Keep each RetroNAS collection on the pool only after every branch is
  mounted at boot. A missing branch hides the files that lived on it.
- `epmfs` needs the parent directory to exist on a branch before it will
  create a new file there. The first file of a new directory goes to the
  branch with the most free space.
- Do not put SnapRAID parity disks, the OS root filesystem, or a branch
  that already contains the mountpoint into the pool.

## TrueNAS NFS branches

Export one dataset per planned branch, for example `/mnt/tank/retronas-a`
and `/mnt/tank/retronas-b`. On RetroNAS mount them first, then list the
mountpoints as branches:

```
# /etc/fstab examples, not managed by this module
truenas:/mnt/tank/retronas-a  /mnt/truenas-a  nfs  defaults,_netdev,nofail  0  0
truenas:/mnt/tank/retronas-b  /mnt/truenas-b  nfs  defaults,_netdev,nofail  0  0
```

```yaml
retronas_mergerfs_branches:
  - /mnt/truenas-a
  - /mnt/truenas-b
```

Use `_netdev` so the NFS mounts come up before the pool. The systemd
`.mount` unit written by RetroNAS sets `RequiresMountsFor=` for each branch.
NFS should allow the RetroNAS host to write as the RetroNAS user. mergerfs
does not replace TrueNAS snapshots or replication; snapshot each dataset on
TrueNAS as usual.

## virtiofs branches

A VM can take each host directory as its own virtiofs tag, mount those tags
on the guest, and pool the guest mountpoints:

```
# guest fstab examples
retronas-a  /mnt/virtiofs-a  virtiofs  defaults  0  0
retronas-b  /mnt/virtiofs-b  virtiofs  defaults  0  0
```

```yaml
retronas_mergerfs_branches:
  - /mnt/virtiofs-a
  - /mnt/virtiofs-b
```

Give each virtiofs share a distinct host directory. Do not point a virtiofs
tag at the guest pool mountpoint, and do not pool a virtiofs share that
already contains `/mnt/retronas-pool`.

## Safety notes

- mergerfs is a union of directories, not RAID. A failed branch loses the
  files stored on that branch. Keep backups.
- The installer never formats a disk, never runs `mkfs`, and never deletes
  files on a branch.
- The recursion guard refuses a mountpoint that is a branch, sits inside a
  branch, or contains a branch.
- Branch paths cannot contain `:`, because mergerfs uses colon to separate
  branches.
- `allow_other` needs `user_allow_other` in `/etc/fuse.conf`. The installer
  enables that option and leaves the rest of the file unchanged.
- Mounting the pool on top of a non-empty directory hides the files already
  in that directory until the pool is unmounted. Use an empty mountpoint.
- After you change branches or policies, run `retronas-mergerfs remount` or
  the installer again.

Tests: `tests/test-mergerfs.sh`.
