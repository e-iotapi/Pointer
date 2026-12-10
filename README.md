# Pointer

Know your CGPA before the ERP does.

Pointer is an academics manager for BITS Pilani students: grades and CGPA, marks, timetable, course reviews and resources, in one app that works offline. It is a Flutter web app on Firebase's free plan, with a small Cloudflare Worker.

**Use it:** https://pointer-bits-pilani.pages.dev/calculator/

## Campuses

Goa, Hyderabad, Pilani and Dubai. Sign-in is limited to BITS student accounts (`f`, `h` or `p` followed by digits, at a BITS campus domain), plus a short list of owners.

## What it does

| Area | What you get |
|---|---|
| Grades | Your course list laid out by discipline and batch, single or dual degree. SGPA and CGPA update as you set grades, with the NC, RC, W and GD rules. Plan with Actual, Expected and Compare views. Import past semesters from your ERP performance sheet; it is read on your device and not uploaded |
| Calendar | The campus timetable with your courses, exam weeks, and dated evaluatives from Marks |
| Marks | Quizzes, labs, midsem and compre with their parts and best-of-n rules, beside the class average |
| Reviews | Anonymous course reviews. A review stores no name or email |
| Resources | Handouts, notes and papers by course, kept by department presidents and course reps |
| Maintainers | Owners, admins, presidents and CRs publish the catalogue, timetable, averages and schemes, manage professors, links and reviews, and appoint roles with an audit log |

Everything is saved on the device first, then synced to your account.

## Channels

| Channel | Address | Branch | Data |
|---|---|---|---|
| Stable | `/calculator/` | `master` | production |
| Beta | `/beta/` | `pointer-beta` | production |
| Staging | https://pointer-staging.web.app | `pointer-dev` | test data |

Code moves `pointer-dev` to `pointer-beta` to `master` only through the `release` workflow.

## How it works

- Local first. Personal data lives in Hive (IndexedDB) and syncs as one document per user.
- Shared data is cached on the device and re-read only when its version marker moves. The budget is Firebase's Spark plan: 50,000 reads and 20,000 writes a day.
- `firestore.rules` is the backend. Roles are Firestore documents that the rules check on each request.
- The Cloudflare Worker in `server/` reads Firestore and serves version markers, the timetable and the calendar. It also pushes changes over a WebSocket. It never writes.

## Repository

| Path | Holds |
|---|---|
| `lib/` | the app: `app`, `features`, `admin` (loaded on demand), `shared` (widget kit), `core` |
| `server/` | the Worker |
| `firestore.rules`, `firestore.indexes.json` | the access rules and indexes |
| `landing/`, `functions/` | the landing page and one Pages Function |
| `test/`, `test_env/`, `tools/`, `agent_toolchains/`, `demo/` | tests, test data, tooling (`pointer-dev` only) |
| `docs/` | topic docs, glossary |
| `AGENTS.md` | the map for coding agents |

## Moving grades from the old site

1. Open the old site and press F12, then Console.
2. Paste `docs/export_from_old_site.js` and press Enter. The JSON is copied.
3. Sign in here, open Settings, then Import from old site, and paste it.

## Contributing and security

- Contributing: [CONTRIBUTING.md](CONTRIBUTING.md)
- Reporting a security problem: [SECURITY.md](SECURITY.md)

## Licence

Code: PolyForm Noncommercial License 1.0.0 ([LICENSE](LICENSE)). Commercial use needs written permission. The name "Pointer", the Tassel mark and the logos are reserved. Pointer began as a fork of CGPA_Calculator by Srijen Raja; the code that remains from it is under the Apache License 2.0 ([LICENSE-APACHE](LICENSE-APACHE), [NOTICE](NOTICE)).

Maintainer: Siddharth Mishra.
