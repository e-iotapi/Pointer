#!/bin/sh
# All break tests, in order. Heavy jobs go through the machine-wide lock. Run from the repo root.
#   bash test/break/run.sh          (known findings hidden)
#   BREAK_STRICT=true bash test/break/run.sh   (every finding fails)
#   BREAK_FULL=1 ...                (rules: all 210 role classes, ~1 hour)
set -e
H=/tmp/pointer-heavy.sh
node test/break/personas.mjs   # regenerate personas.json
git diff --exit-code test/break/personas.json || { echo "personas.json changed: commit it"; exit 1; }
$H flutter test test/break/reachability_test.dart test/break/hostile_test.dart \
  ${BREAK_STRICT:+--dart-define=BREAK_STRICT=true}
$H firebase emulators:exec --only firestore --project demo-pointer \
  'node --test --test-concurrency=1 test/break/rules_personas.test.mjs'
