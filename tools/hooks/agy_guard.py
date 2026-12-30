#!/usr/bin/env python3
"""Antigravity native lifecycle hook adapter (.agents/hooks.json).

Delegates every safety and flow pre-registration check to tools/hooks/claude_guard.py
so Antigravity and Claude Code share one single guard policy.
Output follows the strict Antigravity protojson hook contract:
  PreToolUse:   {"decision": "allow"} | {"decision": "deny", "reason": "..."}
  SessionStart: {"injectSteps": [{"systemMessage": {"systemMessage": "..."}}]} | {}
"""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import claude_guard as cg  # noqa: E402

EDIT_TOOLS = {'write_file', 'edit_file', 'write_to_file', 'replace_file_content', 'multi_replace_file_content'}
READ_TOOLS = {'read_file', 'view_file'}


def translate(tool_name, args):
    """Map an Antigravity toolCall onto (claude_tool_name, claude_tool_input)."""
    args = args if isinstance(args, dict) else {}
    name = (tool_name or '').strip()
    if name == 'run_command':
        return 'Bash', {'command': args.get('CommandLine', '')}
    if name in EDIT_TOOLS:
        return 'Edit', {'file_path': args.get('Path') or args.get('TargetFile') or ''}
    if name in READ_TOOLS:
        return 'Read', {'file_path': args.get('Path') or args.get('AbsolutePath') or ''}
    return None, {}


def handle_pre_tool_use(payload, branch=None, changed_files=None):
    tc = payload.get('toolCall') or {}
    tool, inp = translate(tc.get('name', ''), tc.get('args') or {})
    if tool is None:
        return {'decision': 'allow'}
    cwd = payload.get('cwd') or ROOT
    reason = cg.check(tool, inp, branch=branch or cg.current_branch, cwd=cwd, changed_files=changed_files)
    if reason:
        return {'decision': 'deny', 'reason': f'Blocked by tools/hooks/agy_guard.py: {reason}'}
    return {'decision': 'allow'}


def handle_session_start(payload):
    cwd = payload.get('cwd') or ROOT
    try:
        r = subprocess.run(['node', os.path.join(cwd, 'tools', 'qa', 'doctor.mjs'), '--brief'],
                           cwd=cwd, capture_output=True, text=True, timeout=15)
        msg = (r.stdout or '').strip()
    except (OSError, subprocess.SubprocessError):
        return {}
    if not msg:
        return {}
    return {'injectSteps': [{'systemMessage': {'systemMessage': msg}}]}


def main(argv):
    try:
        raw = sys.stdin.read().strip()
        payload = json.loads(raw) if raw else {}
    except ValueError:
        print(json.dumps({} if '--session-start' in argv else {'decision': 'allow'}))
        return 0
    out = handle_session_start(payload) if '--session-start' in argv else handle_pre_tool_use(payload)
    print(json.dumps(out))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
