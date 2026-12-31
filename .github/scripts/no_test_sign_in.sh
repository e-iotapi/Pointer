#!/usr/bin/env bash
# Fails when a web build contains the test sign-in (lib/core/env/test_sign_in.dart), which a
# production build must drop: bash .github/scripts/no_test_sign_in.sh build/web
# Reads main.dart.js and every deferred part. The marks are text the test sign-in needs whatever
# its password is: account keys and the test domain (test_env/accounts.json) and its own messages.
set -euo pipefail
dir=${1:?usage: no_test_sign_in.sh <build/web>}
[ -s "$dir/main.dart.js" ] || { echo "no_test_sign_in: $dir/main.dart.js is missing or empty" >&2; exit 2; }
marks=('pointer-test-only' '@pointer.test' 'student_full' 'president_expired' 'electiveContributor' '[Pointer test]' 'Test sign-in refused')
args=()
for m in "${marks[@]}"; do args+=(-e "$m"); done
found=$(find "$dir" -name 'main.dart.js*' ! -name '*.map' -type f -exec grep -oHF "${args[@]}" {} + | sort -u || true)
if [ -n "$found" ]; then
  echo "Test-only sign-in leaked into a production build:" >&2
  echo "$found" >&2
  exit 1
fi
echo "no_test_sign_in: ok ($(find "$dir" -name 'main.dart.js*' ! -name '*.map' -type f | wc -l | tr -d ' ') files)"
