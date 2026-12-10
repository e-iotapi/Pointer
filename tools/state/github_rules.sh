#!/usr/bin/env bash
# Branch rulesets + auto-merge for the repo. DEFAULT IS DRY-RUN: prints the JSON it would send.
# `--apply` sends it (needs `gh` auth as a repo admin). Re-running --apply creates duplicates:
# delete old rulesets first (gh api repos/O/R/rulesets).
set -euo pipefail
APPLY=0; [ "${1:-}" = "--apply" ] && APPLY=1
REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner)

# Bypass: repository admin role only (actor_id 5 = Repository admin role; check it in the UI after --apply).
# bypass_mode pull_request: an admin may merge a blocked PR, but never push straight to these branches.
BYPASS='[{"actor_id":5,"actor_type":"RepositoryRole","bypass_mode":"pull_request"}]'

# pointer-dev: PR required (0 approvals: the push-time check on the merged commit gates staging, and strict
# status checks would strand auto-merge PRs, so strict stays off; but code owners must review, so locked paths need the owner),
# required check `check` (job in check.yml, runs on pull_request into pointer-dev), no force-push/deletion.
DEV=$(cat <<JSON
{"name":"pointer-dev","target":"branch","enforcement":"active",
 "conditions":{"ref_name":{"include":["refs/heads/pointer-dev"],"exclude":[]}},
 "bypass_actors":$BYPASS,
 "rules":[
  {"type":"pull_request","parameters":{"required_approving_review_count":0,"dismiss_stale_reviews_on_push":false,"require_code_owner_review":true,"require_last_push_approval":false,"required_review_thread_resolution":false}},
  {"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":false,"required_status_checks":[{"context":"check"}]}},
  {"type":"non_fast_forward"},{"type":"deletion"}]}
JSON
)

# pointer-beta and master: PR + 1 approval + code owner review, no force-push/deletion. NO required status checks:
# release PRs come from release.yml, which runs its checks before opening the PR; a required check
# that never runs on those PRs would block them forever.
REL=$(cat <<JSON
{"name":"release-branches","target":"branch","enforcement":"active",
 "conditions":{"ref_name":{"include":["refs/heads/pointer-beta","refs/heads/master"],"exclude":[]}},
 "bypass_actors":$BYPASS,
 "rules":[
  {"type":"pull_request","parameters":{"required_approving_review_count":1,"dismiss_stale_reviews_on_push":false,"require_code_owner_review":true,"require_last_push_approval":false,"required_review_thread_resolution":false}},
  {"type":"non_fast_forward"},{"type":"deletion"}]}
JSON
)

if [ $APPLY = 0 ]; then
  echo "# dry run for $REPO (use --apply to send)"
  echo "# POST repos/$REPO/rulesets"; echo "$DEV"
  echo "# POST repos/$REPO/rulesets"; echo "$REL"
  echo "# PATCH repos/$REPO  {\"allow_auto_merge\":true}"
  exit 0
fi
echo "$DEV" | gh api -X POST "repos/$REPO/rulesets" --input -
echo "$REL" | gh api -X POST "repos/$REPO/rulesets" --input -
gh api -X PATCH "repos/$REPO" -F allow_auto_merge=true
