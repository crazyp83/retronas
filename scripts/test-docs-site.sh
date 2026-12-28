#!/bin/bash
#
# Offline tests for the GitHub Pages catalog, SEO tags, and README banner.
# No network, GitHub Pages deploy, or RetroNAS install is required.
#
#   scripts/test-docs-site.sh
#
# The checks are passed to check() as strings on purpose.
# shellcheck disable=SC2016,SC2034
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
PYTHON="${PYTHON:-python3}"
MENU="${REPO}/config/menu/install.json"
CATALOG="${REPO}/docs/modules.json"
INDEX="${REPO}/docs/index.html"
SITEMAP="${REPO}/docs/sitemap.xml"
ROBOTS="${REPO}/docs/robots.txt"
WORKFLOW="${REPO}/.github/workflows/pages.yml"
GENERATOR="${REPO}/scripts/build-docs-catalog.py"
README="${REPO}/README.md"

PASS=0
FAIL=0
SKIP=0
ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "  skip - $1"; }
check() {
  if eval "$2"; then
    ok "$1"
  else
    fail "$1 ($2)"
  fi
}

echo "== generator"
check "generator script exists" '[ -f "${GENERATOR}" ]'
check "generator runs cleanly" '"${PYTHON}" "${GENERATOR}" >/dev/null'
check "modules.json was written" '[ -s "${CATALOG}" ]'

MENU_COUNT="$("${PYTHON}" - "${MENU}" <<'PY'
import json, sys
items = json.load(open(sys.argv[1], encoding="utf-8"))["menu"]["items"]
count = 0
for item in items:
    title = (item.get("title") or "").strip().lower()
    command = (item.get("command") or "").strip()
    if title == "back" or command == "EXIT_OK":
        continue
    count += 1
print(count)
PY
)"
CATALOG_COUNT="$("${PYTHON}" - "${CATALOG}" <<'PY'
import json, sys
print(json.load(open(sys.argv[1], encoding="utf-8"))["count"])
PY
)"
CATALOG_LEN="$("${PYTHON}" - "${CATALOG}" <<'PY'
import json, sys
print(len(json.load(open(sys.argv[1], encoding="utf-8"))["modules"]))
PY
)"

check "install.json has 160+ installable modules" '[ "${MENU_COUNT}" -ge 160 ]'
check "catalog count matches install.json" '[ "${CATALOG_COUNT}" = "${MENU_COUNT}" ]'
check "catalog modules length matches count" '[ "${CATALOG_LEN}" = "${CATALOG_COUNT}" ]'
check "generator --check prints the same count" \
  '[ "$("${PYTHON}" "${GENERATOR}" --check)" = "${MENU_COUNT}" ]'
check "catalog records source menu path" \
  'grep -q "config/menu/install.json" "${CATALOG}"'
check "catalog includes landisc, resfork, romm, and install-hub" \
  'grep -q "\"id\": \"landisc\"" "${CATALOG}" && grep -q "\"id\": \"resfork\"" "${CATALOG}" && grep -q "\"id\": \"romm_cifs\"" "${CATALOG}" && grep -q "\"id\": \"install_hub\"" "${CATALOG}"'

echo "== SEO landing page"
check "docs/index.html exists" '[ -f "${INDEX}" ]'
check "canonical URL is the GitHub Pages site" \
  'grep -q "rel=\"canonical\" href=\"https://crazyp83.github.io/retronas/\"" "${INDEX}"'
check "meta description is present" \
  'grep -q "name=\"description\"" "${INDEX}"'
check "OpenGraph title, url, and image tags exist" \
  'grep -q "property=\"og:title\"" "${INDEX}" && grep -q "property=\"og:url\"" "${INDEX}" && grep -q "property=\"og:image\"" "${INDEX}"'
check "Twitter Card tags exist" \
  'grep -q "name=\"twitter:card\"" "${INDEX}" && grep -q "name=\"twitter:title\"" "${INDEX}"'
check "JSON-LD SoftwareApplication is present" \
  'grep -q "application/ld+json" "${INDEX}" && grep -q "\"@type\": \"SoftwareApplication\"" "${INDEX}"'
check "JSON-LD points at the fork and upstream" \
  'grep -q "https://github.com/crazyp83/retronas" "${INDEX}" && grep -q "https://github.com/retronas/retronas" "${INDEX}"'
check "page links LanDisc and ResFork companion repos" \
  'grep -q "https://github.com/CraZyP-industries/landisc" "${INDEX}" && grep -q "https://github.com/CraZyP-industries/resfork" "${INDEX}"'
