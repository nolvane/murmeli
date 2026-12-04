# Sourced by test-transcription.sh and test-dictation.sh: picks macOS voices by name and locale.
# shellcheck shell=bash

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
