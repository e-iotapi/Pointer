---
covers: [.github/workflows/**, .github/CODEOWNERS, pointer.toml, netlify.toml, server/wrangler.toml, firebase.json, firestore.indexes.json, tools/state/**, tools/import/**, tools/timetable/**, tools/backtest/**]
---
# Release and deploy

## Branches and channels

| Branch | Served at | Holds |
|---|---|---|
| `pointer-dev` | https://pointer-staging.web.app (test data) | everything: app, tests, tools, docs, demo |
| `pointer-beta` | `/beta/` on `pointer-bits-pilani.pages.dev` (production data) | the next release: app and deploy config |
| `master` | `/calculator/` on the same site (production data) | the release everyone gets |

- Work happens on `pointer-dev`. Open pull requests against it. Never open a PR from `pointer-dev` straight into `master` or `pointer-beta`.
- Code moves `pointer-dev` to `pointer-beta` to `master` only through the `release` workflow.
- `master` and `pointer-beta` also carry `release.yml`, `deploy-staging*.yml` and `pointer.toml`, which do nothing there (debt: REL-11, REL-15).
- Beta and stable share one origin, IndexedDB, sign-in, production Firestore and the production Worker. A beta change to stored data must be additive and readable by the stable app. Deploy new rules only when both channels work with them.
- In-app beta enrolment: `Settings > Early access`, `prefs.betaOptIn` and the original loader are on `master`; the PR #217 double-marker guard, the `/beta/shell` publish and the PR #306 `<template data-ptr-discard>` fix are on `pointer-dev`, `pointer-beta` and `master` (immediate releases #307/#308).

## `release.yml`

Manual (`workflow_dispatch`), input `to` = `pointer-beta` (default) or `master`. Run it from `pointer-dev` or `pointer-beta` (the `gate` job checks out `pointer-dev` for `tools/` and `pointer.toml`, which stay off `pointer-beta`; `pointer-beta`'s copy has this from the next beta release). The copy on `master` is older and lacks the `qa` job (debt: REL-03).

| Step | Behaviour |
|---|---|
| Source | `pointer-dev` when `to` is `pointer-beta`; `pointer-beta` when `to` is `master` |
| `check` job | `to = pointer-beta`: runs `check.yml` (T0 + T1, npm audit, prod-build guard) on `pointer-dev`; gitleaks is skipped there, since each commit was scanned on its PR and push |
| `qa` job | `to = pointer-beta`: runs `qa.yml` tiers 3 and 4 |
| `gate` job | `to = master`: reads the source sha12 from the latest `Release from pointer-dev (<sha12>)` commit on `pointer-beta`; it must be on `pointer-dev`; `pointer-beta`'s tree must equal that sha's tree minus `DEV_ONLY`; the `pointer-beta` head must be at least `pointer.toml` `[release].min_beta_days` (3, read from `pointer-dev`) old |
| `check_master`, `qa_master` | `to = master`: `check.yml` and `qa.yml` tiers 0,1,2 (`--base origin/master`) at that sha |
| Gate | `release` runs only if the jobs for its target all concluded `success`. Skipped or cancelled counts as failure |
| Branch | `release/<TO>-<UTC YYYYmmdd-HHMM>`, cut from `origin/<TO>` |
| Tree | replaced wholesale by the source's tree, then `git rm` of the dev-only paths. A hotfix committed only on the target is dropped (debt: REL-16) |
| No diff | exits 0 with no PR |
| Commit | `Release from <from> (<12-char sha>)` |
| PR | `gh pr create --base <TO>`; body = `git log --no-merges -n 200` since the last "Release from" commit. It never merges. The owner merges |
| First release to a missing branch | pushes the branch directly, no PR, no workflow; run `deploy.yml` by hand once |

- The repo setting "Allow GitHub Actions to create and approve pull requests" must be on.
- `release.yml` grants `contents: write`, `pull-requests: write` and `actions: read`. The last is for `check.yml`'s `staging` job: GitHub refuses to start a run (startup failure) when a called job asks for a permission the caller does not grant, even a job that would be skipped.
- Each release leaves a bot commit and a merge commit on the target. It is not squashed.
- T2 runs in the release to `master` (`qa_master`), not in the release to `pointer-beta`; run it by hand before a beta release (debt: REL-02).

### Immediate release (`immediate: true`)

Owner-approved urgent path: one run opens PRs to both `pointer-beta` and `master`, skipping the beta soak and the `gate` tree/age checks. `to` is ignored. Normal runs (`immediate` false) are unchanged: `check`, `qa`, `gate` and `release` all skip when `immediate` is true.

| Input / step | Behaviour |
|---|---|
| `reason` | required, trimmed; empty fails `immediate_gate` |
| `ref` | branch, tag or SHA, default `pointer-dev`; `origin/<ref>` is tried first; a leading `-` fails; the commit must contain `tools/qa/run.sh` |
| `run_e2e` | default false; true also runs `qa.yml` tiers 3,4 (`qa_immediate_e2e`) and requires it to pass |
| Checks | `check_master` (`check.yml`) and `qa_master` (tiers 0,1,2, `--base origin/master`) on the resolved sha |
| `release_immediate` | needs `origin/pointer-beta` and `origin/master`; per channel, branch `release/immediate-<TO>-<UTC YYYYmmdd-HHMM>`, same tree replace and `DEV_ONLY` strip as `release`; commit `Release from <ref> (<sha12>) [immediate]`; PR body has a warning banner, source, reason and tiers verified. A channel with no diff gets no PR. It never merges |

- Risks: no beta soak, so a bug reaches stable users at once; the owner must merge both PRs, or the channels diverge. Merging only `master` leaves `pointer-beta` behind, so the next normal master release's `gate` fails until beta is re-released.
- With a non-`pointer-dev` `ref`, the `pointer-beta` commit subject does not match `Release from pointer-dev (`; the next normal master release's `gate` reads the older beta release and fails its tree check. Release `pointer-dev` to `pointer-beta` again after a hotfix.
- Tiers 3,4 do not run unless `run_e2e` is true.
- After `DEV_ONLY` grows, release to `pointer-beta` again before `master`: the tree check compares against the current list.

### Dev-only paths

These do not reach `master` or `pointer-beta`. The list is in `release.yml` (`DEV_ONLY`) and `pointer.toml` `[repo].dev_only`.

<!-- gen:dev_only -->
- `test`
- `test_env`
- `tools`
- `tools/prod_mirror`
- `agent_toolchains`
- `demo`
- `server/test`
- `server/vitest.config.ts`
- `CLAUDE.md`
- `.github/workflows/check.yml`
- `.github/workflows/e2e.yml`
- `.github/workflows/qa.yml`
- `AGENTS.md`
- `debts.toml`
- `ratchet.toml`
- `docs/annotations.toml`
- `docs`
- `contracts`
- `pointer.toml`
- `.githooks`
- `.claude`
- `.agents`
- `.graphifyignore`
<!-- /gen:dev_only -->

A new dev-only path goes in both `release.yml` and `pointer.toml`; `config.py check` fails if they differ. `roadmap-sync.yml` is dev-only (checks out `pointer-dev` for `docs/roadmap.toml` and `tools/roadmap/sync_project.mjs`). `server/wrangler.live.toml` ships although its `main` points into `server/test`, which does not (debt: REL-11). `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `.github/CODEOWNERS` and `.github/dependabot.yml` ship.

## Workflows

<!-- gen:workflows -->
| Workflow | Trigger | Does |
|---|---|---|
| `check.yml` | push to `pointer-dev`, PR into `pointer-dev`, `workflow_call` | parallel jobs `plan` (`tools/qa/smart.mjs` on PRs), `fast` (`tools/flows/check.mjs`, analyzer and T0 tool gates, gitleaks, npm audit, docs, ratchet and roadmap gates), `tests` (push and `workflow_call`: all Dart and Worker tests; PR: the impact plan with `--skip-rules`), `rules` (T1), `crawler` (PR, touched routes), `prod-build` (no test sign-in in it); job `check` passes when each ran and passed or was skipped by the plan |
| `qa.yml` | push to `pointer-dev` touching `firestore.rules`, `lib/core/roles/**`, `lib/admin/**`, `test/rules/**`, `tools/backtest/**`; manual; `workflow_call` | `tools/qa/run.sh --tier <tiers>` (default 2), one VM per step (`QA_STEPS`); job `qa` passes when every step did |
| `roadmap-sync.yml` | push to `pointer-dev`, `pointer-beta`, `master`; PR (`opened`, `closed`, `reopened`, `synchronize`) into `pointer-dev`; `issues` (`opened`, `edited`, `closed`, `reopened`, `labeled`); manual | syncs `docs/roadmap.toml` from `pointer-dev` to GitHub issues and Projects v2 via `tools/roadmap/sync_project.mjs`: closes `shipped` issues, reopens ones moved out of `shipped`, adds open `roadmap` Issue Form submissions (`.github/ISSUE_TEMPLATE/roadmap_item.yml`, not dev-only so `master` shows it) with Status, Category and `cat:` label (no-op exit 0 when token or project number is unset) |
| `e2e.yml` | manual only | seed, `seed.test.mjs`, the whole Playwright suite including perf and quota |
| `release.yml` | manual | promote a branch (above) |
| `deploy.yml` | push to `master` or `pointer-beta`; manual | build both channels, deploy to Cloudflare Pages |
| `deploy-staging.yml` | `workflow_call` from `check.yml` after a passing push to `pointer-dev`; manual (input `reseed`) | rules and indexes, build, Firebase Hosting `staging`, then `staging-smoke`: a read-only `tools/e2e/sentinel.mjs` run as three personas |
| `staging-sentinel.yml` | every 6 hours, only once it is on `master` (GitHub reads schedules from the default branch); manual | `tools/e2e/sentinel.mjs` on staging (explore by default), perf vs rolling median, `sentinel_issues.mjs` issue sync, reseed after explore |
| `deploy-staging-wasm.yml` | push to branch `staging-wasm` | preview channel `wasm` of staging, 7 days |
| `deploy-staging-profile.yml` | push to branch `staging-profile` | preview channel `profile` of staging, 7 days |
<!-- /gen:workflows -->

### `deploy.yml`

- Always checks out `master` into `prod/`. Checks out `pointer-beta` into `beta/` if the branch exists. A push to either branch rebuilds both.
- Builds both trees with `flutter build web --release --base-href /calculator/` (the beta runs at `/calculator/` through the channel loader), with `POINTER_HEADS_URL`, `POINTER_LIVE_URL` and `POINTER_LOG_URL` from repo variables `PROD_POINTER_HEADS_URL`, `PROD_POINTER_LIVE_URL` and `PROD_POINTER_LOG_URL`, `POINTER_BUILD` (each tree's own commit), and `POINTER_CONTRIB_LOG=true` (the `contributorLog` rules and index are live in production since 2026-12-20). Fails the build if `pointer-test-only` is in `main.dart.js`.
- Pins Flutter 3.47.5 like every workflow (`config.py check` enforces it).
- Site layout: `landing/` at `/`, master build at `/calculator/`, beta build stored at `/beta/` with its `index.html` as `/beta/shell` (asset and bootstrap paths rewritten to `/beta/`; `flutter_bootstrap.js` gets `entrypointBaseUrl`, `assetBase` and `canvasKitBaseUrl` under `/beta/`, and the deploy fails if it has `serviceWorkerSettings`), a self-removing `flutter_service_worker.js` at `/`, `functions/` if present. Each `/calculator/` line of the beta's `_redirects` becomes `/beta/<route> /calculator/<route>?channel=beta 302` (plus `/beta` and `/beta/`); `_headers` gets the beta's `/calculator/` header blocks rewritten to `/beta/`, plus `Cache-Control: no-cache` for `/beta/shell`. `Disallow: /beta/` is added to `robots.txt`. `deploy.yml` runs each tree's own (it lives in `.github/scripts/`, not `tools/`, because `tools` is dev-only and absent on master and beta) `.github/scripts/sw_gen.mjs` on `prod/build/web` after the master build and on `beta/build/web` after the beta build (each skipped when that tree has no `gen.mjs`), so each published copy has its own `pointer_manifest.json` and build-stamped `pointer_sw.js`; `deploy-staging.yml` and the production build in `check.yml` run `node .github/scripts/sw_gen.mjs build/web` too (the offline cache is on). Each scope (`/calculator/`, `/beta/`, staging root) gets its own caches.
- Publishes with `wrangler pages deploy site --project-name=pointer-bits-pilani --branch=master` (secrets `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`).
- Concurrency group `pages-deploy`, no cancel.

### `deploy-staging.yml`

- Skips with a warning if `STAGING_DEPLOY_SA` or `STAGING_PASSWORD` is empty.
- Reseeds the staging database when: the manual input is true; the head commit message contains `[reseed]`; there is no previous commit (`github.event.before`); or `tools/test_env` or `test_env` changed. Otherwise it runs `seed.mjs --passwords-only`.
- Always: deploys rules and indexes to staging (up to 3 tries, 30 s apart); builds with `POINTER_ENV=staging`, the Worker URLs from repo variables `POINTER_HEADS_URL`, `POINTER_LIVE_URL` and `POINTER_LOG_URL`, `POINTER_BUILD` (the commit), `POINTER_TEST_PASSWORD`; `firebase deploy --only hosting:staging`. `check.yml`'s `staging` job calls it (`workflow_call`, `secrets: inherit`) after `check` passes on a push to `pointer-dev`; it skips if the commit is no longer the tip. `workflow_run` is not used: GitHub reads it only from `master`.
- Every `pointer-dev` commit that passes `check` deploys staging. A `[reseed]` commit wipes and reseeds it.
- `pointer-logs` is a second Worker, also deployed by hand: `server/README.md` has its steps. The rest of this point is about `pointer-heads`.
- The Worker is deployed by hand for both environments. No workflow deploys it, the rules or the indexes to production. Before each Worker deploy, apply all D1 migrations (`server/migrations/`, currently `0001_init.sql` and additive `0002_course_tags_per_degree.sql` adding `prog` + indexes on `learned_course_tags`, and `0003_drop_idx_te_name.sql`, which drops an unused index) to that environment: `cd server && npx wrangler d1 migrations apply pointer-data-staging --remote --env staging` then `npx wrangler deploy --env staging`; production `npx wrangler d1 migrations apply pointer-data --remote` then `npx wrangler deploy`. Migrations are additive only (beta and stable share production data). The `contributorLog` composite index (campus, dept, at descending) is new: deploy it with the rules, before a build that sets `POINTER_CONTRIB_LOG`.

## What CI and CODEOWNERS enforce

- `.github/CODEOWNERS` makes the owner the reviewer for: `firestore.rules`, `firestore.indexes.json`, `firebase.json`, `server/`, `.github/`, `pointer.toml`, `agent_toolchains/code/rules.py`, `tools/check_analyze_baseline.mjs`, `tools/state/`, `tools/qa/`. It also covers `/firestore/rules/`, `/tools/rules/`, `/.githooks/`, `/.claude/settings.json`, `/.agents/`.
- `tools/state/github_rules.sh` is a dry run unless given `--apply`. Applied, it would require a PR with code-owner review and a passing `check` on `pointer-dev`, and a PR with code-owner review on `pointer-beta` and `master`. Whether it is applied is not visible from the repo. `agent_toolchains/code/commit.py` pushes the current branch straight to `origin`, which such a rule would refuse on `pointer-dev` (debt: REL-13).
- `python3 tools/state/config.py check` validates `pointer.toml`, `ratchet.toml`, `docs/annotations.toml` and `debts.toml` (each file holds only its own keys). It warns that `deploy.yml` has no Flutter version.

## Production deploy runbook

Owner-run, in this order. Do not run any of it as an agent. Production: Firebase project `cgpa-calculator-fb90c`, Pages project `pointer-bits-pilani`, Worker `pointer-heads`.

**Custom roles: create none in production** until a stable release tolerates them.

Why the order matters:
- The rules require most staff writes and every review write to bump `heads/<campus>` in the same batch. An old cached app cannot post a review or make a staff edit until it reloads (the write fails with "Not allowed"; nothing is lost). Keep steps 3 to 5 close together, at a quiet hour.
- New queries need their composite indexes built before the new app runs.
- `resourceVersions.links` is exempt from automatic indexing (`fieldOverrides`): no query filters on it, and a campus's link map would near Firestore's 40,000 index entries per document. The exemption deploys with the indexes.
- A missing `heads/<campus>` doc is fine: the rules read it as version 0 and the app falls back to cache max ages.

| Step | Do | Check |
|---|---|---|
| 1. Release check | `python3 agent_toolchains/code/verify.py`; `cd test/rules && npm test`; `cd server && npm test`; `cd tools/e2e && npm test` and `npm run live`; `node tools/backtest/rules/run.mjs` (add `--base origin/pointer-beta` for the beta); `tools/backtest/app/run.sh` | all green, or every change listed in `allowlist.json` with a reason |
| 2. Worker | Create a Google Cloud service account with Datastore Viewer only, plus a JSON key. Add any custom domain to `ALLOWED_ORIGINS` in `server/wrangler.toml`. `cd server && npx wrangler secret put FIREBASE_SA` (and `ANON_HMAC_SECRET`, `POSTHOG_API_KEY`), `npx wrangler d1 migrations apply pointer-data --remote`, then `npx wrangler deploy --var WORKER_VERSION:$(git rev-parse --short HEAD)` (no `--env`). `gh variable set PROD_POINTER_HEADS_URL` (https URL) and `PROD_POINTER_LIVE_URL` (wss URL) | `curl <worker>/heads/goa` answers; `/version` names the deployed commit |
| 3. Indexes, then rules | `firebase deploy --only firestore:indexes --project default`, wait for all 22 to show Enabled; then `firebase deploy --only firestore:rules --project default` (`firestore.rules` is built from `firestore/rules/`; the deploy still reads `firestore.rules`) | the console shows today's rules version |
| 3b. Backfill summaries | `node tools/import/import.mjs rebuild --project cgpa-calculator-fb90c --allow-prod --key <key>`, check the counts, then add `--commit` | `reviewIndex/goa`, `resourceVersions/goa.links`, `repIndex/goa` exist |
| 4. Site | Run `release` to `pointer-beta`, merge the PR (`deploy.yml` publishes `/beta/`), try it on devices, then run `release` to `master` and merge | `/calculator/version.json` moved and the app loads signed in |
| 5. Data | Faculty first (`import.mjs faculty`), then the timetable (`tools/timetable/extract.mjs`), then reviews and handouts (`import.mjs reviews`). Each runs as a dry run first and writes only with `--commit --allow-prod --key` | read each report |
| 6. After | Sign in as the owner, a student and a president: Home, theme, reviews, resources, calendar, Contribute, approvals. Watch Firebase usage and the Worker request count for a day | |

- Never run `tools/test_env/seed.mjs` against production. It refuses the prod project.
- `tools/timetable/web_api.mjs` and its modules are also served as `web/tt/` (copied by `sync_web.mjs`, checked by `web_copy.test.mjs`) so the admin Timetable page reads a PDF in the browser (`extract`, `semOf`, and `pack` to re-pack courses after rows are entered by hand); the owner script remains the way to add courses, professors and offerings. The owner script and the admin Timetable page both publish; the page does timetable only (a new semester, or section edits of the live one).
- Data tools take `--project`, `--key`, `--allow-prod`, `--commit`. The prod guard is in `connect()` in `tools/timetable/extract.mjs`; `import.mjs` reuses it. The inputs `tools/course_reviews_out/` are gitignored and absent from a clone.

### Rollback

Step by step, with the emulator restore drill: `docs/runbooks/rollback.md`. In short:

- **Site:** a Cloudflare Pages rollback is overwritten by the next push or manual `deploy.yml` run, because it rebuilds both channels from branch heads. To undo a bad release, revert on the target branch or release again from an older source (debt: REL-08).
- **Rules:** Firebase console, Rules, history; or `git show <old master>:firestore.rules > /tmp/r.rules` and deploy that. The new collections are unreadable under old rules.
- **Worker:** clear `PROD_POINTER_HEADS_URL` and `PROD_POINTER_LIVE_URL` and redeploy the site. The app then reads heads from Firestore. Clearing `PROD_POINTER_LOG_URL` stops error reports.

## Compatibility checks (T2)

- `tools/backtest/rules/run.mjs` replays the stable app's writes, the old rules suites and damaged data against the new rules.
- `tools/backtest/app/run.sh` runs the new app on old data and device caches, the stable code on new docs, and old to new to old sync.
- Default base is `origin/master`. `--base` changes it.
- Intended differences go in `tools/backtest/{rules,app}/allowlist.json` with a reason of at least 10 chars. T0 refuses an entry without one.
