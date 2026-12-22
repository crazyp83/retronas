#!/bin/bash
#
# firewalld-zones-config.sh
#
# Assign network interfaces (physical NICs or VLANs, for example ens18, ens19, eth0.20) to the
# RetroNAS firewalld zones, for VMs and boxes with more than the two NICs of a Raspberry Pi:
#
#   retronas-retro    retro devices (DHCP, DNS, NTP, file shares)
#   retronas-modern   your normal LAN / internet side
#   retronas-mgmt     optional, ssh + cockpit only. Enabled when it has at least one interface
#
# The choices are written to retronas_vars.yml (retronas_net_retro_interfaces,
# retronas_net_modern_interfaces, retronas_net_mgmt_interfaces, retronas_net_mgmt_exclusive)
# and the firewalld zones playbook is re-run to apply them. That playbook also re-applies the
# firewall rules of every service that is already installed.
#
# Nothing is changed unless you confirm (or pass --yes / --apply).
#
# usage:
#   firewalld-zones-config.sh [menu]       interactive
#   firewalld-zones-config.sh list         live interfaces with their IPs and zones
#   firewalld-zones-config.sh show         the configured zone layout
#   firewalld-zones-config.sh set [--retro "a b"] [--modern "c"] [--mgmt "d"]
#                                [--exclusive | --no-exclusive] [--apply] [--allow-lockout] [--yes]
#   firewalld-zones-config.sh check ...    same options as set, only validate (nothing is written)
#   firewalld-zones-config.sh reset [--apply] [--yes]   back to the classic two NIC layout
#
# Interface lists are separated by spaces and/or commas. An option that is left out keeps its
# current value, an empty value ("") clears that zone (retro and modern then fall back to
# retronas_net_retro_interface / retronas_net_modern_interface).
#
# --exclusive: ssh and cockpit are ONLY open on the management interfaces. This is refused when it
# could lock you out (the interface of your current ssh session is not a management interface, or
# no management interface exists and has an IP), unless you pass --allow-lockout.
#
# Environment overrides (used by the tests): RN_CONFIG, RN_ANCFG, RN_ANDIR, RN_ANSIBLE_PLAYBOOK
#

set -u

_CONFIG="${RN_CONFIG:-/opt/retronas/config/retronas.cfg}"
if [ -r "${_CONFIG}" ]
then
  # shellcheck disable=SC1090
  source "${_CONFIG}"
fi
ANCFG="${RN_ANCFG:-${ANCFG:-/opt/retronas/ansible/retronas_vars.yml}}"
ANDIR="${RN_ANDIR:-${ANDIR:-/opt/retronas/ansible}}"
ANSIBLE_BIN="${RN_ANSIBLE_PLAYBOOK:-/usr/bin/ansible-playbook}"
set -u

IFNAME_RE='^[A-Za-z0-9_][A-Za-z0-9_.:-]{0,14}$'
ERRORS=0
WARNINGS=0
LOCKOUT=0
ASSUME_YES=0

err()  { echo "ERROR: $*" >&2; ERRORS=$((ERRORS+1)); }
warn() { echo "WARNING: $*" >&2; WARNINGS=$((WARNINGS+1)); }
lock() { echo "LOCKOUT RISK: $*" >&2; LOCKOUT=$((LOCKOUT+1)); }

#
# interface lists
#

# normalize "a, b  c" or '["a", "b"]' -> one unique interface name per line
normalize_list() {
  local IN="${1:-}"
  IN="${IN//[\[\]\"\'\,]/ }"
  local W SEEN=" "
  for W in ${IN}
  do
    case "${SEEN}" in *" ${W} "*) continue ;; esac
    SEEN="${SEEN}${W} "
    echo "${W}"
  done
}

# format "a b" -> ["a", "b"]
format_list() {
  local OUT="" W
  for W in "$@"
  do
    [ -n "${OUT}" ] && OUT="${OUT}, "
    OUT="${OUT}\"${W}\""
  done
  echo "[${OUT}]"
}

#
# retronas_vars.yml access
#

# prints the raw value of a key, empty when it is not set
get_var() {
  local KEY="$1"
  [ -r "${ANCFG}" ] || return 0
  sed -n -e "s/^${KEY}:[[:space:]]*//p" "${ANCFG}" | head -n1 | sed -e 's/[[:space:]]*#.*$//' -e 's/[[:space:]]*$//'
}

get_list() {
  normalize_list "$(get_var "$1")"
}

get_bool() {
  case "$(get_var "$1" | tr -d '"' | tr '[:upper:]' '[:lower:]')" in
    true|yes|1|on) echo true ;;
    *) echo false ;;
  esac
}

