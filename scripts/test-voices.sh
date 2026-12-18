#!/usr/bin/env bash
# Tests the time limit on `say` in scripts/voices.sh (#254, D-130) with a stand-in `say` that hangs as often as asked,
# with a 2 s limit. Nothing here speaks or starts the app.
set -euo pipefail
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
# The stand-in hangs as `sleep 59.<this run's process ID>`, so two runs at once never see or stop each other's.
marker="sleep 59\\.$$\$"
trap 'pkill -f "$marker" 2>/dev/null || true; rm -rf "$work"' EXIT
# The stand-in: lists one voice for `-v ?`, hangs while its calls are at most STANDIN_HANGS (after writing part of
# its file), otherwise writes its file and ends with STANDIN_EXIT. The voice list hangs when STANDIN_LIST_HANGS is set.
cat > "$work/say" <<'STANDIN'
#!/bin/bash
file="" previous=""
for argument in "$@"; do
  [ "$previous" = -o ] && file=$argument
  previous=$argument
done
if [ "${2-}" = "?" ]; then
  [ -n "${STANDIN_LIST_HANGS-}" ] && exec /bin/sleep "$STANDIN_SLEEP"
  echo "Daniel              en_GB    # Hello! My name is Daniel."
  exit 0
fi
calls=$(( $(cat "$STANDIN_CALLS" 2>/dev/null || echo 0) + 1 ))
echo "$calls" > "$STANDIN_CALLS"
if [ "$calls" -le "${STANDIN_HANGS:-0}" ]; then
  echo partial > "$file"
  exec /bin/sleep "$STANDIN_SLEEP"
fi
echo clip > "$file"
exit "${STANDIN_EXIT:-0}"
STANDIN
chmod +x "$work/say"
export SAY_COMMAND="$work/say" SAY_TIME_LIMIT=2 STANDIN_CALLS="$work/calls" STANDIN_SLEEP="59.$$"

failures=0
fail() { echo "FAIL: $1" >&2; failures=$((failures + 1)); }

# run_case <hangs> <exit> [errtrap]: one `say` with a clip file, in a subshell with the scripts' shell options (and,
# with errtrap, test-session.sh's `set -E` and ERR trap). Leaves $status, $text (its stderr), $calls and $seconds.
run_case() {
  echo 0 > "$work/calls"
  rm -f "$work/clip.aiff"
  export STANDIN_HANGS="$1" STANDIN_EXIT="$2"
  local start=$SECONDS
  status=0
  text="$(
    set -euo pipefail
    if [ "${3-}" = errtrap ]; then
      set -E
      trap 'echo "ERR trap: $BASH_COMMAND" >&2; exit 1' ERR
    fi
    source scripts/voices.sh
    say -v Daniel -o "$work/clip.aiff" "Please send the report." 2>&1
  )" || status=$?
  seconds=$((SECONDS - start))
  calls="$(cat "$work/calls")"
}
lines() { printf '%s\n' "$text" | grep -c "$1" || true; }

# 1. A call that ends by itself: as before, no note.
run_case 0 0
[ "$status" = 0 ] || fail "normal call: exit $status ($text)"
[ "$(cat "$work/clip.aiff" 2>/dev/null)" = clip ] || fail "normal call: no clip written"
[ "$calls" = 1 ] || fail "normal call: $calls calls"
[ -z "$text" ] || fail "normal call printed: $text"
[ "$seconds" -le 1 ] || fail "normal call took $seconds s"

# 2. A call that hangs once: stopped at the limit, tried once more, one note naming the script, line and voice.
run_case 1 0
[ "$status" = 0 ] || fail "one hang: exit $status ($text)"
[ "$(cat "$work/clip.aiff" 2>/dev/null)" = clip ] || fail "one hang: no clip written"
[ "$calls" = 2 ] || fail "one hang: $calls calls"
[ "$(lines "^note: say at test-voices.sh:[0-9]* (voice Daniel, file $work/clip.aiff) hung for 2 s, tried once more$")" = 1 ] \
  || fail "one hang: expected one note naming the call, got: $text"
[ "$(printf '%s\n' "$text" | grep -c .)" = 1 ] || fail "one hang: more than the note: $text"
[ "$seconds" -le 4 ] || fail "one hang took $seconds s"

# 3. A call that hangs twice: fails with 124 within about two limits, naming the call; no stand-in or part file left.
run_case 2 0
[ "$status" = 124 ] || fail "two hangs: exit $status, expected 124 ($text)"
[ "$calls" = 2 ] || fail "two hangs: $calls calls"
[ "$(lines "^FAIL say at test-voices.sh:[0-9]* (voice Daniel, file $work/clip.aiff) hung twice for 2 s$")" = 1 ] \
  || fail "two hangs: expected the failure line naming the call, got: $text"
[ ! -e "$work/clip.aiff" ] || fail "two hangs: the part of the clip was left"
pgrep -f "$marker" >/dev/null && fail "two hangs: the stand-in is still running"
[ "$seconds" -le 7 ] || fail "two hangs took $seconds s"

# 4. A call that fails by itself: its exit status, at once, not retried.
run_case 0 3
[ "$status" = 3 ] || fail "failing call: exit $status, expected 3 ($text)"
[ "$calls" = 1 ] || fail "failing call: retried ($calls calls)"
[ "$(lines "^note:")" = 0 ] || fail "failing call: a note: $text"

# 5. One hang under test-session.sh's `set -E` and ERR trap: the trap stays quiet and the retry passes.
run_case 1 0 errtrap
[ "$status" = 0 ] || fail "one hang with the ERR trap: exit $status ($text)"
[ "$(lines "^ERR trap")" = 0 ] || fail "one hang with the ERR trap: the trap fired: $text"
[ "$calls" = 2 ] || fail "one hang with the ERR trap: $calls calls"

# 6. The voice list hanging twice while voices.sh is sourced: its own failure, not "voice … is not installed".
start=$SECONDS
status=0
text="$(
  set -euo pipefail
  export STANDIN_LIST_HANGS=1
  source scripts/voices.sh 2>&1
  echo "sourced"
)" || status=$?
seconds=$((SECONDS - start))
[ "$status" = 124 ] || fail "voice list: exit $status, expected 124 ($text)"
[ "$(lines "^FAIL listing the macOS voices (say -v '?') at voices.sh:[0-9]* hung twice for 2 s$")" = 1 ] \
  || fail "voice list: expected its failure line, got: $text"
[ "$(lines "not installed\|^sourced")" = 0 ] || fail "voice list: went on after the hang: $text"
[ "$seconds" -le 7 ] || fail "voice list took $seconds s"
pgrep -f "$marker" >/dev/null && fail "voice list: the stand-in is still running"

if [ "$failures" -gt 0 ]; then
  echo "$failures say time limit check(s) failed" >&2
  exit 1
fi
echo "say time limit checks passed"
