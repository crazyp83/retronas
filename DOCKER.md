# RetroNAS on Docker

This fork can run RetroNAS as a systemd-based Debian 13 container on macOS, Linux, Windows, and NAS hosts. Bare-metal and VM installs are unchanged.

RetroNAS is a collection of installers for retro file-sharing services. The container therefore runs `systemd` as PID 1 so the existing `retronas.sh` menu, Ansible service modules, and `systemctl` actions keep working.

## Requirements

- Docker Engine 24+ with Compose v2, Docker Desktop, or OrbStack
- About 2 GB of disk for the image, plus space for ROMs
- Permission to run a privileged container (needed for systemd and several RetroNAS modules)

Apple Silicon Macs and x86_64 Linux/NAS hosts both work: the image builds for `linux/arm64` and `linux/amd64`.

## Quick start

```bash
git clone https://github.com/crazyp83/retronas.git
cd retronas
git checkout cursor/docker-support-72f8
docker compose up -d --build
docker compose exec -it retronas retronas
```

After this branch is merged into `testing`, `git checkout testing` is enough.

On first launch of `retronas`, read the security terms and type `AGREE`. Then use **Config** and **Modules** as on a normal install.

The container stays running in the background. Open the menu again with the same `docker compose exec` command.

### macOS (iMac, Apple Silicon or Intel)

