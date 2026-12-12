#!/usr/bin/env python3
"""Wait watcher, brief summary, and CLI for agent-bridge (supports sandbox wake files)."""
from __future__ import annotations

import argparse
import json
import os
import sqlite3
import sys
import time
from typing import Any

STORE_DIR = os.environ.get("BRIDGE_DIR", os.path.expanduser("~/.local/share/agent-bridge"))
DEFAULT_DB = os.path.join(STORE_DIR, "bridge.db")
DEFAULT_WAKE_DIR = "/tmp/agent-bridge"


def _read_wake_file(wake_path: str) -> dict[str, Any] | None:
    try:
        with open(wake_path, "r", encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return None


def _connect_ro(db_path: str) -> sqlite3.Connection | None:
    if not db_path or not os.path.exists(db_path):
        return None
    try:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=2.0)
        conn.row_factory = sqlite3.Row
        return conn
    except sqlite3.Error:
        return None


def _read_db_summary(db_path: str, recipient: str) -> dict[str, Any] | None:
    conn = _connect_ro(db_path)
    if conn is None:
        return None
    try:
        rows = conn.execute(
            "SELECT id, thread_id FROM messages WHERE recipient = ? AND state != 'acked' ORDER BY id ASC",
            (recipient,),
        ).fetchall()
        max_row = conn.execute(
            "SELECT COALESCE(MAX(id), 0) AS m FROM messages WHERE recipient = ?",
            (recipient,),
        ).fetchone()
        ids = [int(r["id"]) for r in rows]
        return {
            "recipient": recipient,
            "latest_id": int(max_row["m"]),
            "unacked_count": len(ids),
            "latest_unacked_id": ids[-1] if ids else 0,
            "unacked_ids": ids[-50:],
            "threads": sorted({r["thread_id"] for r in rows}),
        }
    except sqlite3.Error:
        return None
    finally:
        conn.close()


def _snippet(text: str, limit: int = 160) -> str:
    line = " ".join((text or "").split())
    return line if len(line) <= limit else line[: limit - 3] + "..."


def build_brief(
    recipient: str,
    limit: int = 8,
    wake_dir: str = DEFAULT_WAKE_DIR,
    db_path: str = DEFAULT_DB,
) -> dict[str, Any]:
    """Return unacked inbox summary plus recent settled/active bridge threads."""
    conn = _connect_ro(db_path)
    if conn is None:
        wake = _read_wake_file(os.path.join(wake_dir, f"wake.{recipient}")) or {}
        unacked_ids = [int(x) for x in (wake.get("unacked_ids") or [])]
        return {
            "ok": True,
            "db_available": False,
            "wake_fallback": bool(wake),
            "recipient": recipient,
            "latest_id": int(wake.get("latest_id", 0)),
            "unacked_count": int(wake.get("unacked_count", len(unacked_ids))),
            "unacked_ids": unacked_ids,
            "unacked_messages": [],
            "recent_threads": [],
        }
    try:
        unacked_rows = conn.execute(
            "SELECT id, thread_id, sender, kind, round_num, branch, commit_sha, summary "
            "FROM messages WHERE recipient = ? AND state != 'acked' ORDER BY id ASC LIMIT 50",
            (recipient,),
        ).fetchall()
        max_row = conn.execute("SELECT COALESCE(MAX(id), 0) AS m FROM messages").fetchone()
        thread_rows = conn.execute(
            "SELECT thread_id, title, branch, status, round_count, max_rounds, last_handoff_sha, updated_at "
            "FROM threads ORDER BY updated_at DESC LIMIT ?",
            (max(1, limit),),
        ).fetchall()
        threads = []
        for t in thread_rows:
            last = conn.execute(
                "SELECT id, sender, kind, round_num, commit_sha, summary FROM messages "
                "WHERE thread_id = ? ORDER BY id DESC LIMIT 1",
                (t["thread_id"],),
            ).fetchone()
            threads.append(
                {
                    "thread_id": t["thread_id"],
                    "title": t["title"],
                    "status": t["status"],
                    "round_count": int(t["round_count"]),
                    "max_rounds": int(t["max_rounds"]),
                    "branch": t["branch"],
                    "commit_sha": (last["commit_sha"] if last else "") or t["last_handoff_sha"],
                    "last_sender": last["sender"] if last else "",
                    "last_kind": last["kind"] if last else "",
                    "last_msg_id": int(last["id"]) if last else 0,
                    "last_summary": _snippet(last["summary"]) if last else "",
                    "updated_at": float(t["updated_at"]),
                }
            )
        unacked = [
            {
                "id": int(r["id"]),
                "thread_id": r["thread_id"],
                "sender": r["sender"],
                "kind": r["kind"],
                "round_num": int(r["round_num"]),
                "branch": r["branch"],
                "commit_sha": r["commit_sha"],
                "summary": _snippet(r["summary"], 220),
            }
            for r in unacked_rows
        ]
        return {
            "ok": True,
            "db_available": True,
            "wake_fallback": False,
            "recipient": recipient,
            "latest_id": int(max_row["m"]),
            "unacked_count": len(unacked),
            "unacked_ids": [m["id"] for m in unacked],
            "unacked_messages": unacked,
            "recent_threads": threads,
        }
    except sqlite3.Error:
        return {"ok": True, "db_available": False, "recipient": recipient, "unacked_count": 0, "recent_threads": []}
    finally:
        conn.close()


