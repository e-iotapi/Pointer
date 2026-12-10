#!/usr/bin/env bash
# Appends one deploy record to tools/state/deploys.jsonl.  Usage: record-deploy.sh <env> <what> <ref>
#   e.g. record-deploy.sh prod rules 3f2a9c1      (env: prod|beta|stable|staging; what: rules|indexes|worker|site)
set -euo pipefail
[ $# -eq 3 ] || { sed -n '2,3p' "$0" >&2; exit 2; }
python3 -c 'import json,sys,datetime; print(json.dumps({"env":sys.argv[1],"what":sys.argv[2],"ref":sys.argv[3],"at":datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")}))' "$1" "$2" "$3" >> "$(dirname "$0")/deploys.jsonl"
