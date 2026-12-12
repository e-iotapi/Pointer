# Glossary

| Term | Meaning |
|---|---|
| admin | A role with a live `admin\|all\|all\|email` grant. Acts on every campus for appointments and config |
| allow-list | `tools/backtest/{rules,app}/allowlist.json`: intended differences between the base and the new build, each with a reason |
| as key | The `?as=<key>` query on a staging or emulator build. Signs in as a test account from `test_env/accounts.json` |
| base | The ref a compatibility test compares against. Default `origin/master` |
| module | A feature's `FeatureModule` (`lib/app/module.dart`): its routes, entries and bare pages, listed in `lib/app/features.dart` |
| entry | A card or row a module adds to More, Home or Settings (`MoreEntry`, `HomeEntry`, `SettingsEntry`) |
| beta | The `pointer-beta` branch, served at `/beta/`. Uses production data |
| box | A Hive box: a local key-value store in IndexedDB |
| cache-first | `cacheFirst` in `lib/core/cache/cache_first.dart`: return the saved copy now, refresh when stale or when the marker moved |
| campus | One of `goa`, `hyderabad`, `pilani`. Taken from the email domain |
| capability | One row of the role table (`Capability` enum, `contracts/capabilities.json`). Checked by `may()` in the rules and `can()` in Dart |
| channel | A way users get the app: stable (`/calculator/`), beta (`/beta/`), staging |
| CR | Course representative. A role with a course-scoped grant |
| custom role | A role document `roles/{id}` an owner or manager defines, held through a `custom\|email` grant. Create none in production |
| DAU | Daily active users, the unit of the quota budget |
| debt tag | `(debt: ID)` in a doc: a known bug or gap, with its `debts.toml` id |
| deferred import | `import ... deferred as admin`: the admin code downloads only when an admin route opens |
| department (dept) | A course-prefix group such as `CS` or `ELEC`. `GEN` holds unclaimed electives |
| dev-only | Paths that `release.yml` drops from `master` and `pointer-beta` |
| discipline code | A programme code such as `A7`. A dual degree is the M.Sc. code then the B.E. code (`B3A7`) |
| emulator | The local Firebase Auth (:9099) and Firestore (:8085) emulators. Env `emulator` |
| env | `prod`, `staging` or `emulator`, set at compile time by `POINTER_ENV` |
| grant | A document `grants/{role}\|{campus}\|{scope}\|{email}` that gives a person a role until `expiresAt` |
| handover | A president shortens their own grant and records `handedTo`, beside the successor's new grant |
| head | The doc `heads/{campus}` holding version markers for shared data |
| heads URL | `POINTER_HEADS_URL`: the Worker address the app reads heads from |
| Hive | The local database (IndexedDB on web). Personal data lives here first |
| isTestEnv | True when the env is not `prod`. Gates `?as=` |
| lane | A queue in `tools/qa/heavy.sh`: `emu` or `compute`. One job per lane |
| legacy file | One of the files that predate the rebuild. Never `dart format` them |
| live socket | The WebSocket to the Worker's `/live/<campus>`. Carries version numbers only |
| marker | A counter in `heads/{campus}.v` (or `catalog`, `offerings`). A change tells clients to re-read |
| owner | A person with an active `owners/{email}` doc. Can do everything and may use a non-BITS address |
| poke | A socket frame (`poke`, `pokeUser`, `pokeMe`) that tells the Worker or a client that something changed |
| president | A role with a department-scoped grant. May carry a secretary flag |
| programme | A degree, identified by its discipline code (`lib/core/models/programmes.dart`) |
| reseed | Wipe and refill the staging database. A `[reseed]` in a pushed commit message triggers it |
| rev | The revision counter on `users/{uid}`. Rules accept only `rev + 1` |
| roster | The people list: grants, owners, contributors. Read by `readsRoster` holders |
| secretary | A department grant with `secretary: true`. Cannot appoint secretaries or hand over |
| Spark | Firebase's free plan: 50k reads and 20k writes a day |
| staff index | `staff/{email}`, written with a grant, trusted for reads only |
| stable | The `master` branch, served at `/calculator/` |
| staging | https://pointer-staging.web.app, built from `pointer-dev`, with test data |
| sync doc | `users/{uid}`: one document per student holding the synced Hive boxes |
| tally | `tally` in `lib/core/grading/cgpa.dart`, the one function that turns grades into points and credits |
| tier | A group of tests run by `tools/qa/run.sh`: T0 fast, T1 rules, T2 compat, T3 live, T4 prod-like |
| Worker | The Cloudflare Worker `pointer-heads` in `server/`: serves heads, timetable and calendar, and pushes live changes |
