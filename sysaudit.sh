#!/usr/bin/env bash
# sysaudit.sh - quick health report for a Linux host.
# Exit codes: 0 = OK, 1 = at least one WARN, 2 = at least one CRIT.
# Thresholds can be overridden with environment variables.
set -euo pipefail

DISK_WARN="${DISK_WARN:-80}"
DISK_CRIT="${DISK_CRIT:-90}"
MEM_WARN="${MEM_WARN:-80}"
MEM_CRIT="${MEM_CRIT:-90}"
LOAD_WARN="${LOAD_WARN:-1.0}"   # per CPU core
SERVICES="${SERVICES:-}"        # space separated systemd units to check

status=0
bump() { [ "$1" -gt "$status" ] && status="$1"; return 0; }

level() { # level <value> <warn> <crit> -> prints OK/WARN/CRIT
  awk -v v="$1" -v w="$2" -v c="$3" \
    'BEGIN { if (v >= c) print "CRIT"; else if (v >= w) print "WARN"; else print "OK" }'
}

report() { # report <level> <message>
  printf '[%-4s] %s\n' "$1" "$2"
  case "$1" in WARN) bump 1 ;; CRIT) bump 2 ;; esac
}

check_disk() {
  local pct mount lvl
  while read -r pct mount; do
    pct="${pct%\%}"
    lvl=$(level "$pct" "$DISK_WARN" "$DISK_CRIT")
    report "$lvl" "disk ${mount} at ${pct}%"
  done < <(df -P -x tmpfs -x devtmpfs -x overlay 2>/dev/null | awk 'NR>1 {print $5, $6}')
}

check_memory() {
  local total avail pct lvl
  total=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
  avail=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
  pct=$(awk -v t="$total" -v a="$avail" 'BEGIN { printf "%d", (t - a) * 100 / t }')
  lvl=$(level "$pct" "$MEM_WARN" "$MEM_CRIT")
  report "$lvl" "memory used ${pct}%"
}

check_load() {
  local load cores per lvl
  load=$(awk '{print $1}' /proc/loadavg)
  cores=$(nproc)
  per=$(awk -v l="$load" -v c="$cores" 'BEGIN { printf "%.2f", l / c }')
  lvl=$(level "$per" "$LOAD_WARN" "$(awk -v w="$LOAD_WARN" 'BEGIN { print w * 2 }')")
  report "$lvl" "load ${load} on ${cores} cores (${per} per core)"
}

check_services() {
  local unit
  [ -z "$SERVICES" ] && return 0
  if ! command -v systemctl >/dev/null 2>&1; then
    report WARN "systemctl not available, skipping service checks"
    return 0
  fi
  for unit in $SERVICES; do
    if systemctl is-active --quiet "$unit"; then
      report OK "service ${unit} active"
    else
      report CRIT "service ${unit} not active"
    fi
  done
}

echo "== sysaudit $(hostname) $(date -u +%FT%TZ) =="
check_disk
check_memory
check_load
check_services
exit "$status"
