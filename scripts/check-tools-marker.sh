#!/usr/bin/env bash
# Whether a built Murmeli has the command-line tools (D-154): only the tools build may. build-app.sh runs it on every build, so
# a release with them stops before it is signed. Tested by test-release-guards.sh.
#   check-tools-marker.sh <binary> <1 when it must have them, 0 when it must not>
set -euo pipefail
binary="$1" expected="$2"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
strings - "$binary" > "$work/strings"
# In every Murmeli, so not finding the tools means something.
if ! grep -q "This Murmeli has no commands" "$work/strings"; then
  echo "$binary doesn't read as a Murmeli, so nothing can be said about its tools." >&2
  exit 1
fi
found="$(grep -E -c 'MURMELI_TOOLS_ACTIVE|[Uu]sage: Murmeli (transcribe|transcribe-file|translate|rewrite|website-icon|sounds|demo|render-previews|readme-pictures|meeting-speakers)' "$work/strings" || true)"
if [ "$expected" = 1 ] && [ "$found" -lt 5 ]; then
  echo "The tools build shows $found signs of its tools, so this check would prove nothing for the app that ships." >&2
  exit 1
fi
if [ "$expected" != 1 ] && [ "$found" != 0 ]; then
  echo "$binary has command-line tools ($found signs), which only the tools build may have." >&2
  exit 1
fi
