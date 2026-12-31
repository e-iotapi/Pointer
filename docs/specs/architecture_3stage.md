# Pointer 3-Lane Architecture & 3-Stage Implementation Spec

> **Status:** Approved design record (2026-12-27). Stage 1 and Stage 2 are built and merged on `pointer-dev` (`#289`–`#294`, hardening `#303`/`#305`), as of `origin/pointer-dev` `979323b8`, which also has `#313`–`#315` and the `#321` testing layer and Staging Sentinel; beta and production get them through `release.yml`. Open, not merged: pre-beta PRs `#322`–`#324` and Infra Phase 1 PRs `#326`–`#328`. Stage 3 is open. How it works today: [architecture_readthrough.md](architecture_readthrough.md).  
> **Scale baseline:** 1,028 users (Spark hard limits: 50k reads / 20k writes / 20k deletes per day)  
> **Locked owner decisions:** `1B` cleanup · `2A` D1 + PostHog proxy (+ optional landing analytics) · `3A` Full Read Shield in DO `ctx.storage` + DO SQLite `inbox` counter · `7A–7D` Learning Behaviors · **Elective Planner** ASAP after architecture · **Grade Curves** queued after (automatic de-identified HMAC submission, **no opt-out UI**, view-only UI) · **Custom free domain** migration noted

---

## 1. Provisioned Cloudflare Resources (APAC)

| Environment | D1 Database Name | `database_id` | Worker Name |
|---|---|---|---|
| **Production** | `pointer-data` | `4d2c8abe-01bd-4fb2-88b6-34d87bfdddc2` | `pointer-heads` |
| **Staging** | `pointer-data-staging` | `4b9c7e80-bdb5-49a1-ac81-1ef844fd0903` | `pointer-heads-staging` |

Worker secrets live outside git and are set by the owner from `server/` with `npx wrangler secret put <NAME>` (`--env=""` for production, `--env staging` for staging): `ANON_HMAC_SECRET` (a fresh random value per environment) and `POSTHOG_API_KEY`.

---

## 2. Target 3-Lane Architecture

```mermaid
flowchart TD
  Client["Flutter Web App (Hive Local-First + Service Worker)"]
  Landing["Public Landing (landing/index.html + optional CF Web Analytics / GA4)"]

  subgraph L1["Lane 1: Auth, Personal & Audited Staff Writes (Firebase Spark)"]
    Auth["Firebase Auth (BITS domains + owners)"]
    FS["Firestore + firestore.rules (users/{uid}, audit/, heads/{campus}, grants/, notices/, resources/, reviews/, schemes/)"]
  end

  subgraph L2["Lane 2: Read Shield & Live Push (Cloudflare Worker pointer-heads)"]
    Edge["Worker Routes (/heads, /timetable, /calendar, /shared/*)"]
    DO["CampusHub Durable Object (ctx.storage JSON blobs + SQLite users/roles/inbox counters + WebSocket)"]
  end

  subgraph L3["Lane 3: Telemetry, Learning & Crowd Data (Cloudflare D1)"]
    D1["D1 SQLite (pointer-data / pointer-data-staging: 5M reads, 100k writes/day free)"]
    PH["PostHog Cloud Proxy (1M events/mo free, zero ad-blocker loss)"]
  end

  Client -->|"Sign-in + personal sync + staff writes"| L1
  Client -->|"GET /shared/* + WS /live/<campus>"| L2
  Client -->|"POST /t + POST /learn/tags + GET /learn/defaults"| L3
  DO -->|"1 Firestore read per moved marker"| FS
  Edge --> DO
  L3 -->|"ctx.waitUntil batch forward"| PH
  Landing -.->|"Optional traffic stats"| PH
```

### Flutter Modular Plug-In Walls (Why New Features Don't Break Old Ones)
- **`FeatureModule`** (`lib/app/module.dart`): New features register their own routes, More cards, Settings rows, and prefetch jobs.
- **`CapabilityDoor`** (`lib/core/roles/capabilities.dart`): One table maps every permission → its Controls tile/route and `Open Pointer as` lens.
- **`tokens.g.dart` & `*.style.g.dart`** (Figma codegen): Colour schemes & dark/light detection swap tokens cleanly without touching screen logic.
- **Legacy quarantine:** `lib/main.dart`, `lib/home_page.dart`, `lib/course.dart`, `lib/mastercourselist.dart`, `lib/sync.dart`, `lib/features/settings/settings_page.dart` stay untouched except surgical 1-line hooks (e.g. `NoticeHost` in `main.dart`).

---

