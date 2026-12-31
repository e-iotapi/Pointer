#!/usr/bin/env bash
# The one entry point for the test tiers (docs/topics/07_testing_and_tooling.md).
#   tools/qa/run.sh --tier 0|1|2|3|4[,…]|all [--base origin/master]   (all: ~30 min here)
#   T0 fast       analyzer vs baseline, Dart unit/widget, Worker vitest, tool unit tests, fixture/allow-list checks, ui_check (local)
#   T1 rules      firestore.rules suite, files in parallel (one emulator project per file)
#   T2 compat     tools/backtest/rules + tools/backtest/app vs <base>, on the shared fixtures; the break suite (test/break/run.sh --no-e2e)
#   T3 live       local Worker (wrangler dev) + emulator + browsers: tools/e2e/specs/live
#   T4 prod-like  e2e journeys, base and new builds side by side, on fixtures + synthetic people + seed
# Steps run at once; tools/qa/heavy.sh queues them per lane (emulator, compute)
# and on free RAM. T3 and T4 both serve build/web, so they run one after the other.
# Logs: build/qa/run/<step>.log. Exit 0 only when every step passed.
# QA_STEPS=<name,...> keeps only those steps (qa.yml runs one per VM); QA_LIST=1 prints the kept steps, runs nothing.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
export PATH="$HOME/.local/bin:$HOME/development/flutter/bin:$HOME/.pub-cache/bin:$PATH"
TIERS="" BASE="origin/master"
while [ $# -gt 0 ]; do
  case "$1" in
    --tier) TIERS="${2:-}"; shift $(( $# > 1 ? 2 : 1 )) ;;
    --base) BASE="${2:-}"; shift $(( $# > 1 ? 2 : 1 )) ;;
    *) sed -n '2,12p' "$0"; exit 2 ;;
  esac
done
[ -n "$TIERS" ] || { sed -n '2,12p' "$0"; exit 2; }
[ "$TIERS" = all ] && TIERS=0,1,2,3,4
[[ "$TIERS" =~ ^[0-4](,[0-4])*$ ]] || { echo "unknown --tier '$TIERS'" >&2; sed -n '2,12p' "$0"; exit 2; }
OUT=build/qa/run
H="$ROOT/tools/qa/heavy.sh"
# The backtests queue their own emulator steps through /tmp/pointer-heavy.sh when it
# exists; without it (CI) two emulators would race for 8085.
[ -e /tmp/pointer-heavy.sh ] || ln -s "$H" /tmp/pointer-heavy.sh
# tools/prod_mirror uses tools/test_env's packages (firebase-admin): T0 tests it, T3 and T4 load data with it.
(cd tools/prod_mirror && { [ -e node_modules ] || ln -s ../test_env/node_modules node_modules; })
LIVE_DEFS="--dart-define=POINTER_ENV=emulator --dart-define=POINTER_EMULATOR_HOST=127.0.0.1 --dart-define=POINTER_HEADS_URL=http://127.0.0.1:8793 --dart-define=POINTER_LIVE_URL=ws://127.0.0.1:8793"

# step <name> <lane: emu|compute|self> <command>   ("self": the command queues its own parts)
# QA_STEPS=<name,...> keeps only those steps of the chosen tiers (check.yml: t0-analyze,t0-tools).
STEPS=() CHAIN=()
kept() { [ -z "${QA_STEPS:-}" ] || case ",$QA_STEPS," in *",$1,"*) ;; *) return 1 ;; esac; }
step() { kept "$1" && STEPS+=("$1|$2|$3"); return 0; }
chain() { kept "$1" && CHAIN+=("$1|$2|$3"); return 0; } # T3 and T4 run one after the other
has() { case ",$TIERS," in *",$1,"*) return 0 ;; esac; return 1; }

if has 0; then
  step t0-analyze compute 'flutter analyze --no-fatal-infos > build/qa/run/analyze.out 2>&1; node tools/check_analyze_baseline.mjs < build/qa/run/analyze.out'
  step t0-dart    compute 'flutter test'
  step t0-worker  compute 'cd server && npm test'
  # Renders differ between machines (agent_toolchains/README.md), so CI leaves ui_check out.
  [ -n "${CI:-}" ] || step t0-ui compute 'python3 agent_toolchains/ui_check/ui_check.py run'
  # commit.emu.test.mjs skips itself without an emulator. tools/test_env/seed.test.mjs needs a seeded one: e2e.yml.
  step t0-tools   compute 'node tools/qa/fixtures.mjs check && node tools/qa/allowlists.mjs && node tools/flows/check.mjs && node --test tools/flows/*.test.mjs tools/qa/smart.test.mjs tools/e2e/classify.test.mjs tools/e2e/sentinel_oracle.test.mjs tools/e2e/sentinel_issues.test.mjs tools/e2e/sentinel.test.mjs && node --test tools/test_env/markers.test.mjs tools/qa/*.test.mjs tools/fresh/*.test.mjs tools/state/*.test.mjs test/web/channel_loader.test.mjs && node tools/figma/codegen.mjs --check && node tools/figma/codegen_tokens.mjs --check && python3 -m unittest discover -s tools/state -p "*_test.py" && python3 tools/state/config.py check && node tools/fresh/check.mjs && node tools/fresh/gen.mjs --check && node tools/fresh/ratchet.mjs && python3 -m unittest discover -s tools/hooks -p "*_test.py" && python3 agent_toolchains/code/commit_test.py && bash tools/qa/run_usage.test.sh && (cd tools/prod_mirror && npm test) && node --test tools/{backup,figma,figma/build,import,roadmap,sw,tiers,timetable}/*.test.mjs test/functions/*.test.mjs test/backtest/*.test.mjs && (if python3 -c "import fontTools" 2>/dev/null; then python3 tools/figma/icons_svg_test.py; else echo "skip icons_svg_test.py: fontTools not installed"; fi)'
