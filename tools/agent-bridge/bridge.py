#!/usr/bin/env python3
"""Persistent SQLite message pool + stdio MCP server for Claude Code <-> Antigravity audits."""
from __future__ import annotations

import hashlib
import json
import os
import sqlite3
import sys
import time
from typing import Any, Callable

DEFAULT_DIR = os.path.expanduser("~/.local/share/agent-bridge")
DEFAULT_DB = os.path.join(DEFAULT_DIR, "bridge.db")
DEFAULT_WAKE_DIR = "/tmp/agent-bridge"

VALID_PARTIES = ("claude", "agy", "human")
VALID_KINDS = (
    "ready_for_audit",
    "changes_requested",
    "approved",
    "needs_human",
    "paused_quota",
    "note",
)
SUBSTANTIVE_KINDS = ("ready_for_audit", "changes_requested", "approved", "needs_human")

DEFAULT_MAX_ROUNDS = int(os.environ.get("BRIDGE_MAX_ROUNDS", "4"))
DEFAULT_COOLDOWN_SEC = float(os.environ.get("BRIDGE_COOLDOWN_SEC", "10.0"))
DEFAULT_MIN_TURN_GAP_SEC = float(os.environ.get("BRIDGE_MIN_TURN_GAP_SEC", "1.0"))
MAX_HOURLY_PER_THREAD = int(os.environ.get("BRIDGE_MAX_HOURLY_PER_THREAD", "30"))


def _canonical_json(obj: Any) -> str:
    return json.dumps(obj if obj is not None else {}, sort_keys=True, separators=(",", ":"))