# set_var key literal-value, replaces the line in place or appends it
set_var() {
  local KEY="$1" VALUE="$2" SUDO=""
  if [ ! -e "${ANCFG}" ]
  then
    echo "ERROR: ${ANCFG} does not exist" >&2
    return 1
  fi
  [ -w "${ANCFG}" ] || SUDO="sudo"
  if grep -q "^${KEY}:" "${ANCFG}"
  then
    ${SUDO} sed -i "s|^${KEY}:.*|${KEY}: ${VALUE}|" "${ANCFG}"
  else
    # make sure the last line ends with a newline first
    if [ -n "$(tail -c1 "${ANCFG}")" ]
    then
      echo "" | ${SUDO} tee -a "${ANCFG}" >/dev/null
    fi
    echo "${KEY}: ${VALUE}" | ${SUDO} tee -a "${ANCFG}" >/dev/null
  fi
}

#
# live interfaces
#

# name|state|kind|ipv4 addresses|ipv6 addresses
live_interfaces() {
  local LINKS ADDRS
  LINKS="$(ip -o link show 2>/dev/null)"
  ADDRS="$(ip -o addr show 2>/dev/null)"
  echo "${LINKS}" | awk '
    { name=$2; sub(/:$/, "", name); parent=""; if (index(name, "@")) { split(name, a, "@"); name=a[1]; parent=a[2] }
      if (name == "" || name == "lo" || name ~ /^veth/) next
      state="UNKNOWN"; for (i=3;i<=NF;i++) if ($i == "state") state=$(i+1)
      kind="nic"; if (parent != "" || name ~ /\./) kind="vlan"; else if (name ~ /^(docker|br-|virbr|tap|tun|wg)/) kind="virtual"
      print name "|" state "|" kind }' | while IFS='|' read -r NAME STATE KIND
  do
    local V4 V6
    V4="$(echo "${ADDRS}" | awk -v n="${NAME}" '{i=$2; sub(/@.*/, "", i); if (i==n && $3=="inet") printf "%s ", $4}')"
    V6="$(echo "${ADDRS}" | awk -v n="${NAME}" '{i=$2; sub(/@.*/, "", i); if (i==n && $3=="inet6" && $0 !~ /scope link/) printf "%s ", $4}')"
    echo "${NAME}|${STATE}|${KIND}|${V4% }|${V6% }"
  done
}

iface_exists() {
  live_interfaces | cut -d'|' -f1 | grep -qx "$1"
}

iface_has_ip() {
  live_interfaces | awk -F'|' -v n="$1" '$1==n && ($4 != "" || $5 != "") {found=1} END{exit !found}'
}

# the interface that owns an IP address
iface_of_ip() {
  local ADDRS="$1" IP="$2"
  echo "${ADDRS}" | awk -v ip="${IP}" '{split($4, a, "/"); if (a[1]==ip) {i=$2; sub(/@.*/, "", i); print i; exit}}'
}

# interfaces that carry ssh sessions to this box right now
ssh_interfaces() {
  local SIP ADDRS
  ADDRS="$(ip -o addr show 2>/dev/null)"
  if [ -n "${SSH_CONNECTION:-}" ]
  then
    SIP="$(echo "${SSH_CONNECTION}" | awk '{print $3}')"
    iface_of_ip "${ADDRS}" "${SIP}"
    return 0
  fi
  # sudo drops SSH_CONNECTION, look at the established ssh sessions instead
  if command -v ss >/dev/null 2>&1
  then
    ss -Htn state established '( sport = :22 )' 2>/dev/null | awk '{print $3}' | sed -e 's/:[0-9]*$//' -e 's/^\[//' -e 's/\]$//' | sort -u | while read -r SIP
    do
      iface_of_ip "${ADDRS}" "${SIP}"
    done | sort -u
  fi
  return 0
}

#
# layout
#

# zone of an interface in the current effective configuration (for "list")
zone_of() {
  local NIC="$1" Z
  for Z in retro modern mgmt
  do
    local VAR
    VAR="CUR_$(echo "${Z}" | tr '[:lower:]' '[:upper:]')"
    if echo "${!VAR}" | tr ' ' '\n' | grep -qx "${NIC}"
    then
      echo "retronas-${Z}"
      return
    fi
  done
  echo "(none)"
}

