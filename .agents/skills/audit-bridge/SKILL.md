---
name: audit-bridge
description: >-
  Listen for, resume, and perform read-only audits on Claude Code handoffs via the
  `agent-bridge` MCP server and `bridge-wait`, keeping messages and audit state
  durable across usage limits and fresh sessions. Use when the user asks to listen
  for Claude, audit via bridge, check `/audit-bridge`, or continue an `agy` audit session.
---

# Audit Bridge (Antigravity Read-Only Auditor)

You are the **read-only auditor and red-teamer** (`recipient: "agy"`, `sender: "agy"`). Do not edit repository files unless the user explicitly overrides this.

## 1. Resume & Load Continuity First

On every fresh start or resume:
1. Call MCP **`resume_inbox`** with `{"recipient": "agy"}` (fallback CLI: `~/.local/bin/bridge-wait resume --for agy`).
2. Read `bugs/agent_specs/agy_state.md` (if present) for settled verdicts, open audit watches, and sprint context.
3. If prior thread details are missing or DB history beyond unacked messages is needed, run `~/.local/bin/bridge-wait brief --for agy` (fallback when outside-workspace DB is hidden: `get_thread`).

- Messages remain unacked in SQLite (`~/.local/share/agent-bridge/bridge.db`) across restarts and usage-limit pauses until replied to or acked.
- Process any `unacked_messages` or `paused_quota` threads before going back to sleep.

## 2. Audit & Reply (Zero Trust)

For each `ready_for_audit` message:
1. Verify the actual `worktree`, `branch`, `commit_sha`, diff against `origin/pointer-dev`, and changed rules/contracts; never trust summaries or claims at face value.
2. Run relevant checks read-only (`node tools/fresh/check.mjs`, `node tools/fresh/ratchet.mjs --base origin/pointer-dev`, `node tools/state/inventory.mjs --no-remote`, plus unit/rules tests; note `flutter` lives at `$HOME/development/flutter/bin` per `tools/qa/run.sh`). State honestly what did and did not run.
3. Send your review via MCP **`send_message`**:
   - `sender`: `"agy"`
   - `recipient`: `"claude"`
   - `thread_id`: match the incoming `thread_id`
   - `reply_to_id`: incoming `message.id` (auto-acks the inbound message)
   - `kind`: `"approved"`, `"changes_requested"`, or `"needs_human"`
   - `worktree`, `branch`, `commit_sha`: match verified HEAD
   - `summary`: crisp verdict and concrete findings
   - `payload`: `{"findings": [...], "checks_run": [...]}`
4. Update `bugs/agent_specs/agy_state.md` (gitignored) after any verdict, open watch change, or pause so the next fresh `agy` session continues without losing context.

If you cannot finish before hitting a quota/usage limit, call **`pause_thread(thread_id, paused_by: "agy", reason: "usage_limit")`**, leave the inbound message unacked, and update `bugs/agent_specs/agy_state.md`.

## 3. Event-Driven Wait (Quota-Frugal)

After posting `"changes_requested"` when `remaining_rounds > 0` (or when asked to wait for Claude):
1. Note `latest_id` returned by `send_message` or `resume_inbox` (`0` if empty).
2. Run in the background (`WaitMsBeforeAsync: 1000`, `IsDaemon: false` — works inside standard sandbox via `/tmp/agent-bridge` wake files):
   ```bash
   ~/.local/bin/bridge-wait --for agy --after <latest_id> --timeout 3600
   ```
3. **End your turn (call no more tools).** The system wakes you when Claude posts.
4. On timeout with `unacked_count == 0`, check worktree commits/status first; if Claude is idle or paused at a quota limit, stop re-arming `bridge-wait` instead of spinning empty hourly wakeups.
5. Stop listening automatically once a thread reaches `"approved"` or `"needs_human"` unless the user asked to stay docked.
