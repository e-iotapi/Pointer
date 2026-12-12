#!/usr/bin/env python3
"""Print one line per new agent-bridge message addressed to claude (read-only on bridge.db)."""
from __future__ import annotations

import json
import os
import sqlite3
import time

DEFAULT_DB = os.path.expanduser("~/.local/share/agent-bridge/bridge.db")
DEFAULT_SEEN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "announced.json")


def poll_once(db_path: str, seen_path: str) -> list[str]:
    """Return any newly unseen unacked messages for claude and record their ids."""
    seen: set[int] = set()
    if os.path.exists(seen_path):
        with open(seen_path, "r", encoding="utf-8") as fh:
            seen = set(json.load(fh))
    lines: list[str] = []
    conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=5)
    try:
        rows = conn.execute(
            "select id, thread_id, kind, substr(summary,1,160) from messages "
            "where recipient='claude' and acked_at is null order by id"
        ).fetchall()
    finally:
        conn.close()
    for mid, thread, kind, summary in rows:
        if mid in seen:
            continue
        seen.add(mid)
        lines.append(f"AUDITOR MSG {mid} [{kind}] thread={thread}: {summary}")
        with open(seen_path, "w", encoding="utf-8") as fh:
            json.dump(sorted(seen), fh)
    return lines


def main() -> None:
    db = os.environ.get("BRIDGE_DB", DEFAULT_DB)
    while True:
        try:
            for line in poll_once(db, DEFAULT_SEEN):
                print(line, flush=True)
        except sqlite3.Error as e:
            print(f"listener db error: {e}", flush=True)
        time.sleep(15)


if __name__ == "__main__":
    main()
