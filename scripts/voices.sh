# Sourced by every test script that speaks a clip: picks macOS voices by name and locale, and puts a time limit on
# `say`.
# shellcheck shell=bash

# A hanging `say` is stopped and tried once more (#254, D-130). On 2026-12-18 one call used no CPU for 10 minutes in
# Local CI, until the load gate's watchdog stopped the run without naming the command. The function has the command's
# name, so every `say` of a script that sources this file goes through it. It keeps the command's output and exit
# status; only a hang is retried. A second hang fails with 124 and a line naming the call. Every command in it is
# guarded, since test-session.sh runs with `set -E` and an ERR trap. SAY_TIME_LIMIT (seconds) and SAY_COMMAND (a
# stand-in) are for scripts/test-voices.sh.
say() {
  local limit=${SAY_TIME_LIMIT:-30} command_name=${SAY_COMMAND:-say}
  local where="${BASH_SOURCE[1]##*/}:${BASH_LINENO[0]}" voice="" file="" previous="" argument attempt pid start status
  for argument in "$@"; do
    case "$previous" in -v) voice=$argument ;; -o) file=$argument ;; esac
    previous=$argument
  done
  local what="say at $where (voice ${voice:-default}${file:+, file $file})"
  if [ "$voice" = "?" ]; then what="listing the macOS voices (say -v '?') at $where"; fi
  for attempt in 1 2; do
    command "$command_name" "$@" </dev/null &
    pid=$!
    start=$SECONDS
    while kill -0 "$pid" 2>/dev/null && [ $((SECONDS - start)) -lt "$limit" ]; do
      sleep 0.1
    done
    if ! kill -0 "$pid" 2>/dev/null; then
      status=0
      wait "$pid" || status=$?
      return "$status"
    fi
    # Stopped quietly: the shell's job message ("Terminated") would only add a line to the log.
    { kill -TERM "$pid" || true; sleep 0.5; kill -KILL "$pid" || true; wait "$pid" || true; } 2>/dev/null
    if [ -n "$file" ]; then rm -f "$file"; fi
    if [ "$attempt" = 1 ]; then echo "note: $what hung for $limit s, tried once more" >&2; fi
  done
  echo "FAIL $what hung twice for $limit s" >&2
  return 124
}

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