## 3. Quota Budget (Spark + Cloudflare Free Tiers)

| Metric | Today (1,028 users) | After Stage 1 + 2 (1,028 users) | Projected at 5,000 DAU | Free Limit |
|---|---:|---:|---:|---:|
| Firestore reads/user/day | ~9–11 | **~2–3** | **~10k–15k/day** | 50,000/day |
| Firestore writes/user/day | ~1–1.5 | **~1–1.5** | **~5k–7.5k/day** | 20,000/day |
| D1 writes/day (telemetry + tags) | 0 | **~4k/day** | **~20k/day** | 100,000/day |
| D1 reads/day (rollups + defaults) | 0 | **~2k/day** | **~10k/day** | 5,000,000/day |
| Worker requests/day | ~3k/day | **~15k/day** | **~65k/day** | 100,000/day |
| PostHog events/month | 0 | **~150k–400k/mo** | ~750k–1M/mo | 1,000,000/mo |

> [!TIP]
> **Why `ctx.storage` fixes a hidden bug:** On `workers.dev`, Cloudflare's HTTP edge cache (`caches.default`) is a no-op across isolates. Storing marker-keyed JSON blobs inside `CampusHub` Durable Object `ctx.storage` makes caching **100% persistent** today on `workers.dev` **and** keeps working seamlessly if you move to a custom domain later.

---

## 4. Stage 1 — Unified Cloudflare Read Shield + D1 Telemetry + Learning (`7A–7D`)

### PR 1A: Worker Backend (`server/` — CODEOWNERS-locked)
- **Owner actions after PR 1A merges:**
  1. `npx wrangler d1 migrations apply pointer-data-staging --env staging --remote`
  2. `npx wrangler d1 migrations apply pointer-data --env="" --remote`
  3. `npx wrangler deploy --env staging` (verify on staging first), then `npx wrangler deploy --env=""`

#### `server/wrangler.toml` changes
- Bind D1 database as **`DB`** in both top-level (`pointer-data`, `4d2c8abe-01bd-4fb2-88b6-34d87bfdddc2`) and `[env.staging]` (`pointer-data-staging`, `4b9c7e80-bdb5-49a1-ac81-1ef844fd0903`).
- Add `POSTHOG_HOST = "https://us.i.posthog.com"` (adjustable to EU if your PostHog org is EU).
- Secrets (already outside git): `ANON_HMAC_SECRET`, `POSTHOG_API_KEY`.

#### `server/migrations/0001_init.sql`
```sql
-- Daily rollup counters (powers Owner Analytics with 1 SQL query)
CREATE TABLE IF NOT EXISTS telemetry_daily (
  day TEXT NOT NULL,            -- YYYY-MM-DD (IST)
  campus TEXT NOT NULL,         -- goa | hyderabad | pilani
  event TEXT NOT NULL,          -- screen_view | action | funnel | error | perf
  name TEXT NOT NULL,           -- e.g. marks_opened, erp_import_ok
  count INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, campus, event, name)
);

-- Raw pseudonymous events (90-day TTL pruned on daily rollup / alarm)
CREATE TABLE IF NOT EXISTS telemetry_events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ts INTEGER NOT NULL,          -- epoch ms
  day TEXT NOT NULL,
  anon_id TEXT NOT NULL,        -- HMAC-SHA256(ANON_HMAC_SECRET, uid + ':' + day)
  campus TEXT NOT NULL,
  batch TEXT,                   -- e.g. 2024 (optional, non-identifying)
  prog TEXT,                    -- e.g. A7 (optional)
  app_channel TEXT,             -- stable | beta | staging
  platform TEXT,                -- ios | android | desktop | pwa
  event TEXT NOT NULL,
  name TEXT NOT NULL,
  props TEXT                    -- scrubbed JSON <= 512 bytes (no emails/UIDs/grades)
);
CREATE INDEX IF NOT EXISTS idx_te_day ON telemetry_events(day);
CREATE INDEX IF NOT EXISTS idx_te_name ON telemetry_events(name, day);

-- 7C: Crowd-sourced DEL/OPEL/HUEL/CORE tags (1 vote per student per course)
CREATE TABLE IF NOT EXISTS learned_course_tags (
  voter_hash TEXT NOT NULL,     -- HMAC-SHA256(ANON_HMAC_SECRET, uid + ':' + campus + ':' + course_id)
  campus TEXT NOT NULL,
  course_id TEXT NOT NULL,
  tag TEXT NOT NULL,            -- CORE | DEL | HUEL | OPEL
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (voter_hash)
);
CREATE INDEX IF NOT EXISTS idx_lct_course ON learned_course_tags(campus, course_id);

-- 7D: Campus-wide cold-start defaults computed from telemetry_daily
CREATE TABLE IF NOT EXISTS cold_start_defaults (
  campus TEXT PRIMARY KEY,
  payload TEXT NOT NULL,        -- JSON: top modules, prefetch order, popular calendar mode
  updated_at INTEGER NOT NULL
);

-- Future migration slots (NOT created in 0001):
-- grade curves      -> anonymized grade curves (no opt-out UI, view-only UI, k-anonymity)
-- polls, push, logs -> polls/votes, Web Push subscriptions, pointer-logs
```

