# RetroNAS systemd-based image for linux/amd64 and linux/arm64.
# Build from the repository root:
#   docker build -t retronas:local .

FROM debian:trixie

ENV DEBIAN_FRONTEND=noninteractive \
    container=docker \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TERM=xterm-256color \
    RETRONAS_DOCKER=1 \
    RETRONAS_ROOT=/opt/retronas \
    RETRONAS_STATE_DIR=/var/lib/retronas-docker

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ansible \
        ca-certificates \
        dbus \
        dialog \
        git \
        iproute2 \
        iputils-ping \
        jq \
        less \
        locales \
        lynx \
        pandoc \
        procps \
        psmisc \
        python3 \
        python3-apt \
        sudo \
        systemd \
        systemd-sysv \
        tzdata \
    && rm -rf /var/lib/apt/lists/* \
    && sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen \
    && locale-gen

# Units that fail or hang in an unprivileged-looking container namespace.
RUN set -eux; \
    find /etc/systemd/system /lib/systemd/system -path '*.wants/*' \
        \( -name '*getty*' -o -name '*udev*' -o -name 'systemd-logind*' \) \
        -exec rm -f {} +; \
    systemctl mask \
        systemd-udevd.service \
        systemd-udev-trigger.service \
        systemd-udevd-kernel.socket \
        systemd-udevd-control.socket \
        systemd-modules-load.service \
        systemd-firstboot.service \
        systemd-logind.service \
        systemd-remount-fs.service \
        getty.target \
        console-getty.service \
        apt-daily.timer \
        apt-daily-upgrade.timer \
        man-db.timer; \
    systemctl set-default multi-user.target

COPY . /opt/retronas

RUN set -eux; \
    chmod a+x /opt/retronas/retronas.sh /opt/retronas/install_retronas.sh; \
    find /opt/retronas/dialog /opt/retronas/lib /opt/retronas/scripts /opt/retronas/docker \
        -type f -name '*.sh' -exec chmod a+x {} +; \
    cp /opt/retronas/dist/retronas /usr/local/bin/retronas; \
    chmod 0755 /usr/local/bin/retronas; \
    mkdir -p /opt/retronas/etc /opt/retronas/log /opt/retronas/cache /opt/retronas/bin \
        /data/retronas /mnt /var/lib/retronas-docker; \
    ln -sfn /data/retronas /mnt/retronas; \
    cp /opt/retronas/ansible/retronas_vars.yml.default /opt/retronas/ansible/retronas_vars.yml; \
    groupadd --gid 1000 retronas; \
    useradd --uid 1000 --gid retronas --create-home --shell /bin/bash retronas; \
    chown -R retronas:retronas /data/retronas; \
    install -m 0644 /opt/retronas/docker/retronas-docker-restore.service /etc/systemd/system/retronas-docker-restore.service; \
    install -m 0644 /opt/retronas/docker/retronas-docker-snapshot.service /etc/systemd/system/retronas-docker-snapshot.service; \
    systemctl enable retronas-docker-restore.service retronas-docker-snapshot.service; \
    git config --global --add safe.directory '*'; \
    if [ ! -d /opt/retronas/.git ]; then \
        git -C /opt/retronas init -b docker; \
        git -C /opt/retronas config user.name 'RetroNAS Docker'; \
        git -C /opt/retronas config user.email 'retronas-docker@localhost'; \
        git -C /opt/retronas add -A; \
        git -C /opt/retronas commit -m 'RetroNAS Docker image snapshot' >/dev/null; \
    fi

VOLUME ["/data/retronas", "/opt/retronas/etc", "/opt/retronas/log", "/opt/retronas/cache", "/var/lib/retronas-docker"]

STOPSIGNAL SIGRTMIN+3
EXPOSE 21 80 139 443 445 548 873 2049 9090

HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=5 \
    CMD ["/opt/retronas/docker/healthcheck.sh"]

ENTRYPOINT ["/opt/retronas/docker/entrypoint.sh"]
CMD ["/lib/systemd/systemd"]
