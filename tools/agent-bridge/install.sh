#!/usr/bin/env bash
# Install agent-bridge tools and the agy audit-bridge skill into ~/.local and ~/.agents.
# Leaves existing bridge.db and Claude's builder skill untouched.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SRC/../.." && pwd)"

BRIDGE_DIR="$HOME/.local/share/agent-bridge"
LISTEN_DIR="$HOME/.local/share/agent-bridge-listen"
BIN_DIR="$HOME/.local/bin"
AGY_SKILL_DIR="$HOME/.agents/skills/audit-bridge"

mkdir -p "$BRIDGE_DIR" "$LISTEN_DIR" "$BIN_DIR" "$AGY_SKILL_DIR"

install -m 755 "$SRC/bridge.py" "$BRIDGE_DIR/bridge.py"
install -m 755 "$SRC/bridge_wait.py" "$BIN_DIR/bridge-wait"
install -m 755 "$SRC/listen.py" "$LISTEN_DIR/listen.py"
install -m 644 "$ROOT/.agents/skills/audit-bridge/SKILL.md" "$AGY_SKILL_DIR/SKILL.md"

echo "installed bridge.py -> $BRIDGE_DIR/bridge.py"
echo "installed bridge-wait -> $BIN_DIR/bridge-wait"
echo "installed listen.py -> $LISTEN_DIR/listen.py"
echo "installed agy skill -> $AGY_SKILL_DIR/SKILL.md"

MCP_CFG="$HOME/.gemini/config/mcp_config.json"
if [ -f "$MCP_CFG" ] && grep -q '"agent-bridge"' "$MCP_CFG"; then
  echo "mcp_config.json: agent-bridge already configured"
else
  echo "note: add mcpServers[\"agent-bridge\"] -> python3 $BRIDGE_DIR/bridge.py in $MCP_CFG"
fi