def _atomic_write(path: str, text: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = f"{path}.tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(text)
    os.replace(tmp, path)


class BridgeError(Exception):
    def __init__(self, code: str, message: str, extra: dict[str, Any] | None = None):
        super().__init__(message)
        self.code = code
        self.message = message
        self.extra = extra or {}

    def to_dict(self) -> dict[str, Any]:
        out = {"ok": False, "error": self.code, "message": self.message}
        out.update(self.extra)
        return out


class BridgeStore:
    def __init__(
        self,
        db_path: str | None = None,
        wake_dir: str | None = None,
        cooldown_sec: float | None = None,
        min_turn_gap_sec: float | None = None,
        max_rounds: int | None = None,
        clock: Callable[[], float] | None = None,
    ):
        self.db_path = db_path or os.environ.get("BRIDGE_DB", DEFAULT_DB)
        self.wake_dir = wake_dir if wake_dir is not None else os.environ.get("BRIDGE_WAKE_DIR", DEFAULT_WAKE_DIR)
        self.cooldown_sec = DEFAULT_COOLDOWN_SEC if cooldown_sec is None else float(cooldown_sec)
        self.min_turn_gap_sec = DEFAULT_MIN_TURN_GAP_SEC if min_turn_gap_sec is None else float(min_turn_gap_sec)
        self.default_max_rounds = DEFAULT_MAX_ROUNDS if max_rounds is None else int(max_rounds)
        self.clock = clock or time.time
        os.makedirs(os.path.dirname(os.path.abspath(self.db_path)), exist_ok=True)
        self._init_db()
        with self._connect() as conn:
            self.sync_wake_files(conn)

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self.db_path, timeout=10.0, isolation_level=None)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode=WAL")
        conn.execute("PRAGMA synchronous=NORMAL")
        conn.execute("PRAGMA busy_timeout=5000")
        return conn

    def _init_db(self) -> None:
        with self._connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS threads (
                    thread_id TEXT PRIMARY KEY,
                    title TEXT NOT NULL DEFAULT '',
                    worktree TEXT NOT NULL DEFAULT '',
                    branch TEXT NOT NULL DEFAULT '',
                    round_count INTEGER NOT NULL DEFAULT 0,
                    max_rounds INTEGER NOT NULL DEFAULT 4,
                    cooldown_sec REAL NOT NULL DEFAULT 10.0,
                    last_handoff_sha TEXT NOT NULL DEFAULT '',
                    last_handoff_hash TEXT NOT NULL DEFAULT '',
                    status TEXT NOT NULL DEFAULT 'open',
                    pause_reason TEXT NOT NULL DEFAULT '',
                    paused_by TEXT NOT NULL DEFAULT '',
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                );
                CREATE TABLE IF NOT EXISTS messages (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    thread_id TEXT NOT NULL,
                    sender TEXT NOT NULL,
                    recipient TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    round_num INTEGER NOT NULL,
                    worktree TEXT NOT NULL DEFAULT '',
                    branch TEXT NOT NULL DEFAULT '',
                    commit_sha TEXT NOT NULL DEFAULT '',
                    summary TEXT NOT NULL,
                    payload_json TEXT NOT NULL DEFAULT '{}',
                    state TEXT NOT NULL DEFAULT 'pending',
                    created_at REAL NOT NULL,
                    delivered_at REAL,
                    acked_at REAL,
                    reply_to_id INTEGER
                );
                CREATE INDEX IF NOT EXISTS idx_msg_inbox
                    ON messages(recipient, state, thread_id, id);
                CREATE INDEX IF NOT EXISTS idx_msg_thread
                    ON messages(thread_id, id);
                """
            )

    @staticmethod
    def _row_to_msg(r: sqlite3.Row) -> dict[str, Any]:
        try:
            payload = json.loads(r["payload_json"] or "{}")
        except ValueError:
            payload = {"raw": r["payload_json"]}
        return {
            "id": r["id"],
            "thread_id": r["thread_id"],
            "sender": r["sender"],
            "recipient": r["recipient"],
            "kind": r["kind"],
            "round_num": r["round_num"],
            "worktree": r["worktree"],
            "branch": r["branch"],
            "commit_sha": r["commit_sha"],
            "summary": r["summary"],
            "payload": payload,
            "state": r["state"],
            "created_at": r["created_at"],
            "delivered_at": r["delivered_at"],
            "acked_at": r["acked_at"],
            "reply_to_id": r["reply_to_id"],
        }

    @staticmethod
    def _row_to_thread(r: sqlite3.Row) -> dict[str, Any]:
        return dict(r)

    def sync_wake_files(self, conn: sqlite3.Connection) -> None:
        if not self.wake_dir:
            return
        now = self.clock()
        for party in ("agy", "claude"):
            rows = conn.execute(
                "SELECT id, state, thread_id, kind FROM messages WHERE recipient = ? AND state != 'acked' ORDER BY id ASC",
                (party,),
            ).fetchall()
            max_row = conn.execute(
                "SELECT COALESCE(MAX(id), 0) AS m FROM messages WHERE recipient = ?",
                (party,),
            ).fetchone()
            unacked_ids = [int(x["id"]) for x in rows]
            data = {
                "recipient": party,
                "latest_id": int(max_row["m"]),
                "unacked_count": len(unacked_ids),
                "latest_unacked_id": unacked_ids[-1] if unacked_ids else 0,
                "unacked_ids": unacked_ids[-50:],
                "threads": sorted({x["thread_id"] for x in rows}),
                "updated_at": now,
            }
            _atomic_write(os.path.join(self.wake_dir, f"wake.{party}"), json.dumps(data))

    def _ensure_thread(
        self,
        conn: sqlite3.Connection,
        thread_id: str,
        title: str = "",
        worktree: str = "",
        branch: str = "",
        max_rounds: int | None = None,
    ) -> sqlite3.Row:
        now = self.clock()
        row = conn.execute("SELECT * FROM threads WHERE thread_id = ?", (thread_id,)).fetchone()
        if row is None:
            mr = int(max_rounds) if max_rounds is not None else self.default_max_rounds
            conn.execute(
                """
                INSERT INTO threads(
                    thread_id, title, worktree, branch, max_rounds, cooldown_sec, status, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, 'open', ?, ?)
                """,
                (thread_id, title, worktree, branch, mr, self.cooldown_sec, now, now),
            )
            return conn.execute("SELECT * FROM threads WHERE thread_id = ?", (thread_id,)).fetchone()
        updates = []
        params: list[Any] = []
        if title and not row["title"]:
            updates.append("title = ?")
            params.append(title)
        if worktree:
            updates.append("worktree = ?")
            params.append(worktree)
        if branch:
            updates.append("branch = ?")
            params.append(branch)
        if max_rounds is not None and row["round_count"] == 0:
            updates.append("max_rounds = ?")
            params.append(int(max_rounds))
        if updates:
            updates.append("updated_at = ?")
            params.append(now)
            params.append(thread_id)
            conn.execute(f"UPDATE threads SET {', '.join(updates)} WHERE thread_id = ?", params)
            row = conn.execute("SELECT * FROM threads WHERE thread_id = ?", (thread_id,)).fetchone()
        return row

    def send_message(
        self,
        sender: str,
        recipient: str,
        thread_id: str,
        kind: str,
        summary: str,
        payload: dict[str, Any] | None = None,
        worktree: str = "",
        branch: str = "",
        commit_sha: str = "",
        title: str = "",
        reply_to_id: int | None = None,
        max_rounds: int | None = None,
        force: bool = False,
    ) -> dict[str, Any]:
        if sender not in VALID_PARTIES:
            raise BridgeError("invalid_sender", f"sender must be one of {VALID_PARTIES}")
        if recipient not in VALID_PARTIES or recipient == sender:
            raise BridgeError("invalid_recipient", f"recipient must be one of {VALID_PARTIES} and differ from sender")
        if kind not in VALID_KINDS:
            raise BridgeError("invalid_kind", f"kind must be one of {VALID_KINDS}")
        thread_id = (thread_id or "").strip()
        summary = (summary or "").strip()
        if not thread_id:
            raise BridgeError("invalid_thread", "thread_id is required")
        if not summary:
            raise BridgeError("invalid_summary", "summary is required")

        now = self.clock()
        payload_str = _canonical_json(payload)

        with self._connect() as conn:
            conn.execute("BEGIN IMMEDIATE")
            try:
                th = self._ensure_thread(
                    conn, thread_id, title=title, worktree=worktree, branch=branch, max_rounds=max_rounds
                )

                # Block new audit handoffs on terminal threads unless reopened (or human override).
                if kind == "ready_for_audit" and th["status"] in ("approved", "closed", "needs_human") and not force:
                    raise BridgeError(
                        "thread_locked",
                        f"Thread '{thread_id}' is '{th['status']}'. Call reopen_thread before starting a new audit.",
                        {"thread_status": th["status"], "round_count": th["round_count"], "max_rounds": th["max_rounds"]},
                    )

                # Rate limits & anti-loop guardrails (skip for explicit human or quota pauses).
                if sender != "human" and kind != "paused_quota" and not force:
                    hour_cnt = conn.execute(
                        "SELECT COUNT(*) AS c FROM messages WHERE thread_id = ? AND created_at >= ?",
                        (thread_id, now - 3600.0),
                    ).fetchone()["c"]
                    if hour_cnt >= MAX_HOURLY_PER_THREAD:
                        conn.execute(
                            "UPDATE threads SET status = 'needs_human', pause_reason = 'hourly_limit', updated_at = ? WHERE thread_id = ?",
                            (now, thread_id),
                        )
                        conn.execute("COMMIT")
                        raise BridgeError(
                            "hourly_limit_reached",
                            f"Thread '{thread_id}' hit {MAX_HOURLY_PER_THREAD} messages/hour; paused for human review.",
                        )

                    last = conn.execute(
                        "SELECT * FROM messages WHERE thread_id = ? ORDER BY id DESC LIMIT 1",
                        (thread_id,),
                    ).fetchone()
                    if last is not None:
                        dt = now - float(last["created_at"])
                        if dt < self.min_turn_gap_sec and last["sender"] == sender:
                            raise BridgeError(
                                "turn_gap_too_short",
                                f"Wait {self.min_turn_gap_sec:.1f}s between consecutive '{sender}' messages.",
                                {"retry_after_sec": round(self.min_turn_gap_sec - dt, 2)},
                            )
                        if (
                            last["sender"] == sender
                            and last["kind"] == kind
                            and kind == "ready_for_audit"
                            and dt < float(th["cooldown_sec"])
                        ):
                            raise BridgeError(
                                "cooldown_active",
                                f"Wait {float(th['cooldown_sec']):.1f}s before sending another ready_for_audit from {sender}.",
                                {"retry_after_sec": round(float(th["cooldown_sec"]) - dt, 2)},
                            )

                new_round_count = int(th["round_count"])
                new_handoff_hash = th["last_handoff_hash"]
                new_handoff_sha = th["last_handoff_sha"]
                new_status = th["status"]
                pause_reason = th["pause_reason"]
                paused_by = th["paused_by"]

                if kind == "ready_for_audit":
                    handoff_hash = hashlib.sha256(
                        f"{commit_sha}|{summary}|{payload_str}".encode("utf-8")
                    ).hexdigest()
                    if (
                        not force
                        and th["round_count"] > 0
                        and th["last_handoff_hash"]
                        and handoff_hash == th["last_handoff_hash"]
                    ):
                        raise BridgeError(
                            "duplicate_handoff",
                            "Commit SHA, summary, and payload match the previous audit round; make changes before requesting re-audit.",
                            {"round_count": th["round_count"]},
                        )
                    if new_round_count + 1 > int(th["max_rounds"]) and not force:
                        conn.execute(
                            "UPDATE threads SET status = 'needs_human', pause_reason = 'max_rounds_reached', updated_at = ? WHERE thread_id = ?",
                            (now, thread_id),
                        )
                        conn.execute("COMMIT")
                        self.sync_wake_files(conn)
                        raise BridgeError(
                            "max_rounds_reached",
                            f"Thread '{thread_id}' reached max_rounds={th['max_rounds']}; human check or reopen_thread required.",
                            {"round_count": new_round_count, "max_rounds": th["max_rounds"]},
                        )
                    new_round_count += 1
                    round_num = new_round_count
                    new_handoff_hash = handoff_hash
                    if commit_sha:
                        new_handoff_sha = commit_sha
                    new_status = f"waiting_for_{recipient}"
                    pause_reason = ""
                    paused_by = ""
                elif kind == "changes_requested":
                    round_num = max(new_round_count, 1)
                    new_status = f"waiting_for_{recipient}"
                    pause_reason = ""
                    paused_by = ""
                elif kind == "approved":
                    round_num = new_round_count
                    new_status = "approved"
                    pause_reason = ""
                    paused_by = ""
                elif kind == "needs_human":
                    round_num = new_round_count
                    new_status = "needs_human"
                elif kind == "paused_quota":
                    round_num = new_round_count
                    new_status = "paused_quota"
                    paused_by = sender
                    pause_reason = summary[:200]
                else:  # note
                    round_num = new_round_count
                    if new_status == "paused_quota":
                        pause_reason = th["pause_reason"]

                # Substantive replies automatically ack prior unacked messages addressed to the sender on this thread.
                if kind in SUBSTANTIVE_KINDS:
                    if reply_to_id is not None:
                        conn.execute(
                            """
                            UPDATE messages
                            SET state = 'acked', acked_at = ?
                            WHERE thread_id = ? AND recipient = ? AND state != 'acked' AND id <= ?
                            """,
                            (now, thread_id, sender, int(reply_to_id)),
                        )
                    else:
                        conn.execute(
                            """
                            UPDATE messages
                            SET state = 'acked', acked_at = ?
                            WHERE thread_id = ? AND recipient = ? AND state != 'acked'
                            """,
                            (now, thread_id, sender),
                        )

                cur = conn.execute(
                    """
                    INSERT INTO messages(
                        thread_id, sender, recipient, kind, round_num,
                        worktree, branch, commit_sha, summary, payload_json,
                        state, created_at, reply_to_id
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?)
                    """,
                    (
                        thread_id,
                        sender,
                        recipient,
                        kind,
                        round_num,
                        worktree or th["worktree"],
                        branch or th["branch"],
                        commit_sha,
                        summary,
                        payload_str,
                        now,
                        reply_to_id,
                    ),
                )
                msg_id = int(cur.lastrowid)

                conn.execute(
                    """
                    UPDATE threads
                    SET round_count = ?, last_handoff_sha = ?, last_handoff_hash = ?,
                        status = ?, pause_reason = ?, paused_by = ?, updated_at = ?
                    WHERE thread_id = ?
                    """,
                    (
                        new_round_count,
                        new_handoff_sha,
                        new_handoff_hash,
                        new_status,
                        pause_reason,
                        paused_by,
                        now,
                        thread_id,
                    ),
                )
                conn.execute("COMMIT")
            except Exception:
                if conn.in_transaction:
                    conn.execute("ROLLBACK")
                raise

            self.sync_wake_files(conn)
            msg = self._row_to_msg(conn.execute("SELECT * FROM messages WHERE id = ?", (msg_id,)).fetchone())
            thread = self._row_to_thread(conn.execute("SELECT * FROM threads WHERE thread_id = ?", (thread_id,)).fetchone())

        return {
            "ok": True,
            "message": msg,
            "thread": thread,
            "remaining_rounds": max(0, int(thread["max_rounds"]) - int(thread["round_count"])),
        }

    def read_messages(
        self,
        recipient: str,
        thread_id: str = "",
        unacked_only: bool = True,
        after_id: int = 0,
        limit: int = 20,
        mark_delivered: bool = False,
    ) -> dict[str, Any]:
        if recipient not in VALID_PARTIES:
            raise BridgeError("invalid_recipient", f"recipient must be one of {VALID_PARTIES}")
        now = self.clock()
        clauses = ["recipient = ?", "id > ?"]
        params: list[Any] = [recipient, int(after_id)]
        if thread_id:
            clauses.append("thread_id = ?")
            params.append(thread_id)
        if unacked_only:
            clauses.append("state != 'acked'")
        params.append(max(1, min(int(limit), 100)))

        sql = f"SELECT * FROM messages WHERE {' AND '.join(clauses)} ORDER BY id ASC LIMIT ?"
        with self._connect() as conn:
            conn.execute("BEGIN IMMEDIATE")
            rows = conn.execute(sql, params).fetchall()
            if mark_delivered and rows:
                pending_ids = [r["id"] for r in rows if r["state"] == "pending"]
                if pending_ids:
                    placeholders = ",".join("?" for _ in pending_ids)
                    conn.execute(
                        f"UPDATE messages SET state = 'delivered', delivered_at = ? WHERE id IN ({placeholders})",
                        [now, *pending_ids],
                    )
                    rows = conn.execute(
                        f"SELECT * FROM messages WHERE id IN ({placeholders}) ORDER BY id ASC",
                        pending_ids if len(pending_ids) == len(rows) else [r["id"] for r in rows],
                    ).fetchall() if len(pending_ids) == len(rows) else conn.execute(sql, params).fetchall()
            conn.execute("COMMIT")
            if mark_delivered:
                self.sync_wake_files(conn)
            msgs = [self._row_to_msg(r) for r in rows]
            unacked_total = conn.execute(
                "SELECT COUNT(*) AS c FROM messages WHERE recipient = ? AND state != 'acked'",
                (recipient,),
            ).fetchone()["c"]
        next_after = max([m["id"] for m in msgs], default=int(after_id))
        return {
            "ok": True,
            "recipient": recipient,
            "messages": msgs,
            "next_after_id": next_after,
            "unacked_count": int(unacked_total),
        }

    def resume_inbox(self, recipient: str, thread_id: str = "") -> dict[str, Any]:
        if recipient not in VALID_PARTIES:
            raise BridgeError("invalid_recipient", f"recipient must be one of {VALID_PARTIES}")
        with self._connect() as conn:
            self.sync_wake_files(conn)
            clauses = ["recipient = ?", "state != 'acked'"]
            params: list[Any] = [recipient]
            if thread_id:
                clauses.append("thread_id = ?")
                params.append(thread_id)
            rows = conn.execute(
                f"SELECT * FROM messages WHERE {' AND '.join(clauses)} ORDER BY id ASC",
                params,
            ).fetchall()
            t_sql = (
                "SELECT * FROM threads WHERE (status = 'paused_quota' OR status = ?) "
                + ("AND thread_id = ? " if thread_id else "")
                + "ORDER BY updated_at DESC"
            )
            t_params = [f"waiting_for_{recipient}"] + ([thread_id] if thread_id else [])
            threads = [self._row_to_thread(r) for r in conn.execute(t_sql, t_params).fetchall()]
            max_id = conn.execute(
                "SELECT COALESCE(MAX(id), 0) AS m FROM messages WHERE recipient = ?",
                (recipient,),
            ).fetchone()["m"]
        msgs = [self._row_to_msg(r) for r in rows]
        return {
            "ok": True,
            "recipient": recipient,
            "unacked_messages": msgs,
            "unacked_count": len(msgs),
            "active_or_paused_threads": threads,
            "latest_id": int(max_id),
        }

    def ack_messages(
        self,
        recipient: str,
        message_ids: list[int] | None = None,
        thread_id: str = "",
        up_to_id: int | None = None,
    ) -> dict[str, Any]:
        if recipient not in VALID_PARTIES:
            raise BridgeError("invalid_recipient", f"recipient must be one of {VALID_PARTIES}")
        now = self.clock()
        clauses = ["recipient = ?", "state != 'acked'"]
        params: list[Any] = [now, recipient]
        if message_ids:
            ids = [int(x) for x in message_ids]
            clauses.append(f"id IN ({','.join('?' for _ in ids)})")
            params.extend(ids)
        if thread_id:
            clauses.append("thread_id = ?")
            params.append(thread_id)
        if up_to_id is not None:
            clauses.append("id <= ?")
            params.append(int(up_to_id))
        if not message_ids and not thread_id and up_to_id is None:
            raise BridgeError("invalid_ack_filter", "Provide message_ids, thread_id, or up_to_id.")

        with self._connect() as conn:
            conn.execute("BEGIN IMMEDIATE")
            cur = conn.execute(
                f"UPDATE messages SET state = 'acked', acked_at = ? WHERE {' AND '.join(clauses)}",
                params,
            )
            acked = int(cur.rowcount)
            conn.execute("COMMIT")
            self.sync_wake_files(conn)
        return {"ok": True, "recipient": recipient, "acked_count": acked}

    def get_thread(self, thread_id: str, limit: int = 30) -> dict[str, Any]:
        with self._connect() as conn:
            th = conn.execute("SELECT * FROM threads WHERE thread_id = ?", (thread_id,)).fetchone()
            if th is None:
                raise BridgeError("thread_not_found", f"Thread '{thread_id}' does not exist.")
            rows = conn.execute(
                "SELECT * FROM messages WHERE thread_id = ? ORDER BY id DESC LIMIT ?",
                (thread_id, max(1, min(int(limit), 200))),
            ).fetchall()
        msgs = [self._row_to_msg(r) for r in reversed(rows)]
        return {"ok": True, "thread": self._row_to_thread(th), "messages": msgs}

    def pause_thread(self, thread_id: str, paused_by: str, reason: str = "usage_limit") -> dict[str, Any]:
        if paused_by not in VALID_PARTIES:
            raise BridgeError("invalid_sender", f"paused_by must be one of {VALID_PARTIES}")
        now = self.clock()
        with self._connect() as conn:
            conn.execute("BEGIN IMMEDIATE")
            th = self._ensure_thread(conn, thread_id)
            conn.execute(
                "UPDATE threads SET status = 'paused_quota', paused_by = ?, pause_reason = ?, updated_at = ? WHERE thread_id = ?",
                (paused_by, reason, now, thread_id),
            )
            conn.execute("COMMIT")
            self.sync_wake_files(conn)
            updated = self._row_to_thread(conn.execute("SELECT * FROM threads WHERE thread_id = ?", (thread_id,)).fetchone())
        return {"ok": True, "thread": updated}

    def reopen_thread(
        self,
        thread_id: str,
        max_rounds: int | None = None,
        reset_rounds: bool = False,
        status: str = "open",
    ) -> dict[str, Any]:
        if status not in ("open", "waiting_for_agy", "waiting_for_claude", "closed"):
            raise BridgeError("invalid_status", "status must be open, waiting_for_agy, waiting_for_claude, or closed")
        now = self.clock()
        with self._connect() as conn:
            conn.execute("BEGIN IMMEDIATE")
            th = conn.execute("SELECT * FROM threads WHERE thread_id = ?", (thread_id,)).fetchone()
            if th is None:
                conn.execute("ROLLBACK")
                raise BridgeError("thread_not_found", f"Thread '{thread_id}' does not exist.")
            mr = int(max_rounds) if max_rounds is not None else int(th["max_rounds"])
            rc = 0 if reset_rounds else int(th["round_count"])
            conn.execute(
                """
                UPDATE threads
                SET status = ?, max_rounds = ?, round_count = ?, pause_reason = '', paused_by = '', updated_at = ?
                WHERE thread_id = ?
                """,
                (status, mr, rc, now, thread_id),
            )
            conn.execute("COMMIT")
            self.sync_wake_files(conn)
            updated = self._row_to_thread(conn.execute("SELECT * FROM threads WHERE thread_id = ?", (thread_id,)).fetchone())
        return {"ok": True, "thread": updated}

    def wait_for_message(
        self,
        recipient: str,
        after_id: int = 0,
        thread_id: str = "",
        timeout_sec: float = 45.0,
        poll_sec: float = 0.4,
        progress_cb: Callable[[int, int], None] | None = None,
    ) -> dict[str, Any]:
        if recipient not in VALID_PARTIES:
            raise BridgeError("invalid_recipient", f"recipient must be one of {VALID_PARTIES}")
        timeout_sec = max(0.5, min(float(timeout_sec), 600.0))
        poll_sec = max(0.05, min(float(poll_sec), 2.0))
        start = time.monotonic()
        last_progress = start

        while True:
            res = self.read_messages(
                recipient=recipient,
                thread_id=thread_id,
                unacked_only=True,
                after_id=after_id,
                limit=20,
                mark_delivered=True,
            )
            if res["messages"]:
                res["status"] = "message"
                return res
            elapsed = time.monotonic() - start
            if elapsed >= timeout_sec:
                return {
                    "ok": True,
                    "status": "timed_out",
                    "recipient": recipient,
                    "next_after_id": int(after_id),
                    "unacked_count": res["unacked_count"],
                    "hint": "No new message within timeout; pooled messages stay durable in DB. Retry wait_for_message or call resume_inbox later.",
                }
            if progress_cb and (time.monotonic() - last_progress) >= 10.0:
                last_progress = time.monotonic()
                progress_cb(int(elapsed), int(timeout_sec))
            time.sleep(min(poll_sec, timeout_sec - elapsed))


# ---------------- MCP Server (Stdio: newline JSON + Content-Length auto-framing) ----------------

TOOLS: list[dict[str, Any]] = [
    {
        "name": "send_message",
        "description": "Post a persistent audit handoff, finding review, approval, or quota pause note between Claude and Antigravity. Automatically acks prior inbound messages on that thread when sending a substantive reply.",
        "inputSchema": {
            "type": "object",
            "required": ["sender", "recipient", "thread_id", "kind", "summary"],
            "properties": {
                "sender": {"type": "string", "enum": ["claude", "agy", "human"]},
                "recipient": {"type": "string", "enum": ["claude", "agy", "human"]},
                "thread_id": {"type": "string", "description": "Short task/branch slug, e.g. feat-auth"},
                "kind": {
                    "type": "string",
                    "enum": ["ready_for_audit", "changes_requested", "approved", "needs_human", "paused_quota", "note"],
                },
                "summary": {"type": "string"},
                "payload": {"type": "object", "description": "Optional structured fields: files, checks_run, findings, open_questions"},
                "worktree": {"type": "string"},
                "branch": {"type": "string"},
                "commit_sha": {"type": "string"},
                "title": {"type": "string"},
                "reply_to_id": {"type": "integer"},
                "max_rounds": {"type": "integer"},
                "force": {"type": "boolean"},
            },
        },
    },
    {
        "name": "read_messages",
        "description": "Peek inbox messages without deleting them. Defaults to unacked messages so usage-limit interruptions never drop work.",
        "inputSchema": {
            "type": "object",
            "required": ["recipient"],
            "properties": {
                "recipient": {"type": "string", "enum": ["claude", "agy", "human"]},
                "thread_id": {"type": "string"},
                "unacked_only": {"type": "boolean", "default": True},
                "after_id": {"type": "integer", "default": 0},
                "limit": {"type": "integer", "default": 20},
                "mark_delivered": {"type": "boolean", "default": False},
            },
        },
    },
    {
        "name": "wait_for_message",
        "description": "Block up to timeout_sec (default 45s) waiting for an unacked message with id > after_id. Returns cleanly on timeout without losing messages.",
        "inputSchema": {
            "type": "object",
            "required": ["recipient"],
            "properties": {
                "recipient": {"type": "string", "enum": ["claude", "agy", "human"]},
                "after_id": {"type": "integer", "default": 0},
                "thread_id": {"type": "string"},
                "timeout_sec": {"type": "number", "default": 45},
            },
        },
    },
    {
        "name": "resume_inbox",
        "description": "Resume after a usage-limit pause, restart, or timeout: returns all pooled unacked messages and active/paused threads.",
        "inputSchema": {
            "type": "object",
            "required": ["recipient"],
            "properties": {
                "recipient": {"type": "string", "enum": ["claude", "agy", "human"]},
                "thread_id": {"type": "string"},
            },
        },
    },
    {
        "name": "ack_messages",
        "description": "Mark specific messages (or all messages on a thread up to up_to_id) as processed/acked.",
        "inputSchema": {
            "type": "object",
            "required": ["recipient"],
            "properties": {
                "recipient": {"type": "string", "enum": ["claude", "agy", "human"]},
                "message_ids": {"type": "array", "items": {"type": "integer"}},
                "thread_id": {"type": "string"},
                "up_to_id": {"type": "integer"},
            },
        },
    },
    {
        "name": "get_thread",
        "description": "Inspect thread state (rounds, status, worktree, branch) and recent message history.",
        "inputSchema": {
            "type": "object",
            "required": ["thread_id"],
            "properties": {
                "thread_id": {"type": "string"},
                "limit": {"type": "integer", "default": 30},
            },
        },
    },
    {
        "name": "pause_thread",
        "description": "Mark a thread paused_quota (e.g. when approaching usage limits) without burning an audit round.",
        "inputSchema": {
            "type": "object",
            "required": ["thread_id", "paused_by"],
            "properties": {
                "thread_id": {"type": "string"},
                "paused_by": {"type": "string", "enum": ["claude", "agy", "human"]},
                "reason": {"type": "string", "default": "usage_limit"},
            },
        },
    },
    {
        "name": "reopen_thread",
        "description": "Reopen an approved/needs_human/paused thread or adjust max_rounds / reset rounds.",
        "inputSchema": {
            "type": "object",
            "required": ["thread_id"],
            "properties": {
                "thread_id": {"type": "string"},
                "max_rounds": {"type": "integer"},
                "reset_rounds": {"type": "boolean", "default": False},
                "status": {"type": "string", "default": "open"},
            },
        },
    },
]


def handle_tool_call(store: BridgeStore, name: str, args: dict[str, Any], progress_cb=None) -> dict[str, Any]:
    if name == "send_message":
        return store.send_message(
            sender=args["sender"],
            recipient=args["recipient"],
            thread_id=args["thread_id"],
            kind=args["kind"],
            summary=args["summary"],
            payload=args.get("payload"),
            worktree=args.get("worktree", ""),
            branch=args.get("branch", ""),
            commit_sha=args.get("commit_sha", ""),
            title=args.get("title", ""),
            reply_to_id=args.get("reply_to_id"),
            max_rounds=args.get("max_rounds"),
            force=bool(args.get("force", False)),
        )
    if name == "read_messages":
        return store.read_messages(
            recipient=args["recipient"],
            thread_id=args.get("thread_id", ""),
            unacked_only=bool(args.get("unacked_only", True)),
            after_id=int(args.get("after_id", 0)),
            limit=int(args.get("limit", 20)),
            mark_delivered=bool(args.get("mark_delivered", False)),
        )
    if name == "wait_for_message":
        return store.wait_for_message(
            recipient=args["recipient"],
            after_id=int(args.get("after_id", 0)),
            thread_id=args.get("thread_id", ""),
            timeout_sec=float(args.get("timeout_sec", 45.0)),
            progress_cb=progress_cb,
        )
    if name == "resume_inbox":
        return store.resume_inbox(recipient=args["recipient"], thread_id=args.get("thread_id", ""))
    if name == "ack_messages":
        return store.ack_messages(
            recipient=args["recipient"],
            message_ids=args.get("message_ids"),
            thread_id=args.get("thread_id", ""),
            up_to_id=args.get("up_to_id"),
        )
    if name == "get_thread":
        return store.get_thread(thread_id=args["thread_id"], limit=int(args.get("limit", 30)))
    if name == "pause_thread":
        return store.pause_thread(
            thread_id=args["thread_id"],
            paused_by=args["paused_by"],
            reason=args.get("reason", "usage_limit"),
        )
    if name == "reopen_thread":
        return store.reopen_thread(
            thread_id=args["thread_id"],
            max_rounds=args.get("max_rounds"),
            reset_rounds=bool(args.get("reset_rounds", False)),
            status=args.get("status", "open"),
        )
    raise BridgeError("unknown_tool", f"Unknown tool: {name}")


def _read_rpc(stdin) -> tuple[dict[str, Any] | None, str]:
    while True:
        line = stdin.readline()
        if not line:
            return None, "jsonl"
        stripped = line.strip()
        if not stripped:
            continue
        if stripped.lower().startswith(b"content-length:"):
            length = int(stripped.split(b":", 1)[1].strip())
            while True:
                hdr = stdin.readline()
                if not hdr or hdr in (b"\r\n", b"\n"):
                    break
            body = stdin.read(length)
            return json.loads(body.decode("utf-8")), "lsp"
        return json.loads(stripped.decode("utf-8")), "jsonl"


def _write_rpc(stdout, obj: dict[str, Any], mode: str) -> None:
    raw = json.dumps(obj, separators=(",", ":")).encode("utf-8")
    if mode == "lsp":
        stdout.write(f"Content-Length: {len(raw)}\r\n\r\n".encode("ascii") + raw)
    else:
        stdout.write(raw + b"\n")
    stdout.flush()


def process_rpc(store: BridgeStore, req: dict[str, Any], emit: Callable[[dict[str, Any]], None] | None = None) -> dict[str, Any] | None:
    method = req.get("method", "")
    req_id = req.get("id")
    params = req.get("params") or {}

    # Notifications have no id and expect no response.
    if req_id is None:
        return None

    if method == "initialize":
        proto = params.get("protocolVersion") or "2024-11-05"
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "result": {
                "protocolVersion": proto,
                "capabilities": {"tools": {"listChanged": False}},
                "serverInfo": {"name": "agent-bridge", "version": "1.0.0"},
            },
        }
    if method == "ping":
        return {"jsonrpc": "2.0", "id": req_id, "result": {}}
    if method == "tools/list":
        return {"jsonrpc": "2.0", "id": req_id, "result": {"tools": TOOLS}}
    if method == "resources/list":
        return {"jsonrpc": "2.0", "id": req_id, "result": {"resources": []}}
    if method == "prompts/list":
        return {"jsonrpc": "2.0", "id": req_id, "result": {"prompts": []}}
    if method == "tools/call":
        name = params.get("name", "")
        args = params.get("arguments") or {}
        meta = params.get("_meta") or {}
        token = meta.get("progressToken")

        def progress_cb(elapsed: int, total: int) -> None:
            if token is not None and emit is not None:
                emit(
                    {
                        "jsonrpc": "2.0",
                        "method": "notifications/progress",
                        "params": {"progressToken": token, "progress": elapsed, "total": total},
                    }
                )

        try:
            res = handle_tool_call(store, name, args, progress_cb=progress_cb)
            is_err = not res.get("ok", True)
        except BridgeError as e:
            res = e.to_dict()
            is_err = True
        except Exception as e:
            res = {"ok": False, "error": "internal_error", "message": str(e)}
            is_err = True
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "result": {
                "content": [{"type": "text", "text": json.dumps(res, indent=2)}],
                "isError": is_err,
            },
        }

    return {
        "jsonrpc": "2.0",
        "id": req_id,
        "error": {"code": -32601, "message": f"Method not found: {method}"},
    }


def serve_stdio(store: BridgeStore) -> int:
    stdin = sys.stdin.buffer
    stdout = sys.stdout.buffer
    mode = "jsonl"
    while True:
        try:
            req, mode = _read_rpc(stdin)
        except Exception as e:
            _write_rpc(
                stdout,
                {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": str(e)}},
                mode,
            )
            continue
        if req is None:
            return 0
        resp = process_rpc(store, req, emit=lambda note: _write_rpc(stdout, note, mode))
        if resp is not None:
            _write_rpc(stdout, resp, mode)


if __name__ == "__main__":
    serve_stdio(BridgeStore())
