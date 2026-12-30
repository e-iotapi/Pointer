---
trigger: always_on
---
# Pointer Testing & Guard Rules

- Both Claude Code (`.claude/settings.json` -> `tools/hooks/claude_guard.py`) and Antigravity (`.agents/hooks.json` -> `tools/hooks/agy_guard.py`) enforce the same shared safety and flow pre-registration rules. Do not edit guarded files (`pointer.toml`, `.githooks/**`, `.claude/settings.json`, `.agents/hooks.json`, `tools/hooks/**`).
- Before editing `lib/features/**` or `lib/admin/**`, register or update the user flow in `contracts/flows.toml` and write a failing test in `test/journeys/` first (escape hatch for pure refactors only: `POINTER_FLOW_UNAFFECTED=1` plus a `Flow-Unaffected: <flow-id|all> <reason 10+ chars>` commit trailer, verified in CI by `tools/flows/check.mjs --base origin/pointer-dev`).
- Prove new bugfix/feature tests fail first with `python3 agent_toolchains/code/verify.py --red <test_file>`, then run the fast impact-scoped loop with `python3 agent_toolchains/code/verify.py --smart` (always pass `--timeout 60s` to `flutter test`).
- Never add `skip:`, `.skip(`, `xit(`, `xtest(`, or silent `if (await ...isVisible())` skips. Never commit `bugs/`, secrets, or BITS student emails outside `precommit.py`'s allowed test fixture paths.
- Before pushing (all agents, including Codex/Cursor/Gemini CLI), `.githooks/pre-push` enforces `config.py check`, `gen.mjs --check`, `ratchet.mjs`, `flows/check.mjs --base origin/pointer-dev`, and `fresh/check.mjs`.