check "page has searchable catalog controls" \
  'grep -q "id=\"module-search\"" "${INDEX}" && grep -q "id=\"category-filters\"" "${INDEX}" && grep -q "modules.json" "${REPO}/docs/app.js"'
check "Quick Start covers Debian, TrueNAS, Unraid/Synology/OMV, and appliance" \
  'grep -q "Debian VM" "${INDEX}" && grep -q "TrueNAS" "${INDEX}" && grep -q "Unraid" "${INDEX}" && grep -q "Synology" "${INDEX}" && grep -q "OpenMediaVault" "${INDEX}" && grep -q "Standalone appliance" "${INDEX}"'
check "static assets exist" \
  '[ -f "${REPO}/docs/styles.css" ] && [ -f "${REPO}/docs/app.js" ] && [ -f "${REPO}/docs/assets/retronas-logo.png" ] && [ -f "${REPO}/docs/.nojekyll" ]'

echo "== sitemap and robots"
check "robots.txt exists" '[ -f "${ROBOTS}" ]'
check "robots.txt allows crawl and names the sitemap" \
  'grep -q "User-agent: \*" "${ROBOTS}" && grep -q "Allow: /" "${ROBOTS}" && grep -q "Sitemap: https://crazyp83.github.io/retronas/sitemap.xml" "${ROBOTS}"'
check "sitemap.xml exists" '[ -f "${SITEMAP}" ]'
check "sitemap.xml lists the Cockpit docs page" \
  'grep -q "https://crazyp83.github.io/retronas/cockpit.html" "${SITEMAP}"'
check "Cockpit docs page exists" '[ -f "${REPO}/docs/cockpit.html" ]'
check "sitemap.xml is well-formed and lists the canonical URL" \
  '"${PYTHON}" - "${SITEMAP}" <<'"'"'PY'"'"'
import sys
import xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
ns = {"sm": "http://www.sitemaps.org/schemas/sitemap/0.9"}
locs = [el.text for el in root.findall("sm:url/sm:loc", ns)]
assert "https://crazyp83.github.io/retronas/" in locs
PY'

echo "== Pages workflow"
check "pages.yml exists" '[ -f "${WORKFLOW}" ]'
check "pages.yml is valid YAML" \
  '"${PYTHON}" - "${WORKFLOW}" <<'"'"'PY'"'"'
import sys, yaml
data = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
assert data["name"]
assert "jobs" in data
PY'
check "pages.yml deploys docs on testing or main" \
  'grep -q "testing" "${WORKFLOW}" && grep -q "main" "${WORKFLOW}" && grep -q "actions/upload-pages-artifact" "${WORKFLOW}" && grep -q "actions/deploy-pages" "${WORKFLOW}" && grep -q "path: docs" "${WORKFLOW}"'

echo "== README banner"
check "README has the fork What's New section" \
  'grep -q "What.s New in This Active Fork" "${README}" && grep -q "crazyp83/retronas" "${README}"'
check "README credits upstream and notes an independent fork" \
  'grep -q "retronas/retronas" "${README}" && grep -qi "independent personal fork" "${README}"'
check "README Quick Start uses the testing branch" \
  'grep -q "crazyp83/retronas.git" "${README}" && grep -q -- "-b testing" "${README}"'
check "README links the Pages site and companion repos" \
  'grep -q "https://crazyp83.github.io/retronas/" "${README}" && grep -q "https://github.com/CraZyP-industries/landisc" "${README}" && grep -q "https://github.com/CraZyP-industries/resfork" "${README}"'
check "README highlights the requested fork features" \
  'grep -q "Update Hub" "${README}" && grep -q "NetBoot" "${README}" && grep -q "WPAD" "${README}" && grep -q "TrueNAS" "${README}" && grep -q "MiSTer Cloud Saves" "${README}" && grep -q "RomM" "${README}" && grep -q "LanDisc" "${README}" && grep -q "ResFork" "${README}"'

echo "== shellcheck"
if command -v shellcheck >/dev/null 2>&1; then
  check "shellcheck scripts/test-docs-site.sh" \
    'shellcheck -x "${REPO}/scripts/test-docs-site.sh"'
else
  skip "shellcheck is not installed"
fi

echo
echo "Passed: ${PASS}  Failed: ${FAIL}  Skipped: ${SKIP}"
if [ "${FAIL}" -ne 0 ]; then
  exit 1
fi
exit 0
