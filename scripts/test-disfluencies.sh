#!/usr/bin/env bash
# Disfluency rules against their tuning and held-out sets (#123, D-66), without the app or the speech model: every
# must-keep case stays as said and no set and language gets fewer cases right than scripts/disfluencies/baseline.json.
# Prints the score per set and language and every case whose result changed. `--record` writes a new baseline, only
# when nothing got worse. Also runs in `swift test` (Local CI quick).
set -uo pipefail

cd "$(dirname "$0")/.."
if [ "${1:-}" = "--record" ]; then export MURMELI_RECORD_DISFLUENCIES=1; fi
swift test --filter DisfluencySetsTests 2>&1 | grep -E "^(tuning|heldout|changed|miss|Baseline)|✘|✔ Test run|error:"
exit "${PIPESTATUS[0]}"
