#!/usr/bin/env bash
# UI checks of settings, history and menu in every app language (#44): runs `Murmeli demo check` from the
# app bundle (which has the translations) once per language and fails if any language failed.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
app=build/Murmeli.app/Contents/MacOS/Murmeli
[ -x "$app" ] || { echo "Missing $app (run scripts/build-app.sh)" >&2; exit 1; }
failed=()
for language in en de fr it es; do
  if ! "$app" demo check -AppleLanguages "($language)"; then
    failed+=("$language")
  fi
done
if [ ${#failed[@]} -gt 0 ]; then
  echo "UI checks failed in: ${failed[*]}" >&2
  exit 1
fi
echo "All UI checks passed"
