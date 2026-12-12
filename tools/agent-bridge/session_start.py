#!/usr/bin/env python3
"""Antigravity SessionStart hook: environment doctor + agent-bridge continuity digest."""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import bridge_wait  # noqa: E402


def _run(cmd: list[str], cwd: Path, timeout: float = 5.0) -> str:
    try:
        r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout)
        return r.stdout.strip() if r.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def find_agy_state(repo_root: Path) -> Path | None:
    """Locate bugs/agent_specs/agy_state.md in repo_root or the shared main checkout."""
    direct = repo_root / "bugs" / "agent_specs" / "agy_state.md"
    if direct.is_file():
        return direct
    common = _run(["git", "rev-parse", "--git-common-dir"], repo_root)
    if common:
        main_root = (repo_root / common).resolve().parent
        shared = main_root / "bugs" / "agent_specs" / "agy_state.md"
        if shared.is_file():
            return shared
    return None


def build_startup_message(
    repo_root: Path = ROOT,
    db_path: str | None = None,
    wake_dir: str | None = None,
    doctor_line: str | None = None,
    dev_head: str | None = None,
) -> str:
    """Assemble concise SessionStart continuity lines for a fresh agy session."""
    doc = doctor_line if doctor_line is not None else _run(["node", "tools/qa/doctor.mjs", "--brief"], repo_root, 8.0)
    head = dev_head if dev_head is not None else _run(["git", "log", "-1", "--format=%h %s", "origin/pointer-dev"], repo_root)
    brief = bridge_wait.build_brief(
        "agy",
        limit=4,
        wake_dir=wake_dir or os.environ.get("BRIDGE_WAKE_DIR", bridge_wait.DEFAULT_WAKE_DIR),
        db_path=db_path or os.environ.get("BRIDGE_DB", bridge_wait.DEFAULT_DB),
    )
    state_file = find_agy_state(repo_root)
    lines = ["[agy continuity]"]
    if doc:
        lines.append(doc)
    if head:
        lines.append(f"origin/pointer-dev: {head}")
    if state_file is not None:
        line_count = len(state_file.read_text(encoding="utf-8").splitlines())
        lines.append(f"state ledger: {state_file} ({line_count} lines) -- read first before auditing.")
    else:
        lines.append("state ledger: bugs/agent_specs/agy_state.md not found on disk.")
    if brief.get("unacked_count", 0) > 0:
        lines.append(
            f"agent-bridge: {brief['unacked_count']} unacked message(s) for agy (ids={brief.get('unacked_ids', [])})."
        )
    else:
        lines.append(f"agent-bridge: 0 unacked for agy (latest_id={brief.get('latest_id', 0)}).")
    recent = brief.get("recent_threads") or []
    if recent:
        summary = "; ".join(
            f"{t['thread_id']} [{t['status']} r{t['round_count']}/{t['max_rounds']} {t['commit_sha'] or '-'}]"
            for t in recent
        )
        lines.append(f"recent threads: {summary}")
    lines.append(
        "startup: call resume_inbox(recipient='agy'), read bugs/agent_specs/agy_state.md, follow audit-bridge, and update agy_state.md after verdicts/pauses."
    )
    return "\n".join(lines)


def main() -> int:
    try:
        raw = sys.stdin.read()
        payload = json.loads(raw) if raw.strip() else {}
    except ValueError:
        payload = {}
    cwd = payload.get("cwd") or ""
    repo_root = Path(cwd).resolve() if cwd and Path(cwd).is_dir() else ROOT
    if not (repo_root / "tools" / "qa" / "doctor.mjs").is_file():
        repo_root = ROOT
    msg = build_startup_message(repo_root=repo_root)
    print(json.dumps({"injectSteps": [{"systemMessage": {"systemMessage": msg}}]}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
