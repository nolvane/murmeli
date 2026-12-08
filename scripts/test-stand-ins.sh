# Stand-in apps and dictations for the rewriting checks (#95, #94, D-43). Sourced after scripts/test-session.sh.
# Provides: the clip and its key words, the rule app and the stand-in browser, open_stand_in, dictate_into,
# check_main_thread, expect_rewritten. Fails at once without the rewriting model in Murmeli's Models folder.

REWRITE_MODEL="$OWNER_MODELS/Qwen3.5-4B-Q4_K_M.gguf"
[ -f "$REWRITE_MODEL" ] || fail "the rewriting model is not on this Mac: run scripts/test-rewriting.sh once, it downloads it (2.7 GB)"

source scripts/voices.sh
DANIEL="$(voice Daniel en_GB)"
say -v "$DANIEL" -o "$session/clip.aiff" "Please send the quarterly report to the whole team by Friday."
clip_seconds="$(afinfo "$session/clip.aiff" | awk '/estimated duration/ { print $3 }')"
expected=(quarterly report team friday)
main_thread_limit_ms=50

# The stand-ins: copies of the text field app under other bundle identifiers.
RULE_ID="io.github.nolvane.murmeli.test.rule"
WEB_ID="io.github.nolvane.murmeli.test.web"
stand_in() {
  local name=$1 id=$2 app="$session/$1.app"
  cp -R "$target_app" "$app"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $id" -c "Set :CFBundleName $name" "$app/Contents/Info.plist"
  echo "$app"
}
rule_app="$(stand_in "Rule Target" "$RULE_ID")"
web_app="$(stand_in "Web Target" "$WEB_ID")"

# Opens a stand-in ($1: app bundle) writing to $2 and keeps its process for the cleanup.
open_stand_in() {
  open -n "$1" --args "$2" 1200
  for _ in $(seq 1 25); do [ -f "$2" ] && break; sleep 0.2; done
  [ -f "$2" ] || fail "the stand-in $(basename "$1") did not start"
  extra_pids="$extra_pids $(pgrep -f "$1/Contents/MacOS/dictation-target" | head -1 || true)"
}
# Dictates the clip into a stand-in. $1 case name, $2 bundle id, $3 field file, $4 plain or web.
# Leaves the case's step lines in $case_lines.
dictate_into() {
  local name=$1 id=$2 file=$3 field=$4 before pastes speak text missing
  step="$name"
  before="$(wc -l <"$session/steps.log")"
  pastes="$(steps "pasted\|copied only")"
  rm -f "$file" "$file.focused"
  sleep 0.6
  echo "$field" >"$file.focus"
  for _ in $(seq 1 50); do [ -f "$file.focused" ] && break; sleep 0.1; done
  [ -f "$file.focused" ] || fail "the $field field did not get the focus within 5 s"
  "$helper" clipboard-mark "murmeli-test-marker"
  "$helper" frontmost "$id" || fail "see above"
  speak="$(echo "$clip_seconds - 0.2" | bc)"
  local recordings
  recordings="$(steps "recording started")"
  keys hold "$speak" &
  hold_pid=$!
  wait_step "recording started" 5 "$recordings" || fail "the shortcut did not start a recording within 5 s"
  wait "$hold_pid" || fail "the key helper failed"
  hold_pid=""
  wait_step "pasted\|copied only" 30 "$pastes" || fail "nothing was pasted within 30 s"
  case "$(grep "^pasted\|^copied only" "$session/steps.log" | tail -1)" in
    "copied only"*) fail "the text was only copied: Murmeli Test has no Accessibility access" ;;
    "pasted without a text field") fail "the paste found no text field" ;;
  esac
  local deadline=$((SECONDS + 3))
  while :; do
    text="$(tr '[:upper:]' '[:lower:]' <"$file" 2>/dev/null || true)"
    missing=""
    for word in "${expected[@]}"; do [[ " $text " =~ [^a-z]$word[^a-z] ]] || missing="$missing $word"; done
    [ -z "$missing" ] && break
    [ "$SECONDS" -lt "$deadline" ] || fail "missing$missing in the $field field: $(cat "$file" 2>/dev/null)"
    sleep 0.2
  done
  "$helper" clipboard-wait "murmeli-test-marker" 3 || fail "see above"
  sleep 0.5
  case_lines="$(tail -n +"$((before + 1))" "$session/steps.log")"
  check_main_thread
}

# No main-thread step of the case over the limit; the longest is printed.
check_main_thread() {
  local busy
  busy="$(echo "$case_lines" | grep "^main thread" || true)"
  [ -n "$busy" ] && echo "     $step: longest $(echo "$busy" | awk '$(NF-1) + 0 >= max { max = $(NF-1) + 0; line = $0 } END { print line }')"
  echo "$busy" | awk -v limit="$main_thread_limit_ms" '$(NF-1) > limit { found = 1 } END { exit found ? 0 : 1 }' \
    && fail "the main thread was busy for longer than $main_thread_limit_ms ms: $(echo "$busy" | tr '\n' ';')"
  return 0
}

# The case's rewrite line must be "rewritten $1"; anything else fails with its reason.
expect_rewritten() {
  local line
  line="$(echo "$case_lines" | grep -E "^(rewritten|not rewritten)" | tail -1 || true)"
  [ -n "$line" ] || fail "no rewriting step: $(echo "$case_lines" | grep -E '^rewriting' | tr '\n' ';' || true)"
  [[ "$line" == "rewritten $1 "* ]] || fail "$line"
  echo "$case_lines" | grep -q "^main thread rewriting" || fail "no main thread timing while rewriting"
}
