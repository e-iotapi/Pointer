---
covers: [lib/core/timings.dart, lib/core/cache/**, lib/core/heads/**, lib/core/live/**, lib/core/prefetch/**, lib/app/prefetch_levels.dart, lib/sync.dart, lib/core/prefs/**, lib/core/usage/**, server/src/**, tools/e2e/specs/quota.spec.mjs, tools/e2e/perf_run.mjs]
---
# Quota and performance

Pointer runs on Firebase's free Spark plan. The quota decides how every read and write is designed.

## The budget

Screen-use scores (`lib/core/usage/`) cost 0 Firestore reads and writes: they stay in `deviceBox`.

| Limit (whole project, per day) | Value |
|---|---|
| Reads | 50,000 |
| Writes | 20,000 |
| Deletes | 20,000 |

- A query bills one read per returned doc, with a minimum of 1 even when empty.
- Rules `get()` and `exists()` calls bill as reads.
- When the quota runs out Firestore returns `resource-exhausted`. No code in `lib/` names it, so the app's behaviour depends on each store's generic error handling. It is not verified to behave like being offline.
- Per-user targets are written in three places that disagree (debt: QUOTA-10): `pointer.toml` `[budget]` says at most 8 reads and 3 writes a day (about 3,200 daily users); `lib/core/timings.dart` says about 4 reads and 1.5 writes at 8,000 users.
- **Rule for changes:** state the Firestore reads per user per day that your change adds, in the PR.

## Timings (`lib/core/timings.dart`)

Every sync and cache timing lives in that file, with its cost in a comment.

| Constant | Value | What it controls |
|---|---|---|
| `syncPushDebounce` | 30 s | wait after the last change before pushing (1 write) |
| `syncPullEvery` | 24 h | `Sync.init` pulls at most this often (1 read) |
| `syncFullReadEvery` | 7 d | whole `users/{uid}` read at least this often |
| `headMaxAge` | 6 h | `heads/{campus}` copy refreshed in the background past this |
| `catalogMaxAge` | 1 d | catalogue check when the head has no catalogue version |
| `reviewIndexMaxAge` | 3 h | review index, professors, most reviewed. A course's professor counters (`rbp`, `rst`) are versioned by that course's marker `reviews/<course>`; only the index (`rix`) uses the campus `reviews` marker |
| `reviewPageMaxAge` | 10 min | one course's review page |
| `loadOnOpenMaxAge` | 1 d (`fullReadEvery`) | entries with no marker, read when their screen opens: my review (`rmine`), professor by id (`pid`), courses taught (`taught`), activity (`act`) |
| `repsMaxAge`, `offerMaxAge`, `gateMaxAge`, `timetableMaxAge` | 3 h | representatives, own volunteer offer, review gate, timetable |
| `fullReadEvery` | 1 d | a versioned entry is re-read after this even if its marker never moved |
| `adminMaxAge` | 10 min | admin screens: roster, owners, terms, audit, roles, analytics |
| `publicContactMaxAge` | 7 d | public contact |
| `offeringMaxAge`, `offeringVersionRecheck` | 24 h, 1 d | official offering (marks scheme) |
| `rolesRefreshEvery` | 7 d | `refreshMyRolesIfDue` |
| `signInRecordEvery` | 7 d | one `people/{me}` write per device |
| `clockSlack` | 1 h | grants end this much short of the rules' cap |
| `analyticsSampleEvery` | 20 | 1 in 20 users a day pings analytics, at most once per IST hour per device |

## How a screen avoids reads

1. A screen asks `cacheFirst` (`lib/core/cache/cache_first.dart`). Without a `version`, an entry is fresh while younger than its max age.
2. With a `version` (a heads marker), an entry is fresh only if the saved version equals the current marker, it is younger than `fullReadEvery`, and either the live socket is up or it is younger than its max age.
3. A moved marker blocks on a refetch. A stale copy under an unchanged marker refreshes in the background.
4. `versionsLive` is true only while the live socket is connected and its hello carried a non-empty head. At prefetch time the socket is usually not up yet, so versioned entries are judged by max age. A relaunch after 3 h re-reads the 3 h entries.
**Load on open (owner, 2026-12-14).** Reviews, a course's reviews, a professor's reviews, Representatives and the resource course page's directory and activity have no prefetch job and no background re-read: the screen reads when it opens, a saved copy draws at once, and a marker that moved is read again on the next open only. `Loaded(liveReload: false)` on those screens ignores `liveMoved`, so an open screen never re-reads. Gated Reviews screens load the gate on open (`GateReady`, `refreshGate`) and show a spinner until a first copy exists. A course's professor counters (`rbp`, `rst`) follow that course's marker `reviews/<course>`. `fullReadEvery` stays 1 d. Estimate (spec, not a measurement): about 25-47 reads per active user a day before, about 9-11 after.

5. Prefetch jobs are owned by modules: `FeatureModule.dataJobs` returns `DataJob`s (`id`, `tier` 2-4, optional `markerPath`, `cheap`) built when the run starts from a `DataCtx` (campus, roles, courses taking, term). `lib/app/prefetch_levels.dart` gathers them and `lib/core/prefetch/tier_runner.dart` (`levelsOf`, `runDataJobs`) turns them into the three levels `runPrefetch` runs. Reviews (gate, index, stats, mine, pages, professors) and Representatives (directory, activity, volunteer offers) have no job: those screens read when they open (load on open, above). Still preloaded: resources per department, contributor pages, `roles:publicContact`. Job counts per role: `test/app/data_jobs_neutral_test.dart`. Learned selection (C3, `lib/core/prefetch/learned.dart`, run by `runLearnedPrefetch` in `prefetch_levels.dart`): the first run (no `usage_seeded` flag in `deviceBox`; scores do not count, Home is scored before the selector is built) runs every job once; the flag is set only when that run was online and at least one job finished. A saved marker is trusted only while `versionsLive` (the socket is up): otherwise every job runs and each store's own max age decides, and `jm.<jobId>` is stamped only online and live. After that a job runs if it is `cheap` (no score needed; the timetable job also feeds Marks), or its screen (the job id up to the first `:`) is the open one, scores at least `likelyScore` (0.5) or is in the `likelyTop` (8) best of its tier, and its `markerPath` moved: the head's marker (`peekCache` of `head|<campus>`) differs from the `jm.<jobId>` value saved when the job last ran, or that save is older than `markerTrust` (1 day). Waits up to 3 s for the socket's hello when `POINTER_LIVE_URL` is set. `dataRunner.prioritise(ids)` puts the open screen's jobs in a level ahead of tiers 2-4. Nothing here adds a read: a skipped job costs none, a run job reads what it read before. Every default is a constant at the top of `learned.dart`. A server-only screen (`Loaded(serverOnly: true)`: reviews, resources, course pages) that is offline with no saved copy shows the kit's `NoConnection` with Try again.
6. Live changes (C4, `lib/core/prefetch/live_runner.dart`, started by `runLearnedPrefetch`): after the first run, a `liveMoved` tick re-runs every job whose `markerPath` value on the saved head differs from the one it last ran against, in tier order, if it is `cheap` (so `calendar:timetable` re-runs and the exam dates update) or its screen is likely or open; the marker is noted before the run, so one move is one run and a failure waits for the next move (no loop). The open Calendar page also reloads once on a timetable move (`CalendarPageController.timetableMoved`). A new grant (`myRoles` change) runs the jobs of the new reach once, level 4 with the 400 ms gap, and `loadTiers` loads the admin libraries (Settings already redraws on `myRoles`). Socket down (no `POINTER_LIVE_URL`, or `LiveHeads.gaveUp` after 3 failed connects): markers cannot move, so every `headMaxAge` (6 h), while the app is in front, `headFor(campus, awaitStale: true)` reads the head once (Worker first) and the same check runs. Reads: at most one per marker move per job, from the job's own cache; the 6 h head check adds at most 4 a day only with the socket down.
6. Writers bump the marker in the same batch (`docs/topics/02_data_sync_and_hive.md`).

## Reads per app open

For a student address, `mayUseApp` costs 0 reads. For an owner it costs 1.

| Step | Reads |
|---|---|
| `PrefsStore.pull()` after the first frame | 1 a day per device (also brings `betaOptIn`: no extra read) |
| `PrefsStore.setBetaOptIn` (Settings > Early access) | 1 write per toggle, only for people who use the switch; stable users who never opt in: 0 |
| `Sync.init` pull | 1, at most once per 24 h; a whole-doc read weekly |
| `headFor` (campus head) | 1 per 6 h (up to 4 a day), via the Worker when it is up |
| `refreshCurrentOfferings` | 1 per in-progress course per day |
| `refreshMyRolesIfDue` (`loadMine`) | at least 2: `owners/{me}` get plus the `grants` query (1 per grant doc); plus the `roles` collection (1 + custom roles) for owners and role holders. Weekly. Also on a live `roles` frame, coalesced to one per 10 s |
| Prefetch (2 s after first frame) | timetable, resources per dept, public contact, leaderboard; levels 2-4 once per session; level 4 (admin) only for roles held. Each job goes through `cacheFirst` |

Rough sum for a student who opens daily, before prefetch: `k + 1 + (1..4) + C` reads a day, for `k` opens and `C` courses in progress. A later open is not free.

## Writes per day

| Write | Rate |
|---|---|
| Sync push | one per burst of changes (30 s debounce); the first push from a device is a transaction (1 read + 1 write) |
| Sign-in record | at most 1 a week per device |
| Analytics ping | sampled 1 in 20 users, at most 1 per IST hour per device |
| `pokeMe` | a socket frame, not a write |

## The Worker's cost

| Path | Cost |
|---|---|
| `/heads/<campus>` | memo in the isolate 60 s, then edge cache 60 s (a no-op on workers.dev), then 1 Firestore read |
| `/timetable/<campus>.json`, `/calendar/<campus>.ics` | memo 300 s per isolate, then the edge copy; after both miss, the head doc's `v.timetable` counter (the `/heads` path, memo 60 s) selects an edge copy `?m=<counter>` kept a week. Only a moved counter (or none) rebuilds: `timetable/{campus}\|current`, the meta doc and every chunk (up to 40), 2 + n reads |
| `CampusHub` alarm | a `poke` arms one alarm; it reads `heads/<campus>` at most once per 20 s (1.5 s delay) and sends a `head` frame only if a number moved. Worst case 4,320 reads a day per campus, 17,280 for four |
| `hello` | reuses a head cached under 60 s, else 1 read |

- The 17,280 figure counts only alarm reads. `/heads`, `/timetable` and `/calendar` calls and `hello` reads add to it, each bounded per isolate. The total worst case is not computed (debt: QUOTA-05).
- Frame limits: 1024 bytes; `pokeMe` 2 s per socket; `poke` fan-out 1 s per socket; `pokeUser` 250 ms per socket and 30 an hour per sender per hub (the counter is per hub; the app coalesces roles reads to one per 10 s) (debt: QUOTA-13).
- Frames to the client: `hello {head, me, roles}`, `head {v}`, `me {v}`, `roles {v}`. Only numbers travel.
- The client sends `poke` after a commit with the campuses `noteBump` recorded, `pokeUser` after appointments, and `pokeMe` about 2 s after a push.
- The live socket backs off from 1-10 s, doubling to 5 min, and gives up for the session after 3 connects with no hello. Without `POINTER_LIVE_URL` it never starts.

## Measuring

- `tools/e2e/specs/quota.spec.mjs` counts reads and writes per journey on the seeded emulator. It runs only through `e2e.yml` or by hand, not in a tier (one worker for the journeys: `E2E_WORKERS=1 npm test -- quota -g journeys`). It reads the budget from `pointer.toml` and writes nothing tracked.
- `POINTER_PERF=true` turns on read, write and timing counters (needs `isTestEnv`). `POINTER_FRAMES=true` collects frame timing.
- `tools/e2e/perf_run.mjs` measures staging load and has no caller (debt: TOOL-19). It reports first frame, first interaction, "fully loaded" (the page defines `window.__pointerTiersDone`, which `loadTiers` calls after the last tier; the script turns it into `performance.mark('tiers-done')`), a warm repeat load, and an offline load (`OFFLINE_CTL` switches the app's own server off, because `?as=` sign-in needs the localhost auth emulator), each with "screens opened without error". Steps 7 and 8 dismiss the Contributor dialog and tap a row only if the seed has one.
- Measured 2026-12-15 on pointer-dev 8b36bb57 (seeded emulator, `quota.spec.mjs` "quota journeys", reads / writes by journey; the gated `student_full` and the ungated `gateExempt` where they differ):

| Journey | Reads / writes |
|---|---|
| Cold start on a new device | 10-12 / 0 (offerings = courses taken, roles 2, catalog 1, sync pull 1, resources 1, public contact 1) |
| Warm reopen, nothing changed | 1 / 0 (`resources.version`; the seed head has no resources marker, so likely 0 in production) |
| Reviews home / a course / a professor | 1 (gated: 2) / 5 / 2 |
| Same course, marker unmoved | 1 (expected 0: `course_reviews_controller.dart:77` and `review_form.dart:83` read the offering with no cache) (debt: QUOTA-14) |
| Representatives / Resources home / Resources course | 1-2 / 1 / 1 |
| Marks course page / Contributor pages | 1 / 0 |
| Sync push | 0 / 1 (the first push from a device 1 / 1) |

  Per user a day, from these and the spec's assumptions (`spec_load_on_open.md` section 5): normal day (2 opens) 11-14 reads, exam eve (4 opens) 15-19. Against Spark's 50k: 3,000 users 35k-51k with the Worker's 2k-8k, 8,000 users 128k-160k. Floors: the counters miss raw reads (gate, prefs pull, head, professor lists, timetable), the emulator reads the head from Firestore, and the live socket is not exercised (debt: QUOTA-12).

## Performance facts in the code

- Web startup: `web/index.html` starts the Firebase app and Auth during page load, by hostname.
- iOS: Firestore uses long polling (`configureEnv()`).
- App files are revalidated: `firebase.json` and `landing/_headers` set no-cache on `index.html`, `main.dart.js`, its deferred `main.dart.js_N.part.js` files, `flutter*.js`, `version.json` and the manifest.
- A repeat open shows saved data in the first frame because screens read the Hive-backed cache first.
