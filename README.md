# linux-admin-toolkit

Small, dependency-free Bash tools for day-to-day Linux administration, with a test suite and CI.

| File | What it does |
|---|---|
| `sysaudit.sh` | Health report: disk, memory, load per core, optional systemd services. Exit 0/1/2 = OK/WARN/CRIT, so it plugs into cron or monitoring. Thresholds via env vars. |
| `backup.sh` | `tar.gz` a directory, write a SHA-256 file, verify it, keep only the newest N archives. |
| `user_audit.sh` | Flags extra UID 0 accounts, empty passwords, `NOPASSWD` sudo rules, and system accounts with login shells. |
| `sysaudit.service` / `sysaudit.timer` | systemd units that run `sysaudit.sh` every 15 minutes (hardened with `ProtectSystem`, `NoNewPrivileges`). |
| `backup.cron` | Example `/etc/cron.d` entry for a nightly backup. |
| `test.sh` | Test runner (22 checks, uses fixtures, no extra tools needed). |

## Run
(After cloning: `chmod +x *.sh`.)
```bash
./sysaudit.sh                        # report
SERVICES="ssh cron" ./sysaudit.sh    # also check services
./backup.sh /etc /var/backups/etc 14 # keep newest 14
sudo ./user_audit.sh                 # needs root to read /etc/shadow
./test.sh                            # run tests
```

## Install the timer
```bash
sudo install -m 755 sysaudit.sh backup.sh user_audit.sh /usr/local/bin/
sudo install -m 644 sysaudit.service sysaudit.timer /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now sysaudit.timer
journalctl -u sysaudit.service -n 20
```

## Design notes
- `set -euo pipefail` everywhere; distinct exit codes (64 usage, 66 missing input) so callers can react.
- `user_audit.sh` reads file paths from env vars, which is what makes it testable with fixtures instead of the real `/etc/shadow`.
- Backups are verified immediately (checksum and archive listing), not just written.
- CI runs ShellCheck and the test suite on every push and pull request.

## Limitations
Local backups only (no off-host copy or encryption). `sysaudit.sh` reads Linux `/proc`, so it is not portable to macOS/BSD.
