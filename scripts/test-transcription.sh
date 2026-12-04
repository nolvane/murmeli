#!/usr/bin/env bash
# End-to-end test of the speech pipeline: generates speech with macOS voices in English, German,
# French, Italian and Spanish, runs it through the built app (`Murmeli transcribe`) and checks the words.
# Needs build/Murmeli.app (scripts/build-app.sh) and, on the first run, internet access to
# download the speech model (~600 MB).
set -euo pipefail

cd "$(dirname "$0")/.."
BIN="build/Murmeli.app/Contents/MacOS/Murmeli"
[ -x "$BIN" ] || { echo "Missing $BIN, run scripts/build-app.sh first" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

# Voices are picked by name and locale (#29): macOS lists them with names in the system language
# ("Flo (Französisch (Frankreich))"), and `say` speaks an unknown name with the default voice instead
# of failing. `find_voice <name> <locale> <list>` prints the display name of the first line of a
# `say -v '?'` list with that locale whose name is <name> or starts with "<name> (", or nothing.
find_voice() {
  NAME=$1 LOCALE=$2 awk '
    {
      line = $0
      sub(/[[:space:]]+#.*$/, "", line)
      n = split(line, parts, /[[:space:]]+/)
      if (n < 2 || parts[n] != ENVIRON["LOCALE"]) next
      display = line
      sub(/[[:space:]]+[^[:space:]]+$/, "", display)
      if (display == ENVIRON["NAME"] || index(display, ENVIRON["NAME"] " (") == 1) { print display; exit }
    }' <<<"$3"
}

# Self-check of the lookup with voice lists as an English and a German macOS print them.
english=$'Flo (English (UK))  en_GB    # Hello! My name is Flo.\nFlo (French (Canada)) fr_CA    # Bonjour!\nFlo (French (France)) fr_FR    # Bonjour, je m’appelle Flo.\nBad News            en_US    # The light you see\nAlice               it_IT    # Ciao!\nAlice               it_IT    # Ciao!'
german=$'Flo (Deutsch (Deutschland)) de_DE    # Hallo! Ich heiße Flo.\nFlo (Französisch (Kanada)) fr_CA    # Bonjour!\nFlo (Französisch (Frankreich)) fr_FR    # Bonjour, je m’appelle Flo.\nFloris (Niederländisch) nl_NL    # Hallo!'
expect_voice() {
  local got
  got="$(find_voice "$1" "$2" "$3")"
  [ "$got" = "$4" ] || { echo "FAIL voice lookup: $1 $2 gave '$got', expected '$4'" >&2; exit 1; }
}
expect_voice Flo fr_FR "$english" "Flo (French (France))"
expect_voice Flo fr_FR "$german" "Flo (Französisch (Frankreich))"
expect_voice Alice it_IT "$english" "Alice"
expect_voice "Bad News" en_US "$english" "Bad News"
expect_voice Flo it_IT "$german" ""

# The voices of this Mac; a missing one fails instead of speaking with another voice.
voices="$(say -v '?')"
voice() {
  local name
  name="$(find_voice "$1" "$2" "$voices")"
  if [ -z "$name" ]; then
    echo "FAIL voice $1 ($2) is not installed (System Settings > Accessibility > Spoken Content)" >&2
    exit 1
  fi
  printf '%s' "$name"
}
DANIEL="$(voice Daniel en_GB)"
ANNA="$(voice Anna de_DE)"
FLO="$(voice Flo fr_FR)"
ALICE="$(voice Alice it_IT)"
EDDY="$(voice Eddy de_DE)"
MONICA="$(voice Mónica es_ES)"

# voice | text | words that must appear (lowercase, comma separated)
cases=(
  "$DANIEL|The quick brown fox jumps over the lazy dog. Please send me the report by Friday.|quick,brown,fox,report,friday"
  "$ANNA|Guten Morgen. Ich möchte heute Nachmittag einen Termin beim Zahnarzt vereinbaren.|guten morgen,termin,zahnarzt"
  "$FLO|Bonjour, je voudrais réserver une table pour deux personnes ce soir.|bonjour,réserver,table,personnes"
  "$ALICE|Buongiorno, vorrei prenotare un tavolo per due persone stasera.|buongiorno,prenotare,tavolo,persone"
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
  say -v "$voice" -o "$work/case$index.aiff" "$text"
  result="$("$BIN" transcribe "$work/case$index.aiff" --runs 2)"
  check "$voice" "$result" "$words"
done

# Dictionary: a replacement rule and a line-break command applied to real model output.
cat >"$work/dictionary.txt" <<'EOF'
Zahnarzt -> Dr. Zahn
neue Zeile -> \n
EOF
say -v "$ANNA" -o "$work/dictionary.aiff" "Ich gehe morgen zum Zahnarzt. Neue Zeile. Bis bald."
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
  say -v "$ANNA" -o "$work/boost.aiff" "$text"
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

# Screen words (#37): special words of the window you dictate into are boosted for one dictation, the
# way `--screen-text` picks them from a text. A misheard name comes out as written on screen; a similar
# name on screen never replaces an ordinary word that was said clearly, in any of the five languages.
screen_case() {
  local label=$1 voice=$2 text=$3 screen=$4 must=$5 languages=${6:-}
  say -v "$voice" -o "$work/screen.aiff" "$text"
  printf '%s\n' "$screen" >"$work/screen.txt"
  local result
  result="$("$BIN" transcribe "$work/screen.aiff" --screen-text "$work/screen.txt" ${languages:+--languages "$languages"})"
  if [[ "$result" == *"$must"* ]]; then
    echo "ok   $label: $result"
  else
    echo "FAIL $label: expected '$must' in: $result"
    failures=$((failures + 1))
  fi
}
screen_case "screen names (EN)" "$DANIEL" "Please forward the invoice to Siobhan Nakamura at Quorvex." \
  "From: Siobhan Nakamura. Subject: Invoice for the Quorvex project. Reply Forward Archive" "at Quorvex"
screen_case "screen names (DE)" "$ANNA" "Ich habe mit Herrn Schwizgebel über die Firma Tavolix gesprochen." \
  "Von: Beat Schwizgebel. Betreff: Rechnung der Firma Tavolix. Guten Tag Frau Oberholzer, die Grösse passt." \
  "Schwizgebel über die Firma Tavolix" de-CH,en
screen_case "screen keeps words (EN)" "$DANIEL" "Please send me the report by Friday." \
  "Meeting with Fraiday Consulting and Reportix about the Sendr app" "send me the report by Friday"
screen_case "screen keeps words (DE)" "$ANNA" "Wäre das vielleicht besser geeignet?" \
  "Projekt Geeignix, Kontakt Bessa GmbH, Vielleichta AG" "vielleicht besser geeignet"
screen_case "screen keeps words (FR)" "$FLO" "Bonjour, je voudrais réserver une table pour deux personnes ce soir." \
  "Réservix, Tablo Studio, Personna SA, Bonjoura" "une table pour deux personnes"
screen_case "screen keeps words (IT)" "$ALICE" "Buongiorno, vorrei prenotare un tavolo per due persone stasera." \
  "Tavolix, Prenotax, Buongiornix, Stasira" "Buongiorno, vorrei prenotare un tavolo per due persone stasera"
screen_case "screen keeps words (ES)" "$MONICA" "Quisiera reservar una mesa para dos personas esta noche." \
  "Mesax, Reservix, Personix, Nochera" "una mesa para dos personas"

# Languages: German (Switzerland) writes Swiss spelling; the same speech without it keeps "ß". A
# Latin-only language list must not change what the model hears in normal speech.
say -v "$ANNA" -o "$work/swiss.aiff" "Das ist ein großer Erfolg mit 30.000 Besuchern."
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
short_case "$ANNA" "Ja"
short_case "$EDDY" "Nein"

if [ "$failures" -gt 0 ]; then
  echo "$failures transcription check(s) failed" >&2
  exit 1
fi
echo "All transcription checks passed"