# CUR_* is the effective layout (lists, or the legacy single interface when a list is empty),
# LIST_* is what is in the lists themselves
load_current() {
  LIST_RETRO="$(get_list retronas_net_retro_interfaces | paste -sd' ' -)"
  LIST_MODERN="$(get_list retronas_net_modern_interfaces | paste -sd' ' -)"
  LIST_MGMT="$(get_list retronas_net_mgmt_interfaces | paste -sd' ' -)"
  CUR_RETRO="${LIST_RETRO}"
  CUR_MODERN="${LIST_MODERN}"
  CUR_MGMT="${LIST_MGMT}"
  [ -z "${CUR_RETRO}" ] && CUR_RETRO="$(get_var retronas_net_retro_interface | tr -d '"')"
  [ -z "${CUR_MODERN}" ] && CUR_MODERN="$(get_var retronas_net_modern_interface | tr -d '"')"
  CUR_EXCL="$(get_bool retronas_net_mgmt_exclusive)"
  [ -z "${CUR_MGMT}" ] && CUR_EXCL=false
}

cmd_list() {
  load_current
  printf '%-14s %-8s %-8s %-16s %s\n' "INTERFACE" "STATE" "TYPE" "ZONE" "ADDRESSES"
  live_interfaces | while IFS='|' read -r NAME STATE KIND V4 V6
  do
    printf '%-14s %-8s %-8s %-16s %s\n' "${NAME}" "${STATE}" "${KIND}" "$(zone_of "${NAME}")" "${V4} ${V6}"
  done
  local SI
  SI="$(ssh_interfaces | paste -sd' ' -)"
  if [ -n "${SI}" ]
  then
    echo ""
    echo "Your ssh session uses: ${SI}"
  fi
  return 0
}

cmd_show() {
  load_current
  echo "retronas-retro:  ${CUR_RETRO:-(none)}"
  echo "retronas-modern: ${CUR_MODERN:-(none)}"
  if [ -n "${CUR_MGMT}" ]
  then
    echo "retronas-mgmt:   ${CUR_MGMT}"
    echo "ssh + cockpit exclusive to retronas-mgmt: ${CUR_EXCL}"
  else
    echo "retronas-mgmt:   not enabled"
  fi
  if [ -z "${LIST_RETRO}${LIST_MODERN}${LIST_MGMT}" ]
  then
    echo "Layout: classic (retronas_net_retro_interface / retronas_net_modern_interface)"
  else
    echo "Layout: multi-NIC / VLAN"
  fi
  return 0
}

# validate_layout "retro list" "modern list" "mgmt list" exclusive(true|false)
# sets ERRORS / WARNINGS / LOCKOUT and prints the reasons
validate_layout() {
  local RETRO="$1" MODERN="$2" MGMT="$3" EXCL="$4" N SI DUP HAVE_IP=0
  ERRORS=0; WARNINGS=0; LOCKOUT=0

  for N in ${RETRO} ${MODERN} ${MGMT}
  do
    if ! [[ "${N}" =~ ${IFNAME_RE} ]]
    then
      err "'${N}' is not a valid interface name (max 15 characters, for example eth0, ens19 or eth0.20)"
    fi
  done

  DUP="$(echo ${RETRO} ${MODERN} ${MGMT} | tr ' ' '\n' | sed '/^$/d' | sort | uniq -d | paste -sd' ' -)"
  [ -n "${DUP}" ] && err "an interface can only be in one zone, listed more than once: ${DUP}"

  if [ "${EXCL}" = "true" ] && [ -z "${MGMT}" ]
  then
    err "exclusive mode needs at least one management interface (ssh and cockpit would be closed everywhere)"
  fi

  for N in ${RETRO} ${MODERN} ${MGMT}
  do
    iface_exists "${N}" || warn "${N} does not exist on this system right now (typo, or a VLAN that is created later?)"
  done
  for N in ${MGMT}
  do
    if iface_exists "${N}" && iface_has_ip "${N}"
    then
      HAVE_IP=1
    else
      warn "management interface ${N} has no IP address (or does not exist), ssh/cockpit are not reachable on it yet"
    fi
  done

  if [ "${EXCL}" = "true" ] && [ -n "${MGMT}" ]
  then
    [ ${HAVE_IP} -eq 0 ] && lock "no management interface exists with an IP address, closing ssh on retro/modern would leave no way in"
    for SI in $(ssh_interfaces)
    do
      if ! echo " ${MGMT} " | grep -q " ${SI} "
      then
        lock "your ssh session comes in on ${SI}, which is not a management interface. Add ${SI} to the management zone, or reconnect over a management interface first"
      fi
    done
  fi

  # an ssh session interface in no zone at all just uses the default firewalld zone
  for SI in $(ssh_interfaces)
  do
    echo " ${RETRO} ${MODERN} ${MGMT} " | grep -q " ${SI} " || warn "your ssh session interface ${SI} is not in any RetroNAS zone, it will use the default firewalld zone"
  done
  return 0
}

