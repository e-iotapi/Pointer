---
covers: [firestore.rules, firestore.indexes.json, lib/core/roles/**, lib/auth_util.dart, server/src/**, contracts/capabilities.json, test/rules/**, test/core/capabilities_test.dart, firestore/rules/**, tools/rules/**]
---
# Roles and rules

`firestore.rules` is the backend. There are no Cloud Functions. Roles are Firestore documents that the rules look up on every request. The UI mirrors the rules but never replaces them.

## Source layout

`firestore.rules` is built from `firestore/rules/NN_<domain>.rules` by `node tools/rules/build.mjs`; the deploy still reads the built file. Edit a part, run the build, commit both. Never edit `firestore.rules` by hand. `node tools/rules/build.mjs --check` runs in `check.yml` and `verify.py`. A part holds whole top-level items; splitting one further renumbers all parts in the same change.

| Part | Domain |
|---|---|
| `01_identity.rules` | identity: `signedIn`, `isBits`, `isStudent`, `isOwner`, `mayUse`, `isAdmin`, `isCr` |
| `02_capabilities.rules` | roles as data: `builtin`, `capIn`, `may` |
| `03_audit_signin_people.rules` | audit log, sign-in log, `people` |
| `04_analytics.rules` | site analytics |
| `05_owners.rules` | `owners` |
| `06_grants_and_staff.rules` | terms, appointments, grants, `staff` |
| `07_contacts_reps_directory.rules` | contacts, `repIndex`, `directory` |
| `08_volunteers.rules` | `volunteers` |
| `09_contributors.rules` | contributor requests, claims, activity, `contributors`, `usernames`, `leaderboard` |
| `10_roles_config.rules` | `roles`, `config/grantTerms` |
| `11_heads_markers.rules` | `heads`, `reviewIndex`, `reviewGate`, `config/public`, `timetable` |
| `12_courses_catalog.rules` | catalog, `courses`, `offerings` |
| `13_professors.rules` | `professors` |
| `14_reviews.rules` | reviews, `stats` |
| `15_resources.rules` | resources, versions, reports, flags |
| `16_user_data.rules` | `users`, `reports`, `categoryCounts` |
| `17_notices.rules` | `notices`, `inbox`, and the closing braces |

## Who gets in

- `signedIn()`: auth present, `email_verified == true`, email is a string.
- `isBits()`: signed in and the email matches `(?i)^[fhp][0-9]{4}[0-9]+@(goa|hyderabad|pilani).bits-pilani.ac.in$`. Student addresses only. Faculty and alumni fail. Dubai is out of the rules and the Worker (8b-3; its documents stay, unreachable, `test/rules/dubai_removed.test.mjs`); the app also refuses a Dubai student (`removedCampusRefusal` in `lib/auth_util.dart`, shown by `refusal` in `lib/main.dart`) and `isStudentAddress` in `lib/core/roles/roles.dart` has no Dubai.
- `isOwner()`: signed in, `owners/{email}` exists, `active == true`.
- `mayUse() = isBits() || isOwner()`. This is the gate on almost every collection. A non-BITS Google account gets in only through `owners/{email}`.
- The client mirrors it: `mayUseApp` in `lib/auth_util.dart` (student regex, else read `owners/{email}`). Anyone else is signed out. The Dart regex equals the rules regex (`lib/core/roles/roles.dart`).
- `campusOf(email)` is the text between `@` and the first `.`. Campus always comes from the token address.
- `users/{uid}` `use` (screen-use scores, C5b): `useOk` in `16_user_data.rules` accepts only the fixed `useKeys` ids plus `at`, int values, at most 15 keys (rules cannot loop over keys, so the list is fixed; the parity test guards it). Absent `use` is valid, and a stored `use` that an update does not touch is not re-checked (a stable client cannot be locked out by an old value).
- `users/{uid}` pushes carry `updatedAt == request.time` and come at least 2 s after the stored one (`pushSpaced()`). The app waits 30 s after an edit (`syncPushDebounce`); a refused push stays on the device and goes with the next change or launch. A `prefs`-only update does not wait, and a document with no timestamp there takes its first push at once.
- Directory, volunteers, contributorRequests and review create and update use `isBits()`, so an unverified token is refused. `isPresident`, `isCr` and the roster readers still use `isStudent(me())` beside a live grant.
- Some rules use `isBits()` on purpose, not `mayUse()`: review votes and reports, resourceReports, resourceFlags create, usernames and contributors create, searchHints. They are things students do, and `mayUse()` would only add owners without a BITS address (least privilege; owner, 2026-12-31).

## Roles

Owner, then admin, then department president (+ secretary flag), then CR (course rep), then student.

- A **grant** is one doc `grants/{role}|{campus}|{scope}|{email}`. `holds()` needs: the doc exists, `active == true`, `request.time < expiresAt`, and for a non-`all` campus the holder's address campus equals the grant campus. A lapsed grant stops working with no cleanup. Grants are never deleted. Revoke sets `active: false`.
- Admin grants: campus `all`, scope `all`, target a BITS address. Dept and course grants need a student target on the grant's campus. A new built-in grant's target must already exist in `people/{email}` with the same `name`.
- Admin appointment is not limited to the admin's campus. `mayAppoint` and `mayGrant` never compare campuses.
- **Term lengths:** `config/grantTerms` if present, else `roles/builtin` `termDays`, else 730 (admin), 365 (president), 183 (CR) days. A new or renewed `expiresAt` must be in the future and at most one term away. A contributor grant expires 2100-01-01.
- **Notices** are posted with the `postNotices` row: owner, admin (any campus), a president or secretary for their own department, and a custom role on its holder's own campus within the role's `noticeDepts` (`all` or a list of departments; set by the owner on the role doc, absent means none; only the owner may add, change or remove it, an admin or a role manager must leave it as it was). `MyRoles.may` and `reach` answer `postNotices` as `mayNotify` does (`_mayNotify` in `lib/core/roles/roles.dart`): a president never reaches `all`, a CR never posts, and a custom role with an empty `noticeDepts` reaches nothing. `RoleDef.noticeDepts` (`lib/core/roles/role_defs.dart`) is read, cached and passed through Open as; `RoleStore.saveCustomRole(noticeDepts:, isOwner:)` sends it only for an owner (an empty list clears it) and otherwise writes back the stored list unchanged, so the rules' equality check holds. A notice carries one department or `all`, which is targeting, not confidentiality (debt: NOTIF-01). The per-person inbox has no sender path of its own: an item is accepted only beside an approve, decline or revoke of that person's contributor request, and its id (8 to 36 letters, digits, `_` or `-`) is the `auditId` of that decision: the request's for approve and decline, the grant's for a revoke (whose audit entry must be the caller's, in the same batch), so one decision yields one item (N2 writes the item under that id) (a revoke may carry a `reason`, up to 200 characters).
- **Secretary:** a dept grant with `secretary: true`. A president appoints one for their own dept and programme. A secretary cannot appoint secretaries or hand over.
- **Handover:** the outgoing president shortens their own grant to 20 days or less and records `handedTo`, next to the successor's new grant.
- **Custom role:** a role doc `roles/{id}` (name, up to 60 caps, `termDays` 1-1095, campus, dept) plus one grant `grants/custom|{email}` (scope `role`) per person. The target must be a student on their own campus, never the appointer. Its term is the role's `termDays`. **Create no custom roles in production.** The stable app crashes on a `custom|{email}` grant.
- **Appointing:** the appointer needs the row (`appointAdmins`, `appointPresidents`, `appointCrs`, or `manageRoles` for custom), and the target role's rows must be a subset of the appointer's. Owners skip it. Presidents appoint CRs only inside their dept.
- **Staff index** `staff/{email}`: written in the same batch as a grant, forced to match the grant named by `lastGrant`. Trusted for reads only; writes check the grant. A new entry takes the grant's campus and the campus never moves. The expiry stays as it was or becomes the grant's. Only a signed-in student counts as a president for `isPresidentOn`, and a president reads `people/{email}` of their own campus only.
- Departments: `deptOf(course)` returns `GEN` if the prefix is not 2-5 letters; `ELEC` for EEE, ECE, INSTR, ECOM; `ECON` for FIN; otherwise the prefix if it is one of 16 known keys (BIO BIOT CE CHE CHEM CS ECON ELEC ENVS MAC MATH ME MF PHA PHY SNS), else `GEN`. A GEN course that a department claimed (`courseClaims/{campus|course}`) is managed by the claimant. The Dart copy is in `lib/core/roles/roles.dart`. The key list and the aliases equal Dart's `departments` and `deptOf` (`test/rules/parity.test.mjs`).
- **Role tags:** `lib/core/roles/tier_tags.dart` turns a role def or a grant into the `TierTag` widget (`tierTagOf`, `tierTagOfGrant`); the widget itself is `lib/shared/widgets/tier_tag.dart`.
- **Audit:** shared writes carry `auditId`; `audited(path)` checks the batch's audit entry names the same path and actor and `at == request.time`. Audit entries are create-only. Approving a contributor writes two entries (the request and the grant each need their own); `RoleStore.audit` shows them as one, the 'Approved' row (`oneRowPerApproval`).
- **Contributor log:** `contributorLog/{id}` (`09_contributors.rules`) holds a contributor's link submission or edit and an approver's decision about a request, a contributor grant or a queued link, so these stay out of `audit`. A document names the entry in the same `auditId` field and `audited(path)` accepts either collection (`contribLogged`), so stable apps that still write `audit` keep working: the change is additive. An entry is create-only, in the batch of the write it describes (`at == request.time`, `auditId` points back), with `actor` = the writer, `campus` and `dept` equal to the document's, `subject` the contributor's address. Only requests, contributor grants and unapproved or own links qualify; staff edits of ordinary links stay in `audit`. Read by whoever `approveContributors` covers for that `campus` and `dept`. The app writes it only with `--dart-define=POINTER_CONTRIB_LOG=true` (default false); deploy order: rules and the `contributorLog` index first, then a build with the define. Shared markers move as before (`pathBumped` on the documents themselves; the log has none).

## Capabilities


A custom role is asked an everywhere row (`c == 'all'`) only for rows outside `campusData()`: `customMay` and `customMayAny` both require one (W0; `customMayAny` used to pass any row). `heads/{campus}` offering writes also need `campus` in goa, hyderabad, pilani, so a campus-scoped custom role cannot write `heads/all`.
One row per thing a role may do. All rows go through `may(cap, campus, dept, course)`: owner; or admin with the row and a live admin grant; or president with the row and a live dept grant on their campus; or CR with the row and a live course grant on their campus; or a live custom grant whose role has the row and scope. Students hold none. "Campus data" rows (non-owner acts on own campus only): mergeProfessors, courseStructures, bulkUpload, degreeRequirements, departmentResources, courseResources, averages, professors, moderateReviews, claimElectives, reviewGateSwitch, publishTimetable, publishDirectly, contribute. `approveContributors` is not one: the built-in admin approves, declines and revokes on every campus (QA-24); presidents and custom roles stay on their own campus. "Reject all" can send up to 249 declines in one batch (`MAX_DECLINES_BATCH`: 500 writes, an update and an audit entry each; the rules do not limit it, `test/rules/contributors_campus.test.mjs`).

<!-- gen:capabilities -->
| Capability | Owner | Admin | President | CR | Reach |
|---|---|---|---|---|---|
| `addRemoveOwners` | ✓ (never themselves) | — | — | — | everywhere |
| `appointAdmins` | ✓ | — | — | — | everywhere |
| `appointPresidents` | ✓ | ✓ | — | — | dept |
| `appointCrs` | ✓ | ✓ | ✓ in scope | — | dept |
| `publish` | ✓ | — | — | — | everywhere |
| `publicContact` | ✓ | ✓ | — | — | everywhere |
| `grantTermsCrPresident` | ✓ | ✓ | — | — | everywhere |
| `grantTermsAdmin` | ✓ | — | — | — | everywhere |
| `mergeProfessors` | ✓ | ✓ own campus | ✓ in scope | — | dept |
| `courseStructures` | ✓ | ✓ own campus | ✓ | ✓ own courses | dept |
| `bulkUpload` | ✓ | ✓ own campus | ✓ | — | dept |
| `degreeRequirements` | ✓ | ✓ own campus | ✓ | — | dept |
| `departmentResources` | ✓ | ✓ own campus | ✓ | — | dept |
| `courseResources` | ✓ | ✓ own campus | ✓ | ✓ own courses | dept |
| `averages` | ✓ | ✓ own campus | ✓ | ✓ own courses | dept |
| `professors` | ✓ | ✓ own campus | ✓ | pick only | dept |
| `moderateReviews` | ✓ | ✓ own campus | ✓ in scope | — | dept |
| `readAuditAndRoster` | ✓ | ✓ | ✓ own campus | — | campus |
| `contribute` | ✓ | ✓ own campus | ✓ | ✓ | campus |
| `manageRoles` | ✓ | ✓ | — | — | everywhere |
| `approveContributors` | ✓ | ✓ | ✓ | — | dept |
| `claimElectives` | ✓ | ✓ own campus | ✓ | — | dept |
| `reviewGateSwitch` | ✓ | ✓ own campus | — | — | campus |
| `publishTimetable` | ✓ | ✓ own campus | — | — | everywhere |
| `openAs` | ✓ | — | — | — | everywhere |
| `publishDirectly` | ✓ | ✓ own campus | ✓ | — | dept |
| `postNotices` | ✓ | ✓ | ✓ | — | dept |
<!-- /gen:capabilities -->

`publishTimetable` is used by the admin Timetable page (`lib/admin/timetable_admin.dart`); a president cannot be limited to a department's sections.

- Three copies of this table: `contracts/capabilities.json` (the document), the `Capability` enum in `lib/core/roles/capabilities.dart`, and the defaults in the rules (`builtin()` and `capIn()`).
- Enforced: `test/core/capabilities_test.dart` checks the enum equals `contracts/capabilities.json` cell for cell. `test/rules/capability_matrix.test.mjs` probes every row against every actor. `test/rules/capability_probes.mjs` exports `CR_ACTORS` (the emails whose course-resource probe writes `actingFor`); the break suite adds its CR personas to it.
- Enforced: `test/rules/parity.test.mjs` compares the rules' `builtin()`, `capIn()` and `campusData()` defaults, the fixture `DEFAULT_CAPS` and `defaultTermDays` with `contracts/capabilities.json`.
- `degreeRequirements` has no rules site and no collection (probe list `UNENFORCED`). `bulkUpload` is accepted by the offering rule beside `courseStructures` and `averages`. `openAs` is app-only.
- Rows live in `roles/builtin` when it exists; otherwise the rules use inline defaults (admin 21 rows, president 15, CR 4).
- **Contributor requests:** the applicant's `contributors` doc must hold a username after the write (claimed in the same batch or earlier; since 2026-12-13, `getAfter`). The request's own `username` field is optional (the stable app sends none); if present it must equal the doc's. A `contributor` grant also needs that username (`contributorApproved`); CR, president and custom-role grants do not. A list query on `campus` and `status` alone passes for an owner and an admin (any campus); a president must also name `dept`, and a `dept in [...]` query is refused, so the app runs one query per department (`test/rules/contributors_f1.test.mjs`).
- Custom roles can hold the rows approveContributors, claimElectives, reviewGateSwitch, publishTimetable, postNotices and publish. Handover and secretaries stay built-in only.
- `roles/builtin`: the owner may write anything. An admin or custom manager may change only the three `termDays`, and only with `grantTermsCrPresident` or `grantTermsAdmin`. Never deleted.
- `averages` requires `courseStructures` in the same role.
- `can()` in `capabilities.dart` treats a cell starting with a tick as allowed and gates president and CR on scope.
- Rules budget: `may()` costs up to 7 document lookups before the site's own.
- Rules use `get()` first, then `exists()`: a missing doc reads as a clean false.
- Controls is capability-driven (`reachesControls` in `lib/core/roles/roles.dart`): it opens for the owner or anyone with reach on a row in `controlsCaps` (`lib/core/roles/capabilities.dart`, the union of every Controls tile's rows), built-in or custom alike. Each `/admin` route (`_admin` in `lib/app/admin_module.dart`) asks `reachesControls` plus one of its own capabilities, and each hub child (`_toolPage`) asks the row its hub card needs (a CR's course-only reach opens no department page); there is no hard-coded `presidents:` whitelist, so ticking or unticking a row in `RoleDefs` shows or hides its tile and opens or shuts its route. Everywhere rows (for example `publishTimetable`) still never reach a president or CR (`reach()`, as in the rules). `courseToolsCaps` holds `claimElectives` and no longer `approveContributors` (its own Contributors tile). `AdminHomeTiles._load` reads only what a shown tile needs (public contact, owners, drafts, and the roster for the Maintainers counts only with `readAuditAndRoster`, scoped to the reader's campus unless they reach `all`; a refused roster read leaves the plain subtitle), so a president or CR triggers no read the rules would refuse. `reachesAdmin` keeps its old meaning (owner, admin or live custom grant) for Settings › Campus and the `viewCampus()` override. A CR with one course or a president with one department gets a one-tap Course tools or Reviews tile; a non-secretary, non-GEN president gets "Hand over to your successor" under People. `homeFor` sends admin, president and CR grants to Controls, and a custom grant only when it `reachesControls` (else Home).
- Door map: every `Capability` names one `CapabilityDoor` (`door` in `lib/core/roles/capabilities.dart`): a Controls tile, `contribute` (`contribute`, `publishDirectly`: the student Contribute screen) or `unbuilt` (no row since Stage 2: `postNotices` opens the `notices` tile, Controls › Notices). `appointCaps`, `courseToolsCaps`, `reviewsCaps`, `rolesCaps` and `controlsCaps` are derived from it, and `courseToolsDeptCaps`, `courseToolsCourseCaps`, `deptHomeCaps` from the `courseToolsDept`, `courseToolsCourse` and `onDeptHome` getters; `test/admin/custom_role_ui_map_test.dart` walks all 27 rows. `onDeptHome` covers every row `DeptHome` draws (`courseStructures`, `mergeProfessors` and `readAuditAndRoster` too), so a one-row custom role tapping By department is not bounced Home by the `/maintain/:campus/:dept` gate; a president may therefore open another department's `DeptHome` on their campus, where only campus rows (Audit) show. A custom role's `reach()` now matches `may()`: nothing when the role's campus is not the holder's own, and a whole-campus role (`dept: 'all'`) reaches with `dept: null`. `MyRoles.privileged` still counts grants only (a custom grant is not one), unchanged because the contacts and profile-gate paths depend on it.
- Open as inside Controls: screens read `effectiveRoles` (`lib/core/roles/session.dart`: the owner's lens roles, except the Student lens, else `myRoles`) to pick tiles, rows and campus pills (`AdminHomeTiles`, `AdminScopeCard`, `CourseToolsPage`, `ReviewsToolsPage`, `ClaimCoursePage`, `TimetableHome`, `DeptHome`, the tools pickers in `open_as.dart`). Route redirects and writes keep reading `myRoles`.

## Who reads and writes what

| Who | Collections |
|---|---|
| Any `mayUse` user, own campus | `heads`, `repIndex`, `leaderboard`, `reviewIndex`, `searchHints`, `professors`, `resources`, `directory` |
| Any `mayUse` user, any campus | `catalog`, `timetable`, `config/public`, `config/grantTerms`, `roles/*`, `courseClaims`, `reviewGate`, `resourceVersions`, `activity` |
| Add one only (create with `n` 1, or `n + 1`), never read | `categoryCounts/{degree}\|{course}\|{category}`: counts of first manual placements of a course into DEL1, DEL2, OPEL or HEL, per degree; no marker, nobody reads it in the app; the owner reads it with the admin SDK (QA-23b) |
| Own campus; owners and admins any campus | `notices/{campus}`: broadcast notices, read when `heads` marker `notices` moves; written by an owner, an admin, a president or secretary (a dept grant) for their own department only, or a custom role holding `postNotices` within its `noticeDepts` on its own campus; one item added or removed per write, audited, marker +1 |
| Own inbox only | `inbox/{email}/items/{id}`: a notice for one person; created only by the person who decided that person's contributor request, beside or within an hour of the decision; never updated or deleted |
| Own doc only | `users/{uid}` (rev + 1, `data` under 500000 chars), `people/{email}`, `volunteers`, `contributorRequests`, `directory` self-write |
| Owner only | `signInLog` and `analytics` reads, `courses` drafts (owner or admin), `people` list |
| Roster readers | `audit`, `grants`, `owners` list, `contributors`, `usernames`. Owner; admin; president or CR with the row and a staff entry. CRs lack the row by default |
| Nobody (create only) | `reports`, `resourceReports` entries |

- No client deletes except `directory/{self}`, `courseClaims` (claimant dept), `usernames` (clearing) and custom `roles`. A deleted document cannot name its audit entry, so claims and roles use a derived id (`del|<id>|<ms>`).
- Saving one course's offering (`MaintainStore.save`) is a transaction that checks `updatedAt` first and throws `OfferingChanged` when someone else saved it since it was opened. The rules see the same writes as from a batch (`TransactionBatch`). A bulk upload overwrites on purpose.
- **Reviews:** doc id = sha256(uid + course), so no uid or email is stored. Create needs a student address, the own campus, and counters moved in the same batch. Reviews are never deleted: authors edit, staff hide. The course must have a course code's shape (`courseCodeOk`; two catalogue ids end in a lowercase `l`) and the term is short text. Keep moves no counter (`uncounted`). The campus copy's dates are the review's own.
- **Review anonymity, accepted design (owner, 2026-12-31):** the aim is that a professor or the public cannot casually tell who wrote a review, and the hashed id does that. `lastReview` on `contributors/{email}` and the leaderboard moving with the review are accepted; do not report them as findings.
- **Heads:** `pathBumped` forces each shared write to move its marker by exactly +1 in the same batch. Any `mayUse` user on their own campus (owners and admins on any) may write the `v` map (3000 keys at most, 4 keys changed at most, none removed). A fixed path (`fixedMarkersOk`) is a whole number that moves by one, from 1 to 1,000,000,000; a stored value of another kind there is corrected in the console only. The per-course and per-department families have open key sets, so the head rule checks values, not keys: each new one is 1 or one above a value that was there (`stepsOk`), and a whole number (`wholeNumbers`). The rule of the written document checks its own key's step; stored text counts as 0 there, so the next write puts it right. The marker paths the rules bump equal `lib/core/heads/paths.dart` (`parity.test.mjs`).
- **`stats` counters** are written only in a batch that touches a review of that course, and the stats doc id must be that review's campus, or its campus and professor. While the review is hidden a counter moves only in a moderation batch. A query across courses names a limit of 50 or less; one course's counters need none.
- **`signInLog`:** nobody may create, update or delete; owners read the existing docs. Failed sign-ins go to the Pages Function `/api/signin-log` (`functions/api/signin-log.js`) instead.
- **Resource links:** `linkOk` accepts any http or https URL with a dotted host. A new link has the app's fields only (`resourceNew`), an edit changes only what the app edits, and `order` is an optional whole number. Its copy in `resourceVersions/{campus}` equals the link and has no field the link lacks (`copyOf`). `courseIds` are course codes, here and on a report; a report's are not compared with the link's, as the reporter's copy may be old. The app skips an entry it cannot read (`parseEach`) and shows the rest.
- **Expression budget:** a request, a whole batch included, gets 1000 evaluated expressions. List elements count, so prefer one `matches()`, `join()` or `diff()` over a list, put cheap refusals first, and bind an argument with `let` before using it twice (it is evaluated again at each use).
- Collections matched by exactly one rules-test file: signInLog, analytics, activity, searchHints, users, reports (`app_reports.test.mjs`), resourceReports, resourceFlags.
- `activity/<campus>` has no marker: the client reads it when Representatives or a resource course page opens and keeps it `loadOnOpenMaxAge` (1 d).

## Worker auth

- `/live/<campus>`, `/shared/*`, `/t`, `/learn/*` and `/analytics/summary` are authenticated (`server/src/auth.ts`). The Firebase ID token rides in `Sec-WebSocket-Protocol` (`pointer, <token>`) on `/live` and in `Authorization: Bearer <token>` on the rest, and is verified RS256 against Google's keys, with iss, aud, exp, iat and sub checks (`server/src/token.ts`). Missing or bad token: 401.
- After the token check, each answers 403 unless `email_verified` is true and the email is a student address at one of the Worker's campuses (`isStudentEmail` in `server/src/hub.ts`) or is in the `OWNER_EMAILS` secret. `/live` has no campus match and no Origin check: owners and admins view other campuses. An unknown `kid` refetches Google's keys once, at most once a minute.
- `/shared/*` and `/timetable` replies carry `X-Pointer-Marker`, the marker of the copy they serve, 304s included.
- `/shared/<kind>/<campus>`, `/learn/tags/<campus>` (GET and POST) and `/learn/defaults/<campus>`: a student reaches only the campus of their address (`canReadCampus`), an owner any campus; else 403. `/shared/schemes/<campus>` accepts optional `&dept=<DEPT>` (`^[A-Z]{2,5}$`, 400 on invalid), filters the cached campus term payload server-side, and puts `dept` in the ETag; `If-None-Match` uses RFC 9110 weak comparison (`*`, comma lists, case-sensitive `W/`). `CampusHub` gzips `shared_cache` payloads over 64 KB (`gz:` base64) and splits encoded strings over 512 KB across `shared_cache_chunks` (`__chunked__:<count>` manifest) to stay under the 2 MB DO SQLite row limit, deleting stale chunks synchronously on overwrite and reading legacy uncompressed rows transparently. `/t` files events under the student's campus; an owner may name one. `POST /t` (120 a day) and `POST /learn/tags` (40 a day) answer 429 past a per-caller IST-day cap counted in an isolate-local map (no D1 cost; per isolate, not global). `/analytics/summary` is owner-only (403 for students; empty `?days=` defaults to 30).
- `/t` and `/learn/*` never store or forward an email, uid, name, mark or grade: the caller is `HMAC(ANON_HMAC_SECRET, uid:IST day)` (rotates daily), a tag vote is keyed by `HMAC(uid:campus:course)` (all 4 tags incl. `HUEL` learned per degree; `prog` optional, one of the BITS codes in `ALLOWED_PROGS` (as `lib/core/models/programmes.dart`), else 400 on POST and on `?prog=`, defaulting to `""`; one vote per person/campus/course whatever `prog`, a re-vote overwrites tag and `prog`), and `GET /learn/tags/<campus>` (optional `?prog=`) returns all-time and 180-day `recent` counts plus `cohortSize` (`max` of the busiest single day's distinct `telemetry_events` `anon_id`s in 180 days and distinct 180-day `learned_course_tags` `voter_hash`es) alongside the exported `consensusTag` helper (dynamic `sqrt(N)` minimum votes + 95% Wilson lower bound). Event props use a null-prototype object, reject `__proto__`, `constructor` and `prototype`, drop keys matching `email`, `uid`, `name`, `grade`, `mark`, `score`, `token`, `auth`, `secret`, `pass`, `phone`, `mobile`, `roll`, `cgpa`, `sgpa` or `gpa`, and drop strings containing `@`, `%40` or `＠` (512 bytes max). PostHog gets the same anonymous rows with spoofed metadata keys (`batch`, `prog`, `app_channel`, `platform`, `campus`, `env`, `$process_person_profile`) stripped/overwritten, `$process_person_profile: false`, and response bodies canceled. `GET /learn/defaults/<campus>` preserves the D1 row's `updated_at` timestamp in `ttlMemo` and DO SQLite.
- `CampusHub` wraps WebSocket `send()` calls in `try/catch` inside `notifyUser`, `notifyInbox`, `alarm` and `pokeMe` so one closed socket cannot block delivery to others.
- `/heads`, `/timetable`, `/calendar` and `/version` need no token. CORS limits browsers only. The Worker reads them with its service account, so the rules' BITS-only gate does not apply to the first three; `/version` reads nothing and returns only the service name, the deployed version and the campuses.
- The Worker never writes Firestore and never reads `users/*`. It does see each socket's uid and email claim.
- Frames from any connected holder: `poke {path, campuses?}`, `pokeUser {email}`, `pokeInbox {email}`, `pokeMe`. Limits: 1024 bytes per frame; `poke` 1 s per socket; `pokeUser` and `pokeInbox` each 250 ms per socket and 30 per hour per sender per hub, counted apart (the target must be a student address, else the frame is ignored); `pokeMe` 2 s. Cost bounds: `docs/topics/04_quota_and_perf.md`.
- The deploy guide says the Worker's service account has Datastore Viewer only. The code asks for the `datastore` scope; the role is not checkable from the repo.
- `pointer-logs` (`server/src/logs/index.ts`) has no student sign-in. `POST /e` is anonymous: it answers the app's origins and localhost only (403; a script can forge the header, so the rate limit is the real bound), refuses any key outside its list (400) and passes 10 errors a minute per Cloudflare location under one shared key (429), so no address is read. It stores a message's shape, not its text (`server/src/logs/shape.ts`): one of a fixed list of sentences the compiler, a browser or a parser writes, or the Firebase `plugin/code`, or else the error's class name alone. A stack keeps only `file:line:column`. `GET /errors` and `PATCH /errors/<fingerprint>` need `Authorization: Bearer <LOG_READ_KEY>`, compared by SHA-256 digest (401); with the secret unset they answer 503.

## Changing rules

- Every rules change needs tests in `test/rules`. Run `cd test/rules && npm test` (T1).
- Rules deploys to production are the owner's. The stable app and the beta must both work with the new rules. See `docs/topics/06_release_and_deploy.md`.
- `firestore.rules`, `firestore.indexes.json` and `server/` are CODEOWNERS-protected.
