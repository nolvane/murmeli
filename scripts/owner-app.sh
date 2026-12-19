# The owner's installed Murmeli and the release checks (#258, D-131). Sourced by scripts/test-session.sh and
# scripts/check.sh. The end-to-end checks compare the owner's data before and after (D-43); a running Murmeli
# changes it by itself (dictations past their retention, settings from another Mac, notes, statistics), so the checks
# refuse to start while it runs instead of failing falsely at "owner's data".
#   owner_app_running             true while an app with the owner's bundle identifier runs
#   owner_data_problem <a> <b>    prints why the owner's data check fails (nothing when <a> equals <b>)
#   OWNER_APP_QUIT                what to do about it
# Matched by the exact bundle identifier, which a development build (build/Murmeli.app) shares because it writes the
# same data; the test build (….test), "Murmeli Test Keys" (….test.keys) and "Murmeli Update Test" (….updatetest)
# have their own. The identifier is set here, never taken from the environment, so a leftover variable cannot turn
# the check off; only scripts/test-owner-app.sh reassigns it after sourcing, for its stand-in apps.

OWNER_APP_ID="io.github.nolvane.murmeli"
OWNER_APP_QUIT="quit Murmeli (its menu bar icon → Quit Murmeli) and run again: while it runs, it changes its own history, settings and notes, which the check compares (#258)"

owner_app_running() {
  local found
  # Without lsappinfo nothing can tell, so it counts as running, and the reason goes to stderr.
  if ! command -v lsappinfo >/dev/null 2>&1; then
    echo "lsappinfo is missing, so the check cannot tell whether the installed Murmeli runs" >&2
    return 0
  fi
  found="$(lsappinfo find "bundleid=$OWNER_APP_ID" 2>/dev/null || true)"
  [ -n "$found" ]
}

owner_data_problem() {
  if [ "$1" = "$2" ]; then return 0; fi
  # The checks refuse to start while it runs, so running now means it was started during the run.
  if owner_app_running; then
    echo "the owner's settings, history, dictionary, notes or model files changed during the test, and the installed Murmeli was started during it, so it may have changed them: $OWNER_APP_QUIT"
  else
    echo "the owner's settings, history, dictionary, notes or model files changed during the test"
  fi
  return 0
}
