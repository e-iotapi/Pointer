# AGENTS.md

Router for coding agents. Read this, then one topic file from the table below.

## What this is

- Pointer: a Flutter web app (CGPA, marks, timetable, reviews, resources) for BITS Pilani campuses goa, hyderabad, pilani.
- Backend: Firebase Spark plan (50k reads, 20k writes a day), no Cloud Functions. `firestore.rules` is the backend.
- A read-only Cloudflare Worker (`server/`) serves version markers, the timetable and the calendar, and pushes changes over a WebSocket.
- Local first: personal data is in Hive and syncs as one doc `users/{uid}`. Shared data is cached and re-read when its marker moves.
- Layers: `lib/main.dart`, `lib/app` (router; modules list the routes), `lib/features`, `lib/admin` (deferred), `lib/shared` (theme, widgets), `lib/core`.
- Channels: `pointer-dev` (staging) to `pointer-beta` (`/beta/`) to `master` (`/calculator/`), only through `release.yml`.
- Beta and stable share production data. Data changes must be additive.
- Never push `pointer-dev`: `commit.py` branches `agent/<slug>-<date>` and opens a PR into it. Staging deploys after the PR merges and passes check. Deploys of rules, indexes, the Worker and production are the owner's.
- Terms: `docs/glossary.md`. Ideas that are not behaviour: `docs/ideas.md`.

## Commands

<!-- gen:commands -->
| Do | Command |
|---|---|
| Install | `flutter pub get`; `npm install` in `test/rules`, `server`, `tools/test_env`, `tools/e2e`. macOS: `tools/mac/setup.sh`, then `. tools/mac/env.sh` |
| Run locally | `tools/test_env/up.sh`, then open `http://localhost:5000/?as=student_full` (port 5001 on macOS) |
| Dart tests | `flutter test [file] [--plain-name "..."]` |
| Rules tests | `cd test/rules && npm test` |
| Build the rules | `node tools/rules/build.mjs` after editing a part in `firestore/rules/`; `--check` in CI |
| Worker tests | `cd server && npm test` |
| All tiers | `tools/qa/run.sh --tier 0\|1\|2\|3\|4\|all [--base <ref>]` |
| Verify a change | `python3 agent_toolchains/code/verify.py [--fast\|--affected]` |
| Check a screen | `python3 agent_toolchains/ui_check/ui_check.py run --card <screen>` |
| e2e | `cd tools/e2e && npm test`; `npm run live -- local` |
| Compatibility | `node tools/backtest/rules/run.mjs`; `tools/backtest/app/run.sh` |
| Generate Hive adapter | `dart run build_runner build` |
| Generate test accounts | `node tools/test_env/gen_accounts.mjs` |
| Validate config | `python3 tools/state/config.py check` |
| Commit, push, open PR | `python3 agent_toolchains/code/commit.py -m "msg" <files>` (`--no-push`, `--no-pr`) |
<!-- /gen:commands -->

## Stop-the-line invariants

If your change would break one, stop and ask the owner.

