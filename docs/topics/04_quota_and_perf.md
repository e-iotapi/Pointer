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
- **The one target:** at most 8 reads and 3 writes per active user a day, set in `pointer.toml` `[budget]` (`quota.spec.mjs` reads it from there). It fits 6,250 active users on one day by reads (50,000 / 8) and 6,666 by writes. The design size is 8,000 weekly users; if all 8,000 open the app on one day the limits leave 6.25 reads and 2.5 writes each. What is measured today is above the target: see Measuring.
- **Rule for changes:** state the Firestore reads per user per day that your change adds, in the PR.

## Timings (`lib/core/timings.dart`)

Every sync and cache timing lives in that file, with its cost in a comment.

| Constant | Value | What it controls |
|---|---|---|
| `syncPushDebounce` | 30 s | wait after the last change before pushing (1 write) |
| `syncPullEvery` | 24 h | `Sync.init` pulls at most this often (1 read) |
| `syncFullReadEvery` | 7 d | whole `users/{uid}` read at least this often |
| `headMaxAge` | 6 h | `heads/{campus}` copy refreshed in the background past this; `fullReadEvery` instead while the live socket is on that campus |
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
4. `versionsLive` is true only while the live socket is connected and its hello carried a non-empty head. `LiveHeads.liveOn(campus)` also asks that the socket is on that campus; while it holds, `headFor` makes no `GET /heads` for a saved copy under `fullReadEvery`, because hello and `head` frames keep its markers current. Frames carry no `catalog` or `calm`, so an `awaitStale` caller (the catalogue check at each open) still refreshes past `headMaxAge`; a tab left open and live sees a `calm` change within a day. At prefetch time the socket is usually not up yet, so versioned entries are judged by max age. A relaunch after 3 h re-reads the 3 h entries.
**Load on open (owner, 2026-12-14).** Reviews, a course's reviews, a professor's reviews, Representatives and the resource course page's directory and activity have no prefetch job and no background re-read: the screen reads when it opens, a saved copy draws at once, and a marker that moved is read again on the next open only. `Loaded(liveReload: false)` on those screens ignores `liveMoved`, so an open screen never re-reads. Gated Reviews screens load the gate on open (`GateReady`, `refreshGate`) and show a spinner until a first copy exists. A course's professor counters (`rbp`, `rst`) follow that course's marker `reviews/<course>`. `fullReadEvery` stays 1 d. Estimate (spec, not a measurement): about 25-47 reads per active user a day before, about 9-11 after.

5. Prefetch jobs are owned by modules: `FeatureModule.dataJobs` returns `DataJob`s (`id`, `tier` 2-4, optional `markerPath`, `cheap`) built when the run starts from a `DataCtx` (campus, roles, courses taking, term). `lib/app/prefetch_levels.dart` gathers them and `lib/core/prefetch/tier_runner.dart` (`levelsOf`, `runDataJobs`) turns them into the three levels `runPrefetch` runs. Reviews (gate, index, stats, mine, pages, professors) and Representatives (directory, activity, volunteer offers) have no job: those screens read when they open (load on open, above). Still preloaded: resources per department, contributor pages, `roles:publicContact`. Job counts per role: `test/app/data_jobs_neutral_test.dart`. Learned selection (C3, `lib/core/prefetch/learned.dart`, run by `runLearnedPrefetch` in `prefetch_levels.dart`): the first run (no `usage_seeded` flag in `deviceBox`; scores do not count, Home is scored before the selector is built) runs every job once; the flag is set only when that run was online and at least one job finished. A saved marker is trusted only while `versionsLive` (the socket is up): otherwise every job runs and each store's own max age decides, and `jm.<jobId>` is stamped only online and live. After that a job runs if it is `cheap` (no score needed; the timetable job also feeds Marks), or its screen (the job id up to the first `:`) is the open one, scores at least `likelyScore` (0.5) or is in the `likelyTop` (8) best of its tier, and its `markerPath` moved: the head's marker (`peekCache` of `head|<campus>`) differs from the `jm.<jobId>` value saved when the job last ran, or that save is older than `markerTrust` (1 day). Waits up to 3 s for the socket's hello when `POINTER_LIVE_URL` is set. `dataRunner.prioritise(ids)` puts the open screen's jobs in a level ahead of tiers 2-4. Nothing here adds a read: a skipped job costs none, a run job reads what it read before. Every default is a constant at the top of `learned.dart`. A server-only screen (`Loaded(serverOnly: true)`: reviews, resources, course pages) that is offline with no saved copy shows the kit's `NoConnection` with Try again.
6. Live changes (C4, `lib/core/prefetch/live_runner.dart`, started by `runLearnedPrefetch`): after the first run, a `liveMoved` tick re-runs every job whose `markerPath` value on the saved head differs from the one it last ran against, in tier order, if it is `cheap` (so `calendar:timetable` re-runs and the exam dates update) or its screen is likely or open; the marker is noted before the run, so one move is one run and a failure waits for the next move (no loop). The open Calendar page also reloads once on a timetable move (`CalendarPageController.timetableMoved`). A new grant (`myRoles` change) runs the jobs of the new reach once, level 4 with the 400 ms gap, and `loadTiers` loads the admin libraries (Settings already redraws on `myRoles`). Socket down (no `POINTER_LIVE_URL`, or `LiveHeads.gaveUp` after 3 failed connects): markers cannot move, so every `headMaxAge` (6 h), while the app is in front, `headFor(campus, awaitStale: true)` reads the head once (Worker first) and the same check runs. Reads: at most one per marker move per job, from the job's own cache; the 6 h head check adds at most 4 a day only with the socket down.
6. Writers bump the marker in the same batch (`docs/topics/02_data_sync_and_hive.md`).