> **Update (Wave A):** slot `0003` is `server/migrations/0003_drop_idx_te_name.sql`: no query uses `idx_te_name`.
>
> **Update (`#294`):** slot `0002` is now `server/migrations/0002_course_tags_per_degree.sql` (additive `prog` column on `learned_course_tags`, per-degree 7C tags, 180-day recency window). Grade curves and polls/push/logs take the next free numbers. The owner applies each migration to staging and production before the matching `wrangler deploy`.

#### New/Updated Worker Modules (`server/src/`)
1. **`auth.ts`** — Shared `verifyStudent(req, env)` helper extracting Bearer token (or WS subprotocol), calling `verifyIdToken`, checking `emailVerified` + BITS domain or `OWNER_EMAILS`.
2. **`shared_cache.ts`** — Reusable marker-keyed cache backed by **`CampusHub` DO `ctx.storage`** (with isolate memo + `ETag`/`304`):
   - `GET /shared/notices/<campus>` (keyed by `heads/<campus>.v.notices`)
   - `GET /shared/resources/<campus>` (keyed by `v.resources`)
   - `GET /shared/leaderboard/<campus>` (keyed by `v.leaderboard`)
   - `GET /shared/reviews-index/<campus>` (keyed by `v.reviews`)
   - `GET /shared/schemes/<campus>` (keyed by `v.offerings` / per-term marker; optional `?term=`)
   - Requires verified BITS student of that campus (or owner/admin). Stays **under 10 ms CPU** per hit; returns `502` on upstream failure so clients cleanly fall back to Hive cache / Firestore.
3. **`hub.ts`** — Add `inbox` SQLite table (`email TEXT PRIMARY KEY, v INTEGER NOT NULL DEFAULT 0`), expose `inbox` counter in `hello` & live push frames, and add rate-limited `pokeInbox` frame (`250 ms/socket`, `30/hr/sender` mirroring `pokeUser`).
4. **`telemetry.ts`**:
   - `POST /t` (verified student, max 30 events, max 16 KB body, strict allowlist of event types & key names, rejects/strips email/UID/grade keys): inserts batch into `telemetry_events`, upserts `telemetry_daily`, and `ctx.waitUntil` forwards transformed events to `${env.POSTHOG_HOST}/batch/` when `POSTHOG_API_KEY` is present.
   - `POST /learn/tags` (verified student): upserts `{ campus, course_id, tag }` keyed by `HMAC(secret, uid:campus:course_id)`.
   - `GET /learn/tags/<campus>` (cached in DO `ctx.storage` 6h): returns aggregated `{ course_id: { CORE, DEL, HUEL, OPEL, total } }` for **Elective Planner**.
   - `GET /learn/defaults/<campus>` (cached in DO `ctx.storage` 24h): returns cold-start prefetch/UI defaults.
   - `GET /analytics/summary?days=30&campus=` (**owner only**): returns `telemetry_daily` rollups + top funnels/screens/errors/perf for Pointer's Owner Analytics view.
5. **Vitest tests (`server/test/`):** Cover every endpoint, auth denials, cross-campus rejections, DO `ctx.storage` hit/miss/marker invalidation, `inbox` counter/poke rate limits, D1 SQL rollups, HMAC uniqueness & zero PII storage, and mocked PostHog batch forward.

### PR 1B: Flutter Client (`lib/` — Unlocked)
1. **`lib/core/shared_feed/shared_feed.dart`:** Generic Worker-first fetcher reusing `POINTER_HEADS_URL` with automatic fallback to existing `sharedCache` / Firestore when Worker URL is unset or fails (never stampedes Firestore on transient errors). Wire into **Resources**, **Leaderboard**, **Reviews index**, and **Offerings/Schemes**.
2. **`lib/core/telemetry/`:**
   - `telemetry.dart`: in-memory ring buffer (max 30 events), flushes every 60s or on `visibilitychange` (via `sendBeacon` / `fetch keepalive`), drops silently when offline, **0 Firebase reads/writes**.
   - Hooks: `ScreenObserver` (screen views + dwell), key funnels (`sign_in`, `degree_setup`, `erp_import`, `first_mark`, `review_submitted`, `elective_filter`, `beta_toggle`), perf timings (first frame, tier load), error counts.
   - Privacy: sends only campus, batch year, programme code, channel, platform, and pseudonymous server-salted `anon_id` — **never** email, name, UID, marks, or grades.
