#!/usr/bin/env bash
# UI checks of settings, history and menu in every app language (#44): runs `Murmeli demo check` from the
# app bundle (which has the translations) once per language and fails if any language failed.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
app=build/tools/Murmeli.app/Contents/MacOS/Murmeli
[ -x "$app" ] || { echo "Missing $app (run TOOLS=1 scripts/build-app.sh)" >&2; exit 1; }
failed=()
output=$(mktemp)
trap 'rm -f "$output"' EXIT
for language in en de fr it es; do
  # The output is kept to look for AppKit's warning about long lists (#135): a future macOS turns it into an assert.
  if ! "$app" demo check -AppleLanguages "($language)" 2>&1 | tee "$output"; then
    failed+=("$language")
  elif grep -q "reentrant operation" "$output"; then
    echo "FAIL $language: AppKit warned about a reentrant table operation (#135)" >&2
    failed+=("$language")
  fi
done
if [ ${#failed[@]} -gt 0 ]; then
  echo "UI checks failed in: ${failed[*]}" >&2
  exit 1
fi
echo "All UI checks passed"
