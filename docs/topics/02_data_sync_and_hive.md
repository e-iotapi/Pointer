---
covers: [lib/main.dart, lib/sync.dart, lib/course.dart, lib/course.g.dart, build.yaml, lib/core/storage/**, lib/core/sync/**, lib/core/timetable/calendar_box.dart, lib/core/roles/recent_open_as.dart, lib/core/cache/**, lib/core/heads/**, lib/core/live/**, lib/core/prefs/**, lib/core/settings/**, lib/core/grading/semester_figures.dart, lib/core/models/marks.dart, lib/core/prefetch/**, lib/features/settings/settings_page.dart, lib/core/usage/**]
---
# Data, sync and Hive

Personal data lives on the device in Hive (IndexedDB) and syncs as one doc per user. Shared data is cached on the device and re-read only when a version marker moves.

## Startup order (`lib/main.dart`)

1. `main()`: resampling off unless `?resample=1`; `beforeFirebase()` (emulator only: forget saved sign-in); `Firebase.initializeApp` with options for the env; `configureEnv()`.
2. `initHiveStorage()` (`lib/core/storage/startup.dart`: `Hive.initFlutter`, register `CourseAdapter` and `registerMarksAdapters()`); then `Sync.openBoxes`, so the adapters are in place before any box holding them opens.
3. Handle a sign-in redirect result. If `isTestEnv`, try `testSignIn`.
4. User = test user, or the first `authStateChanges()` value. `mayUseApp(user)`. No user, or not allowed: sign out and `runApp(SignInApp)`. Otherwise `startApp(user)`.
5. `startApp`: start `loadCatalog`, `openOfferings`, `openSharedCache` and `openDeviceBox` together. Await the catalogue and `deviceBox` (Sync.pull restores screen scores into it; sign-out clears it), then `Sync.init(uid)`. Await offerings and the shared cache. Refresh the catalogue in the background. `basicStartup`. `refreshCurrentOfferings`.
6. Only then open `resourcesBox` and `reviewsBox`, in parallel.
7. Build `PrefsStore`; its `pull()` runs after the first frame. `restoreMyRoles`. `startRoles`, `refreshMyRolesIfDue`, and `runLearnedPrefetch` after the first frame (Reviews and Representatives data is not prefetched: it loads when the screen opens) (2 s delay, `lib/core/prefetch/prefetch.dart`; its levels come from the modules' `dataJobs`, `lib/core/prefetch/tier_runner.dart`).
8. The live socket starts after the first frame. Owners may connect to any campus hub; the fallback campus is `goa`. Deep links to `/maintain`, `/admin`, `/roles` and `/campus` wait for roles unless the user is already privileged.
9. Lock orientation, `runApp(MyApp())`.

- `AppSettings.attach` reads each saved setting by type: a value of the wrong type reads as its default, and one of the right type this version does not know stays in the box (a newer version saved it). If the boxes do not open or `startApp` throws, `StartupRecoveryApp` (`lib/app/startup_recovery.dart`) shows instead. "Reset settings" deletes only `AppSettings.savedKeys` (never the rest of `settingsBox`: overrides, minors, stars) and pushes, so the account does not hand the bad value back; the student picks a degree again, and `DegreeSetupPage` seeds nothing over courses that are there. "Sign out & clear local cache" asks first when edits are unsaved (`mayLeave`).

## Hive adapters

- `Course`: typeId 0 (`lib/course.dart`, generated `lib/course.g.dart`: `dart run build_runner build`).
- `Evaluative` 1, `EvalPart` 2, `CourseConfig` 3: hand-written in `lib/core/models/marks.dart`, registered if absent.
- `build.yaml` turns off `hive_registrar`. You register adapters by hand in `main.dart`.

## Hive boxes

<!-- gen:hive_boxes -->
| Box | Kind | Synced | Cleared on sign-out |
|---|---|---|---|
| `settingsBox` | personal, also `starredCourses` (Course resources stars) | yes | yes |
| `coursesBox` (`Course`) | personal | yes | yes |
| `offshootBox` (`Course`) | personal | yes | yes |
| `marksBox` (typeIds 1-3) | personal | yes | yes |
| `syncMeta` | per-device sync state: `uid`, `rev`, `last`, `backup`, `pulledAt`, `fullAt`, `v1ok`, `liveMe` | no | yes |
| `catalogBox` | shared cache | no | no (kept on purpose) |
| `offeringsBox` | shared cache | no | yes |
| `sharedCache` | shared cache (`cacheFirst` entries, heads) | no | yes |
| `deviceBox` | per-device: roles cache, `pref.*` mirrors, `pref.bookmarks`, `pref.newSeen`, campus preview, recents | only two bool prefs | yes |
| `resourcesBox` | shared cache | no | yes |
| `reviewsBox` | shared cache | no | yes |
| `timetable` | shared cache, opened lazily | no | yes |
| `calendar` | per-device calendar overrides, opened lazily | no | yes |
<!-- /gen:hive_boxes -->

- `cacheBoxes` (`lib/core/storage/cache_boxes.dart`) lists the boxes that are not synced and are cleared on sign-out. `test/core/cache_boxes_test.dart` asserts none is synced and all but `catalogBox` clear.
- A new box must be opened at startup, added to sync if personal, and cleared on sign-out.
- `deviceBox` and `calendar` hold personal data that is neither synced nor refetchable: starred courses, resource bookmarks, calendar overrides. Another device does not get them (debt: SYNC-04).
- `lib/main.dart` calls `captureAnonymousErrors()` (`lib/core/telemetry/error_telemetry.dart`) right after `WidgetsFlutterBinding.ensureInitialized()`, before any startup step can throw.
- Screen-use scores (`lib/core/usage/screen_score.dart`) sit in `deviceBox` under `use.<module id>` as `{s, t}` (score, epoch day; half-life 7 days; at most one write a minute per screen). Cleared on sign-out with the other cache boxes; nothing is sent yet.
- Learning and UI habits (`lib/core/usage/user_habits.dart`, 7A–7D) reuse `deviceBox` (no new Hive box): `habit.calView` (preferred calendar view and filters), `habit.courses` (bounded 20-item LRU of opened courses), plus a debounced tag vote whenever `setCourseCategory` or the edit sheet sets a category by hand (`voteCourseTag` in `lib/core/storage/courses.dart`; no Hive write), `habit.defaults` and `habit.defaultsFetched` (one-time cold-start defaults from `GET /learn/defaults/<campus>`), and `habit.learnedTags.<campus>` (6 h cache of `GET /learn/tags/<campus>`; `habit.learnedTags.<campus>.<prog>` for one programme's `?prog=` read). The Calendar opens on the saved `habit.calView` view when there is one (Month otherwise). A tag vote carries `prog`: one per single-degree programme of `AppSettings.discipline`, and on a dual degree a `CORE`/`DEL` vote on a course of one half's department (`departments` in `lib/core/grading/requirements.dart`) goes to that half only (`tagVoteProgs`). All clear on sign-out with `deviceBox`.
- Sign-out (`runSignOut()` in `lib/features/settings/settings_actions.dart`; `signOut()` in `settings_page.dart` and the `/welcome` route in `router.dart` call it) = `Sync.flush()`, `Sync.stop()`, `telemetry.flush()` then `telemetry.clear()` (anonymous events go out while signed in, none carry over), Firebase `signOut()`, `Sync.clearLocal()`, `clearAccountCaches()`, `reloadPage()`. Refusal sign-outs and `?as=` account switches do not wipe. A different uid wipes in `Sync.init`.
- Sign-out first calls `Sync.flush()`, which cancels the 30 s debounce and awaits one push (5 s timeout, errors logged). `Sync.stop()` itself only cancels. With edits still unsent, as when offline, Settings asks before signing out deletes them (`mayLeave`, below); the `/welcome` route signs out without asking.

`settingsBox` is read through `AppSettings` (`lib/core/settings/app_settings.dart`): `basicStartup` (`lib/core/storage/startup.dart`) calls `AppSettings.attach(box)`, and screens read and write `AppSettings.instance` directly (the old `script.dart` shims are no longer imported). Setters change memory only; the matching `save*` method (`saveDiscipline`, `saveSort`, `saveTheme`, `saveSem`, `saveProfiles`) writes the same keys with the same value types as before. `core/settings/home_state.dart` holds the unsaved figures the screens show (`sgpa`, `cgpa`, `selectedprofile`, `scred*`, `ccred*`, `erase`). Course writes and seeding live in `core/storage/course_ops.dart`; the CSV export is `core/export/grades_csv.dart` and `sort` is `core/storage/course_sort.dart`.

## Local migrations
`runMigrations()` (`lib/core/storage/migrations.dart`) runs before `Sync.init` and after a pull applies a server copy. M1 deletes copies of a course (same id and semester) that are equal in every synced field, keeping the first key; differing copies are left and logged. A change marks sync dirty, so the normal debounced push syncs it (at most 1 write).
M2 resets a stored campus of `dubai` (`settingsBox` `campus`, `deviceBox` `previewCampus`) to the signed-in address's campus, or `goa` when the address names none; only the `settingsBox` change marks sync dirty.

## The `users/{uid}` sync doc

| Field | Meaning |
|---|---|
| `rev` | revision counter; rules accept only `rev + 1` |
| `uid` | owner; the pull query filters on it |
| `data` | string: JSON `{format: 2, <box>: [[key, value], ...]}` for the four synced boxes; rules cap it under 500000 chars |
| `updatedAt` | server timestamp |
| `v1` | one-time copy from before format 2; rules cap it under 500000 chars |
| `prefs` | map of three bool flags, `offshootHidden`, `tourSeen` and `betaOptIn` (the beta choice, QA-25); written by `PrefsStore` with merge. `betaOptIn` is mirrored in localStorage `pointer.betaOptIn` (the loader runs before Flutter); `pull()` makes the mirror match the account and reloads once if the build differs (not on a `?channel=` load) |

Timings are in `lib/core/timings.dart`: push debounce 30 s, pull at most every 24 h, a whole-doc read at least every 7 d. A page hide flushes a pending push. The rules want 2 s between two pushes (`docs/topics/03_roles_and_rules.md`); one refused for that stays dirty and goes with the next change or launch.

- **Startup pull** runs only if `pulledAt` is empty or older than 24 h.
- **Pull:** if not forced, local `rev` > 0 and the last full read is under 7 d old, it queries `users where uid == id and rev > local` (1 read, empty when unchanged). Otherwise it reads the doc and stamps `fullAt`.
- **Conflict:** if the server `rev` differs from the local one and the local copy has unpushed edits, the local snapshot goes to `syncMeta['backup']`, then the server copy is applied. Server wins, and `Sync.hasConflictBackup` turns true (also set from `syncMeta` on `Sync.init`, so a backup left from an earlier session still counts). `NoticeHost` (`lib/app/notice_host.dart`) listens and shows a snack bar, "Newer changes synced from another device. Your offline edits were backed up.", with **Restore mine**. It first lists what would change (`Sync.conflictPreview`, `diffSnapshots` in `lib/core/sync/sync_diff.dart`: courses, grades, marks, settings) in a dialog with Cancel and Restore. `Sync.restoreConflictBackup()` then applies the backup locally, stores the copy it replaced as the new backup (so a second restore undoes the first; dropped when the two are equal), and pushes it as `rev + 1`; a backup that fails to apply leaves data and backup unchanged. `NoticeHost` then shows a snack bar for the outcome: "Restored your backup. Previous synced copy was kept as backup." or "Could not restore your backup. Your current data is unchanged." `Sync.dismissConflictBackup()` deletes it and keeps the server copy. The backup stays until one of those two runs, or sign-out (`clearLocal`) wipes `syncMeta`.
- **New user** (doc absent): local data is pushed as the seed.
- **Push:** the first push from a device is a transaction (1 read, 1 write) that aborts if the server `rev` moved. After that it is a plain `update` with `rev: base + 1` (1 write, 0 reads). `not-found` (doc gone) resets the local rev to 0 and recreates it through the first-push transaction once. `permission-denied` reads the doc once: a different `rev` means a conflict and one `pull(full: true)`; the same `rev` is not a conflict, so nothing is pulled, the data stays dirty and the next local change retries.
- `apply()` decodes every box before clearing any, then replaces each present box.
- `Sync.pullLive()` (live socket "account moved") waits for a push in flight, then pushes first if there are unsynced edits, else pulls. It throws if it did not land. Concurrent `Sync.push()` calls join the one in flight. `test/sync/sync_race_test.dart` covers these overlaps and the wipe in `Sync.init` for a new uid.
- **Screen scores (`use`):** every push (update or first-push transaction) carries a top-level `use` map `{<module id>: int(score*100), at: epoch day}` for the ids in `tierOf`, read from `ScreenScore.export`; never a write of its own, so +0 writes and +0 reads. A pull that applies the server copy calls `ScreenScore.restore`, which fills a device with no scores. It is not inside `data`. The users rule (C5b, `16_user_data.rules` `useOk`) checks `use` when present: a map of at most 15 keys, only the `useKeys` ids plus `at`, values ints 1..100000, `at` an int >= 0; absent `use` stays valid (stable never sends it). The id list is fixed in the rules and `test/rules/parity.test.mjs` fails when it differs from `useKeys` (`screen_score.dart`; `export` and `restore` skip any other id). A new module's score is not synced until `useKeys` and the rules both list it; sync never fails because of it. No scores-only write branch exists.
- **Prefs:** write local, then `set(merge)`. `pull()` after the first frame reads the user doc at most once in 24 h per device and account (1 read; the time is `prefs_pulled_at` in `deviceBox`, cleared on sign-out; see `docs/topics/04_quota_and_perf.md`). `pref.starred` is device-only on purpose.

## Shared data and heads

`heads/{campus}` holds one version marker per kind of shared data:

| Field | Content |
|---|---|
| `catalog`, `catalogSchema` | catalogue version |
| `contact` | public contact copy and hash |
| `offerings` | `{courseId\|term: n}` |
| `v` | `{path: n}`; paths are in `lib/core/heads/paths.dart` (resources, reps, reviews, professors/<dept>, grants, owners, terms, timetable, roles, ...). `roles` is counted on the Goa head only |

- A writer bumps the marker in the same batch as its data: `bumpPath`, `bumpOfferings`, `bumpPathOnAllHeads`, `setOnAllHeads` (`lib/core/heads/heads.dart`). The rules force exactly +1 (`docs/topics/03_roles_and_rules.md`).
- A client treats any difference between its saved marker and the new one as "moved". Equality, not order.
- `headFor(campus)` is `cacheFirst` under key `head|<campus>`, max age 6 h, or 1 day while the live socket is on that campus (`LiveHeads.liveOn`; not for `awaitStale` callers, since frames carry no `catalog` or `calm`). It asks the Worker (`GET /heads/<campus>`, 3 s timeout, back-off via `skipWorkerUntil`), then Firestore. A writer that just changed a head skips the Worker for 3 minutes so its next read is fresh.
- `cacheFirst` (`lib/core/cache/cache_first.dart`) returns the cached value now and refreshes behind it. With a `version`: a copy saved under another version is awaited (blocking refetch). A copy under the same version is fresh while the live socket is up (`versionsLive`), otherwise while younger than its max age, and never past `fullReadEvery` (1 day). Concurrent calls for one key share one fetch. A copy from the Worker is saved under the marker it was served with (`servedVersion`, from `X-Pointer-Marker`), never the one the head announced: the Worker can be a minute or two behind the head, and an older or unnamed copy must be asked for again. Markers are compared for equality only (`schemes` uses a hash). `ResourceStore` (`hv`) and `NoticeStore.broadcast` (its 304 too) do the same with their own caches.
- `parseEach` (`lib/core/cache/parse_each.dart`) decodes a shared list entry by entry: one it cannot read is skipped, and the others still show (links, reviews, link reports).
- Max ages for each cache are in `lib/core/timings.dart`.
- Live socket (`POINTER_LIVE_URL`, `lib/core/live/live_heads.dart`): merges `head` frames into the saved head entry, bumps `liveMoved` (open screens listen), and calls `Sync.pullLive` on a `me` frame. It gives up after 3 connects with no hello, and after a drop reconnects only once the page is visible. Without the URL it never starts and heads come from the Worker or Firestore.

## Quota cooldown and sign-out warning

- A `resource-exhausted` from Firestore latches `quotaGuard` (`lib/core/load/quota_guard.dart`, 10 minutes). Meanwhile `Sync.push` returns early and the doc stays dirty; edits stay in Hive and push on the next change after the cooldown.
- Settings › Sign out flushes, then, if `Sync.hasUnsynced` is still true, asks through `confirmDialog` (`mayLeave`) before sign-out clears the boxes (SYNC-02).

## Exam dates in the course structure (A6)

- A course the student takes in the published timetable's term gets that timetable's midsem and compre dates into its own Midsem and Compre component (`lib/core/grading/exam_facts.dart`, written by `lib/core/storage/exam_facts.dart`). Run when `TimetableStore.current` returns (the app-tier prefetch) and after every `applyOfficial`, so a scheme refresh cannot wipe them.
- No such component: one is added with weight 0, one unnamed part carrying the date, and `sourceId == null` (never a `tt:` id: the stable app's `official_scheme` deletes a zero-marks component whose id left the scheme). An empty part is filled; a component with two or more parts is left alone.
- No sourceId to tell a student's edit from ours, so `settingsBox['examApplied']` = `{courseId: {mid|compre: date}}` holds the date last written (synced with settingsBox, additive). A part holding that date follows the timetable; any other date (the student's, or a CR's copied by `applyOffering`) is left; a cleared date or a deleted component with a marker stays that way. `applyOffering(applied:)` lets a CR scheme adopt an auto-dated part without detaching it. `applyOfficial` restores an untouched placeholder it removed.
- Precedence per fact, `lib/core/course/facts.dart`: the student's own, then the offering, then the timetable.
- 0 reads; local writes, and one `users/{uid}` push after the first applying open.
- `offeringsBox` entries (`courseId|campus-term`: `at`, `data`, `ver`) are written by `refreshOffering` (courses the student holds; applies the scheme to marks) and by `readCachedOffering` (the reviews pages, through `readOfferingFor` in `core/catalog/official.dart`; same freshness rule, a missing offering cached too, never applied). A copy `readCachedOffering` fetched carries `unapplied: true`; the next `refreshOffering` applies it with 0 reads and drops the flag, so a version a browse consumed still reaches the marks.
- `applyOffering` (`lib/core/grading/official_scheme.dart`) keeps a mark with its part by name (`_partsFrom`): a removed part takes its mark along, a new one starts blank, and a rename is followed by place when the count is the same or no name is left. An average the student set on a part moves with it (`SchemeUpdate.forget` and `detach`). A component that left the scheme goes with its marks unless the student made it theirs (owner, 2026-12-31); an offering with no scheme removes nothing that holds marks.

## Rules of thumb

- Hive writes started from widget tests stall under fake time. Unit-test storage; give widget tests in-memory data. `test/helpers/fake_seed.dart` is the fake data for widget tests and the `demo/` build.
- No file outside `lib/core` calls `Hive.` directly (`non_core_hive_files = 0` in `ratchet.toml`, counted by `tools/state/inventory.mjs`). `sync.dart` opens, looks up and replaces its boxes through `lib/core/sync/sync_storage.dart` (`syncBoxNames`, `openSyncBoxes`, `syncBox`, `replaceSyncBox`) and keeps the `syncMeta` `Box` that returns; `course.dart` carries the `@HiveType` adapter (debt: hive-in-ui). `main.dart` boots through `initHiveStorage()` and reads the stored campus with `readBootCampus()` (both `core/storage/startup.dart`); `home_page.dart` reads courses through `allCourses()` (`core/storage/courses.dart`). Features and admin go through core: the `calendar` box in `core/timetable/calendar_box.dart`, Open-as recents (`deviceBox` `openAsRecent`) in `core/roles/recent_open_as.dart`, the settings-box prefs the Calendar and Reviews read in `core/storage/settings_prefs.dart`, the ERP import and course delete in `core/storage/courses.dart`. Keys, box names and value types are unchanged. The preview-campus pick (`deviceBox` `previewCampus`) is read and written in `lib/core/storage/view_campus.dart`.
- Email-keyed maps: on web, `SetOptions(mergeFields:)` splits field paths at dots. Use `update` with a `FieldPath`. `fake_cloud_firestore` gets this wrong too, so test it on the emulator.
- On the Wasm build, `dartify()` returns `double`. Read JS numbers as `num`. A throw after the first frame blanks the app.