## Quota cooldown and calm switch

- `resource-exhausted` anywhere (`problem()`, `Sync` push and pull, prefetch, live jobs) latches `quotaGuard` for its cooldown. While it runs, prefetch jobs, `LiveRunner` jobs and `Loaded` live reloads are skipped and the sync push waits. Screens show `busyMessage`: "Pointer is busy right now. Your changes are saved on this device." A failed refresh keeps the screen's saved data.
- The campus head may carry `calm: true` (absent means false). `headFor` copies it to `calmMode`; while true, `backgroundPaused` skips prefetch, live jobs and live reloads, so only the open screen loads. The owner sets it on `heads/{campus}`; no Worker change is needed.

## Reads per app open

For a student address, `mayUseApp` costs 0 reads. For an owner it costs 1.

| Step | Reads |
|---|---|
| `PrefsStore.pull()` after the first frame | 1 a day per device (also brings `betaOptIn`: no extra read) |
| `PrefsStore.setBetaOptIn` (Settings > Early access) | 1 write per toggle, only for people who use the switch; stable users who never opt in: 0 |
| `Sync.init` pull | 1, at most once per 24 h; a whole-doc read weekly |
| `headFor` (campus head) | via the Worker: 0 app reads, one request per 6 h, none from background refreshes while live. Worker down: 1 per 6 h (up to 4 a day) |
| `refreshCurrentOfferings` | 1 per in-progress course per day |
| `readOfferingFor` (course reviews, review form) | 0 while the campus head's `offerings` version holds; 1 per course when it moves or after `offeringVersionRecheck` |
| `refreshMyRolesIfDue` (`loadMine`) | at least 2: `owners/{me}` get plus the `grants` query (1 per grant doc); plus the `roles` collection (1 + custom roles) for owners and role holders. Weekly. Also on a live `roles` frame, coalesced to one per 10 s |
| Prefetch (2 s after first frame) | timetable, resources per dept, public contact, leaderboard; levels 2-4 once per session; level 4 (admin) only for roles held. Each job goes through `cacheFirst` |

Rough sum for a student who opens daily, before prefetch: `k + 1 + (1..4) + C` reads a day, for `k` opens and `C` courses in progress. A later open is not free.

## Writes per day

| Write | Rate |
|---|---|
| Sync push | one per burst of changes (30 s debounce, and at least 2 s apart by the rules); the first push from a device is a transaction (1 read + 1 write) |
| Saving one course's structure, average or professors (`MaintainStore.save`) | a transaction: 1 read, then the same writes as before; refused with `OfferingChanged` when someone else saved it since it was opened. A bulk upload has no check, on purpose |
| Sign-in record | at most 1 a week per device |
| Analytics ping | sampled 1 in 20 users, at most 1 per IST hour per device |
| `pokeMe` | a socket frame, not a write |