1. Install [Docker Desktop](https://www.docker.com/products/docker-desktop/) or [OrbStack](https://orbstack.dev/).
2. Start Docker, then run the quick-start commands in Terminal.
3. Prefer the default bridge Compose file. macOS guests other machines through published ports.

If macOS File Sharing already uses TCP 445, either turn File Sharing off or set `RETRONAS_SMB_PORT` to a free host port. Retro clients almost always expect 445, so a free 445 is strongly preferred.

Copy ROMs into the data volume:

```bash
docker cp ./my-roms/. retronas:/data/retronas/roms/
```

Or bind-mount a folder from the Mac by editing `docker-compose.yml`:

```yaml
volumes:
  - /Users/YOU/RetroNAS:/data/retronas
```

Virtiofs/osxfs mounts can be slower than a named volume and may need a matching `RETRONAS_UID` / `RETRONAS_GID`.

### Linux

```bash
sudo docker compose up -d --build
sudo docker compose exec -it retronas retronas
```

For the closest match to a bare-metal RetroNAS, use host networking:

```bash
sudo docker compose -f docker-compose.yml -f docker-compose.host.yml up -d --build
```

Host networking publishes every RetroNAS service on the host addresses and avoids port maps. Stop any host Samba/NFS/AFP daemons that already own those ports.

### Windows

Use Docker Desktop with the WSL2 backend, then run the same Compose commands from PowerShell or Windows Terminal. Keep ROM data in a named volume or a WSL2 filesystem path for usable performance.

### NAS hosts (TrueNAS SCALE, Unraid, Synology, and similar)

1. Copy this repository onto the NAS or build the image on another machine.
2. Map a dataset or share to `/data/retronas`.
3. Use host networking when the NAS Docker UI allows it (`docker-compose.host.yml`).
4. Set `RETRONAS_UID` and `RETRONAS_GID` to the NAS share owner if bind-mount permissions require it.

If the NAS already runs SMB on 445, RetroNAS Samba inside a bridge container cannot also bind host 445. Use host networking only after stopping or isolating the NAS SMB service, or keep RetroNAS on a dedicated VM.

## Running RetroNAS

| Task | Command |
| --- | --- |
| Start | `docker compose up -d` |
| Menu | `docker compose exec -it retronas retronas` |
| Menu without git updates | `docker compose exec -it retronas /opt/retronas/retronas.sh -g` |
| Shell | `docker compose exec -it retronas bash` |
| Logs | `docker compose logs -f retronas` |
| Stop | `docker compose stop` |
| Remove containers, keep data | `docker compose down` |

`/opt/retronas` is the RetroNAS install. `/data/retronas` is the default ROM/BIOS/save directory. `/mnt/retronas` is a symlink to that directory for older notes that used the `/mnt` path.

## Persistent data

| Volume | Container path | Contents |
| --- | --- | --- |
| `retronas-data` | `/data/retronas` | ROMs, BIOS, saves, RetroNAS profiles |
| `retronas-etc` | `/opt/retronas/etc` | Agreement flag and local RetroNAS settings |
| `retronas-log` | `/opt/retronas/log` | Ansible and RetroNAS logs |
| `retronas-cache` | `/opt/retronas/cache` | Ansible fact cache |
| `retronas-state` | `/var/lib/retronas-docker` | Saved vars, package list, `/etc` overlay, Samba state |

On shutdown the container snapshots installed packages and service config. After `docker compose down && docker compose up -d`, restore puts those modules back. Keep the named volumes unless you intend to wipe the install.

If you run *Install Documentation* inside the container, the wiki copy in `/opt/retronas/doc` is saved with the snapshot (`retronas-doc.tgz`) and put back on recreate. Nothing is cloned at image build time, only what you installed is kept. Removing `/opt/retronas/doc` drops the saved copy at the next snapshot.

Scripts that module installers render into `/opt/retronas/scripts` (for example `romimport.sh`), and everything in `/opt/retronas/bin` (such as `igir` and the SMDB clone), plus `/opt/retronas/config/installed.json`, are saved the same way (`retronas-rendered.tgz`). They are not in the image, so without this they would vanish on recreate. Files the image tracks in git (`scripts/static`, `scripts/patch`, ...) are never saved or overwritten, so a rebuilt image keeps its own versions. Uninstalling a module drops its files from the saved copy at the next snapshot.

## Environment variables

Copy `docker/compose.env.example` to `.env` to customise Compose.

| Variable | Default | Purpose |
| --- | --- | --- |
| `TZ` | `UTC` | Container timezone |
| `RETRONAS_USER` | `retronas` | Service user (`pi` is valid if you want the old Raspberry Pi name) |
| `RETRONAS_GROUP` | `retronas` | Service group |
| `RETRONAS_UID` / `RETRONAS_GID` | image defaults | Match a bind-mounted share owner |
| `RETRONAS_PATH` | `/data/retronas` | Top-level data directory |
| `RETRONAS_PASSWORD` | unset | Optional runtime password for the service user |
| `RETRONAS_SMB_PORT` | `445` | Host port mapped to Samba in bridge mode |
| `RETRONAS_DOCKER_GITOPS` | `0` | Allow `retronas.sh` to `git pull` inside the container |
| `RETRONAS_FORCE_ENV` | `0` | Re-apply user/path env vars on every start |

Do not commit a real `RETRONAS_PASSWORD`. Set it only in the local environment or a private `.env`.

## Networking

**Bridge (default)** maps selected TCP/UDP ports to the host. This is the mode that works on Docker Desktop for Mac and Windows.

Published defaults: 21, 69/udp, 80, 111, 137/udp, 138/udp, 139, 443, 445, 548, 873, 2049, 2049/udp, 9090.

**Host networking** (`docker-compose.host.yml`) attaches the container to the host network stack. Use it on Linux and NAS systems when retro clients need broadcasts, extra ports, or protocols that do not survive NAT.

**macvlan / ipvlan** can give the container its own LAN address. Create that Docker network yourself, then attach the `retronas` service to it. This is the usual workaround when the host already owns port 445.

Docker Desktop host networking is limited and differs by version. Treat bridge + published ports as the supported Mac/Windows path.

## Updating

The supported update is a rebuild from this repository:

```bash
git pull
docker compose up -d --build
```

`retronas.sh` skips `git pull` inside Docker unless `RETRONAS_DOCKER_GITOPS=1`. In-container git updates can drift from the image and are not required.

After an image update, open the menu and re-run any module installer that reports a missing service. The state volume restores packages when possible, then the menu remains the source of truth.

## Limitations

Docker is a practical way to run RetroNAS without dedicating a PC or VM, and some modules still expect a full machine:

- Host firewall, Wi-Fi access point, DHCP, and NIC renaming tools manage the host network and usually do not belong in a container.
- EtherDFS and other layer-2 protocols need a real or macvlan interface on the LAN.
- Kernel modules, USB gadget devices, and some FUSE/NBD workflows need extra device passthrough.
- Cockpit on port 9090 works only if that port is free and published.
- A NAS that already serves SMB/NFS on the standard ports will conflict with a bridge-mode RetroNAS container.
- Bridge mode (the default) only publishes fixed ports, so these do not work through the published ports. Use host networking or macvlan for them:
  - **TFTP**: the data reply comes from a random UDP port, which does not survive NAT.
  - **Passive FTP**: ProFTPD picks a random data port that is not published. Active FTP clients are not affected on a LAN, but passive clients (most modern ones) can log in and then fail to list or transfer.
  - **NFSv3**: `rpc.mountd` and `rpc.statd` use random ports. NFSv4 only needs 2049. The optional NFSv2 server serves MOUNT on 2049 as well, so it does not have this problem.
  - **Broadcast discovery** (NetBIOS name browsing, mDNS/Bonjour) only reaches the container's private bridge network.

Use a VM or bare metal when you need the full RetroNAS network-preset feature set.

## Security

RetroNAS protocols are intended for a private LAN. Do not publish this container to the internet. Privileged mode gives the container wide access to the Docker host; run it only on a machine you control.
