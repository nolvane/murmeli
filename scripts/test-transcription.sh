#!/usr/bin/env bash
# End-to-end test of the speech pipeline: generates speech with macOS voices in English, German,
# French, Italian and Spanish, runs it through the built app (`Murmeli transcribe`) and checks the words.
# Needs build/tools/Murmeli.app (TOOLS=1 scripts/build-app.sh) and, on the first run, internet access to
# download the speech model (~600 MB).
set -euo pipefail

cd "$(dirname "$0")/.."
BIN="build/tools/Murmeli.app/Contents/MacOS/Murmeli"
[ -x "$BIN" ] || { echo "Missing $BIN, run TOOLS=1 scripts/build-app.sh first" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

# shellcheck source=scripts/voices.sh
source scripts/voices.sh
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

# Snippets (#108, D-56): the phrase said on its own pastes the stored lines; inside a sentence it stays as said.
cat >"$work/snippets.txt" <<'EOF'
my signature => Best regards\nAlex Example
EOF
say -v "$DANIEL" -o "$work/snippet-alone.aiff" "My signature."
say -v "$DANIEL" -o "$work/snippet-sentence.aiff" "I will add my signature later."
alone="$("$BIN" transcribe "$work/snippet-alone.aiff" --dictionary "$work/snippets.txt")"
sentence="$("$BIN" transcribe "$work/snippet-sentence.aiff" --dictionary "$work/snippets.txt")"
if [[ "$alone" == $'Best regards\nAlex Example' && "$sentence" != *"Best regards"* \
      && "$(tr '[:upper:]' '[:lower:]' <<<"$sentence")" == *"signature"* ]]; then
  echo "ok   snippets: ${alone//$'\n'/⏎} | $sentence"
else
  echo "FAIL snippets: alone gave \"${alone//$'\n'/⏎}\", in a sentence \"$sentence\""
  failures=$((failures + 1))
fi

# Spoken punctuation (#120, D-63): a sign said between pauses becomes the sign, once; the word in a sentence stays.
punctuation_case() {
  local label=$1 voice=$2 text=$3 expected=$4
  say -v "$voice" -o "$work/punctuation.aiff" "$text"
  local result
  result="$("$BIN" transcribe "$work/punctuation.aiff")"
  if [[ "$result" == "$expected" ]]; then
    echo "ok   $label: $result"
  else
    echo "FAIL $label: expected \"$expected\", got \"$result\""
    failures=$((failures + 1))
  fi
}
punctuation_case "spoken signs de" "$ANNA" \
  "Hallo [[slnc 600]] Komma [[slnc 600]] wie geht es dir [[slnc 600]] Fragezeichen" "Hallo, wie geht es dir?"
punctuation_case "spoken signs en" "$DANIEL" \
  "That is great [[slnc 600]] exclamation mark [[slnc 600]] See you tomorrow [[slnc 600]] full stop" \
  "That is great! See you tomorrow."
punctuation_case "spoken sign word kept" "$ANNA" "Das Komma im Satz ist falsch." "Das Komma im Satz ist falsch."
# Numbered lists (#120 part 2, D-64): the start phrase, then ordinals, one line per item.
punctuation_case "numbered list de" "$ANNA" \
  "Nummerierte Liste [[slnc 600]] erstens Brot [[slnc 600]] zweitens Milch [[slnc 600]] drittens Käse" \
  $'1. Brot\n2. Milch\n3. Käse'
punctuation_case "numbered list en" "$DANIEL" \
  "Numbered list [[slnc 600]] first bread [[slnc 600]] second milk [[slnc 600]] third cheese" \
  $'1. Bread\n2. Milk\n3. Cheese'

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
# A known word right before a version number counts as a name (#104): "ICO" without it (checked on
# 2026-12-10), "haiku" with it.
screen_case "screen versioned name (IT)" "$ALICE" "Usiamo Haiku per i riassunti." \
  "Modelli: Lumivar Haiku 5.5, Lumivar Sonnet 5.5. Lumivar Haiku 5.5 è il più veloce." "haiku per i riassunti" it
# Words of the other windows on screen (#104): the name is only in a window next to the one you dictate
# into, ranked after its words. "Quervex" without it (checked on 2026-12-10).
other_screen_case() {
  local label=$1 voice=$2 text=$3 focused=$4 other=$5 must=$6
  say -v "$voice" -o "$work/screen.aiff" "$text"
  printf '%s\n' "$focused" >"$work/screen.txt"
  printf '%s\n' "$other" >"$work/other-screen.txt"
  local result
  result="$("$BIN" transcribe "$work/screen.aiff" --screen-text "$work/screen.txt" --other-screen-text "$work/other-screen.txt")"
  if [[ "$result" == *"$must"* ]]; then
    echo "ok   $label: $result"
  else
    echo "FAIL $label: expected '$must' in: $result"
    failures=$((failures + 1))
  fi
}
other_screen_case "screen other window (EN)" "$DANIEL" "Please forward the invoice to Siobhan Nakamura at Quorvex." \
  "Inbox. Reply Forward Archive. Meeting notes." \
  "From: Siobhan Nakamura. Subject: Invoice for the Quorvex project." "at Quorvex"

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
# With English among your languages (#114, D-88) a short clip is first heard without the sentence, and that result is
# kept only from three words on, so "Ja" and "Nein" still get the sentence.
short_case() {
  local voice=$1 word=$2; shift 2
  say -v "$voice" -o "$work/short.aiff" "$word"
  local result
  result="$("$BIN" transcribe "$work/short.aiff" "$@")"
  if [[ "$result" == "$word"* ]]; then
    echo "ok   short word context ($voice, $*): $result"
  else
    echo "FAIL short word context ($voice, $*): expected '$word', got: $result"
    failures=$((failures + 1))
  fi
}
short_case "$ANNA" "Ja" --languages de-CH
short_case "$EDDY" "Nein" --languages de-CH
short_case "$ANNA" "Ja" --languages de-CH,en --context de
short_case "$EDDY" "Nein" --languages de-CH,en --context de

# Files (#117, D-78): two minutes of speech cut into 12-second pieces come out complete, without a doubled or lost
# word where they were cut, the same as in one piece; the file stays unchanged; other formats open; a file without
# speech or one that can't be read says so.
text=""
file_words=(apple bridge candle dolphin engine forest guitar harbor island jacket kitchen lemon mountain notebook orange pencil quarter river saddle tiger)
for word in "${file_words[@]}"; do
  text+="The next word on our list is $word, and we will talk about the $word for a little while before we move on. "
done
say -v "$DANIEL" -o "$work/long.m4a" --file-format=m4af "$text"
before="$(md5 -q "$work/long.m4a") $(stat -f %m "$work/long.m4a")"
pieces="$("$BIN" transcribe-file "$work/long.m4a" --piece-seconds 12)"
whole="$("$BIN" transcribe-file "$work/long.m4a" --piece-seconds 600)"
after="$(md5 -q "$work/long.m4a") $(stat -f %m "$work/long.m4a")"
check "file in pieces" "$pieces" "$(IFS=,; echo "${file_words[*]}")"
pieces_words=$(wc -w <<<"$pieces" | tr -d ' ')
whole_words=$(wc -w <<<"$whole" | tr -d ' ')
mentions=$({ grep -oiE "the next word on our list" <<<"$pieces" || true; } | wc -l | tr -d ' ')
doubled=$(perl -ne 'print "$1 " while /\b(\w+)[,.]? \1\b/gi' <<<"$pieces")
if [ "$mentions" -eq 20 ] && [ -z "$doubled" ] && [ $((pieces_words - whole_words)) -le 3 ] && [ $((whole_words - pieces_words)) -le 3 ]; then
  echo "ok   file in pieces: $pieces_words words, $whole_words in one piece, 20 of 20 sentences"
else
  echo "FAIL file in pieces: $pieces_words words vs $whole_words in one piece, $mentions of 20 sentences, doubled: '$doubled'"
  failures=$((failures + 1))
fi
if [ "$before" == "$after" ]; then echo "ok   file unchanged"; else echo "FAIL file changed by transcribing"; failures=$((failures + 1)); fi
say -v "$DANIEL" -o "$work/short.aiff" "Please send me the report by Friday."
afconvert -f WAVE -d LEI16@16000 "$work/short.aiff" "$work/short.wav"
afconvert -f caff -d aac "$work/short.aiff" "$work/short.caf"
afconvert -f mp4f -d aac "$work/short.aiff" "$work/short.mp4"
for format in aiff wav caf mp4; do
  check "file .$format" "$("$BIN" transcribe-file "$work/short.$format")" "report,friday"
done
afconvert -f WAVE -d LEI16@16000 "$work/short.aiff" "$work/silent.wav"
python3 -I - "$work/silent.wav" <<'PY'
import sys, wave
w = wave.open(sys.argv[1], 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000); w.writeframes(bytes(16000 * 2 * 5)); w.close()
PY
# A file of a fifth of a second: the model refuses audio that short, so the piece gets silence after it (D-78).
python3 -I - "$work/tiny.wav" <<'PY'
import sys, wave
w = wave.open(sys.argv[1], 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000); w.writeframes(bytes(3200 * 2)); w.close()
PY
printf 'not audio at all' >"$work/broken.wav"
for case in "silent.wav|No speech" "tiny.wav|No speech" "broken.wav|can't read"; do
  IFS='|' read -r name expected <<<"$case"
  # The messages are checked in English, whatever the language of this Mac.
  if message="$("$BIN" transcribe-file "$work/$name" -AppleLanguages "(en)" 2>&1 >/dev/null)"; then
    echo "FAIL file $name: transcribed, expected '$expected'"
    failures=$((failures + 1))
  elif [[ "$message" == *"$expected"* ]]; then
    echo "ok   file $name: $message" | tail -1
  else
    echo "FAIL file $name: '$message', expected '$expected'"
    failures=$((failures + 1))
  fi
done

if [ "$failures" -gt 0 ]; then
  echo "$failures transcription check(s) failed" >&2
  exit 1
fi
echo "All transcription checks passed"
