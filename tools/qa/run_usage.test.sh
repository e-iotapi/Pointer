#!/usr/bin/env bash
# run.sh refuses an unknown or malformed --tier with usage and exit 2 (it must not run anything).
cd "$(dirname "$0")/../.." || exit 1
for bad in 5 "0, 1" "0,,1" x ""; do
  tools/qa/run.sh --tier "$bad" >/dev/null 2>&1; rc=$?
  [ "$rc" = 2 ] || { echo "FAIL: --tier '$bad' exited $rc, want 2"; exit 1; }
done
tools/qa/run.sh >/dev/null 2>&1; [ $? = 2 ] || { echo "FAIL: no args"; exit 1; }
echo "run.sh tier validation: ok"
