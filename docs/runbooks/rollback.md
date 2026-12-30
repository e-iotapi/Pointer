# Rollback runbook

Owner-run. An agent may prepare the commands and run the drill (section 4), never sections 1 to 3. Production: Pages project `pointer-bits-pilani`, Firebase project `cgpa-calculator-fb90c` (alias `default`), Worker `pointer-heads`. Background: `docs/topics/06_release_and_deploy.md`.

Roll back only the part that broke. If several did: site first, then the Worker, then rules, so no app is left calling a backend that refuses it. Data changes are additive, so an older app reads newer data; never "roll back" data to fix an app bug.

## 1. Site (`/calculator/` and `/beta/`)

Both channels are one Pages deployment: a dashboard rollback moves both. **It does not last.** `deploy.yml` rebuilds both channels from the heads of `master` and `pointer-beta`, so the next push to either, or a manual run, puts the bad build back (debt: REL-08).

1. Freeze deploys: `gh workflow disable deploy.yml`.
2. Cloudflare dashboard, Workers & Pages, `pointer-bits-pilani`, Deployments: pick the last good production deployment, "Rollback to this deployment".
3. Check: `/calculator/version.json` and `/beta/version.json` show the old build, and the app loads signed in.
4. Fix the branch. Branch off the bad one (`master` or `pointer-beta`), `git revert -m 1 <release merge commit>`, open a PR into it and merge.
5. Unfreeze: `gh workflow enable deploy.yml`, then `gh workflow run deploy.yml --ref master`. Merges made while it was disabled do not deploy by themselves. Check again: both channels load, and the bug is gone.
6. Fix the bug on `pointer-dev` too: a release replaces the whole tree, so the revert is lost and the bug returns otherwise. After a revert on `pointer-beta`, release to beta again before `master`, or the `gate` job fails its tree check.

## 2. Firestore rules and indexes

Rules are shared by beta and stable: check that both apps work with the older ones. Collections added since are unreadable under them.

- Fastest: Firebase console, Firestore, Rules, history: pick the last good version and publish it.
- From git, in a separate checkout so nothing else is deployed:

  ```sh
  git worktree add /tmp/ptr-rollback <good commit> && cd /tmp/ptr-rollback
  (cd test/rules && npm install && npm test)   # a pointer-dev commit; master has no tests
  firebase deploy --only firestore:rules --project default
  ```
- Check: the console shows the new version; a student can read reviews and sync. Open listeners can take about 10 minutes to pick rules up.
- Then revert the rules on `pointer-dev` (the parts in `firestore/rules/`, then `node tools/rules/build.mjs`), or the next deploy brings them back.
- **Indexes:** leave them. An extra index breaks nothing; a deleted one makes its queries fail until it is rebuilt. If one is missing, redeploy with `firebase deploy --only firestore:indexes --project default`, answer No to any offer to delete, and never pass `--force`.

## 3. Worker (`pointer-heads`)

1. `cd server && npx wrangler deployments list`, then `npx wrangler rollback <version id>`. No `--env` means production.
2. Check: `curl <worker>/heads/goa` answers, and the error rate in the dashboard falls.
3. Revert on `pointer-dev`: the next `wrangler deploy` ships whatever is checked out.

- A rollback restores code and settings, not data: D1 migrations stay applied (they are additive, so the older code still runs).
- Cloudflare refuses to go back past a Durable Object migration (`[[migrations]]` in `server/wrangler.toml`). Revert the code and deploy forward instead.
- If no version works, run without the Worker: `gh variable delete` both `PROD_POINTER_HEADS_URL` and `PROD_POINTER_LIVE_URL` (note the values first), then run `deploy.yml`. The app reads heads from Firestore, which costs reads.

## 4. Restore drill (emulator only)

`tools/backup/verify_and_restore.mjs` proves an export can be read and restored. It refuses to run without a local `FIRESTORE_EMULATOR_HOST` and a `demo-` project. There is no tool for restoring production; that is a decision for the owner. Exports are real data: keep them outside the repo or in `sensitive_data_NO_COMMIT/`.

```sh
(cd tools/prod_mirror && npm install)                                          # once
firebase emulators:start --only firestore --project demo-restore-drill         # in another terminal
export FIRESTORE_EMULATOR_HOST=127.0.0.1:8085
node tools/backup/verify_and_restore.mjs verify <export>
node tools/backup/verify_and_restore.mjs restore <export> --project demo-restore-drill   # wipes that project first
node tools/prod_mirror/export.mjs --project demo-restore-drill --no-auth --out <empty dir>
node tools/backup/verify_and_restore.mjs diff <export> <empty dir>
```

Pass: `diff` shows the same count on both sides of every line. It compares counts, not contents. Auth users are not restored.

Before a risky deploy, take an export (`tools/prod_mirror/README.md`, step 1) and `diff` it against the previous one: a missing collection or a drop of more than 20% exits 1. Pass `--allow-drop` only when the drop is intended.
