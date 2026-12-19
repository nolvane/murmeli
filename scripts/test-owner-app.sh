#!/usr/bin/env bash
# Checks scripts/owner-app.sh (#258, D-131) with stand-in apps: an app with the owner's bundle identifier counts as
# the installed Murmeli, the test builds' identifiers never do, and the owner's data check names a Murmeli started
# during the run. The stand-ins are app bundles whose executable is a shell script that sleeps; they run in the
# background (LSBackgroundOnly) and are stopped at the end. Local CI quick, a few seconds.
set -euo pipefail

cd "$(dirname "$0")/.."
work="$(mktemp -d)"
# Each stand-in execs a sleep of its own length (60 to 63 s) with this run's process ID as the fraction, so a pattern
# finds exactly one stand-in of this run.
marker() { echo "^/bin/sleep $1\\.$$\$"; }
cleanup() {
  pkill -f "^/bin/sleep 6[0-3]\\.$$\$" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

# A made-up identifier per run, so a run never sees the owner's Murmeli or another run's stand-ins.
base="io.github.nolvane.murmeli.ownercheck$$"
failures=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected $3, got $2"; failures=$((failures + 1)); fi
}

# Starts a stand-in app with bundle identifier $1 sleeping $2 s, and waits until its process runs and LaunchServices
# lists it (LaunchServices lists a launch before its process runs, and a launch can still fail then).
start_stand_in() {
  local app="$work/$1.app"
  mkdir -p "$app/Contents/MacOS"
  cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>stand-in</string>
  <key>CFBundleIdentifier</key><string>$1</string>
  <key>CFBundleName</key><string>Stand-in</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSBackgroundOnly</key><true/>
</dict></plist>
PLIST
  printf '#!/bin/sh\nexec /bin/sleep %s.%s\n' "$2" "$$" >"$app/Contents/MacOS/stand-in"
  chmod +x "$app/Contents/MacOS/stand-in"
  open -n -g "$app"
  local deadline=$((SECONDS + 10))
  until pgrep -f "$(marker "$2")" >/dev/null && [ -n "$(lsappinfo find "bundleid=$1")" ]; do
    [ "$SECONDS" -lt "$deadline" ] || { echo "FAIL the stand-in $1 did not start within 10 s"; exit 1; }
    sleep 0.1
  done
}

running() { if owner_app_running; then echo running; else echo "not running"; fi; }

# shellcheck source=scripts/owner-app.sh
source scripts/owner-app.sh
OWNER_APP_ID="$base"

check "nothing running" "$(running)" "not running"
check "plain data change, nothing running" "$(owner_data_problem a b)" \
  "the owner's settings, history, dictionary, notes or model files changed during the test"
check "same data" "$(owner_data_problem a a)" ""

# The test builds' identifiers end in more than the owner's one; none of them counts.
start_stand_in "$base.test" 60
start_stand_in "$base.test.keys" 61
start_stand_in "$base.updatetest" 62
check "only the test builds running" "$(running)" "not running"

start_stand_in "$base" 63
check "the owner's identifier running" "$(running)" "running"
case "$(owner_data_problem a b)" in
  *"installed Murmeli was started during it"*"Quit Murmeli"*) check "data change while it runs names it" yes yes ;;
  *) check "data change while it runs names it" "$(owner_data_problem a b)" "a line naming the started Murmeli" ;;
esac
check "same data while it runs" "$(owner_data_problem a a)" ""

# Under test-session.sh's set -E and ERR trap, the calls must not trip the trap.
trapped="$(bash -c 'set -E; trap "echo trapped" ERR; source scripts/owner-app.sh; OWNER_APP_ID=nobody.example.none
  if owner_app_running; then echo running; fi; owner_data_problem a a; owner_data_problem a b >/dev/null; echo done')"
check "set -E and an ERR trap" "$trapped" "done"

# The stand-in's entry goes away when it ends.
pkill -f "$(marker 63)" || true
deadline=$((SECONDS + 10))
while [ -n "$(lsappinfo find "bundleid=$base")" ] && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.1; done
check "after it quit" "$(running)" "not running"

if [ "$failures" -gt 0 ]; then
  echo "FAIL $failures installed Murmeli checks failed" >&2
  exit 1
fi
echo "installed Murmeli checks passed"
