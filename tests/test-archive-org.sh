#!/bin/bash
#
# Offline tests for the archive.org share, plus a live FUSE/Samba check
# when those tools and /dev/fuse are present.
#
#   bash tests/test-archive-org.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
TPL="${REPO}/ansible/templates/install_archive_org"
PLAY="${REPO}/ansible/install_archive_org.yml"
PYTHON="${PYTHON:-python3}"

T="$(mktemp -d)"
LIVE=""
BLOCKED_IPS=""
cleanup() {
  if [ -n "${BLOCKED_IPS}" ]; then
    for ip in ${BLOCKED_IPS}; do
      sudo iptables -D OUTPUT -d "${ip}" -j DROP 2>/dev/null || true
    done
  fi
  if [ -n "${FIX_PID:-}" ]; then
    kill "${FIX_PID}" 2>/dev/null || true
  fi
  if [ -n "${WEB_PID:-}" ]; then
    kill "${WEB_PID}" 2>/dev/null || true
  fi
  if [ -n "${LIVE}" ] && mountpoint -q "${LIVE}/remote" 2>/dev/null; then
    sudo fusermount3 -uz "${LIVE}/remote" 2>/dev/null || sudo fusermount -uz "${LIVE}/remote" 2>/dev/null || true
  fi
  sudo rm -rf "${T}" 2>/dev/null || rm -rf "${T}"
}
trap cleanup EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1 ($2)"; fi; }

RN_ROOT="${T}/opt/retronas"
mkdir -p "${RN_ROOT}/bin" "${RN_ROOT}/scripts" "${RN_ROOT}/doc" \
         "${T}/etc/retronas" "${T}/share/archive-org"

render() {
  "${PYTHON}" - "$1" "$2" "${RN_ROOT}" "${3:-}" <<'PY'
import sys, json, jinja2
src, dest, root, extra = sys.argv[1:5]
ctx = dict(
    retronas_root=root,
    retronas_path="/data/retronas",
    retronas_user="retronas",
    retronas_group="retronas",
    archive_org_path="/data/retronas/archive-org",
    archive_org_host="0.0.0.0",
    archive_org_port=8129,
    archive_org_smb_port=4456,
    archive_org_conf="/etc/retronas/archive-org.conf",
    archive_org_items="/etc/retronas/archive-org-items.txt",
    archive_org_rclone_conf="/etc/retronas/archive-org-rclone.conf",
    archive_org_cache_max_size="512M",
    archive_org_cache_max_age="24h",
    archive_org_chunk_size="64k",
    archive_org_encrypt_modern=True,
)
if extra:
    ctx.update(json.loads(extra))
env = jinja2.Environment(undefined=jinja2.StrictUndefined, keep_trailing_newline=True, trim_blocks=True)
open(dest, "w").write(env.from_string(open(src).read()).render(**ctx))
PY
}

echo "== repo wiring"
check "playbook is valid YAML" '"${PYTHON}" -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "${PLAY}"'
check "install menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/install.json"'
check "archive_org menu is valid JSON" '"${PYTHON}" -c "import json,sys; json.load(open(sys.argv[1]))" "${REPO}/config/menu/archive_org.json"'
check "install.json has index 173 archive-org" \
  'grep -q "\"index\": \"173\"" "${REPO}/config/menu/install.json" && grep -q "archive-org" "${REPO}/config/menu/install.json"'