fi
has 1 && step t1-rules emu 'cd test/rules && npm test'
if has 2; then
  step t2-rules self "node tools/qa/fixtures.mjs out rules $ROOT/build/qa/run/fx_rules.json && node tools/backtest/rules/run.mjs --base $BASE --export $ROOT/build/qa/run/fx_rules.json"
  # The app backtest refreshes the stable-encoder fixtures, so the shared file is rebuilt after it.
  step t2-app self "node tools/qa/fixtures.mjs out app $ROOT/build/qa/run/fx_app.json && tools/backtest/app/run.sh --base $BASE --export $ROOT/build/qa/run/fx_app.json; rc=\$?; node tools/qa/fixtures.mjs build; exit \$rc"
  step t2-break self 'bash test/break/run.sh --no-e2e'
fi
if has 3; then
  chain t3-live self "POINTER_LANE=compute $H flutter build web --release $LIVE_DEFS && node tools/qa/fixtures.mjs out jsonl build/qa/run/fx && LIVE_FIXTURES=build/qa/run/fx POINTER_LANE=emu $H bash tools/e2e/live.sh local"
fi
if has 4; then
  chain t4-prodlike self "BASE=$BASE bash tools/qa/t4.sh"
fi
if [ -n "${QA_LIST:-}" ]; then
  for s in ${STEPS[@]+"${STEPS[@]}"} ${CHAIN[@]+"${CHAIN[@]}"}; do echo "${s%%|*}"; done
  exit 0
fi
rm -rf "$OUT"; mkdir -p "$OUT"

run_step() { # name lane cmd
  local s rc; s=$(date +%s)
  if [ "$2" = self ]; then bash -c "$3"; else HEAVY_STARTED_FILE="$OUT/$1.started" POINTER_LANE="$2" "$H" bash -c "$3"; fi > "$OUT/$1.log" 2>&1
  rc=$?
  # queued = before the lane took the job (lane-wrapped steps only; "self" steps queue inside)
  local q=0; [ -s "$OUT/$1.started" ] && q=$(( $(head -1 "$OUT/$1.started") - s ))
  echo "$rc $(( $(date +%s) - s - q )) $q" > "$OUT/$1.rc"
}
T0=$(date +%s)
# ${A[@]+...}: bash 3.2 (macOS) calls an empty array unbound under set -u.
for s in ${STEPS[@]+"${STEPS[@]}"}; do IFS='|' read -r n l c <<< "$s"; run_step "$n" "$l" "$c" & done
( for s in ${CHAIN[@]+"${CHAIN[@]}"}; do IFS='|' read -r n l c <<< "$s"; run_step "$n" "$l" "$c"; done ) &
wait

fail=0 failed=""
printf '\n%-14s %-6s %8s %7s  %s\n' STEP RESULT RUN_S QUEUED LOG
for s in ${STEPS[@]+"${STEPS[@]}"} ${CHAIN[@]+"${CHAIN[@]}"}; do
  n="${s%%|*}"; read -r rc secs q < "$OUT/$n.rc" 2>/dev/null || { rc=?; secs=-; q=-; }
  r=pass; [ "$rc" = 0 ] || { r=FAIL; fail=1; }
  printf '%-14s %-6s %8s %7s  %s\n' "$n" "$r" "$secs" "$q" "$OUT/$n.log"
  [ "$r" = pass ] || failed+=" $n"
done
# CI tails each log afterwards; a failure early in a long log (t0-dart) would scroll out of it.
for n in $failed; do
  printf '\n%s failure lines:\n' "$n"
  grep -nE '\[E\]|FAILED|Some tests failed|AssertionError|Error:' "$OUT/$n.log" 2>/dev/null | tail -n 40 || true
done
printf 'tiers %s: %s in %ss\n' "$TIERS" "$([ $fail = 0 ] && echo PASS || echo FAIL)" $(( $(date +%s) - T0 ))
exit $fail
