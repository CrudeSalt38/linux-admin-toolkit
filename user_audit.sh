#!/usr/bin/env bash
# user_audit.sh - flag risky local account settings.
# Reads passwd/shadow/sudoers from PASSWD_FILE, SHADOW_FILE and SUDOERS_FILE
# so it can be tested against fixtures. Exit 1 if any finding, else 0.
set -euo pipefail

PASSWD_FILE="${PASSWD_FILE:-/etc/passwd}"
SHADOW_FILE="${SHADOW_FILE:-/etc/shadow}"
SUDOERS_FILE="${SUDOERS_FILE:-/etc/sudoers}"
findings=0

finding() { printf 'FINDING: %s\n' "$1"; findings=$((findings + 1)); }

# 1. extra accounts with UID 0 (only root should have it)
while IFS=: read -r user _ uid _; do
  if [ "$uid" = "0" ] && [ "$user" != "root" ]; then
    finding "account '${user}' has UID 0"
  fi
done < "$PASSWD_FILE"

# 2. accounts with an empty password field
if [ -r "$SHADOW_FILE" ]; then
  while IFS=: read -r user hash _; do
    if [ -z "$hash" ]; then
      finding "account '${user}' has an empty password"
    fi
  done < "$SHADOW_FILE"
else
  echo "note: cannot read ${SHADOW_FILE}, skipping password checks (run as root)"
fi

# 3. NOPASSWD sudo rules
if [ -r "$SUDOERS_FILE" ]; then
  while IFS= read -r line; do
    case "$line" in \#*|'') continue ;; esac
    if printf '%s' "$line" | grep -q 'NOPASSWD'; then
      finding "sudoers rule without password: ${line}"
    fi
  done < "$SUDOERS_FILE"
fi

# 4. login shells for system accounts (UID < 1000, not root)
while IFS=: read -r user _ uid _ _ _ shell; do
  case "$shell" in
    */nologin|*/false|'') continue ;;
  esac
  if [ "$uid" -lt 1000 ] && [ "$user" != "root" ] && [ "$user" != "sync" ]; then
    finding "system account '${user}' has login shell ${shell}"
  fi
done < "$PASSWD_FILE"

echo "${findings} finding(s)"
[ "$findings" -eq 0 ]
