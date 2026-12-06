#!/usr/bin/env bash
# backup.sh - tar.gz a directory, verify it, keep the newest N archives.
# Usage: backup.sh <source_dir> <dest_dir> [keep=7]
set -euo pipefail

usage() { echo "usage: $0 <source_dir> <dest_dir> [keep]" >&2; exit 64; }

[ $# -ge 2 ] || usage
src="$1"; dest="$2"; keep="${3:-7}"

[ -d "$src" ] || { echo "error: source '$src' is not a directory" >&2; exit 66; }
case "$keep" in ''|*[!0-9]*) echo "error: keep must be a number" >&2; exit 64 ;; esac
[ "$keep" -ge 1 ] || { echo "error: keep must be >= 1" >&2; exit 64; }

mkdir -p "$dest"
name="$(basename "$(cd "$src" && pwd)")"
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
archive="${dest}/${name}-${stamp}.tar.gz"

tar -czf "$archive" -C "$src" .
( cd "$dest" && sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256" )

# verify: checksum matches and the archive can be listed
( cd "$dest" && sha256sum -c --quiet "$(basename "$archive").sha256" )
tar -tzf "$archive" >/dev/null
echo "created ${archive} (verified)"

# retention: delete everything but the newest $keep archives of this source
mapfile -t old < <(ls -1t "${dest}/${name}"-*.tar.gz 2>/dev/null | tail -n +"$((keep + 1))")
for f in "${old[@]}"; do
  [ -n "$f" ] || continue
  rm -f -- "$f" "$f.sha256"
  echo "pruned ${f}"
done