## The Worker's cost

| Path | Cost |
|---|---|
| `/version` | 0 Firestore reads: `{service, version, campuses}`; `version` is `WORKER_VERSION`, else `dev` |
| `/heads/<campus>` | memo in the isolate 60 s, then edge cache 60 s (a no-op on workers.dev), then the campus hub's SQLite (`shared_cache` row `head:<campus>`, 60 s from the read), then 1 Firestore read, saved to that row |
| `/timetable/<campus>.json`, `/calendar/<campus>.ics` | memo 300 s per isolate, then the edge copy; after both miss, the head doc's `v.timetable` counter (the `/heads` path, memo 60 s) selects an edge copy `?m=<counter>` kept a week. Only a moved counter (or none) rebuilds: `timetable/{campus}\|current`, the meta doc and every chunk (up to 40), 2 + n reads. Not published (404): one entry per campus for both routes, 5 min in the isolate and in the hub's row `tt404:<campus>`, dropped early when `v.timetable` moves; 1 read each time it expires |
| `CampusHub` alarm | a `poke` arms one alarm; it reads `heads/<campus>` at most once per 20 s (1.5 s delay) and sends a `head` frame only if a number moved. Worst case 4,320 reads a day per campus, 12,960 for three |
| `hello` | reuses a head read under 60 s ago, from memory or, after hibernation or a restart, from the row `head:<campus>`; else 1 read |
| `/shared/<kind>/<campus>` | the head (the `/heads` path) gives the marker (`v.notices`, `v.resources`, `v.leaderboard`, `v.reviews`; for `schemes` a hash of that term's `offerings` entries). Isolate memo, then the campus hub's SQLite `shared_cache` table, then 1 Firestore read (`schemes`: one collection-group query, 1 read per offering), so a doc costs 1 read per marker move for every caller. Errors are never cached |
| `/learn/tags/<campus>`, `/learn/defaults/<campus>` | 0 Firestore reads; D1 behind an isolate memo and `shared_cache`, 6 h and 24 h |

- Daily read ceiling, three campuses (goa, hyderabad, pilani):
  - Alarms: 12,960 (above).
  - `/heads` and `hello`, token or not: they share the row `head:<campus>`, so one read a minute per campus, 1,440 a day, 4,320 for three. Alarms refresh the same row. Isolates that miss in the same moment read once each, and with the hub unreachable the bound is one a minute per isolate.
  - Unpublished `/timetable` and `/calendar`: at most 288 a day per campus, 864 for three, plus one per `v.timetable` move.
  - Together 18,144, 36% of the 50,000 a day, only if every campus is poked and polled all day.
  - Published `/timetable` and `/calendar` come on top and have no shared bound: with no edge cache (workers.dev) each isolate rebuilds each file at most every 5 min, 2 + n reads (up to 288 rebuilds a day per isolate and file). With an edge cache only a moved counter rebuilds.
- Frame limits: 1024 bytes; `pokeMe` 2 s per socket; `poke` fan-out 1 s per socket; `pokeUser` 250 ms per socket and 30 an hour per sender per hub (the counter is per hub; the app coalesces roles reads to one per 10 s).
- What unneeded `pokeUser` or `pokeInbox` frames cost the person named: nothing while their app is closed (one re-read at the next hello). While it is open, one roles re-read (at least 2 reads, see `refreshMyRolesIfDue` above) per frame, at most one per 10 s. One sender on one hub: 30 frames an hour, about 60 reads. However many send: 360 re-reads an hour, about 720 reads. `pokeInbox` has the same limits, with one inbox re-read per frame.
- Frames to the client: `hello {head, me, roles, inbox}`, `head {v}`, `me {v}`, `roles {v}`, `inbox {v}`. Only numbers travel. `inbox` is a per-email counter in each hub's SQLite, moved by `pokeInbox` (same limits as `pokeUser`).
- The client sends `poke` after a commit with the campuses `noteBump` recorded, `pokeUser` after appointments, and `pokeMe` about 2 s after a push.
- Bounds in the rules: a query over every course's `stats` names a limit of 50 or less, `reports` take the app's fields and sizes only, and entries of the shared maps are short and typed.
- CPU: Workers Free gives a request 10 ms. For a Durable Object Cloudflare's limits page lists 30 s per request on Free and Paid alike, while its FAQ says objects have the same CPU limits as Workers, so plan for 10 ms. `server/test/hub.test.ts` ("CPU per event") holds `CampusHub` to it with 500 open apps and 1,200 markers; one marker change took about 3 ms there.
- Lane 3 (D1, `server/src/telemetry.ts`): 0 Firestore reads or writes. `POST /t` runs 2 statements per event (an event row and a `telemetry_daily` upsert); D1 also counts one row written per index, so an event costs about 3 rows: its own, `idx_te_day` and the count (`0003` dropped `idx_te_name`, which no query used), at most 30 events per call; event rows older than 90 days are deleted at most once per 6 h per isolate. A tag vote is 1 upsert. D1's free plan (5M rows read, 100k rows written a day) bounds it: 100k rows is about 33k events a day, roughly 4 per weekly user per day at 8,000 users; the client batches up to 30 events per flush (60 s timer or page hide, `keepalive: true`) in `lib/core/telemetry/telemetry.dart`.
- Error reports (`lib/core/diag/error_log.dart`, called from the same two hooks): one `sendBeacon` to `pointer-logs` per distinct error, three a session at most, none for an error Flutter marks `silent` or without `POINTER_LOG_URL`. 0 Firestore reads or writes.
- `pointer-logs` (`server/src/logs/index.ts`): 0 Firestore reads or writes, but it shares the account's 100k requests and 100k D1 rows written a day with `pointer-heads`. An error is one upsert into `error_groups`, which is `WITHOUT ROWID` with no second index, so one row written. The rate limit bounds it to 10 a minute per Cloudflare location, 14,400 rows a day. A daily cron deletes groups unseen for 30 days, at most 20,000 a run.
- Client read shield (`lib/core/shared_feed/shared_feed.dart` over `lib/core/shared_feed/worker_http.dart`): `ResourceStore`, `LeaderboardStore`, `ReviewStore.index`, and `MaintainStore.campusOfferings` try `GET /shared/{resources,leaderboard,reviews-index,schemes}/<campus>` first with a Bearer Firebase ID token and `If-None-Match` (`304` validation, 3 s timeout, 30–60 s per-path back-off on errors), saving each copy under the marker it was served with (`docs/topics/02_data_sync_and_hive.md`), and falling back silently to existing `cacheFirst` / Firestore when `POINTER_HEADS_URL` is unset, offline, `401`/`403`, `502`, or timed out. ISO timestamp strings in Worker JSON are normalised to epoch ms.
- Client telemetry (`lib/core/telemetry/telemetry.dart`, `lib/core/telemetry/telemetry_hooks.dart`): 30-event ring buffer, 60 s timer + web `visibilitychange` flush via `POST /t` (`keepalive: true`), 0 Firestore reads/writes. Strips PII keys, `@` values, and strings over 120 chars; only sends coarse context (`batch` year, `prog` code, `app_channel`, `platform`). `attachTelemetryRouter` listens to `appRouter`'s delegate in `lib/app/router.dart` and sends one `screen_view` per screen change, named from the matched route pattern (`/more/reviews/:id` becomes `/more/reviews/id`), never the URL, with the previous screen as `from` and a `dwell_bucket` (`lt3s`, `3_15s`, `15_60s`, `60s_plus`); GoRouter pages carry only a relative or empty `settings.name`, so no `NavigatorObserver` is used. It is attached before `scoreScreens`, so `session_summary.returning` (`ScreenScore.seen` at the first event) is read before the first screen is scored. Each page hide adds one `session_summary` action (`screens`, `actions`, `duration_bucket`, `returning`) when anything happened since the last one. Other in-memory events (no ids, no text): `review_gate_shown` (`pending`), `review_gate_action` (`started`/`dismissed`/`completed`), `review_submitted` (`source`, `gate_on`, `text_bucket`, `course_kind`; never the course, stars or recommend), `course_open` / `professor_viewed` / `resource_opened` (`course_kind`: `regular`/`project`/`lab`/`ps`, `courseKind` in `telemetry_hooks.dart`), `search_performed` (`surface`, `query_kind`, `result_bucket`, `tapped`; one per query, never the text; `SearchTelemetry`), `notice_shown` / `notice_action` (`showNoticePopup` in `lib/shared/widgets/notice_popup.dart`; the admin preview is not counted), `erp_import_failed` (`stage`), and `form_abandoned` (`review`, `notice`). These add a few batched events per session (one per search, two per notice shown, one summary per hide) and 0 Firestore reads or writes. Sign-out (`lib/features/settings/settings_page.dart`) flushes the buffer while still signed in, then clears it.
- Live funnel and action events (`TelemetryFunnels`): `erp_import_started` / `erp_import_completed {courses}` (`lib/features/import/erp_import_controller.dart`), `review_submitted {edit, text, prof}` with no course, stars, recommend, grade or marks (`lib/features/reviews/review_form.dart`), `resource_submitted {links, scope, direct}` (`lib/features/contribute/add_controller.dart`), `contributor_applied` (`lib/features/contribute/apply_page.dart`), `grades_exported {format}` (Settings export), `gradesheet_image_saved` (`lib/shared/export/semester_image.dart`), `notice_posted {kind, campuses}` (`lib/admin/notices.dart`), `calendar_view {view}` (`lib/features/calendar/calendar_page.dart`), `course_open` (`lib/features/marks/marks_page.dart`), `beta_channel_toggled {enabled}` (`lib/features/settings/channel_switch.dart`, flushed before the reload).
- Anonymous error counter (`lib/core/telemetry/error_telemetry.dart`, called once from `lib/main.dart`): chains `FlutterError.onError` and listens to the window's `error` event (`onUncaughtError`; Flutter never calls `PlatformDispatcher.onError` on the web), taking only errors with a `.dart` file in the stack. It sends `flutter_error` / `async_error` with only `type`, the error's class name without generic arguments (anything else becomes `Object`; minified web builds mostly report `Object` for `flutter_error`). No message, no stack trace. A throwing sink never hides the error. Caught failures send stable codes instead of minified class names: `sync_err` (`stage`: `pull`, `push`, `restore`, from `lib/sync.dart`) and `import_err` (`stage`: `parse`, `match`, `apply`, from `lib/features/import/erp_import_controller.dart`), each with `type` only. `auth_err` exists in `TelemetryFunnels.errorCode` but no auth call site sends it yet (the sign-in code is in `lib/main.dart`).
- Client learning 7A–7D (`lib/core/usage/user_habits.dart`, `lib/core/prefetch/learned.dart`, `lib/app/tier_loader.dart`): 7A skips non-cheap modules with low `ScreenScore` for returning users; 7B persists calendar view/filters (on a Calendar view tab change; the Calendar reopens on that view) and a 20-item course LRU (on opening a course's marks page) in `deviceBox`; 7C turns a hand-set category (`setCourseCategory` / `voteCourseTag` in `lib/core/storage/courses.dart`, also from `lib/features/semester/edit_course_sheet.dart`) into a vote for the student's own campus and each single-degree programme (`prog`; all four tags are learned per programme), skips anything outside the four tags, and debounces `POST /learn/tags` (max 60 `{course_id, tag, prog}` votes) and caches `GET /learn/tags/<campus>[?prog=]` for 6 h. `CourseTagVotes.consensusTag` needs `round(sqrt(N))` votes (5 to 35; a new course `round(0.6 * sqrt(N))`, 3 to 20) from `cohortSize` N and a 95% Wilson lower bound of 0.55 (new course 0.43), using the 180-day `recent` counts when they alone have enough votes, else all time, else `null` (the static category stays). The Worker (`server/src/telemetry.ts`) does not send `cohortSize`, `recent` or read `prog` yet; until it does, N is 0, so the floor (5 votes, new course 3) applies to all-time counts; 7D fetches `GET /learn/defaults/<campus>` once on a fresh device (`!ScreenScore.seen`) from `loadTiers` to seed `LearnedSelect.coldStartPrior`.
- Owner analytics (`lib/core/analytics/worker_analytics.dart`, `SiteAnalytics` in `lib/admin/admin_home.dart`): fetches `GET /analytics/summary?days=30` alongside Firestore `PeopleCounts` and sampled `DayCounts`.
- The live socket backs off from 1-10 s, doubling to 5 min, and gives up for the session after 3 connects with no hello. After a drop it reconnects only once the page is visible (`whenPageVisible` in `lib/core/platform/browser.dart`), so a background tab makes no connects and uses up no attempts. Without `POINTER_LIVE_URL` it never starts.

## Measuring

- `tools/e2e/specs/quota.spec.mjs` counts reads and writes per journey on the seeded emulator. It runs only through `e2e.yml` (started by hand) or locally, in no tier, so it gates nothing; without the counters it fails rather than skips (the journeys: `npm test -- quota -g journeys`). It reads the budget from `pointer.toml` and writes nothing tracked.
- `POINTER_PERF=true` turns on read, write and timing counters (needs `isTestEnv`). `POINTER_FRAMES=true` collects frame timing.
- `tools/e2e/perf_run.mjs` measures staging load and has no caller (debt: TOOL-19). It reports first frame, first interaction, "fully loaded" (the page defines `window.__pointerTiersDone`, which `loadTiers` calls after the last tier; the script turns it into `performance.mark('tiers-done')`), a warm repeat load, and an offline load (`OFFLINE_CTL` switches the app's own server off, because `?as=` sign-in needs the localhost auth emulator), each with "screens opened without error". Steps 7 and 8 dismiss the Contributor dialog and tap a row only if the seed has one.
- Measured 2026-12-15 on pointer-dev 8b36bb57 (seeded emulator, `quota.spec.mjs` "quota journeys", reads / writes by journey, from `Perf.time` counters; the gated `student_full` and the ungated `gateExempt` where they differ). C is the courses a student takes (3 low, 5 high).

| Journey | Reads / writes |
|---|---|
| Cold start on a new device | 10-12 / 0 = sync pull 1, owner 1, grants 1, catalog 1, offerings C (4-6), `resources.version` 1, public contact 1 |
| Warm reopen, nothing changed | 1 / 0 (`resources.version`, a seed artifact, see below) |
| Reviews home / a course / a professor | 1 (gated: 2, `mine` only) / 5 / 2 (gated: course and professor 0, the screen is locked) |
| Same course, marker unmoved | 0 for the offering: `course_reviews_controller.dart` and `review_form.dart` read it through `readOfferingFor` (cached in `offeringsBox`, re-read when the head's `offerings` version moves or after `offeringVersionRecheck`; a missing offering cached too) |
| Representatives / Resources home / Resources course | 1-2 / 1 / 1 |
| Marks course page | 1 |
| Contributor pages | not counted (raw reads, see below), not 0 |
| Sync push | 0 / 1 (the first push from a device 1 / 1) |

  - Not a count of everything. The counters see only reads wrapped in `Perf.time`. The prefs pull (`prefs_store.dart:127`, once a day per device) is not in any measured row: it was added by hand below, never counted.
  - Uncounted raw `.get()` reads, so they are not taken for zeros (checked in code at origin/pointer-dev). Bounds are estimates from the code's `maxAge`, not measurements; "unknown" where the code gives none.

| Read | Where | Bound |
|---|---|---|
| Prefs pull | `prefs_store.dart:127` | 1 a day per device (code: 24 h guard); added by hand |
| Review gate | `gate_store.dart:26` | 1 when its marker moves, else at most 1 per 3 h (`gateMaxAge`), only on Reviews screens |
| Campus head | `heads.dart:121` | production: Worker, 0 app reads; Firestore fallback when the Worker fails, at most 1 per 6 h per device; unknown how often it falls back |
| Timetable | Worker-served | 0 app reads; the fallback is unknown |
| Contributor request, requests, log | `contributor_store.dart:197,290,332` | 1 each per 5 or 10 min under a moved marker, so a handful per Contributor visit |
| Contributor usernames | `contributor_store.dart:257` | 1 per distinct email a day |
| My contributor (grant + contributors doc) | `contributor_store.dart:494,496` | 2 per 10 min |
| Leaderboard | `leaderboard_store.dart:24` | 1 per 10 min under a moved marker (cold start does not read it) |
| My links | `resource_store.dart:693` | 1 per 5 min (cold start does not read `contribute:mine`) |
| Activity | `activity_store.dart:45` | 1 a day per campus |
| Professor's taught courses | `professor_store.dart:115` | 1 a day per professor opened (query: 1 read per matching offering doc, so more than 1) |

  - Contributor pages are therefore "not counted", an estimate of 6-10 reads per visit from the code (me 2, requests, log, leaderboard, mine, request, usernames). The population that visits is unknown.
  - `resources.version` on every open is a seed artifact. `tools/test_env/seed.mjs` `NEW_MARKERS` lacks `resources`, so the head marker is null and `resource_store.dart:138` misses. In production `_bump()` (`resource_store.dart:217`) sets the marker, so a warm reopen is probably 0 (unverified). Caveat: a campus with no `v.resources` yet reads it on every open, because `_load` has no `maxAge` fallback when the marker is null (debt: QUOTA-15).
  - The Resources course row hit a cached directory only because Representatives ran first. `student_full`'s Resources home absorbed the delayed 30 s `sync.push` (1 read, 1 write), so that row reads 2 / 1 there.

  Per user a day (assumptions: `spec_load_on_open.md` section 5). Rows used, per open:
  - First open of the day, returning device: sync pull 1 + offerings C + `resources.version` 1 + prefs pull 1 (by hand) + weekly items spread over 7 days ((roles 2 + public contact 1) / 7 = 0.4). That is 6.4 (C=3) or 8.4 (C=5). The catalog (1) and the first owner, grants reads happen once per device and are not in a daily open.
  - Later open: 1 (the artifact; 0 in production).
  - Reviews session: home 1 + `mine` 1 + C courses x 4 + one professor page 2, minus the course rows already in `mine`: 4 + 4C = 16 (C=3) or 24 (C=5). A gated student reads 2.
  - Representatives 2 (gated, upper bound), resource course page 1, Marks course page 1 per course, Contributor pages not counted.

| Day | Per user, C=3 | Per user, C=5 | Campus reads | + Worker | Against Spark's 50k |
|---|---|---|---|---|---|
| Normal: 3,000 users, 2 opens, Reviews 10%, Representatives 10%, resource course 30%, Marks 20% x C | 6.4 + 1 + 1.6 + 0.2 + 0.3 + 0.6 = 10.1 | 8.4 + 1 + 2.4 + 0.2 + 0.3 + 1.0 = 13.3 | 3,000 x 10.1 = 30.3k; 3,000 x 13.3 = 39.9k | + 2k = 32k; + 8k = 48k | 64% to 96% |
| Exam eve: 8,000 users, 4 opens, Reviews 20%, Representatives 20%, resource course 30%, Marks 20% x C | 6.4 + 3 + 3.2 + 0.4 + 0.3 + 0.6 = 13.9 | 8.4 + 3 + 4.8 + 0.4 + 0.3 + 1.0 = 17.9 | 8,000 x 13.9 = 111k; 8,000 x 17.9 = 143k | + 8k = 119k; + 8k = 151k | 238% to 302%: does not fit |

  - Normal day is 10-13 reads a user, 32k-48k a day. Exam eve is 14-18, 119k-151k.
  - Production likely drops the `resources.version` artifact: 1 less per open, so about 2 less on a normal day and 4 on exam eve (8-11 and 10-14; not measured).
  - Uncounted reads can break 50k on a normal day. The high end is 48k, so 2k more reads is enough: for example 300 contributors (10% of 3,000) at 2 visits x 6-10 reads is 3.6k-6k alone, and professor, activity and gate reads add more. The low end (32k) keeps 18k of room. Exam eve is over the limit either way. Writes are about 1 a day per user (one push per burst): 3,000 to 8,000 against 20k, fits; review and other user writes are not in the journeys.
  - Other floors: the emulator reads the head from Firestore (production does not), the live socket is not exercised, and a first open of the day on a returning device was built from the cold start minus the one-time items, not run (debt: QUOTA-12).

## Performance facts in the code

- Web startup: `web/index.html` starts the Firebase app and Auth during page load, by hostname.
- iOS: Firestore uses long polling (`configureEnv()`).
- App files are revalidated: `firebase.json` and `landing/_headers` set no-cache on `index.html`, `main.dart.js`, its deferred `main.dart.js_N.part.js` files, `flutter*.js`, `version.json` and the manifest.
- A repeat open shows saved data in the first frame because screens read the Hive-backed cache first.
