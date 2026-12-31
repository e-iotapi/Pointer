# Contributing

Open an issue first for anything bigger than a small fix. Branch from `pointer-dev` and open your pull request against it. Never open one against `master` or `pointer-beta`: those take releases only.

## Prerequisites

Linux or macOS. On a Mac, `tools/mac/setup.sh` installs everything below except Homebrew and Java, and `. tools/mac/env.sh` puts the pinned versions on PATH for that terminal.

<!-- gen:toolchain -->
| Tool | Version | Used for |
|---|---|---|
| Flutter | 3.47.5 (Dart 3.13.4; `pubspec.yaml` needs Dart `^3.7.2`) | app, Dart tests |
| Java | 21 | Firestore emulator |
| Node | 22 | rules tests, Worker, e2e, tools |
| firebase-tools | 15 | emulators, deploys |
<!-- /gen:toolchain -->

- CI pins Flutter 3.47.5 in every workflow, `deploy.yml` included. A newer stable deprecates `package:flutter/material.dart`.
- Python 3.11 or newer for `agent_toolchains` and `tools/state/config.py`. `ui_check` also needs `pillow` and `numpy`.
- Playwright Chromium for e2e: `npx playwright install --with-deps chromium`.
- `pyftsubset` (fonttools) only for `tools/subset_fonts.sh`.
- At least 2 GB of free RAM per heavy job; `tools/qa/heavy.sh` waits for it.

Check your versions:

```bash
flutter --version && java -version && node --version && firebase --version && python3 --version
```

## Set up

```bash
git clone -b pointer-dev https://github.com/e-iotapi/Pointer.git
cd Pointer
flutter pub get
(cd test/rules && npm install)
(cd server && npm install)
(cd tools/test_env && npm install)
(cd tools/e2e && npm install && npx playwright install --with-deps chromium)
```

`tools/prod_mirror` reuses the `node_modules` of `tools/test_env`.

Some tests need the owner's private files (`test/fixtures/transcript.csv`, `performance_sheet.json`). They skip themselves without them.

## Run it locally

```bash
tools/test_env/up.sh
```

It starts the Auth and Firestore emulators, seeds them, prints a URL per test account, and serves the app on port 5000 (5001 on macOS, where AirPlay holds 5000; `PORT=` overrides). Keep it running in the foreground. Open one of the printed URLs, for example `http://localhost:5000/?as=student_full`.

| `?as=` key | Who |
|---|---|
| `owner`, `admin` | owner, admin |
| `president`, `president_expired` | Goa ELEC president; an expired grant |
| `cr` | course rep |
| `student_full`, `student_dual`, `student_new`, `student_hyd` | students with data, dual degree, first login, Hyderabad |
| `contributor`, `applicant`, `electiveContributor` | contribution flows |
| `gateStudent`, `gateExempt` | the compulsory-review gate |
| `faculty` | a non-student address (should be refused) |

- `?as=` works only in `staging` and `emulator` builds. Production builds compile it out.
- `flutter run -d chrome` with no `--dart-define` talks to production. Do not use it for changes. Pass `--dart-define=POINTER_ENV=emulator` or use `up.sh`.
- UI-only demo with fake data: `demo/build.sh`.
- All build defines: `docs/topics/01_topology_and_env.md`.

## The loop

1. **Doctor.** Check your toolchain against the table above: `node tools/qa/doctor.mjs --fix` (also sets `core.hooksPath`), then `python3 tools/state/config.py check`.
2. **Read.** Find your task in the routing table of `AGENTS.md` and read that one topic file in `docs/topics/`. Read `docs/glossary.md` for unfamiliar terms.
3. **Change.** Edit the code. Follow the rules below.
4. **Verify.** Run what the change needs:

```bash
python3 agent_toolchains/code/verify.py --fast        # format + analyzer, no tests
python3 agent_toolchains/code/verify.py               # plus the full Dart suite
tools/qa/run.sh --tier 0,1                            # what check.yml runs
tools/qa/run.sh --tier all                            # about 30 minutes
```

   If you changed `firestore.rules`, run `cd test/rules && npm test`. If you changed `server/`, run `cd server && npm test`. If you changed a screen, run `python3 agent_toolchains/ui_check/ui_check.py run --card <screen>`. A new shared widget needs a gallery entry in `test/ui/gallery_entries.dart`.
5. **PR.** Agents run `commit.py`, which pushes an `agent/…` branch and opens a PR into `pointer-dev` with auto-merge; never push `pointer-dev` directly. Humans push a branch and open the PR by hand. State the Firestore reads per user per day your change adds, if any. List every screen a backend change touches. Update the topic file whose `covers:` globs match the files you changed.

## Rules

