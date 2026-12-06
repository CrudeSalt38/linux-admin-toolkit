#!/usr/bin/env bash
# test.sh - dependency-free test runner for the scripts in this repo.
set -uo pipefail
cd "$(dirname "$0")" || exit 1

pass=0; fail=0
ok()   { pass=$((pass + 1)); echo "ok   - $1"; }
nok()  { fail=$((fail + 1)); echo "FAIL - $1"; }
check() { # check <name> <expected_exit> <command...>
  local name="$1" want="$2"; shift 2
  "$@" >/tmp/test.out 2>&1; local got=$?
  if [ "$got" -eq "$want" ]; then ok "$name"; else nok "$name (exit $got, wanted $want)"; cat /tmp/test.out; fi
}
contains() { # contains <name> <needle>  (searches last command output)
  if grep -q -- "$2" /tmp/test.out; then ok "$1"; else nok "$1 (missing '$2')"; cat /tmp/test.out; fi
}

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# ---- sysaudit ----
check "sysaudit runs with lax thresholds" 0 env DISK_WARN=101 DISK_CRIT=102 MEM_WARN=101 MEM_CRIT=102 LOAD_WARN=1000 ./sysaudit.sh
contains "sysaudit prints a memory line" "memory used"
check "sysaudit flags CRIT when threshold is 0" 2 env DISK_WARN=0 DISK_CRIT=0 ./sysaudit.sh
contains "sysaudit CRIT line present" "CRIT"
check "sysaudit flags WARN only" 1 env DISK_WARN=0 DISK_CRIT=101 MEM_WARN=101 MEM_CRIT=102 LOAD_WARN=1000 ./sysaudit.sh

# ---- backup ----
mkdir -p "$tmp/src" "$tmp/dest"; echo hello > "$tmp/src/a.txt"; echo world > "$tmp/src/b.txt"
check "backup creates a verified archive" 0 ./backup.sh "$tmp/src" "$tmp/dest" 3
contains "backup reports verified" "verified"
[ "$(ls "$tmp"/dest/*.tar.gz | wc -l)" -eq 1 ] && ok "one archive exists" || nok "one archive exists"
[ -f "$(ls "$tmp"/dest/*.tar.gz | head -1).sha256" ] && ok "checksum file exists" || nok "checksum file exists"
for _ in 1 2 3 4; do sleep 1; ./backup.sh "$tmp/src" "$tmp/dest" 3 >/dev/null; done
[ "$(ls "$tmp"/dest/*.tar.gz | wc -l)" -eq 3 ] && ok "retention keeps newest 3" || nok "retention keeps newest 3"
[ "$(ls "$tmp"/dest/*.sha256 | wc -l)" -eq 3 ] && ok "retention prunes checksums too" || nok "retention prunes checksums too"
check "backup rejects missing source" 66 ./backup.sh "$tmp/nope" "$tmp/dest"
check "backup rejects bad keep value" 64 ./backup.sh "$tmp/src" "$tmp/dest" abc
check "backup shows usage with no args" 64 ./backup.sh
# tampered archive must fail verification
a="$(ls "$tmp"/dest/*.tar.gz | head -1)"; echo x >> "$a"
( cd "$tmp/dest" && sha256sum -c --quiet "$(basename "$a").sha256" ) >/dev/null 2>&1 \
  && nok "tampered archive detected" || ok "tampered archive detected"

# ---- user_audit ----
cat > "$tmp/passwd.good" <<'P'
root:x:0:0:root:/root:/bin/bash
daemon:x:1:1:daemon:/usr/sbin:/usr/sbin/nologin
alice:x:1000:1000::/home/alice:/bin/bash
P
cat > "$tmp/passwd.bad" <<'P'
root:x:0:0:root:/root:/bin/bash
toor:x:0:0:backdoor:/root:/bin/bash
svc:x:105:105::/var/lib/svc:/bin/bash
alice:x:1000:1000::/home/alice:/bin/bash
P
printf 'root:$6$abc:19000:0:99999:7:::\nalice:$6$def:19000:0:99999:7:::\n' > "$tmp/shadow.good"
printf 'root:$6$abc:19000:0:99999:7:::\nbob::19000:0:99999:7:::\n' > "$tmp/shadow.bad"
printf '# comment\nroot ALL=(ALL:ALL) ALL\n' > "$tmp/sudoers.good"
printf 'alice ALL=(ALL) NOPASSWD: ALL\n' > "$tmp/sudoers.bad"

check "user_audit passes on clean fixtures" 0 env PASSWD_FILE="$tmp/passwd.good" SHADOW_FILE="$tmp/shadow.good" SUDOERS_FILE="$tmp/sudoers.good" ./user_audit.sh
check "user_audit fails on bad fixtures" 1 env PASSWD_FILE="$tmp/passwd.bad" SHADOW_FILE="$tmp/shadow.bad" SUDOERS_FILE="$tmp/sudoers.bad" ./user_audit.sh
contains "flags extra UID 0" "account 'toor' has UID 0"
contains "flags empty password" "account 'bob' has an empty password"
contains "flags NOPASSWD" "NOPASSWD"
contains "flags system account shell" "system account 'svc'"
contains "reports 5 findings" "5 finding(s)"

echo "----"; echo "passed: $pass  failed: $fail"
[ "$fail" -eq 0 ]
