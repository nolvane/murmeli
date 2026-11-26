#!/usr/bin/env bash
# End-to-end test of the speech pipeline: generates speech with macOS voices in English, German,
# French and Italian, runs it through the built app (`Murmeli transcribe`) and checks the words.
# Needs build/Murmeli.app (scripts/build-app.sh) and, on the first run, internet access to
# download the speech model (~600 MB).
set -euo pipefail

cd "$(dirname "$0")/.."
BIN="build/Murmeli.app/Contents/MacOS/Murmeli"
[ -x "$BIN" ] || { echo "Missing $BIN, run scripts/build-app.sh first" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

# voice | text | words that must appear (lowercase, comma separated)
cases=(
  "Daniel|The quick brown fox jumps over the lazy dog. Please send me the report by Friday.|quick,brown,fox,report,friday"
  "Anna|Guten Morgen. Ich möchte heute Nachmittag einen Termin beim Zahnarzt vereinbaren.|guten morgen,termin,zahnarzt"
  "Flo (French (France))|Bonjour, je voudrais réserver une table pour deux personnes ce soir.|bonjour,réserver,table,personnes"
  "Alice|Buongiorno, vorrei prenotare un tavolo per due persone stasera.|buongiorno,prenotare,tavolo,persone"
)

check() {
  local label=$1 text=$2 words=$3
  local lower
  lower="$(printf '%s' "$text" | tr '[:upper:]' '[:lower:]')"
  local missing=()
  IFS=',' read -ra expected <<<"$words"
  for word in "${expected[@]}"; do
    [[ "$lower" == *"$word"* ]] || missing+=("$word")
  done
  if [ ${#missing[@]} -eq 0 ]; then
    echo "ok   $label: $text"
  else
    echo "FAIL $label: missing '${missing[*]}' in: $text"
    failures=$((failures + 1))
  fi
}

index=0
for entry in "${cases[@]}"; do
  IFS='|' read -r voice text words <<<"$entry"
  index=$((index + 1))
  if ! say -v "$voice" "" >/dev/null 2>&1; then
    echo "FAIL voice '$voice' is not installed (System Settings > Accessibility > Spoken Content)"
    failures=$((failures + 1))
    continue
  fi
  say -v "$voice" -o "$work/case$index.aiff" "$text"
  result="$("$BIN" transcribe "$work/case$index.aiff" --runs 2)"
  check "$voice" "$result" "$words"
done

# Dictionary: a replacement rule and a line-break command applied to real model output.
cat >"$work/dictionary.txt" <<'EOF'
Zahnarzt -> Dr. Zahn
neue Zeile -> \n
EOF
say -v Anna -o "$work/dictionary.aiff" "Ich gehe morgen zum Zahnarzt. Neue Zeile. Bis bald."
result="$("$BIN" transcribe "$work/dictionary.aiff" --dictionary "$work/dictionary.txt")"
if [[ "$result" == *"Dr. Zahn"* && "$result" == *$'\n'* ]]; then
  echo "ok   dictionary: ${result//$'\n'/⏎}"
else
  echo "FAIL dictionary: replacement or line break missing in: ${result//$'\n'/⏎}"
  failures=$((failures + 1))
fi

if [ "$failures" -gt 0 ]; then
  echo "$failures transcription check(s) failed" >&2
  exit 1
fi
echo "All transcription checks passed"
