#!/usr/bin/env bash
# Fails when a built binary names the Mac it was built on: the checkout path or the home folder,
# which contain the account name. Used by scripts/check.sh and scripts/make-release.sh.
#
# Usage: scripts/check-build-paths.sh <binary>
set -euo pipefail
cd "$(dirname "$0")/.."

binary="${1-}"
if [ ! -f "$binary" ]; then
  echo "usage: scripts/check-build-paths.sh <binary>" >&2
  exit 2
fi

# The strings go to a file first: `strings | grep -q` under pipefail fails when grep stops reading
# early, which would let a match pass unnoticed.
strings_file="$(mktemp)"
trap 'rm -f "$strings_file"' EXIT
strings -a "$binary" > "$strings_file"
if [ ! -s "$strings_file" ]; then
  echo "No strings found in $binary" >&2
  exit 1
fi

status=0
grep -qF -e "$PWD/" -e "$(pwd -P)/" -e "$HOME/" "$strings_file" || status=$?
case "$status" in
  0)
    echo "$binary contains a path of this Mac (#filePath or #file outside #if DEBUG?):" >&2
    grep -F -e "$PWD/" -e "$(pwd -P)/" -e "$HOME/" "$strings_file" | head -n 5 >&2
    exit 1
    ;;
  1) ;;
  *)
    echo "Could not search $binary for paths" >&2
    exit 1
    ;;
esac
