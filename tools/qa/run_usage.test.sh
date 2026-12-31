#!/usr/bin/env bash
# run.sh refuses an unknown or malformed --tier with usage and exit 2 (it must not run anything),
# and QA_STEPS keeps only the named steps, T3/T4 chain included (QA_LIST=1 lists them, runs nothing).
cd "$(dirname "$0")/../.." || exit 1
bash -n tools/qa/run.sh || { echo "FAIL: run.sh syntax"; exit 1; }
for bad in 5 "0, 1" "0,,1" x ""; do
  tools/qa/run.sh --tier "$bad" >/dev/null 2>&1; rc=$?
  [ "$rc" = 2 ] || { echo "FAIL: --tier '$bad' exited $rc, want 2"; exit 1; }
done
tools/qa/run.sh >/dev/null 2>&1; [ $? = 2 ] || { echo "FAIL: no args"; exit 1; }
want() { # <want> <QA_STEPS> <tiers>
  local got; got=$(QA_STEPS="$2" QA_LIST=1 CI=1 tools/qa/run.sh --tier "$3" 2>&1 | tr '\n' ' ')
  [ "$got" = "$1" ] || { echo "FAIL: QA_STEPS='$2' --tier $3 listed '$got', want '$1'"; exit 1; }
}
want "t0-analyze t0-dart t0-worker t0-tools " "" 0
want "t3-live " t3-live 3,4
want "t4-prodlike " t4-prodlike 3,4
want "t1-rules t3-live " t1-rules,t3-live all
want "" t2-app 0,1
echo "run.sh tier validation and QA_STEPS: ok"