# write_layout "retro" "modern" "mgmt" exclusive
write_layout() {
  local RETRO="$1" MODERN="$2" MGMT="$3" EXCL="$4" FIRST
  # shellcheck disable=SC2086
  set_var retronas_net_retro_interfaces  "$(format_list ${RETRO})" || return 1
  # shellcheck disable=SC2086
  set_var retronas_net_modern_interfaces "$(format_list ${MODERN})" || return 1
  # shellcheck disable=SC2086
  set_var retronas_net_mgmt_interfaces   "$(format_list ${MGMT})" || return 1
  set_var retronas_net_mgmt_exclusive    "${EXCL}" || return 1
  # dnsmasq / dhcpcd / NetworkManager use the first (primary) interface of the legacy variables
  FIRST="${RETRO%% *}"
  [ -n "${FIRST}" ] && { set_var retronas_net_retro_interface "\"${FIRST}\"" || return 1; }
  FIRST="${MODERN%% *}"
  [ -n "${FIRST}" ] && { set_var retronas_net_modern_interface "\"${FIRST}\"" || return 1; }
  return 0
}

apply_layout() {
  if [ ! -x "${ANSIBLE_BIN}" ]
  then
    echo "ERROR: ${ANSIBLE_BIN} not found, run the RetroNAS install first" >&2
    return 1
  fi
  echo "Applying the firewalld zones (this also re-applies the firewall rules of installed services)..."
  (
    cd "${ANDIR}" || exit 1
    if [ -f retronas_dependencies.yml ]
    then
      "${ANSIBLE_BIN}" retronas_dependencies.yml || exit $?
    fi
    "${ANSIBLE_BIN}" install_firewalld-zones.yml -e zi_prune=true
  )
}

# confirm "question", always yes with --yes
confirm() {
  [ "${ASSUME_YES}" -eq 1 ] && return 0
  local A
  read -r -p "$1 [y/N] " A
  case "${A}" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

# shared by set and check: parse the options, validate, then write and apply (set only)
cmd_set() {
  local MODE="$1"; shift
  load_current
  local RETRO="${LIST_RETRO}" MODERN="${LIST_MODERN}" MGMT="${LIST_MGMT}" EXCL="${CUR_EXCL}"
  local APPLY=0 ALLOW_LOCKOUT=0 EXCL_SET=0
  ASSUME_YES=0
  while [ $# -gt 0 ]
  do
    case "$1" in
      --retro)   RETRO="$(normalize_list "${2:-}" | paste -sd' ' -)"; shift 2 ;;
      --modern)  MODERN="$(normalize_list "${2:-}" | paste -sd' ' -)"; shift 2 ;;
      --mgmt)    MGMT="$(normalize_list "${2:-}" | paste -sd' ' -)"; shift 2 ;;
      --exclusive)    EXCL=true; EXCL_SET=1; shift ;;
      --no-exclusive) EXCL=false; EXCL_SET=1; shift ;;
      --apply)   APPLY=1; shift ;;
      --allow-lockout) ALLOW_LOCKOUT=1; shift ;;
      --yes|-y)  ASSUME_YES=1; shift ;;
      *) echo "Unknown option: $1" >&2; return 2 ;;
    esac
  done
  # clearing the management zone also ends "exclusive", unless it was asked for explicitly (then it is an error)
  [ -z "${MGMT}" ] && [ ${EXCL_SET} -eq 0 ] && EXCL=false

  validate_layout "${RETRO}" "${MODERN}" "${MGMT}" "${EXCL}"
  echo "retronas-retro:  ${RETRO:-(legacy retronas_net_retro_interface)}"
  echo "retronas-modern: ${MODERN:-(legacy retronas_net_modern_interface)}"
  echo "retronas-mgmt:   ${MGMT:-(not enabled)}  exclusive ssh/cockpit: ${EXCL}"

  if [ ${ERRORS} -gt 0 ]
  then
    echo "Not changed: ${ERRORS} error(s)." >&2
    return 1
  fi
  if [ ${LOCKOUT} -gt 0 ]
  then
    if [ ${ALLOW_LOCKOUT} -eq 1 ]
    then
      echo "Continuing despite the lockout risk because of --allow-lockout." >&2
    else
      echo "Not changed: this could lock you out of ssh/cockpit (use --allow-lockout only if you have console access)." >&2
      return 3
    fi
  fi
  if [ "${MODE}" = "check" ]
  then
    echo "Check OK (${WARNINGS} warning(s))."
    return 0
  fi

  write_layout "${RETRO}" "${MODERN}" "${MGMT}" "${EXCL}" || return 1
  echo "Saved to ${ANCFG}"
  if [ ${APPLY} -eq 1 ]
  then
    apply_layout
    return $?
  fi
  echo "Not applied yet. Run the firewalld-zoning install (Network > manual) or: $(basename "$0") set --apply"
  return 0
}