- Compose screens from `lib/shared/widgets`. Add no new styles. Staging is the UI spec: leave screens you were not asked to change alone.
- Every grade, GPA or credit figure comes from `tally` in `lib/core/grading/cgpa.dart`.
- A rules change needs tests in `test/rules`.
- Never run `dart format` on legacy files. Edit them by hand.

<!-- gen:legacy -->
- `lib/main.dart`
- `lib/home_page.dart`
- `lib/course.dart`
- `lib/mastercourselist.dart`
- `lib/sync.dart`
- `lib/features/settings/settings_page.dart`
- `test/settings/settings_test.dart`
<!-- /gen:legacy -->

- A new Hive box is opened at startup, synced if personal, and cleared on sign-out.
- Beta and stable share production data. Make data changes additive and readable by the stable app.
- Never commit: `bugs/`, `bug_*.md`, `tools/perf_out/`, `tools/course_reviews_out/`, `sensitive_data_NO_COMMIT/`, `security audit/`, PDFs, images (except the allowed baselines), service-account keys. The full list is in `docs/topics/07_testing_and_tooling.md`.
- Create no custom roles in production.
- Do not add Claude or other AI co-author or "Generated with" lines to commits or PRs.

## What is enforced

| Check | Where | Applies to |
|---|---|---|
| Analyzer issues beyond the baseline | `check.yml` (T0), `tools/check_analyze_baseline.mjs` | PRs into `pointer-dev` |
| Dart tests, Worker tests, rules tests | `check.yml` (T0, T1) | PRs into `pointer-dev` |
| No test sign-in in a prod build (`.github/scripts/no_test_sign_in.sh`) | `check.yml`, `deploy.yml` | the build |
| Owner review of rules, indexes, `firebase.json`, `server/`, `.github/`, `pointer.toml`, `tools/qa/`, `tools/state/` | `.github/CODEOWNERS` | review requested from the owner |
| Doc freshness: every path a doc or code comment names exists, `covers:` globs match, size caps, `(debt: ID)` tags exist (`node tools/fresh/check.mjs`) | T0 (`check.yml`) | docs and comments |
| Gen blocks match their sources (`node tools/fresh/gen.mjs --check`) | T0 | docs |
| Ratchet: test counts do not drop, debt counts do not rise (`node tools/fresh/ratchet.mjs`, baselines in `ratchet.toml`; `ratchet.mjs --base <ref>` fails a PR that loosens one) | T0 | the tree |
| Co-change: a change to a file a topic `covers:` also changes that topic, or a commit says `Docs-Unaffected: <topic file or NN> <reason>`, one trailer per topic (`check.mjs --base <ref>`, judged on the whole PR) | hooks, CI | commits |
| Release gate (check + tiers 3,4) | `release.yml`, beta only | the beta release |

To refresh generated files: `node tools/fresh/gen.mjs` (blocks between `<!-- gen:NAME -->` markers; hand facts live in `docs/annotations.toml`). Do not edit the blocks by hand. `node tools/state/state.mjs` writes `STATE.md` on demand; it is gitignored and CI publishes it to the run summary.

Branch protection (`tools/state/github_rules.sh`) is a dry run in the repo. Whether it is applied is not visible here.

Staging deploys after a PR merges into `pointer-dev` and passes check (every push to `pointer-dev` deploys it) at https://pointer-staging.web.app. A `[reseed]` in the head commit message wipes and reseeds it.

## Add a feature

1. Draw its screens first (UI canvas), then make `lib/features/<name>/`.
2. Add `<name>_module.dart` with a `FeatureModule` (routes, entries, bare pages) and one line in `lib/app/features.dart`. A folder with no route or entry goes in `moduleless` in `test/app/modules_complete_test.dart`.
3. Never import another feature: open it with `openRoute`, or move the shared part to `lib/shared`.
4. Add gallery entries for any new kit widget, and the routes to the route contract.

## Branches

`pointer-dev` to `pointer-beta` (`/beta/`) to `master` (`/calculator/`), only through the `release` workflow. The owner merges release PRs. Details: `docs/topics/06_release_and_deploy.md`. Deploys of rules, indexes, the Worker and production are the owner's.

## Where to ask

Open an issue on https://github.com/e-iotapi/Pointer. For a security problem, follow `SECURITY.md`; do not open a public issue.

## Licence of contributions

Pointer is under the PolyForm Noncommercial License 1.0.0 (`LICENSE`). By opening a pull request you confirm the work is yours or you may submit it, and you give Siddharth Mishra a perpetual, worldwide, royalty-free, irrevocable licence to use, change, relicense and distribute it as part of Pointer, commercially or not. Otherwise it is under the same licence as the rest of Pointer. The name "Pointer", the mark and the logos are not licensed.