| Invariant | Enforced by |
|---|---|
| No `?as=` test sign-in or `pointer-test-only` in a prod build | `check.yml` and `deploy.yml` run `.github/scripts/no_test_sign_in.sh` over `main.dart.js` and its deferred parts; pre-commit scans staged diffs for keys and BITS student emails |
| New analyzer issues are not allowed | `tools/check_analyze_baseline.mjs` in T0 (`check.yml`), baseline in `ratchet.toml` |
| Rules changes have rules tests | `cd test/rules && npm test` in T1 (`check.yml`). That a test exists for your change: not enforced yet |
| Dart capability table equals `contracts/capabilities.json` | `test/core/capabilities_test.dart`; `test/rules/parity.test.mjs` for the rules' inline defaults |
| Every GPA and credit figure uses `tally` (`lib/core/grading/cgpa.dart`) | not enforced yet (debt: UI-03) |
| Screens use `lib/shared/widgets`, no new styles | `test/shared/kit_ratchet_test.dart` counts hard-coded colours, fonts and shapes in features and admin against `ratchet.toml` (`kit_*`), and duplicate widget names too (debt: UI-07) |
| Staging is the UI spec: untouched screens do not change | `agent_toolchains/ui_check` baseline compare, T0 locally |
| Legacy files are never `dart format`ted | `agent_toolchains/code/verify.py` format gate skips them; pre-commit refuses a >40% rewrite; `claude_guard.py` blocks `dart format` with no path, on a legacy file or a folder containing one |
| Shared writes bump their heads marker by exactly +1 in the same batch | `firestore.rules` `pathBumped`; `test/rules/heads.test.mjs` |
| A change that adds Firestore reads states reads per user per day | not enforced yet (reviewer checks the PR) |
| A new Hive box is opened at startup, synced if personal, cleared on sign-out | `test/core/cache_boxes_test.dart` for cache boxes only. Personal boxes: not enforced yet |
| Create no custom roles in production (stable app crashes on `custom\|email` grants) | not enforced yet (owner-only production writes) |
| Only `release.yml` moves `pointer-dev` to `pointer-beta` to `master` | `release.yml` gates (check, qa, tree and age checks for master); `tools/hooks/claude_guard.py` blocks agent pushes to them; `tools/state/github_rules.sh` ruleset (dry run; debt: REL-13) |
| Never commit `bugs/`, `bug_*.md`, `tools/perf_out/`, `tools/course_reviews_out/`, `sensitive_data_NO_COMMIT/`, service-account keys | `.gitignore`; `.githooks/pre-commit` and `commit.py` refuse `pointer.toml` `[repo].forbidden`; gitleaks in `check.yml` |
| No AI co-author or "Generated with" lines in commits or PRs | not enforced yet (agent rule; `git commit -m` is yours to write) |
| Docs stay true to code | `check.yml` runs `tools/fresh/check.mjs` (co-change with `covers:`, `Docs-Unaffected:` escape); `.githooks/pre-commit` runs only `precommit.py` (secrets, forbidden paths, legacy reformat); `.githooks/pre-push` runs `check.mjs`, `gen.mjs --check` and the ratchet |
| Environment is healthy before work starts | `node tools/qa/doctor.mjs` (the Claude `SessionStart` hook runs `--brief`, which also sets `core.hooksPath` when unset); `--fix` sets it too |
| Only student addresses at BITS domains (plus listed owners) get in | `firestore.rules` `mayUse()`; `test/rules/*.test.mjs`; `lib/auth_util.dart` |

## Context routing

Read only the row that matches your task.

| Task | Read | Contracts and code |
|---|---|---|
| Builds, env, defines, `?as=`, Worker routes, campuses, programmes | `docs/topics/01_topology_and_env.md` | `lib/core/env/`, `server/wrangler.toml`, `firebase.json` |
| Hive, sync, startup, caching, heads | `docs/topics/02_data_sync_and_hive.md` | `lib/sync.dart`, `lib/core/cache/`, `lib/core/heads/` |
| Roles, grants, rules, capabilities, Worker auth | `docs/topics/03_roles_and_rules.md` | `firestore.rules`, `contracts/capabilities.json`, `lib/core/roles/` |
| Reads, writes, timings, Worker cost | `docs/topics/04_quota_and_perf.md` | `lib/core/timings.dart` |
| Screens, routes, widgets, GPA, legacy files | `docs/topics/05_ui_and_routing.md` | `lib/app/router.dart`, `lib/shared/widgets/` |
| Release, deploy, CI workflows, rollback | `docs/topics/06_release_and_deploy.md` | `.github/workflows/`, `pointer.toml` |
| Tests, tiers, tools, verify, commit | `docs/topics/07_testing_and_tooling.md` | `tools/qa/run.sh`, `agent_toolchains/` |
| Feature roadmap, stages, open decisions | `docs/ROADMAP.md` | `docs/roadmap.toml`, `tools/roadmap/` |
| Setup, first contribution | `CONTRIBUTING.md` | |
| Unfamiliar term | `docs/glossary.md` | |
| Reporting a vulnerability | `SECURITY.md` | |

## Rules for you

- Each topic file starts with `covers:` globs. When you change a file that matches, update that topic file in the same change.
- Tag a known bug you meet `(debt: ID)`. Do not describe a bug as intended behaviour.
- State what you verified. Do not copy a claim from a doc without checking the code.
- Heavy runs (`flutter test`, emulators, Playwright) go through `tools/qa/heavy.sh` lanes; `tools/qa/run.sh` does this for you.
- Use `pointer.toml` for config values (toolchain versions, dev-only paths, forbidden paths, legacy files). Known debts and features in progress are in `debts.toml`, baselines in `ratchet.toml`, doc facts in `docs/annotations.toml`; you may edit those three. Security findings stay out of tracked files.
- An agent running as an orchestrator starts every output message to the user with `Lord,` (e.g. `Lord, <message>`).
- A subagent working separately for an orchestrator starts every output message with `Master,` (e.g. `Master, <message>`).
- Orchestrator only: when a subagent forgets to start an output message with `Master,`, it has lost the plot. Close it and start a new session to continue the work.
- Orchestrator only: while PRs or release/QA runs are open, keep an active GitHub Actions failure watcher running (e.g. a 5-minute schedule checking open PR checks and recent `check`/`qa`/`release` runs); on any failure or merge conflict, inspect `gh run view --log-failed` immediately and dispatch a fix or alert the user.