3. **`lib/core/usage/user_habits.dart` (`7A–7D`):**
   - **7A (Adaptive Prefetch):** Skips prefetching modules with near-zero `ScreenScore` for returning users so even fewer reads happen.
   - **7B (Personal UI Habits):** Stores preferred Calendar mode/filters & top-opened courses in `deviceBox` (bubbles favorites first).
   - **7C (Learned Course Tags):** Sends user's classified `CORE`/`DEL`/`HUEL`/`OPEL` course tags (de-identified via Worker HMAC) to `POST /learn/tags`.
   - **7D (Cold-Start Defaults):** New devices fetch `GET /learn/defaults/<campus>` once to initialize smart prefetch order & defaults.
4. **Owner Site Analytics (`lib/admin/admin_home.dart`):** Merge Worker `GET /analytics/summary` rows (feature usage, funnels, errors, device split) cleanly alongside existing `PeopleCounts`.
5. **Landing Page (`landing/index.html` — optional):** Add lightweight **Cloudflare Web Analytics** beacon (0 cookies, 0 KB weight) for public visitor/referral counts.

---

## 5. Stage 2 — In-App Broadcast & Per-User Notices (`0 Firebase Reads`)

### PR 2A: Notices Core + Startup Pop-Up + Contributor Inbox (Unlocked)
- **`lib/core/notices/notice.dart`** (pure Dart): `NoticeKind`, `NoticeButton`, `Notice`, tolerant `fromMap`/`toMap`, `showsNotice` (dual-degree aware), `safeNoticeButton` (strict `^/` or `https://`).
- **`lib/core/notices/notice_store.dart`**:
  - `broadcast(campus)`: reads Worker `GET /shared/notices/<campus>` keyed by `heads/<campus>.v.notices` (**0 Firestore reads**!), falls back to local `sharedCache`.
  - `inbox({force})`: reads Firestore `inbox/{me}/items` **only** when DO SQLite `inbox` counter moved (or `force: true` on opening Contribute/Pending) — **0 reads/day for non-applicants**!
  - `post()` / `remove()`: 1 atomic Firestore batch per campus (audited + `pathBumped('notices')` + live `poke`).
  - `stageToUser()`: called inside `ContributorStore.approve`, `decline`, and `revoke(g, reason:)` (using exact `auditId` + `ref` per `17_notices.rules`) and sends `pokeInbox`.
- **`lib/core/notices/notice_feed.dart`**: unseen filter in existing `deviceBox` (`notice.seen`, `notice.inboxAt`), no new Hive box, max **3** pop-ups (inbox first, then newest).
- **`lib/shared/widgets/notice_popup.dart`**: reusable `NoticePopup` + `showNoticePopup` built strictly on `AppDialog` + `TagBadge` (`NEWS`, `UPDATE`, `ALERT`, `NOTICE`).
- **`lib/app/notice_host.dart`**: 1-line wrap in `lib/main.dart`; shows up to 3 unseen notices **1.5s after first frame**, once per app open, barrier tap = Dismiss.
- Optional short **Reason** field in admin contributor revoke dialog.

### PR 2B: Controls › Notices + `CapabilityDoor.notices` + Custom `noticeDepts` + `onDeptHome` Fix (Unlocked)
- **`lib/admin/notices.dart`** (`/admin/notices`): compose form (Title 60, Message 400, To campus/dept scoped to caller, Kind, Duration `1w/2w/1m/3m`, optional button, preview, confirm) + Posted list with `Remove`.
- Flip `Capability.postNotices` from `unbuilt` → **`CapabilityDoor.notices`** (**27/27 permissions mapped to real UI!**).
- Owner-only **`noticeDepts`** department picker inside **Controls › Roles** when `Post notices` is ticked on a custom role.
- **1-line fix from PR #273 audit:** Add `courseStructures`, `mergeProfessors`, and `readAuditAndRoster` to `onDeptHome` so single-cap dept custom roles never bounce Home on `By department`.

---

## 6. Stage 3 — Product Wave & Production Hardening

