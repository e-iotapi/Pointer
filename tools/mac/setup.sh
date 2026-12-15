#!/usr/bin/env bash
# Sets up this Mac for Pointer; safe to run again. Versions come from pointer.toml [toolchain].
#   tools/mac/setup.sh
# Needs Homebrew and Java 21 (both ask for your password, so they are not installed here).
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"
pin() { sed -n "s/^$1 = \"\([^\"]*\)\".*/\1/p" pointer.toml | head -1; }
say() { printf '\n== %s\n' "$*"; }
need() { echo "Missing: $1. Run: $2" >&2; exit 1; }

command -v brew >/dev/null || need Homebrew 'see https://brew.sh'
/usr/libexec/java_home -v "$(pin java)" >/dev/null 2>&1 || need "Java $(pin java)" "brew install --cask temurin@$(pin java)"

say "Homebrew tools"
for f in "node@$(pin node)" gh firebase-cli; do brew list --versions "$f" || brew install "$f"; done

say "Flutter $(pin flutter)"
F="$HOME/development/flutter"
[ -d "$F" ] || git clone -q --depth 1 -b "$(pin flutter)" https://github.com/flutter/flutter.git "$F"
if [ "$(git -C "$F" describe --tags --exact-match 2>/dev/null)" != "$(pin flutter)" ]; then
  git -C "$F" fetch -q --depth 1 origin tag "$(pin flutter)" && git -C "$F" checkout -q "$(pin flutter)"
fi

say "Python for the tools"
V="$HOME/.local/share/pointer/venv"
if [ ! -x "$V/bin/python3" ]; then
  P=""
  for v in 3.14 3.13 3.12 3.11; do P="$(command -v "python$v" || true)"; [ -z "$P" ] || break; done
  [ -n "$P" ] || { brew install python@3.12; P="$(brew --prefix)/bin/python3.12"; }
  "$P" -m venv "$V"
fi
"$V/bin/pip" install -q --disable-pip-version-check pillow numpy fonttools brotli

. tools/mac/env.sh
say "Project packages"
flutter pub get
for d in test/rules server tools/test_env tools/e2e; do (cd "$d" && npm ci --no-fund --no-audit); done
(cd tools/e2e && npx playwright install chromium)
firebase setup:emulators:firestore

say "Doctor"
node tools/qa/doctor.mjs --fix
case "$(type -p node)" in "$(brew --prefix)/opt/node@"*) ;; *) echo "warning: node is $(type -p node)" ;; esac
cat <<T

Done. In each new terminal: . tools/mac/env.sh
To do that by itself whenever you enter the repo, add this to ~/.zshrc:

_pointer_env() { case "\$PWD/" in "$ROOT/"*) [ ! -f "$ROOT/tools/mac/env.sh" ] || . "$ROOT/tools/mac/env.sh" ;; esac }
autoload -Uz add-zsh-hook; add-zsh-hook chpwd _pointer_env; _pointer_env
T
