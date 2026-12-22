#!/usr/bin/env bash
# Short German words and phrases with English as a second language (#114, D-88): 30 words and phrases under three
# seconds, spoken by the macOS voices Anna and Eddy, run through the built app with `--languages de-CH,en --context de`
# the way the app works now (a clip of three words or more without the context sentence) and the way it worked before
# (`--context-only`, always the sentence, D-13). Prints every miss and the counts. A measurement, not in Local CI;
# Local CI checks "Ja" and "Nein" (scripts/test-transcription.sh).
# Needs build/tools/Murmeli.app (TOOLS=1 scripts/build-app.sh), the voices Anna and Eddy (German) and the speech model.
set -euo pipefail

cd "$(dirname "$0")/.."
BIN="build/tools/Murmeli.app/Contents/MacOS/Murmeli"
[ -x "$BIN" ] || { echo "Missing $BIN, run TOOLS=1 scripts/build-app.sh first" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# shellcheck source=scripts/voices.sh
source scripts/voices.sh
words=("Ja" "Nein" "Ja, genau" "Nein, danke" "Hallo" "Danke" "Genau" "Okay" "Gut" "Super" "Bitte" "Tschüss" "Morgen"
       "Heute" "Vielleicht" "Natürlich" "Stimmt" "Klar" "Nicht" "Doch" "Sicher" "Gerne" "Bis später" "Alles klar"
       "Bin gleich da" "Ich komme" "Kein Problem" "Mach ich" "Guten Morgen" "Schönes Wochenende")

for name in Anna Eddy; do
  voice="$(voice "$name" de_DE)"
  for word in "${words[@]}"; do
    say -v "$voice" -o "$work/clip.aiff" "$word" </dev/null
    now="$("$BIN" transcribe "$work/clip.aiff" --languages de-CH,en --context de 2>/dev/null </dev/null | tr '\n' ' ')"
    before="$("$BIN" transcribe "$work/clip.aiff" --languages de-CH,en --context de --context-only 2>/dev/null </dev/null | tr '\n' ' ')"
    printf '%s\t%s\t%s\t%s\n' "$name" "$word" "${now% }" "${before% }" >>"$work/results.tsv"
  done
done

python3 -I - "$work/results.tsv" <<'EOF'
import re
import sys


def plain(text):
    return re.sub(r"[^\w ]", "", text.lower()).strip()


rows = [line.rstrip("\n").split("\t") for line in open(sys.argv[1], encoding="utf-8")]
now = before = 0
for voice, word, said_now, said_before in rows:
    ok_now, ok_before = plain(said_now) == plain(word), plain(said_before) == plain(word)
    now += ok_now
    before += ok_before
    if not (ok_now and ok_before):
        print(f"{voice:5} {word:20} now: {said_now!r} {'ok' if ok_now else 'MISS'}  "
              f"before: {said_before!r} {'ok' if ok_before else 'MISS'}")
print(f"right now {now} of {len(rows)}, before {before} of {len(rows)}")
EOF