check "every installer template exists" '"${PYTHON}" -c "
import os, yaml
v = yaml.safe_load(open(\"${PLAY}\"))[0][\"vars\"]
need = [t[\"name\"] for t in v[\"templates\"]] + [n[\"name\"] + \".xml\" for n in v[\"firewalld_templates\"]]
missing = [n for n in need if not os.path.exists(\"${TPL}/\" + n + \".j2\")]
assert not missing, missing
assert os.path.exists(\"${REPO}/ansible/templates/install_firewalld-zones/services/retronas-archive-org.xml.j2\")
"'
check "docs mention setup, ZIP, DOS, RomM, Docker, and Mac limits" \
  'grep -q "8129" "${REPO}/doc/archive_org.md" && grep -q "ZIP" "${REPO}/doc/archive_org.md" && grep -q "Windows 9x" "${REPO}/doc/archive_org.md" && grep -q "RomM" "${REPO}/doc/archive_org.md" && grep -q "resource forks" "${REPO}/doc/archive_org.md" && grep -q "folder watcher" "${REPO}/doc/archive_org.md" && grep -q "rslave" "${REPO}/doc/archive_org.md" && grep -q "TinyCoreCurrent" "${REPO}/doc/archive_org.md"'
check "defaults mention ports 8129 and 4456" \
  'grep -q "retronas_archive_org_port: 8129" "${REPO}/ansible/retronas_vars.yml.default" && grep -q "retronas_archive_org_smb_port: 4456" "${REPO}/ansible/retronas_vars.yml.default"'
check "README documents the module" \
  'grep -q "Optional: archive.org share" "${REPO}/README.md" && grep -q "8129" "${REPO}/README.md" && grep -q "test-archive-org.sh" "${REPO}/README.md"'
check "starter list has FreeDOS and a Linux item" \
  'grep -q "freedos-kernel dos" "${TPL}/archive-org-items.txt.j2" && grep -q "TinyCoreCurrent linux" "${TPL}/archive-org-items.txt.j2" && grep -q "FD12FLOPPY dos" "${TPL}/archive-org-items.txt.j2"'
check "playbook does not change global Samba protocol settings" \
  '! grep -Eq "min protocol|lanman auth|ntlm auth" "${PLAY}"'
check "modern share requires SMB3 encryption and refuses guest" \
  'grep -q "smb encrypt = required" "${TPL}/retronas_archive_org.conf.j2" && grep -q "guest ok = no" "${TPL}/retronas_archive_org.conf.j2"'
check "dedicated Samba is SMB2 only" \
  'grep -q "server min protocol = SMB2" "${TPL}/archive-org-smb.conf.j2" && grep -q "lanman auth = no" "${TPL}/archive-org-smb.conf.j2"'

echo "== render helper"
render "${TPL}/retronas-archive-org.py.j2" "${T}/retronas-archive-org.py"
render "${TPL}/archive-org.sh.j2" "${T}/archive-org.sh"
render "${TPL}/archive-org-mount.sh.j2" "${T}/archive-org-mount.sh"
render "${TPL}/retronas-archive-org-mount.service.j2" "${T}/retronas-archive-org-mount.service"
render "${TPL}/retronas-archive-org.xml.j2" "${T}/retronas-archive-org.xml"
render "${TPL}/archive-org-smb.conf.j2" "${T}/archive-org-smb.conf"
chmod +x "${T}/retronas-archive-org.py" "${T}/archive-org.sh" "${T}/archive-org-mount.sh"
check "rendered helper compiles" '"${PYTHON}" -m py_compile "${T}/retronas-archive-org.py"'
check "mount unit uses 64k chunks and a bounded cache" \
  'grep -q "vfs-read-chunk-size" "${T}/archive-org-mount.sh" && grep -q "64k" "${T}/archive-org-mount.sh" && grep -q "512M" "${T}/archive-org-mount.sh" && grep -q "read-only" "${T}/archive-org-mount.sh"'
check "firewall XML opens 8129 and 4456" \
  'grep -q "port=\"8129\"" "${T}/retronas-archive-org.xml" && grep -q "port=\"4456\"" "${T}/retronas-archive-org.xml"'
check "dedicated smb.conf listens on 4456" \
  'grep -q "smb ports = 4456" "${T}/archive-org-smb.conf"'

# Local fixture server for metadata and downloads.
FIX="${T}/fixture"
mkdir -p "${FIX}/freedos-kernel/kernel/BIN" "${FIX}/TinyCoreCurrent" "${FIX}/FD12FLOPPY"
printf 'kernel-bytes-0123456789abcdef' > "${FIX}/freedos-kernel/kernel/BIN/KERNL86.SYS"
printf 'iso-bytes-abcdefghijklmnopqrstuvwxyz' > "${FIX}/TinyCoreCurrent/TinyCore-current.iso"
printf 'PK-zip-payload' > "${FIX}/FD12FLOPPY/FD12FLOPPY.zip"
"${PYTHON}" - "${FIX}" <<'PY' &
import hashlib, json, os, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
root = Path(sys.argv[1])

def listing(ident):
    files = []
    base = root / ident
    if not base.is_dir():
        return None
    for path in sorted(base.rglob("*")):
        if path.is_file():
            data = path.read_bytes()
            files.append({
                "name": str(path.relative_to(base)),
                "size": str(len(data)),
                "md5": hashlib.md5(data).hexdigest(),
                "sha1": hashlib.sha1(data).hexdigest(),
                "format": "ZIP" if path.suffix.lower()==".zip" else "Unknown",
                "source": "original",
            })
    return {"metadata": {"title": ident, "licenseurl": "https://example.invalid/license"}, "files": files}

class H(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        return
    def do_GET(self):
        if self.path.startswith("/metadata/"):
            ident = self.path.split("/", 2)[-1]
            data = listing(ident)
            if data is None:
                self.send_response(404); self.end_headers(); return
            body = json.dumps(data).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/download/"):
            rel = self.path[len("/download/"):]
            path = root / rel
            if not path.is_file():
                self.send_response(404); self.end_headers(); return
            data = path.read_bytes()
            rng = self.headers.get("Range")
            if rng and rng.startswith("bytes="):
                start = int(rng.split("=",1)[1].split("-",1)[0] or "0")
                chunk = data[start:]
                self.send_response(206)
                self.send_header("Content-Range", "bytes %s-%s/%s" % (start, len(data)-1, len(data)))
                data = chunk
            else:
                self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        self.send_response(404); self.end_headers()

httpd = ThreadingHTTPServer(("127.0.0.1", 0), H)
open("/tmp/archive-org-fixture-port", "w").write(str(httpd.server_address[1]))
httpd.serve_forever()
PY
FIX_PID=$!
sleep 0.3
FIX_PORT=$(cat /tmp/archive-org-fixture-port)

ROOT="${T}/share/archive-org"
ITEMS="${T}/etc/retronas/archive-org-items.txt"
CONF="${T}/etc/retronas/archive-org.conf"
cat > "${ITEMS}" <<'EOF'
freedos-kernel dos
TinyCoreCurrent linux
FD12FLOPPY dos
EOF
cat > "${CONF}" <<'EOF'
OLD_CLIENTS=no
ROMM=no
GUEST=yes
ENCRYPT_MODERN=yes
PORT=18129
SMB_PORT=4456
EOF

cli() {
  ARCHIVE_ORG_ROOT="${ROOT}" \
  ARCHIVE_ORG_CONF="${CONF}" \
  ARCHIVE_ORG_ITEMS="${ITEMS}" \
  ARCHIVE_ORG_RCLONE_CONF="${T}/rclone.conf" \
  ARCHIVE_ORG_METADATA_BASE="http://127.0.0.1:${FIX_PORT}/metadata" \
  ARCHIVE_ORG_DOWNLOAD_BASE="http://127.0.0.1:${FIX_PORT}/download" \
  ARCHIVE_ORG_SKIP_MOUNT=1 \
  ARCHIVE_ORG_PORT=18129 \
  "${PYTHON}" "${T}/retronas-archive-org.py" "$@"
}

echo "== validation and listing"
check "bad identifier is refused" '! cli add-item "../x" dos'
check "bad platform is refused" '! cli add-item gooditem "DOS!"'
check "path traversal keep is refused" '! cli keep freedos-kernel "../secret"'
check "refresh builds the share view" 'cli refresh > "${T}/refresh.json"'
check "share exposes the FreeDOS kernel file" 'test -L "${ROOT}/share/freedos-kernel/kernel/BIN/KERNL86.SYS"'
check "ZIP file gets an unpack-first note" 'test -f "${ROOT}/share/FD12FLOPPY/FD12FLOPPY.zip.UNPACK-FIRST.txt" && grep -q "does not stream" "${ROOT}/share/FD12FLOPPY/FD12FLOPPY.zip.UNPACK-FIRST.txt"'
check "rclone combine lists only allowed items" 'cli write-rclone >/dev/null && grep -q "freedos-kernel=ia:freedos-kernel" "${T}/rclone.conf" && grep -q "TinyCoreCurrent=ia:TinyCoreCurrent" "${T}/rclone.conf" && ! grep -q "ia:$" "${T}/rclone.conf"'

echo "== local copies"
check "keep one small file" 'cli keep freedos-kernel kernel/BIN/KERNL86.SYS'
check "kept file matches fixture bytes" 'grep -q "kernel-bytes-0123456789abcdef" "${ROOT}/local/freedos-kernel/kernel/BIN/KERNL86.SYS"'
check "module marker exists" 'test -f "${ROOT}/local/freedos-kernel/kernel/BIN/KERNL86.SYS.retronas-archive-org-copy"'
check "share prefers the local copy" 'test "$(readlink -f "${ROOT}/share/freedos-kernel/kernel/BIN/KERNL86.SYS")" = "${ROOT}/local/freedos-kernel/kernel/BIN/KERNL86.SYS"'
check "share links stay relative" 'readlink "${ROOT}/share/freedos-kernel/kernel/BIN/KERNL86.SYS" | grep -qv "^/"'
printf 'user-owned' > "${ROOT}/local/freedos-kernel/kernel/BIN/USER.SYS"
check "remove refuses a copy this module did not make" '! cli remove-copy freedos-kernel kernel/BIN/USER.SYS'
check "remove deletes a module copy" 'cli remove-copy freedos-kernel kernel/BIN/KERNL86.SYS && test ! -f "${ROOT}/local/freedos-kernel/kernel/BIN/KERNL86.SYS"'
check "user file is still present" 'test -f "${ROOT}/local/freedos-kernel/kernel/BIN/USER.SYS"'

echo "== RomM rules"
check "RomM view stays empty while off" 'cli refresh >/dev/null && test -z "$(find "${ROOT}/romm/roms" -type l 2>/dev/null)"'
check "enable RomM view" 'cli romm on'
check "streamed Linux item is exposed to RomM" 'test -L "${ROOT}/romm/roms/linux/TinyCoreCurrent/TinyCore-current.iso"'
check "streamed DOS item is not exposed to RomM" 'test ! -e "${ROOT}/romm/roms/dos/freedos-kernel/kernel/BIN/KERNL86.SYS"'
check "full local DOS copy can be exposed to RomM" 'cli keep freedos-kernel kernel/BIN/KERNL86.SYS && cli keep freedos-kernel >/dev/null; cli refresh >/dev/null; test -L "${ROOT}/romm/roms/dos/freedos-kernel/kernel/BIN/KERNL86.SYS"'
check "disable RomM view" 'cli romm off && test -z "$(find "${ROOT}/romm/roms" -type l 2>/dev/null)"'

echo "== offline failure"
check "offline refresh uses saved listings" 'ARCHIVE_ORG_OFFLINE=1 cli refresh > "${T}/offline.json" && grep -q "freedos-kernel" "${T}/offline.json"'

echo "== web page and CSRF"
ARCHIVE_ORG_ROOT="${ROOT}" ARCHIVE_ORG_CONF="${CONF}" ARCHIVE_ORG_ITEMS="${ITEMS}" \
ARCHIVE_ORG_METADATA_BASE="http://127.0.0.1:${FIX_PORT}/metadata" \
ARCHIVE_ORG_DOWNLOAD_BASE="http://127.0.0.1:${FIX_PORT}/download" \
ARCHIVE_ORG_SKIP_MOUNT=1 \
  "${PYTHON}" "${T}/retronas-archive-org.py" serve >/tmp/archive-org-web.log 2>&1 &
WEB_PID=$!
sleep 0.4
# The helper serve() uses cfg.host/cfg.port. Conf sets PORT=18129. Host default is 0.0.0.0 from template.
check "status page loads" 'curl -sf "http://127.0.0.1:18129/" | grep -q "archive.org share"'
check "ZIP note is on the page" 'curl -sf "http://127.0.0.1:18129/" | grep -q "does not stream"'
check "POST without token is refused" 'curl -s -o /dev/null -w "%{http_code}" -X POST --data "id=freedos-kernel" "http://127.0.0.1:18129/keep" | grep -q 403'
TOKEN="$("${PYTHON}" -c "print(open('${ROOT}/state/web-token').read().strip())")"
check "POST with token is accepted" 'curl -sf -X POST --data "token=${TOKEN}&id=TinyCoreCurrent&file=TinyCore-current.iso" "http://127.0.0.1:18129/keep" | grep -q "Full local copy saved"'
kill "${WEB_PID}" 2>/dev/null || true
wait "${WEB_PID}" 2>/dev/null || true

echo "== uninstall leaves local copies"
check "uninstall reports local copies stay" 'cli uninstall | grep -q "left alone" && test -f "${ROOT}/local/freedos-kernel/kernel/BIN/KERNL86.SYS"'

echo "== live fuse and samba"
if [ "${ARCHIVE_ORG_LIVE:-}" != "1" ]; then
  skip "live FUSE/Samba check runs when ARCHIVE_ORG_LIVE=1"
elif [ -e /dev/fuse ] && command -v rclone >/dev/null && command -v smbd >/dev/null && command -v smbclient >/dev/null; then
  LIVE="${T}/live"
  # mktemp creates a 0700 directory. Samba guest access runs as nobody and
  # must be able to traverse the test path.
  chmod 755 "${T}"
  mkdir -p "${LIVE}/remote" "${LIVE}/cache" "${LIVE}/share" "${LIVE}/local" "${LIVE}/state"
  cat > "${LIVE}/items.txt" <<'EOF'
freedos-kernel dos
TinyCoreCurrent linux
EOF
  cat > "${LIVE}/rclone.conf" <<'EOF'
[ia]
type = internetarchive

[archiveorg]
type = combine
upstreams = freedos-kernel=ia:freedos-kernel TinyCoreCurrent=ia:TinyCoreCurrent
EOF
  if sudo -n true 2>/dev/null; then
    sudo mkdir -p "${LIVE}/remote"
    sudo rclone mount archiveorg: "${LIVE}/remote" \
      --config "${LIVE}/rclone.conf" --read-only --allow-other \
      --vfs-cache-mode full --vfs-cache-max-size 64M --vfs-cache-max-age 1h \
      --vfs-read-chunk-size 64k --vfs-read-chunk-size-limit 1M \
      --vfs-read-ahead 64k --buffer-size 64k \
      --timeout 8s --contimeout 4s --retries 1 --low-level-retries 1 \
      --cache-dir "${LIVE}/cache" --daemon --daemon-timeout 40s
    if mountpoint -q "${LIVE}/remote"; then
      ok "rclone mount is active"
      check "only listed items are visible" 'test -d "'"${LIVE}"'/remote/freedos-kernel" && test -d "'"${LIVE}"'/remote/TinyCoreCurrent" && test ! -e "'"${LIVE}"'/remote/not-listed"'
      ISO="${LIVE}/remote/TinyCoreCurrent/TinyCore-current.iso"
      START=$(date +%s%N)
      dd if="${ISO}" of="${LIVE}/mid.bin" bs=65536 skip=32 count=1 status=none
      END=$(date +%s%N)
      FIRST_MS=$(( (END-START)/1000000 ))
      # du -sb reports the sparse file's apparent size. Allocated blocks show
      # how much archive.org data was actually stored.
      CACHE_BYTES=$(sudo du -s -B1 "${LIVE}/cache" | awk '{print $1}')
      ISO_BYTES=$(stat -c%s "${ISO}")
      check "middle range read returned 64KiB" 'test "$(stat -c%s "'"${LIVE}"'/mid.bin")" -eq 65536'
      check "only part of the ISO was cached" 'test "${CACHE_BYTES}" -gt 0 && test "${CACHE_BYTES}" -lt "${ISO_BYTES}"'
      START=$(date +%s%N)
      dd if="${ISO}" of="${LIVE}/mid2.bin" bs=65536 skip=32 count=1 status=none
      END=$(date +%s%N)
      SECOND_MS=$(( (END-START)/1000000 ))
      check "second range read matches the first" 'cmp -s "'"${LIVE}"'/mid.bin" "'"${LIVE}"'/mid2.bin"'
      echo "  info - first 64KiB read ${FIRST_MS} ms, second ${SECOND_MS} ms, cache ${CACHE_BYTES} of ${ISO_BYTES} bytes"
      check "write to the mount is refused" '! dd if=/dev/zero of="'"${LIVE}"'/remote/TinyCoreCurrent/nope.bin" bs=1 count=1 status=none'
      # dedicated samba on a high port
      mkdir -p "${LIVE}/share" "${LIVE}/local" "${LIVE}/state" "${LIVE}/romm" "${LIVE}/smb-private" "${LIVE}/smb-lock" "${LIVE}/smb-state" "${LIVE}/smb-cache" "${LIVE}/smb-pid" "${LIVE}/smb-ncalrpc"
      cat > "${LIVE}/items.txt" <<'EOF'
freedos-kernel dos
TinyCoreCurrent linux
EOF
      cat > "${LIVE}/module.conf" <<'EOF'
OLD_CLIENTS=no
ROMM=no
GUEST=yes
ENCRYPT_MODERN=yes
PORT=18130
SMB_PORT=14456
EOF
      ARCHIVE_ORG_ROOT="${LIVE}" ARCHIVE_ORG_CONF="${LIVE}/module.conf" ARCHIVE_ORG_ITEMS="${LIVE}/items.txt" \
        ARCHIVE_ORG_SKIP_MOUNT=1 \
        "${PYTHON}" "${T}/retronas-archive-org.py" refresh >"${LIVE}/refresh.json"
      cat > "${LIVE}/smb.conf" <<EOF
[global]
   server min protocol = SMB2
   smb ports = 14456
   disable netbios = yes
   map to guest = Bad User
   guest account = nobody
   unix extensions = no
   allow insecure wide links = yes
   private dir = ${LIVE}/smb-private
   lock directory = ${LIVE}/smb-lock
   state directory = ${LIVE}/smb-state
   cache directory = ${LIVE}/smb-cache
   pid directory = ${LIVE}/smb-pid
   ncalrpc dir = ${LIVE}/smb-ncalrpc
   log file = ${LIVE}/smbd-file.log
[archive-org]
   path = ${LIVE}/share
   read only = yes
   guest ok = yes
   follow symlinks = yes
   wide links = yes
EOF
      # Start smbd in its own process group. Without that, smbd shutdown can
      # signal the test shell as well.
      sudo smbd --foreground --configfile="${LIVE}/smb.conf" >"${LIVE}/smbd.log" 2>&1 &
      SMB_PID=$!
      sleep 2
      if ! smbclient -p 14456 -N "//127.0.0.1/archive-org" -c "ls" >"${LIVE}/smb-ls.txt" 2>"${LIVE}/smb-ls.err"; then
        echo "  info - smbclient ls failed"
        cat "${LIVE}/smb-ls.err" || true
        cat "${LIVE}/smbd.log" || true
      fi
      check "smbclient can list the share" 'grep -q TinyCoreCurrent "'"${LIVE}"'/smb-ls.txt"'
      check "smbclient can read the small kernel file" 'smbclient -p 14456 -N "//127.0.0.1/archive-org" -c "get freedos-kernel/kernel/BIN/KERNL86.SYS '"${LIVE}"'/smb-kernel.sys" >/dev/null && test -s "'"${LIVE}"'/smb-kernel.sys"'
      check "share listing hides archive.org metadata files" \
        'smbclient -p 14456 -N "//127.0.0.1/archive-org" -c "cd TinyCoreCurrent; ls" > "'"${LIVE}"'/smb-iso-ls.txt" && grep -q TinyCore-current.iso "'"${LIVE}"'/smb-iso-ls.txt" && ! grep -q "_archive.torrent" "'"${LIVE}"'/smb-iso-ls.txt"'
      # smbclient cannot request a byte range. Read the cached middle through the
      # share symlink, which is the same path Samba follows.
      START=$(date +%s%N)
      dd if="${LIVE}/share/TinyCoreCurrent/TinyCore-current.iso" of="${LIVE}/share-mid.bin" bs=65536 skip=32 count=1 status=none
      END=$(date +%s%N)
      echo "  info - share middle 64KiB read $(( (END-START)/1000000 )) ms"
      check "share middle range matches the FUSE read" 'cmp -s "'"${LIVE}"'/mid.bin" "'"${LIVE}"'/share-mid.bin"'
      if command -v mount.cifs >/dev/null && sudo -n true 2>/dev/null; then
        sudo mkdir -p "${LIVE}/cifs"
        if sudo mount -t cifs "//127.0.0.1/archive-org" "${LIVE}/cifs" -o "port=14456,guest,ro,vers=3.0"; then
          START=$(date +%s%N)
          dd if="${LIVE}/cifs/TinyCoreCurrent/TinyCore-current.iso" of="${LIVE}/smb-mid.bin" bs=65536 skip=32 count=1 status=none
          END=$(date +%s%N)
          echo "  info - CIFS middle 64KiB read $(( (END-START)/1000000 )) ms"
          check "CIFS middle range matches the FUSE read" 'cmp -s "'"${LIVE}"'/mid.bin" "'"${LIVE}"'/smb-mid.bin"'
          sudo umount "${LIVE}/cifs" || sudo umount -l "${LIVE}/cifs" || true
        else
          skip "CIFS mount of the test share failed"
        fi
      else
        skip "mount.cifs is not available"
      fi
      check "smbclient write is refused" '! smbclient -p 14456 -N "//127.0.0.1/archive-org" -c "put '"${LIVE}"'/mid.bin write-test.bin"'
      if [ -f "${LIVE}/smb-pid/smbd.pid" ]; then
        SMBD_PID=$(sudo cat "${LIVE}/smb-pid/smbd.pid")
        if [ -n "${SMBD_PID}" ] && [ "${SMBD_PID}" != "$$" ] && tr '\0' ' ' < "/proc/${SMBD_PID}/cmdline" 2>/dev/null | grep -q smbd; then
          sudo kill "${SMBD_PID}" 2>/dev/null || true
        fi
      fi
      sleep 1
      check "helper keeps one small verified file" \
        'ARCHIVE_ORG_ROOT="'"${LIVE}"'" ARCHIVE_ORG_CONF="'"${LIVE}"'/module.conf" ARCHIVE_ORG_ITEMS="'"${LIVE}"'/items.txt" ARCHIVE_ORG_SKIP_MOUNT=1 "'"${PYTHON}"'" "'"${T}"'/retronas-archive-org.py" keep freedos-kernel kernel/BIN/KERNL86.SYS'
      MD5_GOT=$(md5sum "${LIVE}/local/freedos-kernel/kernel/BIN/KERNL86.SYS" | awk '{print $1}')
      MD5_WANT=$("${PYTHON}" -c "import json; d=json.load(open('${LIVE}/state/listings/freedos-kernel.json')); print([f['md5'] for f in d['files'] if f.get('name')=='kernel/BIN/KERNL86.SYS'][0])")
      check "small full local copy matches archive.org MD5" 'test "'"${MD5_GOT}"'" = "'"${MD5_WANT}"'"'
      if command -v iptables >/dev/null && sudo -n iptables -L OUTPUT -n >/dev/null 2>&1; then
        DL_HOST=$(curl -sI --max-time 15 "https://archive.org/download/TinyCoreCurrent/TinyCore-current.iso" | awk 'tolower($1)=="location:" {print $2}' | tr -d '\r' | awk -F/ '{print $3}')
        BLOCKED_IPS=$(
          for host in archive.org s3.us.archive.org ${DL_HOST}; do
            getent ahostsv4 "${host}" | awk '{print $1}'
          done | sort -u | tr '\n' ' '
        )
        for ip in ${BLOCKED_IPS}; do
          sudo iptables -I OUTPUT -d "${ip}" -j DROP
        done
        if dd if="${ISO}" of="${LIVE}/mid-down.bin" bs=65536 skip=32 count=1 status=none; then
          check "cached range still reads while archive.org is unreachable" 'cmp -s "'"${LIVE}"'/mid.bin" "'"${LIVE}"'/mid-down.bin"'
        else
          fail "cached range did not read while archive.org was unreachable"
        fi
        if timeout 20 dd if="${ISO}" of="${LIVE}/uncached.bin" bs=65536 skip=80 count=1 status=none; then
          fail "uncached range succeeded while archive.org was unreachable"
        else
          ok "uncached range fails while archive.org is unreachable"
        fi
        for ip in ${BLOCKED_IPS}; do
          sudo iptables -D OUTPUT -d "${ip}" -j DROP 2>/dev/null || true
        done
        BLOCKED_IPS=""
      else
        skip "iptables is not available to simulate an archive.org outage"
      fi
      sudo fusermount3 -u "${LIVE}/remote" || sudo fusermount -uz "${LIVE}/remote" || true
      check "local copy still readable after the mount is down" 'test -s "'"${LIVE}"'/local/freedos-kernel/kernel/BIN/KERNL86.SYS"'
    else
      skip "rclone mount did not become ready"
      sudo fusermount3 -uz "${LIVE}/remote" 2>/dev/null || true
    fi
  else
    skip "sudo is required for the live FUSE/Samba check"
  fi
else
  skip "FUSE, rclone, smbd, or smbclient is not available"
fi

kill "${FIX_PID}" 2>/dev/null || true
wait "${FIX_PID}" 2>/dev/null || true

echo
echo "Passed: ${PASS}  Failed: ${FAIL}  Skipped: ${SKIP}"
if [ "${FAIL}" -ne 0 ]; then
  exit 1
fi
exit 0
