#!/usr/bin/env bash
# Shared harness of the end-to-end checks of the release stage (#45, #93, D-28, D-43). Sourced by a check
# script after it sets CHECK (its name, for the failure line). Provides:
#   fail, steps, wait_step, keys, owner_state, check_owner_data, start_test_build, start_target, send_command, model_clone,
#   extra_pids (stand-ins a check starts itself, quit by the cleanup),
#   a cleanup trap that quits the test processes and the mirror, puts the clipboard back, compares the owner's
#   data also when a check fails midway or is interrupted, removes the session folder and prints the duration.
# One-time setup (docs/releasing.md): Accessibility for "Murmeli Test" (build/test/Murmeli.app) and for
# "Murmeli Test Keys" (build/test/Murmeli Test Keys.app). Needs an unlocked screen and the installed Murmeli quit (#258).

# shellcheck source=scripts/owner-app.sh
source scripts/owner-app.sh

TEST_APP="build/test/Murmeli.app"
KEYS_APP="build/test/Murmeli Test Keys.app"
OWNER_SUPPORT="$HOME/Library/Application Support/Murmeli"
OWNER_MODELS="$OWNER_SUPPORT/Models"
OWNER_DOMAIN="io.github.nolvane.murmeli"
OWNER_HISTORY="$OWNER_SUPPORT/History"
SHARED_MODELS="$HOME/Library/Application Support/FluidAudio"
TARGET_ID="io.github.nolvane.murmeli.test.target"
check_started=$SECONDS

step="preconditions"
session=""
# A command that fails outside a condition still ends with the one failure line (#93).
set -E
trap 'fail "the command \"$BASH_COMMAND\" failed (line $LINENO)"' ERR
fail() {
  echo "FAIL ${CHECK:-check}, step \"$step\": $1" >&2
  if [ -n "$session" ] && [ -s "$session/steps.log" ]; then
    echo "Steps of Murmeli Test:" >&2
    sed 's/^/  /' "$session/steps.log" >&2
  fi
  exit 1
}

# The owner's data that a check must leave alone: the settings that matter (read only), the history's and the
# dictionary's checksums, and the model folders' names and sizes (no checksums of gigabytes).
owner_state() {
  local key
  for key in shortcut.pushToTalk shortcut.toggle spokenLanguages historyRetention dictionaryFolder murmeliFolder notesFolder stats languageUsage; do
    printf '%s ' "$key"
    defaults read "$OWNER_DOMAIN" "$key" 2>/dev/null | shasum -a 256 || true
  done
  if [ -d "$OWNER_HISTORY" ]; then find "$OWNER_HISTORY" -type f -exec shasum -a 256 {} + | sort; fi
  local folder
  folder="$(defaults read "$OWNER_DOMAIN" dictionaryFolder 2>/dev/null || echo "$OWNER_SUPPORT")"
  if [ -f "$folder/Dictionary.txt" ]; then shasum -a 256 "$folder/Dictionary.txt"; fi
  # The Murmeli folder (#200, AC11): its dictionary, and its notes' names and sizes.
  local root
  root="$(defaults read "$OWNER_DOMAIN" murmeliFolder 2>/dev/null || true)"
  if [ -n "$root" ] && [ -f "$root/Dictionary/Dictionary.txt" ]; then shasum -a 256 "$root/Dictionary/Dictionary.txt"; fi
  if [ -n "$root" ] && [ -d "$root/Notes" ]; then (cd "$root/Notes" && find . -maxdepth 1 -type f -exec stat -f '%z %N' {} + | sort); fi
  [ -d "$OWNER_MODELS" ] && (cd "$OWNER_MODELS" && find . -type f -exec stat -f '%z %N' {} + | sort)
  # FluidAudio's shared folder: only whether it and its model folders are there (other apps may write in it).
  [ -d "$SHARED_MODELS" ] && (cd "$SHARED_MODELS" && find . -maxdepth 2 -type d | sort)
  return 0
}

