# Break tests

Tests that try to make Pointer fail for every kind of user. Findings: `bugs/bug_tracker.md` (BRK-n, not committed).

| What | File | Run |
|---|---|---|
| Persona matrix (1,298 people: 4 campuses x role x grant state x activity, multi-role, owners, faculty, non-BITS) | `personas.mjs`, built on the fly (Dart runs it with `--print`) | `node test/break/personas.mjs` writes `personas.json`, a git-ignored copy to read |
| Roles load right, `may`/`reach` match `contracts/capabilities.json`, every router redirect | `reachability_test.dart` | `flutter test test/break/reachability_test.dart` |
| Damaged, old-format, extreme data | `hostile_test.dart` | `flutter test test/break/hostile_test.dart` |
| Rules on the emulator, 23 probes x persona, expected answers from the Dart run | `rules_personas.test.mjs` | needs `build/break/ui_may.json` from the reachability test |
| Staging/local e2e with `?as=` | `tools/e2e/break/routes.spec.mjs` | `cd tools/e2e && E2E_BASE_URL=https://pointer-staging.web.app npx playwright test -c break.config.mjs` |
| All of the above but e2e | `run.sh` | `bash test/break/run.sh` |

Known findings are hidden unless `BREAK_STRICT=true` (Dart: `--dart-define=BREAK_STRICT=true`), so the suite is green until one regresses.
`run.sh` links `test/break/node_modules` to `../rules/node_modules` when missing (the link is gitignored).
When `tools/prod_mirror/synth.mjs` lands, map its personas onto the shape in `personas.mjs` and regenerate.
