#!/usr/bin/env bash
# Tests scripts/notary.sh, the credential check of make-release.sh (#62), with a fake `xcrun` that prints a
# chosen output and records its arguments. Nothing here talks to Apple or reads a real keychain.
set -euo pipefail
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
cat > "$work/bin/xcrun" <<'FAKE'
#!/bin/bash
echo "$*" >> "$FAKE_XCRUN_CALLS"
printf '%s\n' "$FAKE_XCRUN_OUTPUT"
exit "${FAKE_XCRUN_EXIT:-1}"
FAKE
chmod +x "$work/bin/xcrun"
export PATH="$work/bin:$PATH" FAKE_XCRUN_CALLS="$work/calls"

failures=0
fail() { echo "FAIL: $1" >&2; failures=$((failures + 1)); }

# run_check <exit> <output> [keychain]: runs the check the way make-release.sh does (same shell options,
# sourced after NOTARY_PROFILE is set) and leaves its exit status in $status and its text in $text.
run_check() {
  export FAKE_XCRUN_EXIT="$1" FAKE_XCRUN_OUTPUT="$2"
  : > "$work/calls"
  status=0
  text="$(
    set -euo pipefail
    NOTARY_PROFILE=demo-profile
    NOTARY_KEYCHAIN="${3-}"
    source scripts/notary.sh
    check_notary_credentials 2>&1
  )" || status=$?
}
expect() { # expect <label> <status> <text must contain> [text must not contain]
  if [ "$status" != "$2" ]; then fail "$1: exit $status, expected $2 ($text)"; fi
  case "$text" in *"$3"*) ;; *) fail "$1: missing \"$3\" in: $text" ;; esac
  if [ -n "${4-}" ]; then case "$text" in *"$4"*) fail "$1: must not contain \"$4\": $text" ;; esac; fi
}

kc="$work/notary.keychain-db"
touch "$kc"

run_check 1 "Error: No Keychain password item found for profile: demo-profile" ""
expect "AC1 profile not found" 1 "demo-profile was not found" "rejected"
expect "AC1 says how to store it" 1 "store-credentials"

run_check 1 "Error: HTTP status code: 401. Invalid credentials. Username or password is incorrect." ""
expect "AC2 password rejected" 1 "rejected" "was not found"
expect "AC2 asks for a new password" 1 "app-specific password"

run_check 1 "Error: The notary.keychain-db is locked. Use Keychain Access or the \`security unlock-keychain\` command." "$kc"
expect "AC3 locked, names the keychain" 1 "$kc"
expect "AC3 locked, names the command" 1 "security unlock-keychain"

run_check 1 "Error: The login.keychain-db is locked." ""
expect "locked without NOTARY_KEYCHAIN" 1 "holds demo-profile is locked"

run_check 0 "unused" "$work/missing.keychain-db"
expect "AC4 keychain file missing" 1 "does not exist"
if [ -s "$work/calls" ]; then fail "AC4: notarytool must not run for a missing keychain file"; fi

run_check 0 "unused" "relative/path.keychain-db"
expect "NOTARY_KEYCHAIN must be absolute" 1 "absolute"

run_check 1 "
Error: The Internet connection appears to be offline.
second line that must stay hidden" ""
expect "AC5 other error shows the first line" 1 "The Internet connection appears to be offline" "second line"
expect "AC5 not the credentials message" 1 "could not check" "was not found"

run_check 1 "Error: cannot sign in anne@example.org right now" ""
expect "AC8 no Apple Account in the output" 1 "could not check" "anne@example.org"

run_check 0 "Successfully received submission history." "$kc"
expect "AC6 works with a keychain" 0 ""
grep -qxF -- "notarytool history --keychain-profile demo-profile --keychain $kc" "$work/calls" \
  || fail "AC6: the check must pass the profile and the keychain: $(cat "$work/calls")"

run_check 0 "Successfully received submission history." ""
expect "AC7 works without a keychain" 0 ""
grep -qxF -- "notarytool history --keychain-profile demo-profile" "$work/calls" \
  || fail "AC7: without NOTARY_KEYCHAIN the call is exactly as before: $(cat "$work/calls")"

# AC6: the submit and log calls use the same arguments, and no call names the profile on its own.
for call in "notarytool submit" "notarytool log"; do
  grep -F "$call" scripts/make-release.sh | grep -q -F '"${notary_args[@]}"' \
    || fail "AC6: make-release.sh: \"$call\" must use \"\${notary_args[@]}\""
done
if grep -n -e '--keychain-profile' scripts/make-release.sh; then
  fail "AC6: make-release.sh names --keychain-profile itself instead of using notary_args"
fi

# AC10: the check runs only for a real release, never for --test; and both scripts parse.
bash -n scripts/notary.sh scripts/make-release.sh || fail "a script does not parse"
awk '/^if \[ "\$test_build" = 1 \]; then$/ { branch = "test" } /^else$/ && branch == "test" { branch = "release" }
     /check_notary_credentials/ { print branch }' scripts/make-release.sh | grep -qx release \
  || fail "AC10: check_notary_credentials must be called only in the release branch"

if [ "$failures" -ne 0 ]; then echo "$failures notary check(s) failed" >&2; exit 1; fi
echo "Notary checks passed"
