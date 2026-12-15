#!/usr/bin/env bash
# Frees disk: lists what can be rebuilt (build output, packages, caches, debug logs), and deletes it with --yes.
#   tools/mac/clean.sh          what would go, with sizes
#   tools/mac/clean.sh --yes    delete it; tools/mac/setup.sh brings the packages back
# Only ever touches git-ignored paths from the list below.
set -euo pipefail
cd "$(dirname "$0")/../.."
found=()
while IFS= read -r p; do
  git check-ignore -q "$p" && found+=("$p")
done < <(
  for p in build .dart_tool .flutter-plugins-dependencies firestore-debug.log server/.wrangler tools/e2e/out/live; do [ ! -e "$p" ] || echo "$p"; done
  find test server tools agent_toolchains \( -name node_modules -o -name __pycache__ \) -type d -prune -print
)
[ ${#found[@]} -gt 0 ] || { echo "Nothing to clean."; exit 0; }
du -shc "${found[@]}"
if [ "${1:-}" = --yes ]; then rm -rf "${found[@]}"; echo "Deleted."; else echo "Nothing deleted. Run with --yes to delete these."; fi
