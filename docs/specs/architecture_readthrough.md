# Pointer Architecture Read-Through

> **Baseline:** `origin/pointer-dev` at `979323b8` (3-lane work `#283`–`#294`, hardening `#303`/`#305`, modularization `#297`–`#312`, board sync and QA output `#313`–`#315`, testing layer and Staging Sentinel `#321`; the `#294` Worker and D1 `0002` are live on staging + prod since 2026-12-30). Open, not merged: pre-beta PRs `#322`–`#324` and Infra Phase 1 PRs `#326`–`#328`. Design record: [architecture_3stage.md](architecture_3stage.md).  
> **Audience:** You (the owner) — plain-English explanation first, verified code references underneath.  
> **Scale:** 1,028 users today · engineered for **~5,000 DAU at \$0/month**.

---

## Table of Contents
1. [The Big Picture — Why Pointer Has 3 Lanes](#chapter-1-the-big-picture--why-pointer-has-3-lanes)
2. [Life of an App Open — Channels, Boot & Local-First Hive](#chapter-2-life-of-an-app-open--channels-boot--local-first-hive)
3. [The Read Shield & Live Push Engine](#chapter-3-the-read-shield--live-push-engine)
4. [Auth, Roles & "Firestore Rules Is the Backend"](#chapter-4-auth-roles--firestore-rules-is-the-backend)
5. [Telemetry, PostHog US & Learning Behaviors (7A–7D)](#chapter-5-telemetry-posthog-us--learning-behaviors-7a7d)
6. [In-App Notices (End-to-End)](#chapter-6-in-app-notices-end-to-end)
7. [Modular Plug-In Walls, Design System & Release Pipeline](#chapter-7-modular-plug-in-walls-design-system--release-pipeline)
8. [Quota Headroom, Honest Limitations & What Plugs In Next](#chapter-8-quota-headroom-honest-limitations--what-plugs-in-next)

---

## Chapter 1: The Big Picture — Why Pointer Has 3 Lanes

Think of Pointer as running on a **tiny free campus power grid**: Firebase's **Spark plan** gives you **50,000 reads**, **20,000 writes**, and **20,000 deletes per day**, with **zero Cloud Functions**. Every architecture decision in Pointer exists to do one job: **give thousands of BITS students a fast, real-time app without ever hitting those daily walls.**

To make that work cleanly without tangling everything together, Pointer separates traffic into **3 distinct lanes**:

- **Lane 1 — Truth & Personal Data (Firebase Auth + Firestore):** Only handles what *must* be strongly authenticated and audited — Google sign-in, each student's own `users/{uid}` backup, and staff writes (`notices/`, `resources/`, `reviews/`, `courses/*/offerings`, `grants/`, `audit/`).
- **Lane 2 — Read Shield & Live Push (Cloudflare Worker + Durable Object SQLite):** Stands in front of Firestore for *shared* reads. When 1,000 students ask for the same notices, resources, leaderboard, reviews index, or marks schemes, Cloudflare reads Firestore **once** when a version marker moves and serves everyone else from memory/SQLite. It also holds WebSocket connections to whisper *"hey, something changed"* in real time.
- **Lane 3 — Telemetry, Learning & Crowd Data (Cloudflare D1 + PostHog US):** Absorbs high-volume, non-critical, strictly anonymous data — screen views, funnel events, error counts, crowd-sourced course category votes (`CORE`/`DEL`/`HUEL`/`OPEL`), and cold-start defaults — for **0 Firestore reads/writes**.

```mermaid
flowchart TD
  Browser["Flutter Web App (Hive Local-First + Service Worker)"]
  Controls["Controls Portal (Deferred Admin Bundle, 27/27 Doors)"]

  subgraph L1["Lane 1: Truth & Audited Writes (Firebase Spark)"]
    Auth["Firebase Auth (BITS Domains + Owners)"]
    FS["Cloud Firestore + firestore.rules (no Cloud Functions)"]
  end

  subgraph L2["Lane 2: Read Shield & Live Push (Cloudflare Worker)"]
    Worker["HTTPS Routes (/heads, /timetable, /calendar, /shared/*)"]
    DO["CampusHub DO (SQLite shared_cache + WebSocket Counters)"]
  end

  subgraph L3["Lane 3: Telemetry, Learning & Crowd Data (D1 + PostHog)"]
    D1["Cloudflare D1 SQLite (pointer-data / pointer-data-staging)"]
    PH["PostHog US (/batch/, prod only, zero PII)"]
  end

  Browser -->|"Google Sign-In"| Auth
  Browser -->|"Personal users/{uid} sync + inbox on poke"| FS
  Controls -->|"Atomic audited batch + bumpPath"| FS
  Browser -->|"GET /shared/* + WS /live/<campus>"| Worker
  Worker --> DO
  DO -->|"1 read per moved marker"| FS
  Controls -->|"poke / pokeUser / pokeInbox"| DO
  Browser -->|"POST /t (keepalive) + POST /learn/tags + GET /learn/*"| L3
  Controls -->|"GET /analytics/summary (owner only)"| D1
  L3 -->|"ctx.waitUntil batch forward"| PH
```

### Where Each Environment Lives Right Now

| Environment | Frontend URL | Firebase Project | Cloudflare Worker | D1 Database (APAC) | PostHog |
|---|---|---|---|---|---|
| **Production (`master`)** | `pointer-bits-pilani.pages.dev/calculator/` | `cgpa-calculator-fb90c` | `pointer-heads` (`c92fc79d`) | `pointer-data` (`4d2c8abe-...`) | **ON** (`us.i.posthog.com`) |
| **Beta (`pointer-beta`)** | `pointer-bits-pilani.pages.dev/beta/` (302 → `/calculator/?channel=beta`) | `cgpa-calculator-fb90c` | `pointer-heads` (`c92fc79d`) | `pointer-data` (`4d2c8abe-...`) | **ON** (`us.i.posthog.com`) |
| **Staging (`pointer-dev`)** | `pointer-staging.web.app` | `pointer-staging` | `pointer-heads-staging` (`225740d0`) | `pointer-data-staging` (`4b9c7e80-...`) | **OFF** (keeps prod charts clean) |

*(Notice Beta and Production share the same live Firestore and D1 databases — so every data/migration change must be **additive only**.)*

---

## Chapter 2: Life of an App Open — Channels, Boot & Local-First Hive

When a student taps Pointer on their phone, the app is designed to **feel instant because it doesn't wait for the network to show their grades**.

### Step 1: The Channel Loader Runs Before Flutter Even Starts
Before Dart loads, a tiny inline script (`<!-- channel-loader -->`) in [index.html](https://github.com/e-iotapi/Pointer/blob/pointer-dev/web/index.html) checks two things:
1. Did the address have `?channel=beta` or `?channel=stable`? (One-off override; stripped from the URL bar with `replaceState`.)
2. Otherwise, is `localStorage['pointer.betaOptIn'] === '1'`? (A mirror of `users/{uid}.prefs.betaOptIn`.)

If the student belongs on **beta**, the loader synchronously fetches `/beta/shell` (checking that it actually got the shell HTML and not a Pages fallback) and swaps the page into beta — with **zero** extra server call for normal stable users. If beta ever fails to load twice in the same tab before the first frame, it falls back to stable automatically.

Meanwhile, the offline service worker (`web/pointer_sw.js`) is scoped strictly to `/calculator/`, so `/beta/` assets always bypass it.

### Step 2: Flutter Boots Straight Into Local Hive Storage
Inside [main.dart](https://github.com/e-iotapi/Pointer/blob/pointer-dev/lib/main.dart):
1. `usePathUrlStrategy()` turns on real bookmarkable paths (`/calculator/stats`, not `#/stats`).
2. `captureAnonymousErrors()` hooks uncaught errors *before* startup work (sends class name only — Chapter 5).
3. `Firebase.initializeApp(...)` selects prod or staging options (`lib/firebase_options*.dart`).
4. `Hive.initFlutter()` opens the **4 personal boxes** synced to Firestore, packed into a **single `users/{uid}` document** as JSON (`format: 2`, hard-capped under **500,000 chars** by Firestore rules).

### Step 3: How Personal Sync Works Without Burning Quota
- **Local writes first:** Adding a course or editing marks saves immediately to Hive (IndexedDB) on the device.
- **30-second debounce push:** After changes settle for 30 s (or when the tab hides), Pointer pushes **one write** (`rev: base + 1`, 0 reads on normal updates) to `users/{uid}`. Only the *first* push from a device uses a transaction (1 read + 1 write) to avoid overwriting a newer cloud copy.
- **24-hour / 7-day pull:** On startup, Pointer pulls only if the last pull is older than **24 hours**. Under 7 days, it asks `where uid == id and rev > local` (returns empty if nothing moved!). Every 7 days it reads the full doc once.
- **Conflict handling:** If two devices edited offline and `rev` diverges, **server wins** — the losing local copy is saved in `syncMeta['backup']` before applying the server copy (see Chapter 8 for the caveat!).
- **Screen scores hitch a free ride:** `users/{uid}.use` piggybacks on the same push (+0 extra writes) so your favorite screens follow you to a new laptop.

### Step 4: Separate Cache Boxes (Never Pushed to `users/{uid}`)
Shared data and device-local state live in **8 non-synced boxes** defined in [cache_boxes.dart](https://github.com/e-iotapi/Pointer/blob/pointer-dev/lib/core/storage/cache_boxes.dart) (enforced by `test/core/cache_boxes_test.dart`):

| Box | What It Stores | Opened | Cleared on Sign-Out? |
|---|---|---|---|
| `catalogBox` | Published course catalogue bundle (same for everyone) | Startup | No |
| `offeringsBox`, `resourcesBox`, `reviewsBox` | Domain-specific shared caches | On use / startup | Yes |
| `sharedCache` | Generic `cacheFirst` store (heads, leaderboard, review index, etc.) | Startup | Yes |
| `deviceBox` | Device-only state: `Open as` role, cached role defs, `ScreenScore`, `UserHabits` (`7A–7D`), `NoticeFeed` seen flags, `inbox` counter | Lazy | Yes |
| `timetable`, `calendar` | Parsed campus timetable & calendar events | Lazy | Yes |

### Step 5: Tiered Background Loading
Instead of making students download the entire admin portal and every feature upfront, `tier_loader.dart` loads deferred libraries (`admin`, etc.) and runs prefetch jobs *after* the first frame — prioritized by what that student actually visits (`7A` & `7D`, Chapter 5).

---

## Chapter 3: The Read Shield & Live Push Engine

This is the single biggest upgrade that moved Pointer from *"Spark limit anxiety"* to *"comfortable at 5,000 DAU."*

### The Idea: Version Markers (`heads/{campus}`)
Every campus has **one tiny document** in Firestore: `heads/goa`, `heads/hyderabad`, and `heads/pilani`. It stores integer version counters:
- `v`: `{ notices: 13, resources: 41, leaderboard: 28, reviews: 19, timetable: 7, roles: 5, ... }` (defined in [paths.dart](https://github.com/e-iotapi/Pointer/blob/pointer-dev/lib/core/heads/paths.dart))
- `offerings`: `{ "CS F213|2026-1": 4, ... }` (one counter per course-term eval scheme)
- `catalog`, `catalogSchema`, `contact`

**Strict rule:** Every staff write that changes shared data **must** bump the matching counter by **exactly +1 in the same atomic Firestore batch** (`bumpPath` / `pathBumped` in `firestore.rules`). Clients check equality (`saved != current`), never `>` — so even a reset counter forces one harmless refresh instead of freezing forever.

### Why Durable Object SQLite Beat `caches.default`
Originally, Pointer tried caching responses in Cloudflare's HTTP edge cache (`caches.default`). There's a subtle Cloudflare quirk: **on `*.workers.dev` subdomains, `caches.default` is a no-op across isolates.** And Durable Object KV storage caps values at **128 KB**, which big campuses' `reviews-index` or `schemes` lists can easily outgrow.

So [hub.ts](https://github.com/e-iotapi/Pointer/blob/pointer-dev/server/src/hub.ts) stores cached blobs inside `CampusHub`'s **SQLite database** (`shared_cache` table, keyed by `(k, marker, body, updated_at)`). Since `#294`, bodies over 64 KB are gzipped and anything still over 512 KB spills into `shared_cache_chunks` rows, so no payload hits the 2 MB/row limit. It works reliably on `workers.dev` today and keeps working unchanged if you ever attach a custom domain.

### Shared Endpoints Served by the Read Shield
All 5 endpoints in [shared_cache.ts](https://github.com/e-iotapi/Pointer/blob/pointer-dev/server/src/shared_cache.ts) require a verified Firebase Bearer token, enforce campus isolation, return an `ETag`, honor `If-None-Match` with `304 Not Modified`, and return uncached `502` on upstream failure (never caching errors):

- `GET /shared/notices/<campus>` → `notices/<campus>` (keyed by `v.notices`)
- `GET /shared/resources/<campus>` → `resourceVersions/<campus>` (keyed by `v.resources`)
- `GET /shared/leaderboard/<campus>` → `leaderboard/<campus>` (keyed by `v.leaderboard`)
- `GET /shared/reviews-index/<campus>` → `reviewIndex/<campus>` (keyed by `v.reviews`)
- `GET /shared/schemes/<campus>?term=<term>[&dept=<dept>]` → `runCollectionGroupQuery("offerings")` (keyed by a deterministic hash of `head.offerings` entries ending in `|<term>`; `&dept=` filters one department out of the cached term, `#294`)

On the Flutter side, `SharedFeed` (`lib/core/shared_feed/shared_feed.dart`) wraps every call with a **3-second timeout** and **per-path back-off** (30 s after `502`/timeout, 60 s after `401`/`403`) before falling back to local Hive / Firestore — preventing stampedes if Cloudflare ever hiccups.

```mermaid
sequenceDiagram
  participant Staff as Admin / President
  participant FS as Cloud Firestore
  participant DO as CampusHub DO (SQLite)
  participant S1 as Student 1
  participant S2 as Students 2..1000

  Staff->>FS: Atomic batch: write notices/goa + audit + v.notices (+1)
  Staff->>DO: WS { t: "poke", path: "notices" }
  DO->>FS: 1 read: heads/goa (debounced alarm)
  FS-->>DO: v.notices moved (12 -> 13)
  DO-->>S1: WS push { t: "head", v: { notices: 13 } }
  DO-->>S2: WS push { t: "head", v: { notices: 13 } }

  S1->>DO: GET /shared/notices/goa (Bearer + If-None-Match)
  DO->>DO: shared_cache miss (marker 13 != 12)
  DO->>FS: 1 read: notices/goa
  FS-->>DO: Notices JSON
  DO->>DO: Save in SQLite shared_cache (gzip + chunks when large)
  DO-->>S1: 200 OK + ETag "notices:goa:13"

  S2->>DO: GET /shared/notices/goa
  DO->>DO: shared_cache HIT (marker 13 == 13)
  DO-->>S2: 200 OK (0 Firestore reads)

  Note over Staff,S1: Personal contributor decision (approve / decline / revoke)
  Staff->>FS: Batch: update request + inbox/{email}/items/{auditId}
  Staff->>DO: WS { t: "pokeInbox", email }
  DO-->>S1: WS push { t: "inbox", v: 1 }
  S1->>FS: Reads inbox/{me}/items ONLY because counter moved
```

### Live WebSocket Counters (Numbers Only — Zero Private Data)
Each campus gets one `CampusHub` Durable Object (`GET /live/<campus>`, auth via `Sec-WebSocket-Protocol: pointer, <idToken>`). On connect, `hello` sends only 4 tiny maps/numbers:
- `head`: current version markers for the campus
- `me`: personal sync counter (`pokeMe`) — tells a second open device to pull `users/{uid}`
- `roles`: role-change counter (`pokeUser`) — tells a newly appointed/revoked student to re-read their grants
- `inbox`: per-email inbox counter (`pokeInbox`) — tells a contributor applicant they have a decision notice waiting (non-applicants never read `inbox/` at all!)

Rate limits on every socket protect against abuse (`poke`: 1 s; `pokeUser` & `pokeInbox`: 250 ms/socket and 30/hr/sender with separate counters; `pokeMe`: 2 s).

---

## Chapter 4: Auth, Roles & "Firestore Rules Is the Backend"

There are **no Cloud Functions** in Pointer. Instead, **two guards** enforce every permission identically:
1. **`firestore.rules`** — assembled from 17 domain parts (`firestore/rules/01_identity.rules` … `17_notices.rules`) via `node tools/rules/build.mjs` (never edit `firestore.rules` by hand).
2. **[auth.ts](https://github.com/e-iotapi/Pointer/blob/pointer-dev/server/src/auth.ts) (Worker)** — verifies Firebase RS256 ID tokens against Google's JWKS keys ([token.ts](https://github.com/e-iotapi/Pointer/blob/pointer-dev/server/src/token.ts)), checks `email_verified == true`, and enforces the exact same BITS student regex (`f/h/p` + 4-digit year + digits at `goa`, `hyderabad`, or `pilani`) or `OWNER_EMAILS` secret.

### Campus & Identity Rule
- **Campus is never stored or trusted from the client.** It is always derived from the verified email domain (`goa`, `hyderabad`, `pilani`).
- **Owners** come from the allowlist (and `OWNER_EMAILS` Worker secret) — any verified Google account so Pointer survives graduation.

### Audit Trails (Append-Only)
Every sensitive staff write must create an immutable log entry in the same Firestore batch:
- **`audit/{id}`** for general staff actions (roles, offerings, notices, professors, ownership, catalogue publishes).
- **`contributorLog/{id}`** for contributor requests, grants, and queued links (kept separate so contributor volume doesn't flood the main audit log).

### The 27/27 Plugin-Like Permission Map (`CapabilityDoor`)
Every permission in Pointer lives in **one single Dart table** — [capabilities.dart](https://github.com/e-iotapi/Pointer/blob/pointer-dev/lib/core/roles/capabilities.dart) — kept in strict lockstep with `contracts/capabilities.json` and `test/rules/parity.test.mjs`.

As of **PR #292**, **all 27 of 27 capabilities** map cleanly to a real UI surface (`CapabilityDoor`):
- **Controls tiles:** `maintainers`, `rosterAndAudit`, `courseTools`, `reviews`, `contributors`, `timetable`, `roles`, `publicContact`, `owners`, `publishAndAnalytics`, `openAs`, and now **`notices`**.
- **Student surface:** `contribute` (`contribute`, `publishDirectly`).

What makes this truly plugin-like:
- When you create a **custom role** in **Controls › Roles** and tick *any* single permission (even just `publishTimetable` or `postNotices`), **every matching tile, route guard, and `Open Pointer as` preview appears automatically** — no hardcoded role checks in UI screens.
- **`noticeDepts` is owner-only** (`10_roles_config.rules`): only an owner can set which departments (or `'all'` for whole campus) a custom role may post notices to. Non-owners creating a custom role must omit `noticeDepts`, and updating one must leave it untouched — enforced both in `RoleStore.saveCustomRole(isOwner: false)` (fail-closed default!) and in Firestore rules.
- **President `By department` fix:** `onDeptHome` now includes all 9 rows shown on `DeptHome` (adding `courseStructures`, `mergeProfessors`, and `readAuditAndRoster`), while each row stays individually gated by `may()`.

### How `Open Pointer as` Works Safely
When an owner previews any role via **Controls › Open Pointer as**, `effectiveRoles` (`lib/core/roles/session.dart`) switches what the **UI shows** (tiles, tabs, campus/dept pickers, notice reach). Underneath, **saves still run under the owner's real identity** (with `viewingAs` logged in `audit/`), so Firestore rules stay honest and nobody ever impersonates another account.

---

## Chapter 5: Telemetry, PostHog US & Learning Behaviors (7A–7D)

Why did we close PostHog's auto-generated bot **PR #288** and build our own Worker proxy? Three reasons:
1. **Ad-blockers:** 30–50% of BITS engineering students run uBlock/Brave, blinding client-side analytics SDKs.
2. **Privacy & review anonymity:** PR #288 called `Posthog().identify(uid, email, name)` right next to `review_submitted(course_id, stars)` — **de-anonymizing course reviews**.
3. **Speed & cleanliness:** Zero `posthog-js` bundle bloat on startup, zero hardcoded tokens in `web/index.html`, and staging stays completely isolated from prod dashboards.

```mermaid
flowchart LR
  subgraph Client["Flutter Web Client (0 Firebase Reads/Writes)"]
    Nav["attachTelemetryRouter (canonical route patterns)"]
    Fun["10 Funnel / Action Helpers (TelemetryFunnels)"]
    Err["captureAnonymousErrors (class name only)"]
    Tags["7C voteCourseCategory (DEL / HUEL / OPEL / CORE)"]
    Buf["30-Event Ring Buffer (60s + visibilitychange keepalive)"]
  end

  subgraph Worker["Cloudflare Worker (server/src/telemetry.ts)"]
    Auth["verifyBearer (RS256 + BITS/Owner)"]
    Scrub["Allowlist + PII Scrubber (16 KB streaming cap)"]
    Hmac["HMAC-SHA256 (daily anon_id / per-course voter_hash)"]
  end

  subgraph Out["Storage, Dashboards & Learning"]
    D1["D1 SQLite (telemetry_events 90d, telemetry_daily, learned_course_tags, cold_start_defaults)"]
    PH["PostHog US (/batch/, prod only, $process_person_profile: false)"]
    Site["Controls > Site Analytics (Owner-only)"]
    EP["Elective Planner (GET /learn/tags/<campus>)"]
    CS["7D Cold-Start Defaults (GET /learn/defaults/<campus>)"]
  end

  Nav --> Buf
  Fun --> Buf
  Err --> Buf
  Buf -->|"POST /t (max 30 / 16 KB)"| Auth
  Tags -->|"POST /learn/tags (max 60)"| Auth
  Auth --> Scrub --> Hmac
  Hmac --> D1
  Hmac -->|"ctx.waitUntil (ad-blocker proof)"| PH
  D1 --> Site
  D1 --> EP
  D1 --> CS
```

### Layer-by-Layer Zero-PII Guarantee
1. **Client (`lib/core/telemetry/telemetry.dart`):** Only 5 allowlisted event kinds (`screen_view`, `action`, `funnel`, `error`, `perf`), drops any prop key matching `email|uid|name|grade|mark|score|token|auth|secret|pass` or any string containing `@`, caps props at 512 bytes, flushes via `fetch(..., { keepalive: true })` (because `sendBeacon` can't attach `Authorization: Bearer`), and **flushes + clears on `signOut()`**.
2. **Worker ([telemetry.ts](https://github.com/e-iotapi/Pointer/blob/pointer-dev/server/src/telemetry.ts)):** Independently re-validates size (streaming 16 KB cutoff regardless of `Content-Length`), allowlist, and PII scrubber. Replaces the student's UID with a **daily-rotating IST hash** (`HMAC-SHA256(ANON_HMAC_SECRET, uid:YYYY-MM-DD)`), stores 90 days of events + permanent daily rollups in D1 (`0001_init.sql`), and forwards to **PostHog US** via `ctx.waitUntil` with `$process_person_profile: false`.
3. **Anonymous error counter (`lib/core/telemetry/error_telemetry.dart`):** Hooks both `FlutterError.onError` and `PlatformDispatcher.instance.onError` (chaining cleanly to existing handlers) and sends **only the sanitized runtime class name** (`^[A-Za-z0-9_]{1,40}$`, fallback `'Object'`). Zero exception message, zero stack trace.

### Exactly What Events Are Live Now
- **Screen views (`attachTelemetryRouter`):** Listens to `GoRouter.routerDelegate`, turns unnamed route patterns like `/more/reviews/:id` into `/more/reviews/id`, and deduplicates consecutive identical screens.
- **10 product funnels/actions (`TelemetryFunnels`):** `erp_import_started`, `erp_import_completed` (`courses`), `review_submitted` (**only `{edit, text, prof}` — zero `course_id`/`stars`/`recommend`!**), `resource_submitted` (`links`, `scope`, `direct`), `contributor_applied`, `grades_exported` (`format: csv`), `gradesheet_image_saved`, `notice_posted` (`kind`, `campuses`), `calendar_view` (`view`), `course_open`, and `beta_channel_toggled` (`enabled`, flushed before reload).
- **2 error counters:** `flutter_error` and `async_error` (`type` only).

### How Learning Behaviors `7A–7D` Work (Zero New Hive Boxes)
All client-side learning state lives inside the existing `deviceBox` (`lib/core/usage/user_habits.dart`):
- **7A — Adaptive Prefetch (`lib/core/prefetch/learned.dart`):** Returning users skip background prefetching for non-cheap modules with near-zero `ScreenScore`, reducing unnecessary reads even further.
- **7B — Personal UI Habits:** Records the student's preferred Calendar view (`saveCalView`) and most-opened courses (`recordCourseOpen` from `MarksPage`) locally.
- **7C — Crowd-Sourced Course Tags:** Whenever a student classifies a course as `CORE`, `DEL`, `HUEL`, or `OPEL` (skipping plain `CDC`/empty/missing campus), `voteCourseCategory` debounces a `POST /learn/tags` vote. D1 stores 1 row per `(uid, campus, course)` via `HMAC-SHA256(ANON_HMAC_SECRET, uid:campus:course_id)` so re-votes overwrite instead of duplicating. Since `#294` each vote carries the voter's degree (`prog`, one of 19 allowed programme codes; migration `0002_course_tags_per_degree.sql`), tags are counted per degree over a 180-day window with a peak-daily `cohortSize`, and daily caps answer `429`. `GET /learn/tags/<campus>` caches the aggregated counts for **6 hours** in DO SQLite — ready to power **Elective Planner**.
- **7D — Cold-Start Defaults:** On a brand-new device with no `ScreenScore` yet, `tier_loader.dart` fetches `GET /learn/defaults/<campus>` once (cached **24 hours** in DO SQLite, computed from the last 30 days of `telemetry_daily`) to seed smart initial prefetch priority.

---

## Chapter 6: In-App Notices (End-to-End)

Notices give you a direct megaphone to students — campus-wide, department-specific, or per-person — at **0 extra Firestore reads/day** for almost everyone.

### Two Kinds of Notices
1. **Broadcast notices (`notices/{campus}`):**
   - Kinds: `news`, `update`, `alert` (`request` is **forbidden** on broadcasts by [17_notices.rules](https://github.com/e-iotapi/Pointer/blob/pointer-dev/firestore/rules/17_notices.rules)).
   - Read through **Worker `GET /shared/notices/<campus>`** keyed by `heads/<campus>.v.notices` (**1 Firestore read per campus post, shared by all students**).
   - Dual-degree aware filtering (`showsNotice`): shows `'all'` notices plus any department matching the student's programme(s), hiding expired ones.
   - Safe action buttons (`safeNoticeButton`): only relative in-app paths (`^/...`) or `https://` links (no `javascript:`, `http://`, or `//evil.com`).
2. **Personal inbox notices (`inbox/{email}/items/{auditId}`):**
   - Only written alongside a real contributor decision (`approve`, `decline`, or `revoke(g, reason:)`) — rules enforce `decidedFor` + `revokeEntryMine` using the exact `auditId` and `contributorRequests/...` ref so nobody can spoof an inbox message.
   - After commit, staff send `LiveHeads.pokeInbox(email)`. The recipient's app reads `inbox/{me}/items` **only when their DO SQLite `inbox` counter moved** — so non-applicants pay **0 reads/day forever**.

### What Students & Staff See
- **Students:** `NoticeFeed` tracks seen IDs inside existing `deviceBox`. `NoticeHost` (1 surgical hook in `main.dart`) waits **1.5 seconds after the first frame** and displays up to **3 unseen active notices** (inbox decisions first, then newest broadcasts) using `NoticePopup` (`AppDialog` + `TagBadge`). Tapping outside dismisses cleanly.
- **Staff (`Controls › Notices`, `/admin/notices`):** Built strictly from existing kit widgets in `lib/admin/notices.dart`:
  - Campus & department dropdowns strictly scoped to `effectiveRoles.reach(Capability.postNotices)` (`All campuses` posts 1 atomic batch per campus for owner/admin).
  - Duration caps at **89 days** (`1w`, `2w`, `1m`, `3m`) — 1 day under the rules' 90-day limit so positive client clock skew never triggers a false rejection.
  - **Preview** button renders the exact `showNoticePopup` students will see before posting.
  - **Up now** list shows **Remove** only to the notice author or someone allowed to post to that exact `campus` + `dept` (matching `noticeMoved` in `17_notices.rules`).

---

## Chapter 7: Modular Plug-In Walls, Design System & Release Pipeline

To keep future features (Elective Planner, Grade Curves, Colour Schemes) from breaking old screens, Pointer uses **4 plug-in walls**:

```mermaid
flowchart TD
  Router["lib/app/router.dart (Deep Links + attachTelemetryRouter)"]
  Mod["FeatureModule (routes, More cards, Settings rows, prefetch jobs)"]
  Cap["CapabilityDoor (27/27 permissions mapped to real UI)"]
  Design["tokens.g.dart + *.style.g.dart + components.json (Figma Codegen)"]
  Legacy["Legacy Quarantine (main.dart, home_page.dart, course.dart, sync.dart, settings_page.dart)"]

  Router --> Mod
  Mod --> Cap
  Mod --> Design
  Legacy -.->|"Surgical 1-3 line hooks only (never formatted)"| Mod
```

- **`FeatureModule`** ([module.dart](https://github.com/e-iotapi/Pointer/blob/pointer-dev/lib/app/module.dart) & [module_registry.dart](https://github.com/e-iotapi/Pointer/blob/pointer-dev/lib/app/module_registry.dart)): Every new feature declares its own routes, More cards, Home buttons, Settings rows, Calendar sources, and prefetch jobs in one file.
- **Design System Guardrails:** `test/shared/kit_ratchet_test.dart` prevents adding new hard-coded colors, fonts, shapes, or duplicate widget names (`NoticeItem` avoided colliding with the `Notice` widget!). `tools/figma/export_components.mjs` keeps `tools/figma/design/components.json` synced (enforced by `tree_emitter_test.dart`).
- **Legacy Quarantine:** `lib/main.dart`, `lib/home_page.dart`, `lib/course.dart`, `lib/mastercourselist.dart`, `lib/sync.dart`, and `lib/features/settings/settings_page.dart` are never `dart format`ted — only tiny surgical hooks are allowed.

### Release Pipeline & Guardrails
- **Branch promotion:** `agent/<slug>-<date>` PR → **`pointer-dev`** (auto-deploys staging + rules) → **`pointer-beta`** (`/beta/`) → **`master`** (`/calculator/`) via `release.yml` (plus the immediate Beta+Prod hotfix workflow when needed).
- **CI gates on every PR (`check.yml`):** `flutter analyze` baseline ratchet, Dart tests, `test/rules` emulator tests, `server/` Vitest suite, `gitleaks` secret scan, `tools/fresh/check.mjs` (docs co-change + path existence), `tools/roadmap/check.mjs` (roadmap co-change / `Roadmap-Unaffected:` trailer), `gen --check`, and `ratchet.mjs`.
- **CODEOWNERS locks:** Protected paths (`server/`, `.github/`, `firestore.rules`, `tools/qa/`, etc.) never auto-merge — always reviewed and merged by you.
- **Mechanical Project #1 sync:** `roadmap-sync.yml` keeps GitHub Project #1 synced with `docs/roadmap.toml` / `docs/ROADMAP.md`.

---

## Chapter 8: Quota Headroom, Honest Limitations & What Plugs In Next

### Quota & Cost Summary

| Metric | Before Read Shield | Today (1,028 users) | Projected @ 5,000 DAU | Free Cap |
|---|---:|---:|---:|---:|
| Firestore reads/user/day | ~9–11 | **~2–3** | **~10k–15k/day** | 50,000/day |
| Firestore writes/user/day | ~1–1.5 | **~1–1.5** | **~5k–7.5k/day** | 20,000/day |
| D1 rows written/day | 0 | **~4k/day** | **~20k/day** | 100,000/day |
| D1 rows read/day | 0 | **~2k/day** | **~10k/day** | 5,000,000/day |
| Worker requests/day | ~3k/day | **~15k/day** | **~65k/day** | 100,000/day |
| PostHog US events/month | 0 | **~100k–300k/mo** | ~750k–1M/mo | 1,000,000/mo |
| **Monthly cost** | **\$0** | **\$0** | **\$0** | — |

### Honest Limitations & Open Debts (Worth Knowing Before Scaling)
1. **Sync conflict backup (`SYNC-01`):** When two devices conflict offline, the losing snapshot goes to `syncMeta['backup']`. Since `#303`/`#305`, `NoticeHost` shows a SnackBar offering **Restore mine**; restoring swaps the backup with the current data, so a second tap undoes the first.
2. **Minified web error class names:** In release Flutter web builds, JS/Wasm minifies class names, so `captureAnonymousErrors()` will mostly report `'Object'` until we add explicit error-code tags where needed (still zero PII!).
3. **7B Calendar view:** recorded by `userHabits.saveCalView` and read back on open (`readCalView`, `#303`).
4. **`schemes` payload size:** gzip plus overflow chunks (`#294`) keep a large term under the DO SQLite 2 MB/row limit; `&dept=` lets a client ask for one department.
5. **`POST /t` offline drop:** Events buffered while offline are dropped instead of retried later (prevents retry storms on flaky campus Wi-Fi).
6. **Audit polish:** the parked Worker and Controls nits were closed in `#294`.
7. **Safety nets still queued (Stage 3A):** Firebase App Check (Cloudflare Turnstile), automated Firestore snapshot backups + pre-deploy DB integrity tests. External PR `#213` is closed with credit: parallel Hive opens landed in `#304`, full `--wasm` is deferred.
8. **Staging vs. Prod:** The beta channel-loader fix (`#306`–`#308`) is live on `pointer-dev`, `pointer-beta` and `master`. Everything else from `#289` onward is on **staging (`pointer-dev`)** until a `release.yml` run; Worker changes from `#294` also need the owner to apply D1 `0002` before the Worker deploy.
9. **File size:** Wave 1 and Wave 2 splits (`#297`–`#311`) left no hand-written Dart file in `lib/` over 900 lines; `#312` cut direct Hive use outside `lib/core` to `lib/sync.dart`.

### Custom Free Domain Migration Checklist (Saved Note)
Whenever you attach a custom domain:
1. Add it to **Cloudflare Pages** and a Worker route (unlocks native edge caching on top of DO SQLite).
2. Add the new origin to `ALLOWED_ORIGINS` in [wrangler.toml](https://github.com/e-iotapi/Pointer/blob/pointer-dev/server/wrangler.toml) (keep `.pages.dev` during transition).
3. Add it to **Firebase Auth → Authorized domains**.
4. Update `PROD_POINTER_HEADS_URL` / `PROD_POINTER_LIVE_URL` GitHub Actions vars and redeploy.

### What Plugs Straight Into This Foundation Next
- **Elective Planner (next up!):** Reads Hive current semester + Worker `/timetable/<campus>.json` + Worker `/shared/reviews-index/<campus>` + **your already-live `GET /learn/tags/<campus>`** (`7C` `DEL`/`HUEL`/`OPEL`/`CORE` votes). Zero new backend needed!
- **Grade Curves (queued after Elective Planner):** Takes the next free D1 migration slot after `0002` (`HMAC(ANON_HMAC_SECRET, uid:campus:course_id:sem)` primary key, automatic de-identified submission, **no opt-out UI**, view-only UI, k-anonymity gated).
- **Pickable Colour Schemes (`#248`):** Drops straight into `tokens.g.dart` + System Dark/Light detection without touching screen logic.
