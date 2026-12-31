---
covers: [firebase.json, .firebaserc, web/index.html, landing/**, functions/**, netlify.toml, server/wrangler.toml, server/wrangler.logs.toml, lib/core/env/**, lib/firebase_options*.dart, lib/core/models/programmes.dart, .github/workflows/deploy*.yml]
---
# Topology and environments

What is deployed, where, and how a build picks its backend.

## Deployed pieces

| Piece | Where | Deployed by |
|---|---|---|
| Stable app | `/calculator/` on Cloudflare Pages project `pointer-bits-pilani` | `deploy.yml` on push to `master` |
| Beta app | `/beta/` on the same Pages project | `deploy.yml` on push to `pointer-beta` |
| Landing page | `/` (`landing/`) | `deploy.yml` |
| Staging app | https://pointer-staging.web.app (Firebase Hosting target `staging`) | `deploy-staging.yml` on push to `pointer-dev` |
| Firestore rules and indexes | Firebase project `cgpa-calculator-fb90c` (prod), `pointer-staging` (staging) | prod: the owner by hand. Staging: `deploy-staging.yml` |
| Worker `pointer-heads` | Cloudflare (`server/`), one Durable Object class `CampusHub` | the owner by hand, both envs |
| Worker `pointer-logs` | Cloudflare (`server/src/logs/`, `server/wrangler.logs.toml`), its own D1 database | the owner by hand, both envs; not created yet |
| Pages Function `signin-log` | `functions/api/signin-log.js`, copied into the site by `deploy.yml` | `deploy.yml` |

- Beta by account: a loader at the top of `web/index.html` (`<!-- channel-loader -->`) runs on `/calculator/` only. The beta is built with base `/calculator/` but stored under `/beta/`, its HTML shell at `/beta/shell`. If localStorage `pointer.betaOptIn` is `1` (mirror of `users/{uid}.prefs.betaOptIn`) or the address has `?channel=beta`, the loader reads the shell with one synchronous request and writes it followed by a trailing <template data-ptr-discard> tag (trapping the rest of the stable page in an inert DocumentFragment, because document.open() inside an inline parser script is a spec no-op). `?channel=beta|stable` is a one-off, removed from the address with `replaceState` and beating the saved choice. A missing shell, or two beta loads in a tab with no first frame, leaves stable running. It sets `window.__pointerChannel`/`__pointerOverride` for Dart (`appChannel()`). Stable users who never opt in pay one localStorage read, no Function request. The shell is accepted only with a 200 that contains `<!-- channel-loader -->` and `flutter_bootstrap.js`, so the Pages 200 fallback (the landing page) for a missing `/beta/shell` is never written over the app. `.github/workflows/deploy.yml` builds the beta with `--base-href /calculator/` (no manifest rewrite), copies it to `site/beta/`, stores its `index.html` as `site/beta/shell` with `src="flutter_bootstrap.js"` rewritten to `/beta/flutter_bootstrap.js` and `href="assets/` to `href="/beta/assets/`, sets `entrypointBaseUrl: '/beta/', assetBase: '/beta/', canvasKitBaseUrl: '/beta/canvaskit/'` in `site/beta/flutter_bootstrap.js` (failing if it contains `serviceWorkerSettings`), generates one 302 per route `/beta/<route> /calculator/<route>?channel=beta 302` (plus `/beta` and `/beta/`; wildcards as `:splat`, never a bare `/beta/*`) and adds no-cache for `/beta/shell` in `_headers`. The loader, the `/beta/shell` publish and the PR #306 fix are released to `pointer-beta` and `master` (#307/#308). In the beta shell (`window.__pointerShell === 'beta'`) the offline-worker script does nothing; the font preloads need the `href="/beta/assets/` rewrite above, since relative links resolve to `/calculator/`. Settings shows the opt-out when on the beta or opted in (after a fallback it says the beta did not load); a `?channel=` load never writes the account choice; sign-out removes the localStorage flag. The offline worker (`web/pointer_sw.js`) is scoped to `/calculator/`, so `/beta/` files and the shell request bypass it.
- Firebase Hosting serves staging only. `firebase.json` has no prod hosting entry.
- `netlify.toml` only redirects the old Netlify address to the Pages site.
- A push to `master` or `pointer-beta` rebuilds both channels. `deploy.yml` runs no tests.
- Firebase projects: `.firebaserc` default = `cgpa-calculator-fb90c`, alias `staging` = `pointer-staging`.
- Staging Firebase options are in `lib/firebase_options_staging.dart`; prod options in `lib/firebase_options.dart`.

## Campuses

<!-- gen:campuses -->
| Code | Label |
|---|---|
| goa | Goa |
| pilani | Pilani |
| hyderabad | Hyderabad |
<!-- /gen:campuses -->

- The same three appear in `enum Campus` (`lib/core/models/programmes.dart`), the Worker's `CAMPUSES` (`server/src/hub.ts`), the sign-in regex (`lib/auth_util.dart`) and `firestore.rules`.
- A person's campus comes from their email domain, never from a stored field.
- Programmes: `programmes` in `programmes.dart` lists each discipline code with the campuses that run it. Goa and Hyderabad have their own lists. Pilani has no list, so it sees every programme.
- A9 runs nowhere (`campuses: {}`). AB runs at Pilani only. A2 and A5 run at Hyderabad only. AC runs at Goa only. AJ has the common core only (its `gap` text says so).
- A dual degree is stored as the M.Sc. code followed by the B.E. code (`B3A7` = M.Sc. Economics + B.E. Computer Science). An M.Sc. code starts with `B`.

## Environments

| Env | Backend | How you get it |
|---|---|---|
| `prod` | `cgpa-calculator-fb90c` | default; `/calculator/` and `/beta/` builds |
| `staging` | `pointer-staging` | `--dart-define=POINTER_ENV=staging` |
| `emulator` | local Auth `:9099` and Firestore `:8085`, project `demo-pointer` (or `window.pointerEmulatorProject`) | `--dart-define=POINTER_ENV=emulator` |

- `isTestEnv` = env is not `prod` (`lib/core/env/app_env.dart`).
- Beta builds use env `prod` and the prod Worker URLs. Beta and stable share production data.
- `flutter run -d chrome` with no define talks to production.
- `web/index.html` starts Firebase early by hostname: `pointer-staging*.web.app` gets the staging options, `pointer-bits-pilani.pages.dev` gets prod, any other host gets none. Its options must equal FlutterFire's (`test/env/index_html_test.dart`).
- Emulator builds call `forgetSavedSignIn()` before init and connect to the emulators after init (`lib/core/env/app_env.dart`).

## Compile-time defines

<!-- gen:defines -->
| Define | Type, default | Effect |
|---|---|---|
| `POINTER_LOG_URL` | String, empty | `pointer-logs` base URL; empty = no error reports |
| `POINTER_BUILD` | String, `dev` | the commit built, 12 characters; names the build in error reports |
| `POINTER_ENV` | String, `prod` | `staging`, `emulator`; anything else is prod |
| `POINTER_EMULATOR_HOST` | String, `localhost` | host of the Auth and Firestore emulators |
| `POINTER_TEST_AS` | String, empty | test account key when `?as=` is absent |
| `POINTER_TEST_PASSWORD` | String, `pointer-test-only` | test account password |
| `POINTER_HEADS_URL` | String, empty | Worker base URL; empty = heads read from Firestore |
| `POINTER_LIVE_URL` | String, empty | Worker WebSocket base; empty = no live push |
| `POINTER_FRAMES` | bool, false | frame timing stats |
| `POINTER_PERF` | bool, false | perf counters (with `isTestEnv`) |
| `POINTER_CONTRIB_LOG` | bool, false | contributor writes go to contributorLog, not audit; rules must be deployed first (topic 03) |
<!-- /gen:defines -->

Prod builds pass only `POINTER_HEADS_URL`, `POINTER_LIVE_URL` and `POINTER_LOG_URL` (from repo variables of the same names after `PROD_`), `POINTER_BUILD` and `POINTER_CONTRIB_LOG=true`. Unset variables build empty.

## `?as=` test sign-in

- `main()` calls `testSignIn` only when `isTestEnv`. The sign-in screen's test hook is also null in prod (`lib/main.dart`, `lib/core/env/test_sign_in.dart`).
- `testSignIn` reads `?as=<key>` (or `POINTER_TEST_AS`), looks the key up in `testAccounts` (`lib/core/env/test_accounts.g.dart`), and signs in with email and password. Switching account signs out first.
- `test_accounts.g.dart` is generated: `node tools/test_env/gen_accounts.mjs` from `test_env/accounts.json`.
- Keys: owner, admin, president, cr, student_full, student_dual, student_new, student_hyd, president_expired, faculty, contributor, applicant, electiveContributor, gateStudent, gateExempt, plus a `mirror` list.
- Prod excludes it because `isTestEnv` is `const false`, so dart2js drops the call sites. `check.yml` and `deploy.yml` run `.github/scripts/no_test_sign_in.sh`, which fails a build whose `main.dart.js` or any deferred part holds the default password, an account key, the test domain or a message of the test sign-in. A test keeps its marks equal to the source.
- Other query switches: `?semantics=1|0`, `?resample=1`, `?dpr=<n>`.

## Sign-in

- Popup on desktop. Redirect on phones and tablets, or after a popup failure (`signsInByRedirect` in `lib/main.dart`).
- `landing/__/auth/` serves the Firebase auth helper from the app's origin so redirect sign-in works. The auth domain is `pointer-bits-pilani.pages.dev`.
- Staging also accepts email and password test accounts.
- Who may use the app: see `docs/topics/03_roles_and_rules.md`.

## Pages site files

- `landing/_redirects`: one 200-rewrite line per top-level route under `/calculator/`. Never `/calculator/*`. `deploy.yml` derives the `/beta/` lines with `sed`.
- `landing/_headers`: COOP `same-origin-allow-popups`, nosniff, referrer policy, `frame-ancestors 'none'`, and no CSP on `/__/auth/*`.
- `firebase.json` hosting headers: no-cache and must-revalidate on `index.html`, `main.dart.js`, `main.dart.js_*.part.js` (deferred parts), `flutter*.js`, `pointer_sw.js`, `pointer_manifest.json`, `version.json` and the manifest.
- `functions/api/signin-log.js`: POST only (405), from the app's own origins (403), 4096 bytes at most (413), JSON with the fields of `signInEntry` only (400), 30 a minute per address and isolate (429). It logs `{signin, country, colo, asn}` to Cloudflare logs and returns 204. It stores nothing. The app calls it with `sendBeacon` from `lib/core/diag/sign_in_log.dart`, which sends the JSON as text, so the type is not checked. `deploy.yml` ships all of `functions/`, so its test is `test/functions/signin_log.test.mjs`; a change goes live with a `master` release.
- `web/index.html` saves the browser's `beforeinstallprompt` and exposes `window.promptInstall()` (opens it) and `window.canPromptInstall()` (is it waiting); the install reminder on Home reads both through `core/platform/browser.dart` (docs/topics/05_ui_and_routing.md).

## Worker

- Config: `server/wrangler.toml`. Top level = production. `[env.staging]` = worker `pointer-heads-staging`, `PROJECT_ID=pointer-staging`, own Durable Object binding and D1 database. Workers Logs and traces (`[observability]`) are on in both.
- Vars: `PROJECT_ID`, `ALLOWED_ORIGINS` (prod: `https://pointer-bits-pilani.pages.dev`; staging: `https://pointer-staging.web.app`), and `POSTHOG_HOST = https://us.i.posthog.com` in production only, so staging never reaches PostHog. Bindings: `HUB`, and `DB` (D1 `pointer-data` in production, `pointer-data-staging` in staging; schema in `server/migrations/0001_init.sql` and `server/migrations/0002_course_tags_per_degree.sql`).
- Secrets (set by the owner before deploying, never in `wrangler.toml`): `FIREBASE_SA`; `OWNER_EMAILS` (comma-separated owner addresses allowed besides students; unset = students only); `ANON_HMAC_SECRET` (keys the daily anonymous id and tag votes; unset = the write routes `POST /t` and `POST /learn/tags` answer 503; GET routes require only `DB`); `POSTHOG_API_KEY` (production only; unset = no forwarding).
- Routes (OPTIONS answers 204 with CORS: methods GET, POST; headers `Authorization`, `Content-Type`, `If-None-Match`; `ETag` and `X-Pointer-Marker` exposed; `Access-Control-Max-Age: 86400`, which browsers cap lower):

| Route | Answers |
|---|---|
| `/live/<campus>` | WebSocket (426 without Upgrade, 401 bad token, 403 unless a verified student address or in `OWNER_EMAILS`) |
| `GET /version` | `{service, version, campuses}`; `version` is the `WORKER_VERSION` var given at deploy, else `dev`. Shows which build is live, for a rollback check |
| `/heads/<campus>` | the `heads/<campus>` doc; 502 if Firestore fails |
| `/timetable/<campus>.json` | the published timetable; 404 `{error}` when none, as for the calendar |
| `/calendar/<campus>.ics` | the timetable as a calendar |
| `GET /shared/<kind>/<campus>` | read shield (`server/src/shared_cache.ts`): `notices`, `resources`, `leaderboard`, `reviews-index`, or `schemes?term=<term>[&dept=<DEPT>]` (filtered server-side from one cached campus term payload); RFC 9110 `If-None-Match` (`*`, comma lists, `W/`), 304 on match; 502 if Firestore fails |
| `POST /t` | telemetry batch, up to 30 events in 16 KB; 202 `{accepted}` (`server/src/telemetry.ts`) |
| `POST /learn/tags` | per-degree course tag votes (`CORE`, `DEL`, `HUEL`, `OPEL`, optional `prog`), up to 60 |
| `GET /learn/tags/<campus>` | all-time + 180-day `recent` vote counts and `cohortSize` (optional `?prog=<PROG>`) |
| `GET /learn/defaults/<campus>` | cold-start top screens and actions |
| `GET /analytics/summary` | owner-only telemetry summary (`?days=1..90`, empty = 30, `?campus=`) |

- Unknown campus or path: 404. Auth and abuse limits: `docs/topics/03_roles_and_rules.md`. Cost: `docs/topics/04_quota_and_perf.md`.
- Local Worker for the live suite: `wrangler.live.toml` (`tools/e2e/live.sh`, which sets `OWNER_EMAILS=owner@pointer.test`, the test owner in `test_env/accounts.json`).

### pointer-logs

A second Worker in `server/`, for grouped errors from devices. It holds no person: no uid, email, campus or role. `POST /t` stays the count of errors; a group's `count` is a lower bound, because the app and the Worker both drop repeats. The app's side is `lib/core/diag/error_log.dart`, off until `POINTER_LOG_URL` is set.

- Config: `server/wrangler.logs.toml` (every Wrangler command needs `-c wrangler.logs.toml`), with `[env.staging]` = `pointer-logs-staging`. Bindings: `LOG_DB` (D1, schema in `server/logs_migrations/0001_init.sql`; the ids are placeholders until the owner creates the databases) and `INGEST_LIMIT` (rate limit). Var: `ALLOWED_ORIGINS`. Secret: `LOG_READ_KEY`. Stored logs leave out invocations, which would hold request headers, and traces are off.

| Route | Answers |
|---|---|
| `POST /e` | one error `{code, message, channel, build, stack?, route?}`, 8 KB at most; 202 `{ok}`. Any other key: 400 |
| `GET /errors` | owner: groups, newest first (`?status=`, `?channel=`, `?build=`, `?limit=1..100`, 50 by default) |
| `PATCH /errors/<fingerprint>` | owner: `{status}`, one of `open`, `resolved`, `ignored`. A resolved group that comes back opens again |
| `GET /health` | `{ok}` without touching D1 |

## Open points

- Whether Firebase Auth has providers other than Google enabled in prod is not visible in the repo. It decides how the rules in `docs/topics/03_roles_and_rules.md` that check only the email pattern behave for unverified emails.
- `window.pointerTtTool` in `web/index.html` loads `tt/web_api.mjs` on demand (the admin Timetable PDF reader).
- `web/index.html` hard-codes both projects' web keys. They are public by design. App Check is not on, so the rules are the only backend gate.
- Offline from closed: `web/pointer_sw.js` (one cache per build, filled whole on install, served cache first, shell included; no skip-waiting and no claim, so the old worker serves old tabs and the next cold open activates the new one and deletes the old cache). `.github/scripts/sw_gen.mjs build/web` after `flutter build web` writes `pointer_manifest.json` (every file, plus the 3 `gstatic.com/firebasejs/<v>/` SDK files read from `index.html`) and stamps the build id into the worker. The `index.html` block registers after the first frame, on idle, only if the manifest exists; `{"off": true}` or a 404 manifest unregisters every worker and deletes `pointer-*` caches (kill switch). With no manifest the worker is dormant. `landing/_headers` sets `no-cache` on `pointer_sw.js`, `pointer_manifest.json` and the part files. Called by `deploy.yml` (master and beta builds), `deploy-staging.yml` and `check.yml`. `canvaskit/` is not in `files`: the manifest lists the two engine variants and install precaches only the one Flutter's loader picks (`chromium/` when the browser has `Intl.v8BreakIterator` and `Intl.Segmenter`, else the full one), in the same atomic set. The kill switch and the old-stub unregister touch only this scope's registration and `pointer-<scope>-*` caches. Measured manifest of an emulator release build: 57 files plus 3 SDK files, 7.4 MB raw plus about 1.0 MB SDK; brotli 1.6 MB plus the SDK; engine 5.5 MB raw (1.6 brotli) for Chromium or 7.4 MB (2.3) for the rest. The install compares each file with its hash in the manifest (the first 16 hex digits of its SHA-256); one mismatch stops it, and the worker and cache in use stay. HTML is not compared, as a host setting could rewrite it, and the SDK files have no hash.