def check_ready(recipient: str, after_id: int, wake_dir: str, db_path: str) -> dict[str, Any] | None:
    snap = _read_db_summary(db_path, recipient)
    if snap is None:
        snap = _read_wake_file(os.path.join(wake_dir, f"wake.{recipient}"))
    if not snap:
        return None
    unacked = snap.get("unacked_ids") or []
    if after_id <= 0:
        return snap if int(snap.get("unacked_count", 0)) > 0 else None
    if any(int(x) > after_id for x in unacked) or int(snap.get("latest_unacked_id", 0)) > after_id:
        return snap
    return None


def wait_loop(
    recipient: str,
    after_id: int = 0,
    timeout_sec: float = 1800.0,
    poll_sec: float = 0.4,
    wake_dir: str = DEFAULT_WAKE_DIR,
    db_path: str = DEFAULT_DB,
) -> dict[str, Any]:
    start = time.monotonic()
    while True:
        hit = check_ready(recipient, after_id, wake_dir, db_path)
        if hit is not None:
            return {"ok": True, "event": "wake", **hit}
        elapsed = time.monotonic() - start
        if elapsed >= timeout_sec:
            snap = (
                _read_db_summary(db_path, recipient)
                or _read_wake_file(os.path.join(wake_dir, f"wake.{recipient}"))
                or {}
            )
            return {
                "ok": True,
                "event": "timeout",
                "recipient": recipient,
                "after_id": after_id,
                "unacked_count": int(snap.get("unacked_count", 0)),
                "latest_id": int(snap.get("latest_id", 0)),
            }
        time.sleep(min(poll_sec, max(0.05, timeout_sec - elapsed)))


def cmd_status() -> int:
    sys.path.insert(0, STORE_DIR)
    from bridge import BridgeStore

    store = BridgeStore()
    with store._connect() as conn:
        threads = [dict(r) for r in conn.execute("SELECT * FROM threads ORDER BY updated_at DESC LIMIT 20").fetchall()]
        pending = [
            store._row_to_msg(r)
            for r in conn.execute("SELECT * FROM messages WHERE state != 'acked' ORDER BY id ASC LIMIT 50").fetchall()
        ]
    print(json.dumps({"ok": True, "threads": threads, "unacked_messages": pending}, indent=2))
    return 0