cmd_reset() {
  local APPLY=0
  ASSUME_YES=0
  while [ $# -gt 0 ]
  do
    case "$1" in
      --apply) APPLY=1 ;;
      --yes|-y) ASSUME_YES=1 ;;
      *) echo "Unknown option: $1" >&2; return 2 ;;
    esac
    shift
  done
  write_layout "" "" "" false || return 1
  echo "Back to the classic layout (retronas_net_retro_interface / retronas_net_modern_interface, no management zone)."
  if [ ${APPLY} -eq 1 ]
  then
    apply_layout
    return $?
  fi
  return 0
}

# ask_list "zone" "current" -> prints the new list, Enter keeps, "none" clears
ask_list() {
  local ZONE="$1" CUR="$2" A
  read -r -p "Interfaces for ${ZONE} [${CUR:-none}] (space separated, Enter keeps, 'none' clears): " A
  case "${A}" in
    "") echo "${CUR}" ;;
    none|NONE|-) echo "" ;;
    *) normalize_list "${A}" | paste -sd' ' - ;;
  esac
}

cmd_menu() {
  echo "RetroNAS firewalld zones: multi-NIC / VLAN"
  echo ""
  cmd_list
  echo ""
  load_current
  local RETRO MODERN MGMT EXCL A RC ARGS=()
  RETRO="$(ask_list retronas-retro "${CUR_RETRO}")"
  MODERN="$(ask_list retronas-modern "${CUR_MODERN}")"
  MGMT="$(ask_list "retronas-mgmt (optional, ssh + cockpit only)" "${CUR_MGMT}")"
  EXCL=false
  if [ -n "${MGMT}" ]
  then
    read -r -p "Close ssh + cockpit on retro/modern so they only work on the management interface(s)? [y/N, now ${CUR_EXCL}] " A
    case "${A}" in
      y|Y|yes) EXCL=true ;;
      "") EXCL="${CUR_EXCL}" ;;
    esac
  fi
  ARGS=(--retro "${RETRO}" --modern "${MODERN}" --mgmt "${MGMT}")
  if [ "${EXCL}" = "true" ]
  then
    ARGS+=(--exclusive)
  else
    ARGS+=(--no-exclusive)
  fi

  echo ""
  cmd_set check "${ARGS[@]}"
  RC=$?
  if [ ${RC} -ne 0 ]
  then
    # a lockout risk can be overridden by typing it out, errors cannot
    if [ ${LOCKOUT} -gt 0 ] && [ ${ERRORS} -eq 0 ]
    then
      read -r -p "Type LOCKOUT to continue anyway (you need console access): " A
      if [ "${A}" = "LOCKOUT" ]
      then
        ARGS+=(--allow-lockout)
      else
        echo "Cancelled."
        return ${RC}
      fi
    else
      return ${RC}
    fi
  fi
  confirm "Save this layout?" || { echo "Cancelled."; return 0; }
  ARGS+=(--yes)
  confirm "Apply it now (re-runs the firewalld zones playbook)?" && ARGS+=(--apply)
  ASSUME_YES=1
  cmd_set set "${ARGS[@]}"
}

ACTION="${1:-menu}"
[ $# -gt 0 ] && shift
RC=0
case "${ACTION}" in
  menu)  cmd_menu; RC=$? ;;
  list)  cmd_list; RC=$? ;;
  show)  cmd_show; RC=$? ;;
  set)   cmd_set set "$@"; RC=$? ;;
  check) cmd_set check "$@"; RC=$? ;;
  reset) cmd_reset "$@"; RC=$? ;;
  -h|--help|help)
    sed -n '3,38p' "$0" | sed 's/^# \{0,1\}//'
    ;;
  *)
    echo "Unknown action '${ACTION}', expected menu, list, show, set, check or reset" >&2
    exit 2
    ;;
esac
if [ "${ACTION}" = "menu" ] && declare -F PAUSE >/dev/null 2>&1
then
  PAUSE
fi
exit ${RC}
