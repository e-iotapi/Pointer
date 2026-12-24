---
covers: [lib/core/calendar/**, lib/app/**, lib/features/**, lib/admin/**, lib/shared/**, lib/home_page.dart, lib/core/grading/**, agent_toolchains/ui_check/**, test/ui/**]
---
# UI and routing

## Layers

```
main.dart -> app (router) -> features/* and admin -> shared (theme, widgets) -> core -> Hive + Firestore
```

That is the intended direction. The real import graph has exceptions:

| Edge | Count | Note |
|---|---|---|
| feature -> core | 271 | intended |
| feature -> shared | 350 | intended (the theme now lives here) |
| feature -> app | 18 | routes |
| feature -> admin | 0 | `test/shared/layers_test.dart` enforces it |
| feature -> feature | 0 | `test/app/modules_complete_test.dart` fails on a new one; features reach each other by route (`openRoute`) or through `lib/shared` |
| admin -> feature | 0 | holds; `test/shared/layers_test.dart` fails on a new one |
| core -> legacy | 16 | `cgpa.dart`, `forecast.dart`, `requirements.dart`, `minor_progress.dart`, `catalog.dart`, `publish.dart` import `course.dart` or `mastercourselist.dart` |
| legacy -> feature | 32 | |
| shared -> app | 2 | `layout/responsive.dart` and `sheets/campus_prompt.dart` read `app/routes.dart`; `test/shared/layers_test.dart` allows only that |
| core -> features, admin, app | 0 | holds |

- There are no import cycles (ratchet `cycles = 0`). Do not add one: move a shared type down a layer, pass a callback, or use a `part` file.
- The admin library (deferred) loads on first visit; a failed load is not cached, so the next visit retries. A failed load shows "Could not load this screen" with Retry (`lib/app/deferred.dart`, `DeferredLib` + `DeferredPage`).
- `test/app/route_contract.txt` lists every route path; `route_contract_test.dart` fails if a route is dropped or added (regenerate with `ROUTE_CONTRACT_WRITE=1`).
- Nine files outside `lib/core` use Hive directly (debt: hive-in-ui).
- W2e: `Stars` and `CategoryDropdown` (with `pickCategory`) moved into `lib/shared/widgets` with gallery entries; `LinkRow`/`BookmarkButton` stay in `lib/shared/sheets/` (no gallery entry).
- `lib/shared/sheets/` holds sheets and prompts that are not kit atoms and have no gallery entry (W2a: `campus_prompt.dart`; W4c: `contribute_prompt.dart` with `maybeShowContributePrompt`, and `more_card.dart`). `viewCampus` and `setViewCampus` are in `lib/core/storage/view_campus.dart`.
- The old globals file (`script.dart`) is gone: its code moved in W3e and the owner deleted it. `basicStartup` is `lib/core/storage/startup.dart`, `thm`, `themeVersion`, `switchTheme` and `setnavcolor` are `lib/shared/theme/theme_state.dart`, the grades CSV is `lib/core/export/grades_csv.dart`, the semester image `lib/shared/export/semester_image.dart`, `sort` `lib/core/storage/course_sort.dart`, `degreelist` `lib/core/models/degrees.dart`. Screens read `AppSettings.instance` directly.
- `onRolePath`, `leaveRoleOutside` and `anyOf` are in `lib/app/role_paths.dart`; the tour steers the router through `lib/app/router_ref.dart`, so only `main.dart`, `prefetch_levels.dart` and tests import `router.dart`.
- Six files exceed 900 lines; three are in `lib/admin`. `lib/core/roles/role_store.dart` is split into mixin parts (`role_store_audit`, `_defs`, `_succession`, `_owners`) over `RoleStoreBase`; `lib/admin/maintain.dart` into `part` files, one per screen or job (`maintain_dept_home`, `_courses`, `_upload`, `_cr_home`) and `lib/admin/config_pages.dart` into `config_owners`, `config_public_contact`, `config_audit_log`, each one library (debt: HEALTH-07).
- Six `*_web.dart` files look unimported. They are chosen by conditional imports (`if (dart.library.js_interop)`) and are not dead.

### Legacy files

Never run `dart format` on these. It rewrites them wholesale. Edit them by hand. Check any other file with `dart format --output=none` before formatting it.

<!-- gen:legacy -->
- `lib/main.dart`
- `lib/home_page.dart`
- `lib/course.dart`
- `lib/mastercourselist.dart`
- `lib/sync.dart`
- `lib/features/settings/settings_page.dart`
- `test/settings/settings_test.dart`
<!-- /gen:legacy -->

`tools/state/inventory.mjs` lists the first seven; `agent_toolchains/code/rules.py` and `pointer.toml` list all eight (debt: SETUP-14).

## Deferred admin code

- `lib/app/admin_module.dart` (the app layer: a deferred library cannot supply routes at startup) imports `admin/admin.dart deferred as admin` and is `adminModule` in `modules`; it holds the `/admin/**` and `/maintain/**` routes with their gates. Every admin route builds through `DeferredPage` (`lib/app/deferred.dart`), which calls `admin.loadLibrary()`.
- Of the 27 files in `lib/admin`, 26 (12,702 lines) are reachable only through `admin.dart`. `lib/admin/widgets.dart` holds four admin-only widgets (`ScopePills`, `CampusPills`, `NameEmail`, `ManagerHomeHeader`) and no feature imports it, so it is not in the main bundle through features.
- `/admin/terms` is a redirect to `/admin/roles`, not a deferred page.
- `prefetchPresidentPages()` (in `admin_module.dart`, re-exported by `router.dart`) loads the library and calls `admin.prefetchDeptScreens` for presidents; it is job `admin:president` of the admin module's `dataJobs`, which are all of level 4 (empty unless a grant gives reach).

## Admin lists and forms

- CR appointment (`lib/admin/grant_form.dart`) suggests catalogue courses by code or by name through `searchCourses`; a name match shows as `CODE · Title`.
- Maintainers (`lib/admin/people.dart`) and Roster (`lib/admin/roster.dart`) list admins, presidents, secretaries (a `SECRETARY` tag), CRs and custom roles. Contributors are not listed there: they crowd out the maintainers and have their own page. Roster's filters are All, Presidents, Secretaries, CRs, custom roles' names and Expiring.
- Contributors tools (`lib/admin/approvals.dart`; route `/admin/contributors`, row in Controls › Tools): `ContributorsPage` is a hub, one card with four rows in the order of `ContribPage` (Applications, Links, Contributors, Activity log), each its own page: `/admin/contributors/applications`, `/links`, `/list`, `/log`. The old `/admin/approvals` and `/maintain/:campus/:dept/approvals` open Applications (the second pre-filtered to that campus and department). Every page has Campus and Department dropdowns (`_ScopePage`): only what the viewer may approve, disabled when there is one choice, `All` departments when there are several. "Name (username)" is the name on the request and the username claimed when applying (one read of `contributors/{email}` per person, kept a day; a refused read gives no username and is not cached, as for pendingCourses). An application with no username cannot be approved (Approve is dimmed with a note; Approve all skips it and says how many it skipped); it can still be denied. Applications and Links have Approve all and Reject all after a confirm dialog that states the count; they act one item at a time on what the filters show (each item is one batch, so each carries its own heads-marker bump), carry on past a failure and end with "N of M done, K failed". Links adds Course and Link type filters (one read per pending link for its courses, kept an hour) and a search over usernames, titles and addresses (no names: it no longer reads the roster; not courses or types). Contributors: live grants with a name or username search and Revoke; it reads the roster, so a role without `readAuditAndRoster` sees a note instead (the rules refuse the read). Activity log: the contributor log (`contributorLog`, topic 03) of the chosen scope, newest `activityCap` (50), one list in the audit-log look, the contributor shown by username (`activityText` swaps the stored name for the username; with no username it says "a contributor", never a name or address; link cards do the same). With All departments it runs one query of up to 50 reads per department; while `POINTER_CONTRIB_LOG` is off it says `activityOffNote`. The row shows for anyone with `approveContributors` reach.
- Controls card (`lib/admin/admin_home.dart`): owner and admin keep their own tag and text. Anyone else (a president, a CR, a custom role) sees the tag of their own grant (`tierTagOfGrant`), `roleLabel` after the name ("CR · EEE F311") and "Controls shows only what your role may reach."; with several grants the president is named before the CR, then the custom role. Open as keeps its own text.
- Spec F's usernames, notices and Reject all join Requests later.
- Timetable (`lib/admin/timetable_admin.dart`, `/admin/timetable`): campus pills, the live semester, older semesters read-only; opens for `publishTimetable` holders. Semesters are listed with `where('campus','==',campus)` on the meta docs. Publishing core (no UI yet): `TimetableTool` (`lib/core/timetable/timetable_tool.dart`, the web/tt reader via `ttTool` in `core/platform/browser*.dart`) returns the parsed doc, chunks and check report; unreadable PDF rows come back as `fix` items (page, line, raw text) and never block `canPublish`. `TimetablePublisher` writes one batch: meta, changed chunks, `current` pointer, audit, head `v.timetable` +1 (1 read, about 5 to 8 writes). Nothing about unreadable rows is stored. Upload (`lib/admin/timetable_upload.dart`, `/admin/timetable/upload?campus=`, the home's "Upload a new semester" row): three steps, Upload (semester, choose the PDF; read in the browser), Check (summary, check rows, ERROR as a notice), Publish (confirm, then `TimetablePublisher`). Rows the reader could not parse (`TtFix`) are listed with page, line, raw text and why; the admin enters each by hand (`FixRowSheet`, `ManualRow` in `lib/core/timetable/manual_row.dart`) or skips it, and Publish stays off until all are done. Section warnings (clash, norooms, notimes, times, conflicts) carry `items` (`'CS F111|L1'`); tapping one lists its sections, and a section opens `FixRowSheet` on a `TimetableDraft` of the upload (memory only), after which the reader's `recheck` reruns the checks (catalogue and fewer stay info only; an exam-time conflict stays until the PDF changes). Entered rows are merged into the draft's courses and re-packed through the reader's `pack`, refused if a chunk is over 900 KB or more than 40 chunks. Reads per publish: 1 (live pointer) + 1 + chunks of the live semester (diff) + 1 (campus head); writes: meta + changed chunks + pointer + audit + head.
  Edit (`lib/admin/timetable_edit.dart`, `/admin/timetable/edit?campus=&sem=`, the `Edit` row under the LIVE row; only the live semester opens, an older one shows "Only the live semester can be edited."): the raw meta and chunks are read from Firestore (1 live pointer + 1 + chunks reads) into a `TimetableDraft` (`lib/core/timetable/timetable_draft.dart`, memory only, so unknown keys survive; changed `prof` drops that section's `profIds`). A course opens to its sections; a section opens `FixRowSheet` prefilled (Save to draft, Remove this section unless it is the course's last), `+ Add a section` adds one; the bar shows `N unpublished changes` and the counts (changed, added, removed). Leaving with edits asks first. Publish is `TimetablePublisher.publish(live:, editedSections:)`: one audited batch (`edit timetable`, sections and chunks written), only the changed chunks, head +1, so 1 head read and about 4 to 6 writes; a chunk over the limit re-packs all courses through `pack`. Whole courses are added or removed only by the owner script.
- Past semesters (students): no page. `/more/semesters*` redirects to `/calendar` (`movedPath`). When the Calendar's visible dates are before the live semester's first day, `CalendarPageController.loadPast` reads each earlier semester that overlaps them, once (any number back; through `TimetableAdminStore.pastSemesters`/`semester`; list cached 1 day, a semester 30 days), and Week and Day draw its classes for the student's courses of that term, read-only, nothing stored. Month shows none and no past exam dates. Reads per student per day: 0 unless they go back; then S (list) once a day and 1 + chunks once a month per semester reached. `TimetableView` stays for the admin Timetable page.

## Routes

`lib/app/router.dart`, `lib/app/routes.dart`. The global redirect first runs `leaveRoleOutside(location)`, then `profileGate(location) ?? movedPath(uri)`.

- `profileGate`: while `ownerSetupDue`, every location goes to `/setup/owner`. While `profileDue`, every location except `/welcome` goes to `/welcome`.
- `movedPath`: `/` goes to the selected tab (`/home`, `/expected`, `/compare` or `/offshoot`). Old paths `/resources`, `/leaderboard`, `/contribute`, `/representatives`, `/reviews` are rewritten under `/more`.
- `leaveRoleOutside`: outside `/admin`, `/maintain`, `/roles` and `/campus`, it clears `workingAs` and `viewAs`, so "Switch role" and "Open as" last only while role pages are open. Two stay on across every student page, because their home is Home: the Open as Student lens (`ViewAs.student`) and a working-as grant of role contributor or custom. They end with the `RoleStrip` button ("Back to Owner" or "Student", `role_switch_page.dart`).
- `openRoute(context, location, [page, extra])`: a feature opens another feature's page by route name and imports nothing of it. With a router it pushes `location`; bare (widget tests) it builds `page` if given, else the page `registerModules()` (`lib/app/features.dart`, called from `startApp` and `test/flutter_test_config.dart`) registered for that location. The registry is temporary until W4. Not yet by name: settings opens `ErpImportPage` and the pickers that return a value (`push<String>`) directly (W4d).
- Route guards are UI only. Firestore rules are the backend.

<!-- gen:routes -->
| Path | Page | Guard |
|---|---|---|
| `/`, `/home`, `/expected`, `/compare`, `/offshoot` | `MyHomePage` (the four tabs are profiles 1-4) | none |
| `/stats` | `StatsPage` | none |
| `/import` | `ErpImportPage` (web only) | Home outside the web build |
| `/calendar` | `CalendarPage` | none |
| `/settings` | `SettingsPage` | none |
| `/more` | `MorePage` | none |
| `/more/resources`, `/more/resources/courses`, `/more/resources/bookmarked`, `/more/resources/:id` | resources pages (`:id` is a degree or a course) | none |
| `/more/leaderboard` | `LeaderboardPage` | none |
| `/more/contribute`, `/more/contribute/apply`, `/more/contribute/add`, `/more/contribute/edit/:id` | contribute pages | none |
| `/more/representatives` | `RepresentativesPage` | none |
| `/more/semesters`, `/more/semesters/view` | `PastSemestersPage`, `TimetableView` | none |
| `/more/reviews`, `/more/reviews/compulsory`, `/more/reviews/professor/:id`, `/more/reviews/:courseId` | review pages | `compulsory` needs a campus |
| `/course/:id` | `MarksPage` | Home if the course id is unknown |
| `/setup/owner` | `OwnerSetupPage` | reached by `profileGate` |
| `/welcome` | `RepProfilePage` | Home unless privileged |
| `/campus` | `CampusPickPage` | owner only |
| `/roles` | `RoleSwitchPage` | privileged only |
| `/admin` and its children: `people`, `terms` (redirects to `roles`), `grant`, `owners`, `analytics`, `roles`, `roles/:id`, `contact`, `audit`, `roster`, `roster/volunteers`, `open-as`, `open-as/department`, `open-as/course`, `open-as/role`, `publish`, `approvals`, `contributors`, `contributors/applications`, `contributors/links`, `contributors/list`, `contributors/log`, `course-tools`, `course-tools/department`, `course-tools/course`, `course-tools/merge`, `course-tools/upload`, `reviews`, `reviews/department`, `reviews/gate`, `timetable`, `timetable/view`, `timetable/edit`, `professors/merge` | deferred admin pages | `_admin(path, page, caps, presidents:)`: staff, and some capability with reach |
| `/maintain/:campus/:dept` and children `approvals`, `professors`, `professors/add`, `professors/merge`, `succession`, `succession/confirm`, `reviews`, `resources`, `resources/bulk`, `courses` | `DeptHome` and pages | any of 6 capabilities on the parent; children have no redirect of their own (debt: UI-09) |
| `/maintain/:campus/course/:courseId` | `CrHome` | any of courseStructures, averages, courseResources |
<!-- /gen:routes -->

Screen use: `lib/app/screen_observer.dart` listens to the router and counts one visit per screen change in `ScreenScore` (device only). The screen id is the owning module's id (`m.routes` and `m.moreRoutes`, first module wins), or `home` for Home and its tabs; `welcome` is unscored.

## Tokens and skins

- Two independent layers in `lib/shared/theme/`. `scheme.dart`: `AppScheme` holds the accent family (`accent`, `hero`, `onHero`, `onHeroMuted`) per light and dark; `AppPalette.withScheme(s)` returns a palette with those four swapped (Mint returns the same instance). `style.dart`: `AppStyle` (a `ThemeExtension`, registered in `AppPalette`'s Material theme) holds corner radii (`shape`), text styles (`text`, not `type`, because `ThemeExtension.type` is the lookup key), and `density`.
- `lib/shared/theme/tokens.g.dart` is generated from `tools/figma/design/tokens.json` via `node tools/figma/codegen_tokens.mjs` (`--check` verifies it is current); `tokens.dart`, `palette.dart`, `scheme.dart` and `style.dart` read its `static const` values.
- Standard with Mint is the reference: its values are the `Radii` and `TypeScale` constants, and ui_check must show no change.
- Only `lib/shared/**` reads `AppStyle`; feature code asks the kit. Shared widgets read `AppStyle.of(context)`; the `Radii` and `TypeScale` statics are the Standard values and are read only by `shared/theme`, `AppStyle.standard`, `appFieldDecoration` and `appFieldStyle` (public, no `BuildContext`, used by legacy `settings_page`; marked `// skin: n/a`) and feature code not yet migrated (Waves 2-3, 6). `AppCard.radius` and `SliverRowGroup.radius` are nullable and default to the style's `row`. `test/shared/skin_test.dart` checks it, including that no kit file uses the statics unmarked. Nothing is persisted.

## Widget kit

- Tokens, palettes, colour schemes and styles (see Tokens and skins), the Material theme and the circle-reveal transition: `lib/shared/theme/`.
- Compose new screens from `lib/shared/widgets` (43 widget files, not counting `*.style.g.dart`; `timetable_view.dart` holds two data-loading screens, `PastSemestersPage` and `TimetableView`, so it has no gallery entry). Do not add styles.
- Kit files: app_card, app_nav, app_text_field, bottom_action, card_row, circle_icon_button, code_badge, confirm_dialog, count_badge, count_pill, dashed_outline, grade_chip, icon_dialog, no_connection, not_found_page, notice, offline_strip, outlined_pill, page_header, pill_button, pointer_mark, retired_tag, search_box, segmented, sliver_row_group, stat_card, tag_badge. Moved from `admin/widgets.dart` in W1b: amber_pill, choice_pills, icon_tile, ink_card, label_row, mini_chip, nav_row, note, row_group, scope_chip, section_label, select_row, text_link; from W1c: tier_tag. Pure helpers: `lib/shared/dates.dart` (`ago`, `shortDay`) and `lib/core/load/{loaded,problem}.dart` (`Loaded`, `prefetchLoaded`, `problem`); `tierTagOf` and `tierTagOfGrant` are in `lib/core/roles/tier_tags.dart`.
- Look specs: 13 kit widgets (amber_pill, app_card, card_row, circle_icon_button, code_badge, count_badge, count_pill, grade_chip, mini_chip, outlined_pill, pill_button, stat_card, tag_badge) keep their sizes, padding, radii, colour roles and text styles, per variant, in `tools/figma/design/kit_styles.json`. `node tools/figma/codegen_kit_styles.mjs` writes `<widget>.style.g.dart`, a `part` of the widget holding `<Widget>Style`. To change a look, edit the JSON and run it; never edit the generated file. Behaviour and structure stay in the widget. Colours come from `AppPalette`, radii and text from `AppStyle`, so styles and schemes still apply. `test/shared/kit_styles_codegen_test.dart` compares the JSON with the compiled values and runs `--check`.
- Enforced by `test/shared/kit_ratchet_test.dart`: lines in `lib/features`, `lib/admin` and `lib/shared/calendar` with a hard-coded colour, font or shape, and class names declared in more than one file, must equal the `kit_*` baselines in `ratchet.toml` (colours 24, fonts 720, shapes 217, duplicate names 0), not just stay below them. No ignore comment: add the widget or token to `lib/shared/`. Duplicate names are gone (the calendar button is `CalSheetButton`, the programme badge is private, the admin editor is `AdminSchemeEditorPage`); the `kit_hard_*` counts stay open (debt: UI-07). `CourseEdit` (`core/catalog/publish.dart` class, `semester/edit_course_sheet.dart` typedef) is not seen by the class scan.
- Screen logic lives in a `<screen>_controller.dart` beside the page (no `BuildContext`); the page lays out, shows dialogs and navigates. Reviews: `reviews_home_controller.dart` (tabs, your-reviews filter and order, searches) and `course_reviews_controller.dart` (professor, semester and order filters, the loads from the server or saved copies).
- NEW tags: `CountBadge.newUntil(until, seen:)` gives a small "NEW" until a date or until the person opens the feature, whichever comes first, then null. Opened features are kept per device in `deviceBox` `pref.newSeen` (`newSeen`, `markNewSeen` in `lib/core/prefs/prefs_store.dart`). The five Controls tools use `controlsNewUntil` (20 Jan 2027, 30 days after they reached stable).
- Staging is the UI spec. Screens or parts that your task does not name must not change.
- Controllers (W3g, W3i): the state and decisions of the resources and contribute screens sit in `resources_controller.dart`, `resource_course_controller.dart`, `add_controller.dart`, `edit_controller.dart`, `contribute_controller.dart` and `leaderboard_controller.dart` (plain `ChangeNotifier`s, no `BuildContext`); the pages draw them. `bookmarks_page.dart` has no logic and has none.
- New or changed screens for backend work are drawn first. The plan lists every screen it changes, including screens that only change who can open them.
- Screen logic lives in a `<screen>_controller.dart` beside the page (a `ChangeNotifier`, no `BuildContext`); the page lays out, shows dialogs and navigates. Done: `features/marks/marks_controller.dart` (what diverged from the official scheme, tags, course-average rule, versus-bar shares); also `semester_controller`, `stats_controller`, `calendar_controller`.
- Also: `import/erp_import_controller.dart` (the read, parse, plan, preview and apply steps; the page supplies the dialogs and the degree write) and `calendar/calendar_page_controller.dart` (month, day and week position, the timetable and overrides loads and writes).

## One GPA function

- `tally` in `lib/core/grading/cgpa.dart` turns grades into points and credits. `semesterTally` and `cumulativeTally` wrap it; `progression` uses `semesterTally` for each SGPA.
- Repeats: the same course id in two semesters is a repeat, and its credits count once. `latestAttempts` keeps the attempt in the latest semester with a letter grade (a later NC, W, RC or Ongoing leaves the old letter counting, even when the new letter is lower), or with no letter the latest whose grade earns credits without points; empty ids are never grouped. `semesterTally`, `cumulativeTally` and `progression` all tally through it, so an older semester's SGPA and every CGPA-history point leave out an attempt a later repeat replaced (pass them every course). The replaced attempt still shows in its old semester with no mark (debt: UI-11).
- Descriptive grades and symbols (Excellent, S, U, GA...) have codes -9 and down in `grade_scale.dart` and carry no points. Which of them count is set in `config/grades.toml` (run `python3 tools/gen_grades.py` after an edit). "Counts" means `creditsWithoutPoints`: the credits count toward the degree everywhere GD counts (`tally` credits shown, degree audit, minor progress, forecast), never in the CGPA. All the descriptive grades, GA, TGA and I count; AU and RRA count nowhere. Letters, NC, CLR, GD, RC, W and Ongoing keep their rules in code. RC is Registration cancelled.
- Callers: `core/grading/semester_figures.dart` (`sgcalc`, `cgcalc`, `creditTotals`), `requirements.dart`, `stats_controller.dart`, `semester_controller.dart`, `add_course_controller.dart`, `import_plan.dart`. `home_page.dart` calls `sgcalc` and `cgcalc`.
- `minor_progress.dart` and `forecast.dart` count through `tally` too, on the Actual profile whatever profile is selected. A repeated course fills a minor slot with its deciding attempt (`latestAttempts`). `withPlanned` adds a planned SGPA to a tally; it does not drop the old attempt of a planned retake (debt: UI-13). Nothing checks that new code uses `tally` (debt: UI-03).
- Lists and GPA share one `inDiscipline` filter.

## Progress tab

On the Progress tab the CGPA chart is pinned above the scrolling plan (`StatsBody.pinned`) when the body is at least 648 px high and text is at most 130 percent; otherwise it scrolls. The To reach card scrolls with the plan.

## Settings: early access

Settings has an EARLY ACCESS section (`SettingsView.onBeta`, `askAndSwitch` in `features/settings/channel_switch.dart`) wherever the loader set a channel: `/calculator/`, also in the installed app; hidden on staging and localhost. Going to the beta warns once; going back asks nothing. It saves `prefs.betaOptIn` and reloads. There is no strip or banner anywhere.

## Install reminder

`shared/sheets/install_reminder.dart` is a modal popup (`AppDialog`, centred on every width) that `SemesterView` opens 600 ms after Home first appears, on every open from a phone browser until Pointer is on the Home Screen. `installHintFor` (`core/platform/install_hint.dart`) decides: installed (`isStandalone`: `display-mode: standalone` or iOS `navigator.standalone`) or a laptop/desktop (`parseInstallTarget`: mobile UA, or an iPad reporting a Mac with touch) shows nothing; iPhone/iPad shows three steps (Share, Add to Home Screen, Add); Android shows a one-tap Install button while `canPromptInstall()` is true, else Menu then Install app steps (the tap consumes the prompt at once in `web/index.html`, so the popup switches to the steps). Inside an in-app browser (Instagram, WhatsApp, Facebook, Snapchat, LinkedIn, Android WebView; `InstallHint.inApp`) it shows one line, open Pointer in Safari or Chrome, with no steps. The popup removes its window listeners in `dispose`. Once per visit: `InstallReminder.shown` (memory, no storage) is set when it opens, so "Not now", a tap outside and Back all close it until the next open, and Home appearing again does not reopen it. It opens only when Home is the current route (`ModalRoute.isCurrent`), never over another dialog or the sign-in flow, and not while the guided tour runs (`tourActive` in `shared/tour_key.dart`; `shown` stays false, so the next open shows it). Kit widgets only, 0 Firestore reads and writes, not behind a flag. Tests: `test/install/`, cards (the popup, `install_ipad` at 820) `install_ios`, `install_android`, `install_android_fallback`, `install_inapp` in `test/ui/install_screens_test.dart`.

## Programmes in the UI

- `programmes` (`lib/core/models/programmes.dart`) drives which discipline codes a campus offers (see `docs/topics/01_topology_and_env.md`).
- AJ shows only the common-core courses (no branch courses entered yet).
- `Programme.gap` carries the reason a course list is incomplete.
- The 'Counts as' menu (`categoryOptions`) offers DEL1 whenever the first half of the discipline code is a programme (a single M.Sc. or a dual) and DEL2 whenever the second is. It is one sheet (`pickCategory`), shared by the add sheet, the edit sheet and the Degree page. A choice is pinned (`setCourseCategory`) and never moved by the department rules.
- The add sheet lets you add a course that is already in another semester (a repeat). It warns first, naming the other semester and grade; on confirm `addCourseReplacingRepeats` saves the new entry, then deletes the old one, then clears the course's marks (`clearMarks`; they are keyed by course id and must not carry over). A course already in this semester is still refused.

## Feature modules

- `Loaded` (`lib/core/load/loaded.dart`) takes `liveReload` (false: ignore live marker moves, for load-on-open screens) and `frame` (wraps the spinner, error and No connection so the header and tabs stay). `GateReady` (`features/reviews/gate_ready.dart`) loads the review gate on open and shows header plus spinner until a first copy exists. Cards for the loading and offline states: `test/ui/load_on_open_*_test.dart`.
- `lib/app/module.dart` defines `FeatureModule` (`id`, `routes`, `moreRoutes`, `moreEntries`, `homeEntries`, `settingsEntries`, `bare`, `dataJobs`, `calendarSources`, `lib`) and the three entry kinds: `MoreEntry` (a More card; `order`, `tourId`, `visible`, `rebuildOn`), `HomeEntry` (a header button: `order`, `tourId`, a builder given the button size) and `SettingsEntry` (with a `SettingsSection`).
- `lib/app/features.dart` holds `modules`. W4b: `statsModule` (route `stats`, the Stats button in the Home header, drawn by `semester_page.dart` from `homeEntries()` at `order` 20). W4c: `marksModule` (`course/:id`), `reviewsModule`, `resourcesModule` and `contributeModule`. The first three put their pages under the More route through `moreRoutes`, which `router.dart` mounts inside `more` with `modules.expand((m) => m.moreRoutes)`; their cards come from `moreEntries()` (orders 10 reviews, 20 resources, 30 contribute, 40 leaderboard), drawn by `more_page.dart` with `MoreCard` (`lib/shared/sheets/more_card.dart`). The Contribute card shows only while `contribState` is applied or approved. 
- W4e: `adminModule` (`lib/app/admin_module.dart`; bare `openAs` is the admin Open as page, not Working as). `calendarModule` (route `calendar`; the header button, `order` 10, bumps `homeStale` on return so Home redraws). `moreModule(children)` in `lib/features/more/more_module.dart` owns `more` and `representatives`; `features.dart` passes it the other modules' `moreRoutes`, so it does not import `features.dart`. `MorePage` reads its cards through `moreEntriesOf`, set by `registerModules`, like `settingsEntriesOf`. `bare_pages.dart` is gone: `registerModules()` (`module_registry.dart`, called from `startApp` and `test/flutter_test_config.dart`) registers each module's `bare` map; `modules_test.dart` checks every bare pattern is a real route. `router.dart` now holds `appRouter`, the Home route, `welcome`, `movedPath`, `profileGate` and the tab routes.
- W4f: pages a hub opens that take only strings are routes (the `routes_test` contract lists them): under `/admin/course-tools/` `department`, `course`, `merge`, `upload` and under `/admin/reviews/` `department`, `gate` (each takes `?campus=`; an unknown campus goes Home, none means the viewed campus), `/maintain/:campus/:dept/professors/merge`, `/maintain/:campus/:dept/resources/bulk`, and `/import` (web only; elsewhere Home). The parent route's gate guards each child. Not routed, by design: pickers and forms that return a value (`ProgrammePickPage`, `ReviewFormPage`, `SchemeEditorPage`), pages that need an object (`PersonPage`, `AdminGrant` prefill) or pasted file text (`BulkUploadPage`), and the two `RepProfilePage()` pushes (the `/welcome` route adds a Sign out button).
- W4d: `rolesModule` (`roles`; bare `welcome`, `roles`, `openAs`), `setupModule` (`setup/owner`, `campus`), `settingsModule` (`settings`). `/welcome` stays in `router.dart` because its Sign out button is Settings'. Settings rows owned by features are `SettingsEntry`s (`SettingsEntry.visible` hides one): `importModule` the ERP import row (Your data, web only), `offshootModule` the Show Offshoot switch and `tourModule` Replay the tour (App; students only). `SettingsView` draws `entries`; the row widgets are `lib/shared/settings_item.dart`. `SettingsPage` reads the rows through `settingsEntriesOf`, which `registerModules` sets to `settingsEntries` (importing the registry would make registry -> features -> settings_module -> settings_page a cycle). Still callbacks: Working as, Contact, Controls, Campus, Become a contributor, Install.
- `lib/app/module_registry.dart` returns the sorted entry lists (`moreEntries()`, `homeEntries()`, `settingsEntries()`); ties keep the module order.
- `router.dart` mounts `modules.expand((m) => m.routes)` under Home; `registerModules` registers each module's `bare` map.
- Add a feature: a folder, its `<feature>_module.dart`, one line in `features.dart`. Features may import `app/routes.dart`, `app/module.dart` and `app/module_registry.dart` only. A folder with no module is named, with a reason, in `moduleless` in `test/app/modules_complete_test.dart` (`auth`, `semester`); that test also checks `features.dart`, that route paths are unique, and that no feature or admin file imports a feature.

- W4g: pages that more than one feature opened moved to `lib/shared/sheets/` (`programme_pick_page.dart`, `rep_profile.dart`, `public_contact.dart`); `roleLabel` to `lib/core/roles/role_label.dart`; setup opens the ERP import by `Routes.erpImport` with its `onDone` as `extra`; the tour reads the first course row by shape. They left the scanned folders, so `kit_hard_fonts` and `kit_hard_shapes` fell.

## Calendar core

- `lib/core/calendar/` is pure Dart (no `package:flutter` import, no `DateTime.now()`; `today` is passed in). Dates are local `YYYY-MM-DD`, times minutes since midnight; no zone in the core (an external-sync adapter converts with `Asia/Kolkata`).
- `item.dart`: `CalItem` (stable namespaced `id`, `kind` cls/eval/event, `courseId`, `date`, `start`/`end`, `endDate`, `repeat`, `payload`), `CalRepeat` (weekly: `isoWeekday`, `until`, `exceptions`), `CalMark`, `CalRowData` (label, sort, action id: data, drawn by the shared layer), `CalAction`, `CalTab`. `source.dart`: `CalendarSource` (`id`, `changes` (a `Stream<void>`), `load`, `items`, `mark`, `rows`, `actions`, `tab`) and `CalendarRegistry`. `days.dart` is the old `calendar_time.dart`, moved.
- `source.dart` also holds `CalQuery` (from, to, today, filter). `query.dart`: `expand` (merge, filter, clamp, sort: date, all-day first, start, id), `onDay` (a multi-day item is on each day of its range), `layoutColumns` (overlap lanes, same as Week's `layoutLanes`), `freeSlots` and `clashes` (timed class/eval items only; touching ends do not clash). `filter.dart`: `applyFilter`, `monthRows` (Month never lists classes), `showClassesFilter = false` (the Classes chip stays hidden). Nothing calls them yet (A2).
- A module adds a source with `FeatureModule.calendarSources`; `calendarSourcesOf(mods)` (`module_registry.dart`) builds the registry. Nothing reads it yet (A1 of `spec_calendar_and_tiers`).
- `lib/features/calendar/sources/` wraps today's calendar functions as sources; the page reads them (A5b: `calendar_views.dart` builds Month's Next up and Week/Day data from `expand`, `onDay` and the sources; registration through `FeatureModule.calendarSources` is not done yet): `TimetableSource` (`expandOccurrences`, `cls` items `tt:<occurrence id>`), `ExamsSource` (published midsem/compre and `marksInSpan`; ids `ev:<course>|mid`, `ev:<course>|compre`, `ev:<course>|<label>|<date>`; `entries()` is the Month's `evalEntries`). They read the page controller's `tt` and `state` through closures. Exam components added from the timetable keep `sourceId == null`.
- `lib/shared/calendar/` holds the calendar's drawing widgets, moved verbatim out of `calendar_page.dart` (A5a, no pixel change): `MonthGrid`, `WeekView` (+ `AllDayItem`), `showDaySheet`, `CampusRow`, `EntryRow`, `CalendarTabs` (not `SegmentedTrack`: different height, fill and weights). They take data and callbacks; `_CalendarPageState` keeps the one `setState` and reads the sources (A5b). Month uses `ExamsSource.entries()`, Week `items()`.
- A4 adds `CampusSource` (`AcademicEvent` to all-day `event` items, multi-day via `endDate`, `mark` = the page's dotted days, ids `camp:<from>|<title>`), `MineSource` (`CalendarCustom`; ids `my:<custom.id>|<date>`, a custom course's times are `cls`) and `NoticeSource` (the page banners as `CalRowData` with ids `notice:added|error|unpublished`; broadcast notices not read yet). Marks parts the student timed stay in `ExamsSource`.

## Code tiers

- `node tools/tiers/gen.mjs` scans the modules and writes `lib/app/tier_map.g.dart` (`tierOf`: module id to taps from Home; `grantGated`: modules only grant holders load, now `admin`). A module is placed at the shortest path: a Home entry or a `Routes.x` in `home_page.dart` is 1; a More entry or `moreRoutes` is More plus 1; a Settings entry is Settings plus 1; a `Routes.x` in another module's files is that module plus 1.
- `--check` fails when the file is stale or a module is unreached. `test/app/tier_map_test.dart` runs it, and `check.yml` runs it as its own step.
- `lib/app/tier_loader.dart` (`loadTiers`, started from `main.dart` after the first frame) reads the map: after about 2 s idle it loads each module's deferred library (`FeatureModule.lib`, a `DeferredLib`) a tier at a time, the libraries of a tier together; a failed load is dropped and the tap that needs the screen loads it again (Retry); offline it does nothing. After the last tier it calls `window.__pointerTiersDone()` if the page defines it (`lib/core/platform/tiers_done.dart`; the perf script defines it; no-op off web and in a page without it). `grantGated` modules (admin) wait for `myRoles` and load only when the person `privileged` (a grant or owner); everyone else never downloads them. A screen tapped before its tier arrived joins the load in flight and shows the spinner until it lands.
- Deferred libraries now: stats, calendar, contribute (not the leaderboard), resources, reviews, import and admin; each module file holds `final _lib = DeferredLib(...)` over one `<feature>_pages.dart` (or the page) imported `deferred as pages`. A page file imported by non-deferred code would pull its library back into `main.dart.js`, so keep such imports out.

## ui_check

- `python3 agent_toolchains/ui_check/ui_check.py run --card <screen>` renders screens in light and dark and reports UI problems against a baseline (`agent_toolchains/ui_check/baseline/`, 1510 files).
- Gallery: `test/ui/gallery_test.dart` renders every `lib/shared/widgets` widget, in every `AppStyle` x `AppScheme`, light and dark, as `gallery_<widget>_<style>_<scheme>_<mode>_<frame>`. A new shared widget needs an entry in `test/ui/gallery_entries.dart` (`gallery_complete_test.dart` fails without it). A new style or scheme added to `AppStyle.all` / `AppScheme.all` renders its own cards on the next run; accept only those. Findings recorded as they are: the `official` `CompactField` overflows by 2 px at 150% text (dropped from the entry; debt not yet filed).
- Subcommands: `run`, `compare`, `accept`, `sheet`, `show`, `audit`, `atlas`. Exit 0 clean, 1 look at it, 2 tooling broken.
- Needs Flutter, `pillow` and `numpy`. Tier T0 runs it locally and skips it when `$CI` is set.
- Widget tests: give them in-memory data (`test/helpers/fake_seed.dart`). See `docs/topics/02_data_sync_and_hive.md` for the Hive limit.
- Files no test imports directly: 42 of 257, including `progression_view.dart`, `evaluative_card.dart`, `timings_sheet.dart`, `cal_sheet.dart`, `class_sheet.dart` (debt: HEALTH-02). Most are reached through their parent screen's test.
- A6: Marks and the course page show a dated Midsem and Compre part for a course the timetable lists (see topic 02, "Exam dates in the course structure"). The Month list builds `ExamsSource.entries()` once per build and passes it to `nextUp(entries:)`. `examOff` (`calendar_controller.dart`) hides a published exam part of an `examsOff` course in both `evalEntries` and `marksInSpan`.
