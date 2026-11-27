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

# Word boosting: names the model nearly gets right are corrected, but a dictionary word never
# replaces a different word that was said clearly ("geeignet" once became "gemerged").
printf '%s\n' "Brönnimann" "Wädenswil" "gemergt -> gemerged" "gemercht -> gemerged" >"$work/boost.txt"
boost_case() {
  local label=$1 text=$2 must=$3 must_not=$4
  say -v Anna -o "$work/boost.aiff" "$text"
  local result
  result="$("$BIN" transcribe "$work/boost.aiff" --dictionary "$work/boost.txt")"
  if [[ "$result" == *"$must"* && ( -z "$must_not" || "$result" != *"$must_not"* ) ]]; then
    echo "ok   $label: $result"
  else
    echo "FAIL $label: expected '$must'${must_not:+ and no '$must_not'} in: $result"
    failures=$((failures + 1))
  fi
}
boost_case "boost names" "Ich treffe Herrn Brönnimann morgen in Wädenswil." "Brönnimann morgen in Wädenswil" ""
boost_case "boost keeps other words" "Wäre das vielleicht besser geeignet?" "geeignet" "gemerged"
boost_case "boost keeps similar words" "Kannst du den Pull Request mergen?" "mergen" "gemerged"

# Languages: German (Switzerland) writes Swiss spelling; the same speech without it keeps "ß". A
# Latin-only language list must not change what the model hears in normal speech.
say -v Anna -o "$work/swiss.aiff" "Das ist ein großer Erfolg mit 30.000 Besuchern."
swiss="$("$BIN" transcribe "$work/swiss.aiff" --languages de-CH,en)"
plain="$("$BIN" transcribe "$work/swiss.aiff" --languages de,en)"
if [[ "$swiss" == *"grosser"* && "$swiss" != *"ß"* && "$swiss" == *"30'000"* && "$plain" == *"ß"* ]]; then
  echo "ok   swiss spelling: $swiss | without: $plain"
else
  echo "FAIL swiss spelling: expected 'grosser' and 30'000 with de-CH, 'ß' with de, got: $swiss | $plain"
  failures=$((failures + 1))
fi
latin="$("$BIN" transcribe "$work/case2.aiff" --languages de-CH,en,fr)"
check "alphabet hint" "$latin" "guten morgen,termin,zahnarzt"

# Short dictations get a sentence of context in your language: alone, "Ja" and "Nein" come out as
# English "Yeah" and "Nine".
short_case() {
  local voice=$1 word=$2
  say -v "$voice" -o "$work/short.aiff" "$word"
  local result
  result="$("$BIN" transcribe "$work/short.aiff" --languages de-CH)"
  if [[ "$result" == "$word"* ]]; then
    echo "ok   short word context ($voice): $result"
  else
    echo "FAIL short word context ($voice): expected '$word', got: $result"
    failures=$((failures + 1))
  fi
}
short_case "Anna" "Ja"
short_case "Eddy (German (Germany))" "Nein"

if [ "$failures" -gt 0 ]; then
  echo "$failures transcription check(s) failed" >&2
  exit 1
fi
echo "All transcription checks passed"
