#!/usr/bin/env bash
# A meeting's "Others" end to end (#112, D-82): the test build records the sound of a player that speaks a sentence
# through the same Core Audio process tap a meeting uses, muted so nothing plays aloud, and transcribes it.
# The test build is started with `open`, so macOS asks it (not the terminal) for the system audio recording
# permission. One-time setup: allow "Murmeli" (the test build) under System Settings → Privacy & Security →
# Screen & System Audio Recording → System Audio Recording Only (docs/releasing.md). Without it macOS sends only
# silence and this check fails saying so. Needs macOS 14.2 or later. Release stage.
# First "Me": the microphone recorded as a meeting does, with echo cancellation on, must give sound after the conversion
# to mono, not only silence as every meeting did before #262 (D-133). It runs from this shell, so macOS asks for the
# terminal that runs Local CI, not the test build; it never needs a voice, the room's own sound is enough.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="build/test/Murmeli.app"
[ -x "$APP/Contents/MacOS/Murmeli" ] || { echo "FAIL meeting: no test build at $APP (TEST_HOOKS=1 scripts/build-app.sh)" >&2; exit 1; }

if ! mic="$("$APP/Contents/MacOS/Murmeli" meeting-microphone 4 2>&1)"; then
  echo "FAIL meeting: the microphone with echo cancellation gave no sound: $mic" >&2
  echo "     If it says \"sound heard: no\", allow the terminal that runs Local CI under System Settings → Privacy & Security → Microphone" >&2
  exit 1
fi
echo "ok   meeting: the microphone gives sound with echo cancellation: $(printf '%s' "$mic" | tail -1)"

major="$(sw_vers -productVersion | cut -d. -f1)"
minor="$(sw_vers -productVersion | cut -d. -f2)"
if [ "$major" -lt 14 ] || { [ "$major" = 14 ] && [ "$minor" -lt 2 ]; }; then
  echo "skip meeting: macOS $(sw_vers -productVersion) has no process taps (needs 14.2)"
  exit 0
fi

session="$(mktemp -d "${TMPDIR:-/tmp}/murmeli-meeting.XXXXXX")"
trap 'kill "${player:-0}" 2>/dev/null || true; rm -rf "$session"' EXIT

source scripts/voices.sh
DANIEL="$(voice Daniel en_GB)"
# Silence first: the model loads before the tap looks for the player.
say -v "$DANIEL" -o "$session/clip.aiff" \
  "[[slnc 12000]] The quarterly budget review moves to Thursday at ten, and Priya sends the figures before then. [[slnc 1500]]"

afplay "$session/clip.aiff" &
player=$!
open -n -W "$APP" --args meeting-tap "pid:$player" 24 --languages en --out "$session/out.txt" || true
wait "$player" 2>/dev/null || true

[ -f "$session/out.txt" ] || { echo "FAIL meeting: the test build wrote no result" >&2; exit 1; }
if grep -q "sound heard: no" "$session/out.txt"; then
  echo "FAIL meeting: the tap heard only silence. Allow the test build under System Settings → Privacy & Security →" >&2
  echo "     Screen & System Audio Recording → System Audio Recording Only (one-time setup, docs/releasing.md)" >&2
  exit 1
fi
text="$(grep '^text: ' "$session/out.txt" | sed 's/^text: //' | tr '[:upper:]' '[:lower:]')"
for word in budget thursday figures; do
  case "$text" in
    *"$word"*) ;;
    *) echo "FAIL meeting: \"$word\" missing from what the tap heard: $(cat "$session/out.txt")" >&2; exit 1 ;;
  esac
done
echo "ok   meeting: the app's sound tapped and transcribed: $text"