### 3A: Safety Nets (Can run in parallel with Stage 2!)
- **Firebase App Check via Cloudflare Turnstile** (blocks automated scripts/quota burn).
- **Automated Snapshot Backups + Restore Drill** & **Pre-Deploy DB Integrity Tests**.
- **External PR #213** (Wasm + parallel Hive opens): closed with credit; its safe Dart wins (parallel `Sync.openBoxes()`) landed in `#304`, full `--wasm` is deferred. Resolve bot PRs `#274`/`#275` (`setup-node`, `wrangler`).

### 3B: High-Impact Features (Spec'd right after Stage 1)
1. **Elective Planner (TOP PRIORITY after Architecture):**
   - Reads current semester courses from Hive + published campus timetable + Reviews ratings + **`GET /learn/tags/<campus>`** (DEL/HUEL/OPEL/CORE from `7C`!).
   - Filters to **zero-clash electives** (lecture/tut/lab/midsem/compre), supports category/search/no-8-AM/free-day/min-rating filters, shows ratings + 1-tap Reviews link.
2. **Grade Curves (Queued after Elective Planner):**
   - D1 migration (next free slot after `0002`): `grade_curve_points(point_hash PRIMARY KEY, campus, course_id, sem, prof, marks_pct, grade, updated_at)`.
   - `point_hash = HMAC-SHA256(ANON_HMAC_SECRET, uid + ':' + campus + ':' + course_id + ':' + sem)` — zero email/UID ever stored, 1 point per student per course-semester.
   - **Owner rule locked:** Automatic de-identified contribution; **no opt-out UI** — students only see **"View Grade Curves"** (gated by k-anonymity minimum sample size, finalized during Grade Curves spec).
3. **Pickable Styles & Colour Schemes (`#248`):** Plugs directly into `tokens.g.dart` + System Dark/Light mode detection.

---

## 7. Custom Free Domain Cutover Note
Whenever you attach a custom free domain (e.g. `pointer.yourdomain.tld`):
1. Add the custom domain to **Cloudflare Pages** and a Worker route (e.g. `api.yourdomain.tld/*`) — this also enables Cloudflare's native HTTP edge cache on top of DO `ctx.storage`.
2. Update `ALLOWED_ORIGINS` in `server/wrangler.toml` (keeping the old `.pages.dev` origin during transition).
3. Add the new domain to **Firebase Auth → Authorized domains**.
4. Update `PROD_POINTER_HEADS_URL` / `PROD_POINTER_LIVE_URL` GitHub Actions vars and redeploy `deploy.yml` (with a 301 redirect from the old URL if desired).

---

## 8. `/swarm` Execution Plan & Parallel Lanes

| Stage | Lane / PR | Owner | Locked? | Depends On |
|---|---|---|---|---|
| **Stage 1** | **PR 1A:** Worker Read Shield (DO `ctx.storage`) + `inbox` counter + D1 `0001_init.sql` + Telemetry/PostHog + `/learn/*` | Claude Opus + Gemini Auditor | **Yes (`server/`)** | Two D1 DBs (done!) + secrets set |
| **Stage 1** | **PR 1B:** Flutter `SharedFeed` + `Telemetry` + `UserHabits (7A–7D)` + Owner Analytics upgrade | Claude Opus + Gemini Auditor | No (auto-merge) | PR 1A deployed to staging |
| **Stage 2** | **PR 2A:** Notices Core + `NoticePopup` + `NoticeHost` + Contributor Inbox + revoke reason | Claude Opus + Gemini Auditor | No (auto-merge) | PR 1A contract |
| **Stage 2** | **PR 2B:** Controls › Notices + `CapabilityDoor.notices` + `noticeDepts` + `onDeptHome` fix | Claude Opus + Gemini Auditor | No (auto-merge) | PR 2A |
| **Stage 3** | **PR 3A:** App Check (Turnstile) + Backups/Integrity + PR #213 audit | Parallel swarm lanes | Mixed | Stage 1 live |
| **Stage 3** | **PR 3B:** **Elective Planner** (uses `learned_course_tags`!) → **Grade Curves** → **Colour Schemes** | Parallel swarm lanes | No | Stage 1 (`7C` tags) |

**Mandatory Gates on Every PR:**
- No private tracker paths or security findings in tracked files, zero AI co-author lines, `pubspec.lock` untouched.
- Full `flutter analyze`, `flutter test` (incl. `tree_emitter_test.dart` & `components.json`), `server/` Vitest suite, `roadmap`/`fresh`/`config` checks, and `ui_check` on touched screens.
- Independent read-only audit before merge; `--auto --squash` only on unlocked `APPROVED` PRs.
