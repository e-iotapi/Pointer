# Puts Pointer's pinned tools first on PATH, for this shell only (bash or zsh):
#   . tools/mac/env.sh
# Flutter, Node 22, and a Python with tomllib, pillow, numpy and fonttools, all placed by tools/mac/setup.sh.
_pointer_path="$HOME/.local/share/pointer/venv/bin:$HOME/development/flutter/bin:$HOME/.pub-cache/bin:${HOMEBREW_PREFIX:-/opt/homebrew}/opt/node@22/bin"
case "$PATH" in "$_pointer_path":*) ;; *) export PATH="$_pointer_path:$PATH" ;; esac
unset _pointer_path
