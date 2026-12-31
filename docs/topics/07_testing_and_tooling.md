---
covers: [test/break/**, tools/e2e/break/**, tools/**, agent_toolchains/**, .github/workflows/**, demo/**, test/flutter_test_config.dart, test/helpers/**, test/rules/helpers.mjs, test/rules/capability_probes.mjs, server/vitest.config.ts]
---
# Testing and tooling

## Tiers

One entry point: `tools/qa/run.sh --tier 0|1|2|3|4[,..]|all [--base <ref>]`. Default base is `origin/master`. `all` is 0,1,2,3,4 and takes about 30 minutes.

<!-- gen:tiers -->
| Tier | Name | Steps |
|---|---|---|
| T0 | fast | `flutter analyze` then `tools/check_analyze_baseline.mjs`; `flutter test`; `cd server && npm test`; `ui_check` (skipped when `$CI` is set); tool checks: `fixtures.mjs check`, `allowlists.mjs`, `markers.test.mjs`, `tools/qa/*.test.mjs`, `tools/fresh/*.test.mjs`, `tools/state/*` tests, `test/web/channel_loader.test.mjs`, `tools/figma/codegen.mjs --check`, `tools/figma/codegen_tokens.mjs --check`, `tools/fresh/check.mjs`, `gen.mjs --check`, `ratchet.mjs`, `run_usage.test.sh`, `tools/prod_mirror` tests, `tools/flows/check.mjs`, flow, smart, classifier and sentinel unit tests |
| T1 | rules | `cd test/rules && npm test` (files in parallel, one emulator project each) |
| T2 | compat | `tools/backtest/rules/run.mjs` and `tools/backtest/app/run.sh` against `<base>`, on shared fixtures; `bash test/break/run.sh --no-e2e` (break suite) |
| T3 | live | release build with emulator and local Worker defines, then `tools/e2e/live.sh local`: local Worker (`wrangler dev`), emulators, browsers |
| T4 | prod-like | `tools/qa/t4.sh`: base build and new build side by side, e2e journeys on fixtures plus synthetic people |
<!-- /gen:tiers -->

- Steps start at once. `tools/qa/heavy.sh` queues them in two lanes (`emu`, `compute`), one job per lane, and waits for free RAM (`HEAVY_MIN_GB`, default 2) with no timeout. It runs on Linux (`/proc/meminfo`, `flock`) and macOS (`sysctl`, `lockf`). `run.sh` symlinks `/tmp/pointer-heavy.sh` to it if absent.
- T3 and T4 both serve `build/web`, so they run one after the other. `QA_STEPS=<name,...>` keeps only those steps, T3 and T4 included; `QA_LIST=1` prints the kept step names and runs nothing (`run_usage.test.sh` checks both).
- Each tier needs nothing an earlier tier leaves behind (the release runs only 3 and 4, on a fresh runner): `run.sh` links `tools/prod_mirror/node_modules` to `tools/test_env`'s before any step, and `e2e_build.sh` makes `build/backtest`.
- Output: a table of STEP, RESULT, RUN_S, QUEUED, LOG; logs in `build/qa/run/<step>.log`. Exit 0 only if every step passed. After the table, each failed step prints its matched failure lines (`[E]`, `FAILED`, `Error:` and so on, last 40), so a failure early in a long log is not lost to CI's tail. A tier outside 0-4 (or `"0, 1"` with a space) prints usage and exits 2.
- The analyzer gate (`tools/check_analyze_baseline.mjs`) fails a log that has no "issues found" line, and any issue count above the baseline in `ratchet.toml` `[analyzer].baseline` (per file and rule, not per line).
- T4 builds with `--profile`. `deploy-staging-profile.yml` says a `--profile` build hangs in `firebase_auth_web`; whether the emulator build is exempt is not determined (debt: TOOL-21).
- T4 excludes the perf and quota specs (`--grep-invert "perf|quota"`). They run only through `e2e.yml` or by hand. The quota journeys (per-journey reads and writes, two accounts) need the seeded emulator (any worker count; each uses its own project): `firebase emulators:exec --only auth,firestore --project demo-pointer "node tools/test_env/seed.mjs && npm --prefix tools/e2e test -- quota -g journeys"` after `flutter build web --profile` with the emulator defines (CI step in `e2e.yml`); results land in `tools/e2e/out/quota_journeys_<account>.json`.
- `student_full` has 3 electives and 1 review, so the seeded Goa review gate locks its review pages (the quota journeys rely on it). Review pages load the gate when opened (#154), so the two review specs in `student_full.spec.mjs` switch `reviewGate/goa` off through the Firestore emulator REST API in `beforeEach` and back on in `afterEach`.

### In CI

| Workflow | Runs |
|---|---|
| `check.yml` | Parallel jobs. `plan` (Node and Python, no Flutter): the flow coverage matrix to the run summary; on PRs `tools/qa/smart.mjs --json` decides `tests`, `rules` and `crawler`; pushes and `workflow_call` run `tests` and `rules` in full. `fast`: `tools/rules/build.mjs --check`, `tools/flows/check.mjs` (`--base` on PRs), `QA_STEPS=t0-analyze,t0-tools` (analyzer and every T0 tool gate), gitleaks (pushes and PRs only: called from `release.yml` it would scan all history), `npm audit --audit-level=high` (fails only on the Worker's runtime packages, `--omit=dev`; dev tooling in `server/`, `test/rules` and `tools/test_env` warns), the tier map and roadmap checks, on PRs the docs co-change, precommit range scan, ratchet and roadmap co-change. `tests`: push and `workflow_call` `QA_STEPS=t0-dart,t0-worker`; PRs `smart.mjs --run --skip-rules` (affected Dart tests and journeys, format, write replay, Worker tests when `server/` changed). `rules`: T1 (no Flutter). `crawler` (PRs with touched routes): profile build, seeded emulators, `CRAWL_ROUTES` from the plan. `prod-build`: release build and the `pointer-test-only` grep. Job `check` (the required status) passes only when `plan`, `fast` and `prod-build` passed and `tests`, `rules`, `crawler` passed or were skipped; `staging` reads `needs.check.result`. Caches npm, the emulator JARs and Playwright Chromium. Flutter 3.47.5, Java 21, Node 22 |
| `qa.yml` | the tiers you pass (default 2): job `plan` turns them into a matrix, job `run` gives each `run.sh` step its own VM (`QA_STEPS=<step>`, 90 min timeout; Java and the emulators from T1, Playwright Chromium only for T3 and T4); job `qa` passes when every step did |
| `e2e.yml` | manual: seed, `seed.test.mjs`, full Playwright suite on a `--profile` build |
| `deploy-staging.yml` | job `staging-smoke` after a deploy: read-only sentinel, 12 steps, `student_full,admin,owner`; P0/P1 fail it |
| `staging-sentinel.yml` | manual, and every 6 hours once the file is on `master` (GitHub ignores schedules on other branches; it is on `pointer-dev` only today, so nothing runs by itself). Separate from `staging-smoke`, which follows each staging deploy: the sentinel on staging (explore by default), issue sync, reseed after explore |

`release.yml` calls `check.yml` and `qa.yml` tiers 3,4 before a beta release and reads their `check` and `qa` results (`docs/topics/06_release_and_deploy.md`).

### Never run by any tier or workflow

`tools/timetable/commit.emu.test.mjs` (skips itself without an emulator), `prod_mirror` `test:emulator` (roundtrip and `synth_rules`), `tools/test_env/seed.test.mjs` (needs a seeded emulator; manual `e2e.yml`), and the Playwright specs, `quota.spec.mjs` among them (manual `e2e.yml`).

### Freshness checks (T0, step `t0-tools`)

- `node tools/fresh/check.mjs [--staged] [--base <ref>] [--warn-cochange] [--message-file <f>]`: every repo path named in a tracked `.md` or in a code comment exists (a github.com `blob` URL of this repo resolves to its path); each `docs/topics/*.md` has `covers:` globs that match files; line caps from `pointer.toml` `[docs].caps`; with `--base` (`--warn-cochange` prints co-change problems without failing), judged on the PR's final state per topic: a changed covered file needs that topic changed or a `Docs-Unaffected: <topic file or NN> <reason, 10+ chars>` line in a commit message (one trailer excuses only the topic it names); every `(debt: ID)` is a `[[debts]]` id in `debts.toml` (agents may edit that file; `pointer.toml` is owner-locked).
- `python3 tools/gen_grades.py`: writes `lib/core/grading/grade_config.dart` from `config/grades.toml`. Run it after editing the TOML and commit both; `test/grading/grade_config_test.dart` fails when they differ.
- `node tools/figma/codegen_tokens.mjs [--check]`: writes `lib/shared/theme/tokens.g.dart` from `tools/figma/design/tokens.json`. `--check` fails when the generated file is missing or stale.
- `node tools/fresh/gen.mjs [--check]`: fills the `<!-- gen:NAME -->` blocks from `pointer.toml`, the source files and the inventory. Facts the code cannot show (Hive box sync, route guards, workflow triggers, tier steps) are in `docs/annotations.toml`; a workflow or tier without an annotation fails the run; a new box, route or define without one renders an empty cell (annotations are optional there, a stale annotation still fails).
- `node tools/state/state.mjs`: writes `./STATE.md` on demand. It is generated and gitignored; `check.yml` publishes it to the run summary on a push to `pointer-dev`.
- `node tools/fresh/ratchet.mjs [--base <ref>]`: counts against `ratchet.toml` `[ratchet]`. With `--base`, `ratchet.toml` may not loosen any value vs `<ref>` (a count raised, a test count lowered, an analyzer entry added or raised) unless `pointer.toml` `[test_ratchet]` allows it (`allow_removed` ids for test counts, `allow_loosen = { key = amount }`); tightening is always fine. Test counts (`dart_tests`, `dart_groups`, `rules_tests`) must not drop (`[test_ratchet].allow_removed` excuses that many); import edges, cycles, Hive files, `script.dart` importers, skipped tests, `// ignore:` comments and the analyzer baseline total must not rise. When one improves, the tool says to edit the baseline.
- The `kit_*` keys in `ratchet.toml` `[ratchet]` are checked by `test/shared/kit_ratchet_test.dart` (equal, not just no-higher), not by `ratchet.mjs`.

## Seven layers

What catches a broken flow, cheapest first.

1. Flow registry: `contracts/flows.toml` puts every route of `test/app/route_contract.txt` and every feature folder in a flow (journey, personas, `denied_personas`, `replays_writes`). `node tools/flows/check.mjs [--base <ref>] [--staged] [--matrix]` checks schema, coverage, co-change (`Flow-Unaffected: <id|all> <reason>`) and lints journeys and specs against fake or silently skipped tests.
2. Pre-registration: `verify.py --red <test>` proves a new test fails first.
3. Journeys: `test/journeys/*_test.dart` drive the wired app (`harness.dart`) and classify failures; `RECORD_WRITES=1` records the Firestore writes.
4. Rules replay: `node tools/flows/replay_rules.mjs` replays the recorded writes against the real `firestore.rules` on the emulator.
5. Browser: `tools/e2e/specs/diagnostics.mjs` (fixture with `console.error`, `pageerror`, first-party HTTP >= 400, third-party noise dropped), `specs/golden.spec.mjs` (six journeys with writes and reloads on the emulator), and the crawler (`crawler.spec.mjs`, `crawler.config.mjs`): every contract route as its allowed personas (lands there, content, hard reload, no errors) and as its denied personas (sent to `/home`), at 1280x800 and 390x844. `:params` come from `tools/e2e/route_params.json` (seeded values or Firestore lookups); an unmapped one fails. `persona @viewport` groups run in parallel (`CRAWL_WORKERS`, default 3 on CI, 2 locally), each group in order on one signed-in page. `CRAWL_ROUTES=/calendar,/stats`, `CRAWL_MODE=readonly` (one persona each way), `E2E_BASE_URL` (no local server). `node tools/e2e/classify.mjs --in <report.json> [--markdown]` sorts failures into `ACTUAL_APP_BUG`, `UI_DRIFT`, `INFRA_FLAKE`, `TEST_DEFECT`.
6. Speed: `node tools/qa/smart.mjs [--base <ref>|--local] [--browser] [--run [--serial] [--skip-rules]]` plans only what a change reaches. `config/grades.toml`, `assets/catalog.json` and `contracts/capabilities.json` run the full Dart suite, the last one the rules tests too. `--run` runs phases: flow check, format and Worker tests at once; then Dart tests, journeys and the write replay (emulator lane) beside the rules build and tests; then the crawler. Each step's output prints whole when it ends; `--serial` runs one by one. `node tools/e2e/smart_run.mjs [--crawler [--routes ...]|--golden] [--dry-run]` rebuilds `build/web` only when `lib/`, `web/`, `assets/` or `pubspec.*` changed (`build/web/.src_hash`), builds missing seed snapshots, reuses warm emulators (9099, 8085) or starts them with `emulators:exec`, seeds, then runs.
7. Staging sentinel (below).

### Staging sentinel

`node tools/e2e/sentinel.mjs [--target staging|local] [--base-url <url>] [--seed <N>] [--mode explore|readonly] [--steps <N>] [--personas <csv>] [--route-budget <N>] [--out build/qa/sentinel] [--history-in <file>] [--strict] [--concurrency <N>]`

- Personas run side by side in their own browser contexts: `readonly` takes `--concurrency` (default 3 on CI, 2 locally), `explore` always runs one at a time (it writes). Results merge in `--personas` order; findings sort by severity, route and fingerprint.
- Deterministic (mulberry32 per persona and viewport via `derivePersonaSeed`, the same whatever runs alongside; seed defaults to the UTC epoch second) and coverage-guided: `<out>/history.json` keeps visit counts per persona, route and control, and the last 20 perf summaries.
- Phase A: least-visited routes per persona, open and hard reload, desktop then mobile, plus denied-route probes (`/admin/people`, `/admin/owners`, `/admin/notices` and three more). Phase B: search typing stress, Home tabs with back, forward and reload; in `explore`, theme toggle and the `EEE F313` volunteer round trip, each checked after a reload and put back. Phase C: a walk over live semantics controls, least visited first, with back, forward, reload and viewport switches; destructive labels and Flutter's hidden `Enable accessibility` placeholder are never pressed, writes only in `explore`.
- `tools/e2e/sentinel_oracle.mjs` judges every step: `CRASH_EXCEPTION`, `BLANK_OR_STUCK`, `AUTH_GUARD_LEAK` (P0); `BACKEND_OR_RULES_ERROR`, `USER_ERROR_BANNER`, `BROKEN_NAV_OR_RELOAD`, `STATE_NOT_PERSISTED`, `INPUT_DROPPED_OR_BROKEN` (P1); `FROZEN_OR_DEAD_UI`, `MOBILE_LAYOUT_CLIP`, `PERF_REGRESSION` (P2). Fingerprint: sha256 of code, route and signature with ids, numbers and timestamps masked.
- Writes `findings.json` (a replay command per finding), `perf.json` and `perf_summary.md` (boot, route and reload p50/p95/max with the five slowest routes, action latency, long tasks, transfer bytes, JS heap, `window.pointerPerf`, delta vs the rolling median), `shots/` and `traces/` for findings. Exit 1 on P0/P1 (P2 too with `--strict`), 3 if the run itself broke.
- `node tools/e2e/sentinel_issues.mjs --in <findings.json> [--dry-run]` files one GitHub issue per fingerprint (`sentinel-bug`, `staging`, `p0|p1|p2`; emails and keys masked), comments when it reproduces, labels `sentinel-possibly-fixed` after 2 clean runs on newer SHAs; no token, no-op. `node tools/e2e/sentinel_queue.mjs [--local [file]]` lists open findings P0 first with replay commands.
- Local: warm seeded emulators and a build (`smart_run.mjs`), then `--target local`; `tools/e2e/serve.mjs` starts on its own.

## Break suite

Tests that try to break Pointer for every kind of user: a persona matrix (`test/break/personas.mjs`, built on the fly and never committed; 3 campuses x role x grant state x activity), reachability (`may`/`reach` against `contracts/capabilities.json`, every router redirect), hostile data (damaged, old-format, extreme), rules probes per persona on the emulator, and staging e2e specs (`tools/e2e/break/`).
- Run: `bash test/break/run.sh` (Dart, then rules personas; `BREAK_FULL=1` for all role classes, about an hour). The e2e specs: `cd tools/e2e && E2E_BASE_URL=<url> npx playwright test -c break.config.mjs`.
- Known findings are hidden unless `BREAK_STRICT=true`, so the suite stays green until one regresses. The rules personas have no known cases left: a CR whose custom grant expired is a plain CR, and built-in staff publish directly instead of queueing, so their `contribute` probe is refused.
- `tools/qa/run.sh` runs it in tier 2 as `t2-break` (`--no-e2e`; the e2e specs are not part of any tier). Details: `test/break/README.md`.

## Test locations

| Suite | Where | Run |
|---|---|---|
| Dart unit and widget | `test/**` (153 `*_test.dart` files) | `flutter test [file] [--plain-name "..."]` |
| Firestore rules | `test/rules/*.test.mjs` (22 files), helpers in `helpers.mjs` | `cd test/rules && npm install && npm test`; `npm run test:warm` against a running emulator. `RULES_JOBS` = parallel files, default 4 |
| Worker | `server/test` (9 vitest files, after a `tsc` type check; `server/test/d1.ts` applies all sorted SQL files in `server/migrations/`, or in `server/logs_migrations/` for `pointer-logs`) | `cd server && npm test` |
| e2e | `tools/e2e/specs` (15 specs, 5 live specs; the live specs include a real-UI resource journey, QA-21, with no faked writer, and a grant that adds Controls to an open Settings and opens the admin screen with no reload, C4) | `cd tools/e2e && npm test`; `npm run live -- local` |
| offline worker | `tools/sw/gen.test.mjs` (manifest and build id); `tools/e2e/specs/offline.spec.mjs` (serves its own copy of `build/web` on port 5071, stops it, reopens: Home and `/calendar` draw; a changed build is the one served on the second open; the Auth emulator stays up because emulator builds sign in on every load; a second test keeps the saved sign-in, blocks both emulators and opens `/` with no `?as=`: Home and `/stats` draw offline) | `node --test tools/sw/gen.test.mjs`; `cd tools/e2e && npx playwright test specs/offline.spec.mjs` |
| Tool tests | `tools/**/*.test.mjs` | `node --test <file>` |
| Backtest | `test/backtest`, `tools/backtest` | T2 |

- Tests that need the owner's private data (`test/fixtures/transcript.csv`, `performance_sheet.json`) skip themselves when the files are absent. They are gitignored, so on a clone and in CI `flutter test` skips them.
- e2e workers: `E2E_WORKERS` (default 2). With more than one, each worker uses emulator project `demo-e2e-<n>`, read by the app from `window.pointerEmulatorProject`.
- Dart test conventions: widget tests get in-memory data; storage is unit-tested (`docs/topics/02_data_sync_and_hive.md`). `test/flutter_test_config.dart` configures all tests.
- `visitAndCheck(page, route, { expectedUrl, expectedHeading, reload, allowRedirect, diag })` in `tools/e2e/specs/helpers.mjs` checks the final path (the route after the `contracts/flows.toml` rewrites, `?as=` ignored), visible text that is not sign-in or `NotFoundPage`, no problem strings, an optional heading, a hard reload with `reload: true`, and no console, page or first-party network errors when `diag` is given (or the `diagnostics.mjs` fixture is used).
- Env vars read by tests and tools: `POINTER_SEED`, `SHOTS_DIR`, `FIGMA_OUT`, `BACKTEST_RUN`, `RULES_JOBS`, `E2E_WORKERS`, `E2E_DATA`, `LIVE_FIXTURES`, `STAGING_PASSWORD`, `POINTER_LANE`, `HEAVY_MIN_GB`, `HEAVY_SETTLE`, `T4_USERS`, `BASE`, `UI_CHECK_DIR`, `UI_CHECK_BASE`, `QA_STEPS`, `QA_LIST`, `E2E_BASE_URL`, `CRAWL_ROUTES`, `CRAWL_WORKERS`, `CRAWL_MODE`, `CRAWL_VIEWPORTS`, `STAGING_SHA`.

## Figma export
- `FIGMA_OUT=<dir>` makes the screen tests also write one JSON tree per render to `<dir>/trees/<stem>.json` (CustomPaint crops in `<dir>/assets/`), through `tools/figma/tree_emitter.dart` called from `recordRender`. Unset, nothing is written and nothing else changes.
- With it set, `framesFor` and `shoot` draw 390, 768 and 1440 wide (`test/helpers/figma_frames.dart`) and the semester screenshots skip 320.
- Run: `FIGMA_OUT=build/figma_out tools/qa/heavy.sh flutter test test/ui/student_screens_test.dart test/semester/semester_screenshots_test.dart test/ui/calendar_screens_test.dart test/ui/manager_screens_test.dart test/figma/export_kit_test.dart`. The kit trees (`kit_*`) and the app shell (`tpl_shell_*`) come from `test/figma/export_kit_test.dart`.
- The state tests (`test/figma/states/`) and `test/figma/export_kit_test.dart` always run: without `FIGMA_OUT` they draw each state at 390 (`stateFrames`; the kit tests pump one light frame) and check for errors and the text they look for, writing nothing. `states_rendered_test.dart` then checks that every `rendered = true` stem in `tools/figma/design/states.toml` is named in a test under `test/`.
- `node tools/figma/build/check_real.mjs <trees/ or resolved/ folder>` runs by hand the checks on the real trees (84 frames, section titles, no missing slot); they need files that are not in the repo, so they are not tests.
- The draw scripts store code references (`src`, `id`, `at`) as hidden shared plugin data, namespace `pointer`, never as Figma annotations: Figma draws every annotation as a box on the canvas. `layout_kit.js` and `layout_screens.js` (written to `<work>/` by `run_kit.mjs` and `run_screens.mjs`) are run last and write every title and sentence, from `design/widget_notes.json` and the `note` of each state in `design/states.toml`.
- Phase 1 Figma layout scripts (tested by `tools/figma/build/layout.test.mjs` against `fake_figma.mjs`): `layout_kit.js` arranges Page `02` into three titled groups (`pointer/group`: `shared`, `feature`, `admin`) with a 2-column `Card · ` catalog and hoisted `COMPONENT_SET` descriptions; `layout_screens.js` places five 1-click switcher sections (`pointer/stage`) on Page `03` backed by canonical `Screen / *` `COMPONENT_SET`s (84 variants) on Page `03b - Screen Sources (Generated)`; `flows.js` builds four linked-instance user journeys (`pointer/flow`) on Page `04` from Page `03b` variants; `prototype.js` builds the 84-variant `App Preview Studio` on `04b - Interactive Wireframe` (`Pointer App Preview` player frame, live Screen/Device/State `CHANGE_TO`, `Light`/`Dark` `SET_VARIABLE_MODE`, 54 in-app hotspots); and `guide.js` rebuilds the short `"Guide"` launchpad on Page `00` with node links across Pages `01`–`05`.
- Full-scroll capture & `03b` redraw: `tools/figma/tree_emitter.dart` supports `fullScroll` (`emitFigmaTree` enables it unless `FIGMA_FULL_SCROLL=0`; `figmaTree` defaults to `false`; `FIGMA_FULL_SCROLL=1` makes it explicit; tested by `test/figma/tree_emitter_test.dart`). `tools/figma/build/lib.js` sets `clipsContent = true` + `overflowDirection = 'VERTICAL'` when `t.overflow === 'vertical'` and updates `placeScreen` to redraw variants inside `03b`'s `Screen / *` `COMPONENT_SET`s in place.
- `tools/figma/export_components.mjs` writes `tools/figma/design/components.json` and `component_fields.g.dart` (the emitter reads slot, option and text fields through the latter); `test/figma/tree_emitter_test.dart` fails when they are stale.
- `tools/figma/codegen_kit_styles.mjs` writes the 41 `lib/shared/widgets/*.style.g.dart` files from `tools/figma/design/kit_styles.json` (`docs/topics/05_ui_and_routing.md`, Widget kit). It lays the code out as the Dart formatter does, so it needs no Dart. `--check` fails on a stale, missing or orphaned file; T0 runs it through `test/shared/kit_styles_codegen_test.dart`. Its own tests: `node --test tools/figma/codegen_kit_styles.test.mjs`, by hand.
- Screen codegen (design JSON `pointer-design-screen/v1`; committed screens in `tools/figma/design/screens/`: `s_stats` (gives `lib/features/stats/views/stats_view.g.dart` and `stats_view_model.g.dart`), `s_more`, `m_admin_home`, `sem_actual` (gives `lib/features/semester/views/sem_actual_view.g.dart`), `cal_month` (gives `lib/features/calendar/views/cal_month_view.g.dart`), `s_sign_in_title`, `s_setup`, `s_import`, `sem_offshoot` (each gives `<feature>/views/<screen>_view.g.dart`); T0 (`t0-tools`) runs `codegen.mjs --check` and `codegen_tokens.mjs --check`; `codegen.test.mjs` runs by hand):
  - `tools/figma/pull.mjs`: the schema, its lint (raw colours, fonts, radii and spacing, default layer names, unnamed data text, missing state or device) and `buildPullScript`, the `use_figma` script that reads the `Screen / *` sets on page `03b` (page `05` for a screen not there yet). `--from <raw.json> [--out <file>] [--check-lint]`. In Figma, a data text is named `{field}`, a list is a frame named `repeat:{field}` or `sliver:{field}`, a section `section:<name>`, and a component whose description says `code-owned` is placed as it is.
  - `tools/figma/codegen.mjs [--check]`: writes `<feature>/views/<screen>_view.g.dart`, `_view_model.g.dart`, `<feature>/sections/*.g.dart` and a wiring brief in `build/figma_out/wiring/`. The kit widgets it can place are its `KIT` table; any other must be `code_owned`. A state field of type `Widget` is a part the page builds (a chart, a stateful body), placed by `{"t": "code_owned", "field": "<name>"}`; a `size` prop (CircleIconButton) names a `sizes` token. The `s_` or `m_` prefix is dropped from file and class names (`m_admin_home` gives `AdminHomeView`). A list child with `when: "<bool field>"` becomes `if (v.<field>) ...`; a text with `header: true` is wrapped in `Semantics(header: true)`. `--check` fails on a stale, missing or orphaned file and needs no Dart. Fixtures: `tools/figma/fixtures/screens/`.
  - `tools/figma/roundtrip.mjs <design.json> <export.json> [--tolerance 2]`: per-node differences between a design tree and a `tree_emitter.dart` export.
  - Tests, by hand: `node --test tools/figma/*.test.mjs` (the Dart format and analyze checks need the Flutter SDK).

## Emulators and the test environment

- `tools/test_env/up.sh` starts the Auth and Firestore emulators (`firebase emulators:start --only auth,firestore --project demo-pointer`), installs `tools/test_env`, seeds, prints a `?as=<key>` URL for each account, then runs `flutter run -d web-server --web-port 5000` with `POINTER_ENV=emulator`. It stops the emulators when it exits. `HOST` defaults to `localhost`.
- `tools/test_env/seed.mjs` seeds from `test_env/accounts.json` and `test_env/fixtures`. It refuses the production project.
- `tools/test_env/staging.sh` deploys rules and indexes, seeds and builds against the staging project; it cannot deploy to production.
- `demo/build.sh` builds a UI-only demo (`-t demo/main.dart`, fake Firestore) into `build/demo`.

## agent_toolchains

| Tool | Does |
|---|---|
| `code/verify.py` | format check (changed `.dart` files; legacy and unformatted-at-HEAD files skipped; a new file with the basename of a file deleted in the same change is judged by that file's HEAD content), analyzer vs the baseline in `ratchet.toml`, `flutter test`, rules tests when rules or `test/rules` changed. Flags: `--fast`, `--affected` (follows import edges; a change to pubspec, `main.dart`, `sync.dart` or `analysis_options.yaml` runs everything), `--ui <card>`, `--selftest`. It does not run Worker tests, tool tests or `ui_check` unless `--ui` |
| `code/commit.py` | `python3 agent_toolchains/code/commit.py -m "msg" <files>`: stages only the named files, refuses forbidden files, runs verify (`--fast` skips the tests), commits, pushes. PR flow: on `pointer-dev` it switches to a new `agent/<slug>-<date>` branch (a name taken locally or on `origin` gets `-2`, `-3`, ...), pushes it, opens a PR into `pointer-dev` and enables squash auto-merge; never `--admin`, never a push to `pointer-dev`. `--no-push` / `--no-pr` stop earlier. Adds no trailer. Refuses `pointer-beta`, `master` and a detached HEAD |
| `code/rules.py` | `LEGACY`, `FORBIDDEN`, `ALLOWED`, `PROTECTED`, `KNOWN_ANALYZE`, read from `pointer.toml` (`KNOWN_ANALYZE` from `ratchet.toml`) |
| `code/edit.py` | dry-run-first exact text replacement; refuses legacy and protected files. No caller (debt: TOOL-19) |
| `ui_check/` | screen renders vs baseline, and the shared-widget gallery (`test/ui/gallery_*`; `docs/topics/05_ui_and_routing.md`). `run` compiles `fakenow.c` (needs gcc, or clang on macOS) and preloads it into `flutter_tester` (macOS draws text slightly bolder than the Linux baseline, so there nearly every screen reads as changed), so the wall clock starts at 2026-12-11 12:00 (`FROZEN_NOW`; `UI_CHECK_NOW_ISO` overrides) and ticks on: cards that print today's date do not drift. A test can stop the clock with `freezeClock()` (`test/helpers/freeze_clock.dart`, dart:ffi into the shim; a no-op without it); `m_cr_home` does, so its "edited … ago" cannot move |

- One analyzer baseline: `ratchet.toml` `[analyzer].baseline` (file, rule, count). CI (`check_analyze_baseline.mjs`) and `verify.py` both read it.
- Python 3.11 or newer for `tools/state/config.py` and `agent_toolchains/code/rules.py` (`tomllib`).

<!-- gen:forbidden -->
Never commit these. The list is `pointer.toml` `[repo].forbidden`; `commit.py` refuses it, and `.gitignore` covers most of it.

- Forbidden: `test/fixtures/transcript.csv`, `test/fixtures/performance_sheet.json`, `*.pdf`, `sensitive_data_NO_COMMIT/*`, `idthp`, `*.png`, `*.jpg`, `test/ui/zz_*`, `build/*`, `bugs/*`, `bug_*.md`, `tools/perf_out/*`, `tools/course_reviews_out/*`, `tools/who_signed_in*`, `*.jpeg`, `security audit/*`, `*service-account*.json`, `*firebase-adminsdk*.json`
- Allowed exceptions: `ui_sheet/ui_sheet.png`, `agent_toolchains/ui_check/baseline/*`
<!-- /gen:forbidden -->

## tools/*

| Path | Purpose | Run by |
|---|---|---|
| `tools/qa/` | tier runner `run.sh`, lanes `heavy.sh`, `t4.sh`, `fixtures.mjs` (merge backtest fixtures into `test_env/fixtures/prod_shapes.json`), `allowlists.mjs`, `base_shim.py` | CI, you |
| `tools/backtest/rules`, `tools/backtest/app` | compatibility backtests vs a base ref; the app backtest asks for review when student-data code (sync, models, storage, grading, cache, prefs) differs from the base, ignoring comment-only edits | T2 |
| `tools/e2e/` | Playwright specs, live suite (`live.sh`), `perf_run.mjs` (no caller), `serve.mjs` | `e2e.yml`, T3, T4 |
| `tools/mac/` | macOS: `setup.sh` installs the pinned toolchain and packages, `env.sh` puts it on PATH for one shell, `clean.sh` lists and (with `--yes`) deletes rebuildable caches | a person on a Mac |
| `tools/test_env/` | emulators, seed, staging helper, `gen_accounts.mjs` | `up.sh`, CI |
| `tools/prod_mirror/` | export prod, anonymise, load into staging, synthetic people (`synth.mjs`), `combine.mjs` | T4, owner |
| `tools/backup/` | `verify_and_restore.mjs`: `verify` a Firestore export, `diff` two (refuses a missing collection or a drop over 20%), `restore` into a local emulator with a `demo-` project only (through `tools/prod_mirror/load.mjs`) | owner, by hand (`docs/runbooks/rollback.md`) |
| `tools/import/` | course reviews and faculty import, `rebuild` backfill | owner (runbook) |
| `tools/timetable/` | timetable PDF extractor with a prod guard; browser modules (`web_api.mjs` `extract`, `semOf`, `pack`, `recheck`, each tested; `checks.mjs` gives section warnings an `items` list of `course|section` for the Check step's fix-before-publish), parity test (needs the sample PDF, skipped without) | owner (runbook) |
| `tools/state/` | `inventory.mjs` (repo facts as JSON), `config.py` (validates and merges `pointer.toml`, `ratchet.toml`, `docs/annotations.toml`, `debts.toml`), `state.mjs` (writes `STATE.md` on demand), `record-deploy.sh` (appends to `deploys.jsonl`), `github_rules.sh` | you, CODEOWNERS-protected |
| `tools/rules/build.mjs` | writes `firestore.rules` from `firestore/rules/*.rules`; `--check` compares only and exits 1 on drift (runs in `check.yml` and `verify.py`). Tested by `test/rules/rules_build.test.mjs`; `test/rules/parity.test.mjs` compares the rules' head paths, department keys and capability defaults with Dart and `contracts/capabilities.json` | you, CODEOWNERS-protected |
| `tools/tiers/` | `gen.mjs` writes `lib/app/tier_map.g.dart` (`--check` for staleness); `gen.test.mjs` runs on a fixture tree with `node --test` | T0 (via `test/app/tier_map_test.dart`) |
| `tools/fresh/` | `check.mjs` (references, `covers:`, size caps, co-change, debt tags), `gen.mjs` (fills gen blocks), `ratchet.mjs` (test counts must not drop, debt counts must not rise) | T0 |
| `tools/roadmap/` | `parse.mjs` (TOML parser/validator for `docs/roadmap.toml`), `gen.mjs` (writes `docs/ROADMAP.md`, `--check` in CI), `check.mjs` (co-change gate with `Roadmap-Unaffected:` escape, `--base` on PRs), `sync_project.mjs` (GitHub Projects v2 sync: closes `shipped` issues, reopens the rest, auto-adds `.github/ISSUE_TEMPLATE/roadmap_item.yml` submissions; `--dry-run`, graceful exit 0 when unset), `roadmap.test.mjs` | `check.yml`, `roadmap-sync.yml` |
| `tools/check_analyze_baseline.mjs` | CI analyzer gate | T0 |
| `tools/export_catalog.dart` | writes `assets/catalog.json` from a bundle | owner |
| `tools/subset_fonts.sh` | font subsetting; needs `pyftsubset` (fonttools) | manual |
| `tools/export_course_reviews.py` | one-off scrape of the old reviews site | nothing |

Every `docs/roadmap.toml` feature needs one `category`: `ui`, `architecture`, `backend`, `bugs`, `deployment` or `feature` (synced as `cat:<category>` labels and the Project `Category` field when present).
Optional `specs` (repo-relative paths; absolute, `file://`, `..` and `bugs/` are rejected) and `context` (owner and agent notes: key files, channel, owner gates, next step) render in `docs/ROADMAP.md` and in each issue's `### Specs & Artifacts` (blob links on `pointer-dev`) and `### Context (Owner & Agents)`. `check.mjs` fails when a `specs` path does not exist. `sync_project.mjs` also lists up to 5 `### Recent Merged PRs` into `pointer-dev` touching the feature's `covers` (one GraphQL query over the last 30; on error it warns and syncs without them).

- `lib/core/env/test_accounts.g.dart` must equal `node tools/test_env/gen_accounts.mjs` output. T0's fixture check covers the fixtures; regenerate the accounts file yourself after you edit `test_env/accounts.json`.
- Untracked owner tools (not in a clone): the owner's backend tools and prod-export scripts under `tools/`, and `graphify-out`.

## Hooks and Claude guard rails

Set once per clone: `git config core.hooksPath .githooks` (or `node tools/qa/doctor.mjs --fix`); Claude sessions set it automatically (`doctor.mjs --brief` on `SessionStart`). `node tools/qa/doctor.mjs` lists tools, caches and which tiers can run here.

Principle: a blocking gate stops only high-signal failures (secrets and PII, forbidden files, prod deploys and admin overrides, broken tests, loosened baselines, broken references). Doc co-change nags warn locally and block only in CI on PRs.

### Gates: what blocks where

`guard` is `tools/hooks/claude_guard.py` (Claude `PreToolUse`). `CI push` and `CI PR` are `check.yml`; `release` is `release.yml`, which calls `check.yml`.

| Check | guard | pre-commit | pre-push | CI push | CI PR | release |
|---|---|---|---|---|---|---|
| Forbidden paths (`[repo].forbidden`) | block (secret paths) | block | - | - | block (`precommit.py --range`) | - |
| Secrets, BITS student emails in added lines | - | block | - | block (gitleaks) | block (gitleaks, `precommit.py --range`) | block |
| Legacy-file reformat; `dart format` on a legacy file or a folder containing one | block | block | - | - | - | - |
| `--no-verify`, `-c core.hooksPath`, `GIT_CONFIG_*`, `git add -A`, `git commit -a` | block | - | - | - | - | - |
| Push to `master`, `pointer-beta`, `pointer-dev` | block | - | - | - | - | - |
| Deploys (`firebase`/`wrangler` beyond emulators, `dev`, dry runs), `gh pr merge` without `--auto`, PR approvals, `gh api` writes, `gh auth` | block | - | - | - | - | - |
| Edits to `.githooks`, `settings.json`, `tools/hooks`, `pointer.toml` | block | - | - | - | - | - |
| Doc references, `covers:`, caps, debt tags | - | - | block | block | block | block |
| Release PR into `pointer-beta` / `master` needs 1 approval (the code owner's for locked paths) | - | - | - | - | - | block (ruleset) |
| Doc co-change (`check.mjs --base`) | - | - | warn | - | block | - |
| Generated blocks (`gen.mjs --check`), config check | - | - | block | block | block | block |
| Ratchets, and `ratchet.mjs --base` (no loosening) | - | - | block | block (no `--base`) | block | block |
| Analyzer baseline, Dart, rules, Worker tests | - | - | - | block | block | block |

- pre-commit (`tools/hooks/precommit.py`) scans only added lines for private keys, `AIza`, `ghp_`, `github_pat_`, `sk-` and student emails (allowed under `test/`, `test_env/`, `tools/test_env/`, `tools/prod_mirror/fixtures/`, `tools/backtest/`, `agent_toolchains/ui_check/baseline/`, `lib/core/env/test_accounts.g.dart`). A `pii-ok` marker exempts an email only on a comment line (`//`, `#`, `*`, `/*`, `<!--`), never a secret. `SECRET_OK` is a list of exact files (the public Firebase web keys, `server/` PEM-header code). A legacy-file change over 40% of its lines is refused. CI runs the same scan over a PR's range with `--range`.
- pre-push runs `config.py check`, `gen.mjs --check`, `ratchet.mjs`, `ratchet.mjs --base origin/pointer-dev`, `node tools/flows/check.mjs --base origin/pointer-dev` and `check.mjs --base origin/pointer-dev --warn-cochange`.
- **Universal agent guards:** Antigravity loads `.agents/hooks.json` -> `tools/hooks/agy_guard.py`, delegating directly to `tools/hooks/claude_guard.py` (tested by `tools/hooks/agy_guard_test.py`). Both block edits to `.agents/hooks.json` and require flow pre-registration (`contracts/flows.toml` or `test/journeys/**`) before editing `lib/features/**` or `lib/admin/**` (`POINTER_FLOW_UNAFFECTED=1` for pure refactors with a `Flow-Unaffected:` commit trailer). Workspace guidance lives in `.agents/rules/testing-guardrails.md`.
- The guard (exit 2 blocks) splits commands on `&&`, `||`, `;`, `|`, `&` and newlines, sees through `env`/`sudo`/`nice`/`time` wrappers, `bash|sh|zsh -c` (also `-xc`, `-lc`), `eval`, and every `$( )`, backtick, `<( )` and `( )` body. It blocks: pushes to `master`, `pointer-beta` and `pointer-dev` (work lands through `commit.py`'s `agent/` branch and PR); `gh pr merge` without `--auto`, `--admin`, `gh pr review --approve`, `gh api` writes and graphql; `firebase` (also via `npx firebase-tools`) except `emulators:*`, `setup:emulators:*`, `--version`, `help`, `login:list`, `projects:list`; `wrangler` except `dev`, `deploy --dry-run`, `types`, `whoami`, `--version`; `dart format` with no path or on a legacy file or a folder above one (`--output=none` is fine); any touch of `sensitive_data_NO_COMMIT`, the two forbidden fixtures and key files; writes to the guarded files (the token after `>`/`>>`, and `tee`/`mv`/`cp`/`rm`/`sed -i` arguments).
- Known limits: interpreters (`python -c`, `node -e`), `patch`/`git apply`, variables, aliases, scripts and local branch operations get past the guard. CODEOWNERS, the branch rulesets and CI stop them; the guard is a seatbelt against accidents.
- `.claude/settings.json` `permissions.deny` is only a short backstop for when the guard cannot run: `--no-verify`, `gh pr merge --admin`, `gh auth`, `gh api` on rulesets or protection, `firebase deploy`, `wrangler deploy` and `secret`, reading `sensitive_data_NO_COMMIT/**` and key files, editing `pointer.toml`, `.githooks/**`, `.claude/settings.json`, `tools/hooks/**`. `ratchet.toml`, `debts.toml` and `docs/annotations.toml` are open to agents.