# A check's "owner's data" step: fails when the owner's data differs from the start, naming a Murmeli started
# during the run (#258, D-131).
check_owner_data() {
  step="owner's data"
  local problem
  problem="$(owner_data_problem "$owner_before" "$(owner_state)")"
  if [ -n "$problem" ]; then fail "$problem"; fi
  return 0
}

session="$(mktemp -d)"
helper="$session/helper"
saved_clipboard=0
app_pid=""
target_pid=""
hold_pid=""
mirror_pid=""
# More stand-in apps a check starts (#95); quit with the others.
extra_pids=""
owner_before=""
cleanup() {
  local status=$?
  set +e
  trap - ERR
  # An interrupted hold must not leave Control down.
  if [ -n "$hold_pid" ]; then kill "$hold_pid" 2>/dev/null || true; keys hold 0 2>/dev/null || true; fi
  [ -n "$target_pid" ] && kill "$target_pid" 2>/dev/null || true
  [ -n "$app_pid" ] && kill "$app_pid" 2>/dev/null || true
  [ -n "$mirror_pid" ] && kill "$mirror_pid" 2>/dev/null || true
  for pid in $extra_pids; do kill "$pid" 2>/dev/null || true; done
  [ -n "$session" ] && pkill -f "$TEST_APP/Contents/MacOS/Murmeli --test-session $session" 2>/dev/null
  # Until they are gone, so nothing still writes into the folder removed below.
  local pid
  for pid in $app_pid $mirror_pid $target_pid $extra_pids; do
    for _ in $(seq 1 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  done
  # A check's own cleanup (#97), also after a failure.
  if declare -F check_cleanup >/dev/null; then check_cleanup; fi
  [ "$saved_clipboard" = 1 ] && "$helper" clipboard-restore "$session/clipboard" 2>/dev/null || true
  # Also after a failure or Ctrl-C: the owner's data must be unchanged (#93).
  local problem=""
  if [ -n "$owner_before" ]; then problem="$(owner_data_problem "$owner_before" "$(owner_state)")"; fi
  if [ -n "$problem" ]; then
    echo "FAIL ${CHECK:-check}: $problem" >&2
    status=1
  fi
  # A folder left read-only by a check must not keep dictated text behind.
  if [ -n "$session" ]; then
    chmod -R u+w "$session" 2>/dev/null
    rm -rf "$session"
  fi
  echo "     ${CHECK:-check}: $((SECONDS - check_started)) s"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# Before anything starts: the installed Murmeli changes the owner's data by itself while it runs (#258, D-131).
if owner_app_running; then fail "the installed Murmeli is running: $OWNER_APP_QUIT"; fi
for app in "$TEST_APP" "$KEYS_APP"; do
  [ -d "$app" ] || fail "missing $app: run TEST_HOOKS=1 scripts/build-app.sh first"
  if codesign -dv "$app" 2>&1 | grep -c "Signature=adhoc" >/dev/null; then
    fail "$app is signed ad hoc, so macOS forgets its Accessibility access: rebuild it with a signing identity"
  fi
done
[ -d "$OWNER_MODELS/parakeet-ultra" ] || fail "the speech model is not on this Mac: start Murmeli once and let it download the model"

# Runs a key command in the signed key app, so macOS asks that app for the grant to post keys. It succeeds
# when the app printed "ok"; otherwise its message goes to stderr.
keys() {
  local out timeout=10
  [ "$1" = hold ] && timeout="$(echo "${2:-0} + 10" | bc | cut -d. -f1)"
  out="$(mktemp "$session/keys.XXXXXX")"
  open -n -g "$KEYS_APP" --stdout "$out.out" --stderr "$out.err" --args "$@" || return 1
  local deadline=$((SECONDS + timeout))
  while [ "$SECONDS" -lt "$deadline" ]; do
    grep -qx "ok" "$out.out" 2>/dev/null && return 0
    if [ -s "$out.err" ]; then cat "$out.err" >&2; return 1; fi
    sleep 0.1
  done
  echo "Murmeli Test Keys did not answer within $timeout s." >&2
  return 1
}

# The text field runs as a small app launched through LaunchServices, so macOS lets it come to the front.
target_app="$session/Dictation Target.app"
target="$target_app/Contents/MacOS/dictation-target"
mkdir -p "$target_app/Contents/MacOS"
cat >"$target_app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>dictation-target</string>
  <key>CFBundleIdentifier</key><string>$TARGET_ID</string>
  <key>CFBundleName</key><string>Dictation Target</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
swiftc -O scripts/test-dictation-helper.swift -o "$helper" || fail "the key helper does not compile"
keys preflight || fail "see above"
"$helper" shortcuts || fail "see above"
swiftc -O scripts/dictation-target.swift -o "$target" || fail "the text field window does not compile"

owner_before="$(owner_state)"
"$helper" clipboard-save "$session/clipboard"
saved_clipboard=1

# Number of steps.log lines starting with $1.
steps() {
  local count
  count="$(grep -c "^$1" "$session/steps.log" 2>/dev/null || true)"
  echo "${count:-0}"
}

# Waits until steps.log has more than $3 (default 0) lines starting with $1, at most $2 seconds.
wait_step() {
  local deadline=$((SECONDS + $2))
  while [ "$SECONDS" -lt "$deadline" ]; do
    [ "$(steps "$1")" -gt "${3:-0}" ] && return 0
    sleep 0.2
  done
  return 1
}

# Starts the test build on the session folder with extra arguments ($@) and waits for it.
start_test_build() {
  step="app start"
  : >"$session/steps.log"
  rm -f "$session/commands"
  open -n "$TEST_APP" --args --test-session "$session" "$@" || fail "could not open $TEST_APP"
  wait_step "started" 20 || fail "the test build did not start within 20 s"
  app_pid="$(pgrep -f "$TEST_APP/Contents/MacOS/Murmeli --test-session $session" | head -1 || true)"
  [ -n "$app_pid" ] || fail "the test build started but its process was not found"
  if grep -q "^accessibility missing" "$session/steps.log"; then
    fail "Murmeli Test has no Accessibility access: allow it once in System Settings → Privacy & Security → Accessibility"
  fi
  grep -q "^shortcut unavailable" "$session/steps.log" && fail "another app owns the test shortcut Control-Option-Shift-F19"
  grep -q "^test registry refused" "$session/steps.log" && fail "the test build refused the mirror's address"
  return 0
}

# Waits until the speech model is ready (or failed), at most $1 seconds (default 240).
wait_model() {
  step="model ready"
  local deadline=$((SECONDS + ${1:-240}))
  while [ "$SECONDS" -lt "$deadline" ]; do
    grep -q "^model ready$" "$session/steps.log" && return 0
    grep -q "^model failed$" "$session/steps.log" && fail "the speech model could not be loaded"
    sleep 0.2
  done
  fail "the speech model was not ready within ${1:-240} s (the first start of a new test build prepares it for the Neural Engine)"
}

# Opens the text field window writing to $session/field.txt.
start_target() {
  step="text field"
  open -n "$target_app" --args "$session/field.txt" 120
  for _ in $(seq 1 25); do [ -f "$session/field.txt" ] && break; sleep 0.2; done
  [ -f "$session/field.txt" ] || fail "the text field window did not start"
  target_pid="$(pgrep -f "$target" | head -1 || true)"
  sleep 1
}

# Appends a command line ($*) to the session's commands file and waits until the test build ran it.
send_command() {
  local name=$1 count
  count="$(steps "command $name ")"
  echo "$*" >>"$session/commands"
  wait_step "command $name " 5 "$count" || fail "the test build did not take the command \"$*\" within 5 s"
  grep "^command $name " "$session/steps.log" | tail -1 | grep -q " done$" \
    || fail "the test build does not know the command \"$name\""
}

# Clones the owner's model folder $1 (relative to Models) into $2, instantly and without extra disk (APFS).
model_clone() {
  mkdir -p "$(dirname "$2")"
  [ -d "$OWNER_MODELS/$1" ] || fail "the model $1 is not on this Mac: start Murmeli once and let it download it"
  cp -cR "$OWNER_MODELS/$1" "$2" || fail "could not clone the model folder $1 (an APFS clone, see the message above)"
}