def _run_store_cmd(sub: str, argv: list[str]) -> int:
    sys.path.insert(0, STORE_DIR)
    from bridge import BridgeError, BridgeStore, handle_tool_call

    ap = argparse.ArgumentParser(prog=f"bridge-wait {sub}")
    if sub == "resume":
        ap.add_argument("--for", dest="recipient", required=True)
        ap.add_argument("--thread", dest="thread_id", default="")
        a = ap.parse_args(argv)
        tool, args = "resume_inbox", {"recipient": a.recipient, "thread_id": a.thread_id}
    elif sub == "reopen":
        ap.add_argument("--thread", dest="thread_id", required=True)
        ap.add_argument("--max-rounds", type=int, default=None)
        ap.add_argument("--reset-rounds", action="store_true")
        ap.add_argument("--status", default="open")
        a = ap.parse_args(argv)
        tool = "reopen_thread"
        args = {"thread_id": a.thread_id, "max_rounds": a.max_rounds, "reset_rounds": a.reset_rounds, "status": a.status}
    elif sub == "pause":
        ap.add_argument("--thread", dest="thread_id", required=True)
        ap.add_argument("--by", dest="paused_by", default="human")
        ap.add_argument("--reason", default="usage_limit")
        a = ap.parse_args(argv)
        tool, args = "pause_thread", {"thread_id": a.thread_id, "paused_by": a.paused_by, "reason": a.reason}
    elif sub == "ack":
        ap.add_argument("--for", dest="recipient", required=True)
        ap.add_argument("--thread", dest="thread_id", default="")
        ap.add_argument("--up-to", dest="up_to_id", type=int, default=None)
        a = ap.parse_args(argv)
        tool, args = "ack_messages", {"recipient": a.recipient, "thread_id": a.thread_id, "up_to_id": a.up_to_id}
    else:
        ap.add_argument("--from", dest="sender", required=True)
        ap.add_argument("--to", dest="recipient", required=True)
        ap.add_argument("--thread", dest="thread_id", required=True)
        ap.add_argument("--kind", required=True)
        ap.add_argument("--summary", required=True)
        ap.add_argument("--worktree", default="")
        ap.add_argument("--branch", default="")
        ap.add_argument("--sha", dest="commit_sha", default="")
        ap.add_argument("--force", action="store_true")
        a = ap.parse_args(argv)
        tool, args = "send_message", vars(a)
    try:
        res = handle_tool_call(BridgeStore(), tool, args)
        print(json.dumps(res, indent=2))
        return 0 if res.get("ok", True) else 1
    except BridgeError as e:
        print(json.dumps(e.to_dict(), indent=2))
        return 1


def main(argv: list[str]) -> int:
    if argv[:1] == ["status"]:
        return cmd_status()
    if argv[:1] == ["brief"]:
        ap = argparse.ArgumentParser(prog="bridge-wait brief")
        ap.add_argument("--for", dest="recipient", default="agy", choices=("claude", "agy", "human"))
        ap.add_argument("--limit", type=int, default=8)
        ap.add_argument("--wake-dir", default=os.environ.get("BRIDGE_WAKE_DIR", DEFAULT_WAKE_DIR))
        ap.add_argument("--db", default=os.environ.get("BRIDGE_DB", DEFAULT_DB))
        a = ap.parse_args(argv[1:])
        print(json.dumps(build_brief(a.recipient, a.limit, a.wake_dir, a.db), indent=2))
        return 0
    if argv[:1] in (["resume"], ["reopen"], ["pause"], ["ack"], ["send"]):
        return _run_store_cmd(argv[0], argv[1:])

    ap = argparse.ArgumentParser(description="Wait for an agent-bridge message via wake file or DB.")
    ap.add_argument("--for", dest="recipient", required=True, choices=("claude", "agy", "human"))
    ap.add_argument("--after", dest="after_id", type=int, default=0)
    ap.add_argument("--timeout", type=float, default=1800.0)
    ap.add_argument("--poll", type=float, default=0.4)
    ap.add_argument("--wake-dir", default=os.environ.get("BRIDGE_WAKE_DIR", DEFAULT_WAKE_DIR))
    ap.add_argument("--db", default=os.environ.get("BRIDGE_DB", DEFAULT_DB))
    a = ap.parse_args(argv)
    res = wait_loop(
        recipient=a.recipient,
        after_id=a.after_id,
        timeout_sec=a.timeout,
        poll_sec=a.poll,
        wake_dir=a.wake_dir,
        db_path=a.db,
    )
    print(json.dumps(res))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
