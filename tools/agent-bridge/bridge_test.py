"""Tests for agent-bridge store, bridge_wait brief/wake loop, and SessionStart hook."""
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bridge  # noqa: E402
import bridge_wait  # noqa: E402
import listen  # noqa: E402
import session_start  # noqa: E402


class BridgeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.db = os.path.join(self.tmp, "db", "bridge.db")
        self.wake = os.path.join(self.tmp, "wake")
        self.now = [1000.0]

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def make_store(self, **kw):
        kw.setdefault("db_path", self.db)
        kw.setdefault("wake_dir", self.wake)
        kw.setdefault("cooldown_sec", 10.0)
        kw.setdefault("min_turn_gap_sec", 1.0)
        kw.setdefault("max_rounds", 2)
        kw.setdefault("clock", lambda: self.now[0])
        return bridge.BridgeStore(**kw)

    def test_persistent_pool_survives_restart_and_usage_limit(self):
        s1 = self.make_store()
        r = s1.send_message(
            sender="claude",
            recipient="agy",
            thread_id="feat-1",
            kind="ready_for_audit",
            summary="round 1 ready",
            commit_sha="abc111",
            payload={"files": ["lib/a.dart"]},
        )
        msg_id = r["message"]["id"]
        self.assertEqual(r["thread"]["round_count"], 1)
        self.assertEqual(r["thread"]["status"], "waiting_for_agy")

        peek = s1.read_messages("agy", mark_delivered=False)
        self.assertEqual(peek["messages"][0]["state"], "pending")

        w = s1.wait_for_message("agy", after_id=0, timeout_sec=0.5)
        self.assertEqual(w["status"], "message")
        self.assertEqual(w["messages"][0]["state"], "delivered")

        s1.pause_thread("feat-1", paused_by="agy", reason="usage_limit")
        shutil.rmtree(self.wake, ignore_errors=True)

        s2 = self.make_store()
        res = s2.resume_inbox("agy")
        self.assertEqual(res["unacked_count"], 1)
        self.assertEqual(res["unacked_messages"][0]["id"], msg_id)
        self.assertEqual(len(res["active_or_paused_threads"]), 1)
        self.assertEqual(res["active_or_paused_threads"][0]["status"], "paused_quota")
        with open(os.path.join(self.wake, "wake.agy")) as fh:
            wake_data = json.load(fh)
        self.assertEqual(wake_data["unacked_count"], 1)
        self.assertEqual(wake_data["latest_unacked_id"], msg_id)

    def test_audit_loop_auto_acks_and_guardrails(self):
        s = self.make_store()
        m1 = s.send_message(
            sender="claude",
            recipient="agy",
            thread_id="t1",
            kind="ready_for_audit",
            summary="initial",
            commit_sha="sha1",
        )["message"]

        self.now[0] += 15.0
        with self.assertRaises(bridge.BridgeError) as cm:
            s.send_message(
                sender="claude",
                recipient="agy",
                thread_id="t1",
                kind="ready_for_audit",
                summary="initial",
                commit_sha="sha1",
            )
        self.assertEqual(cm.exception.code, "duplicate_handoff")

        self.now[0] += 2.0
        r2 = s.send_message(
            sender="agy",
            recipient="claude",
            thread_id="t1",
            kind="changes_requested",
            summary="fix null bug",
            reply_to_id=m1["id"],
            payload={"findings": [{"severity": "high", "issue": "null"}]},
        )
        self.assertEqual(r2["thread"]["round_count"], 1)
        self.assertEqual(s.read_messages("agy", unacked_only=True)["unacked_count"], 0)
        self.assertEqual(s.read_messages("claude", unacked_only=True)["unacked_count"], 1)

        self.now[0] += 12.0
        s.send_message(
            sender="claude",
            recipient="agy",
            thread_id="t1",
            kind="ready_for_audit",
            summary="fixed null",
            commit_sha="sha2",
        )
        self.assertEqual(s.read_messages("claude", unacked_only=True)["unacked_count"], 0)

        self.now[0] += 2.0
        app = s.send_message(
            sender="agy",
            recipient="claude",
            thread_id="t1",
            kind="approved",
            summary="LGTM",
        )
        self.assertEqual(app["thread"]["status"], "approved")
        self.now[0] += 15.0
        with self.assertRaises(bridge.BridgeError) as cm2:
            s.send_message(
                sender="claude",
                recipient="agy",
                thread_id="t1",
                kind="ready_for_audit",
                summary="extra",
                commit_sha="sha3",
            )
        self.assertEqual(cm2.exception.code, "thread_locked")

    def test_max_rounds_and_cooldown(self):
        s = self.make_store(max_rounds=1, cooldown_sec=10.0)
        s.send_message("claude", "agy", "t2", "ready_for_audit", "r1", commit_sha="s1")
        self.now[0] += 2.0
        s.send_message("agy", "claude", "t2", "changes_requested", "fix", commit_sha="s1")
        self.now[0] += 12.0
        with self.assertRaises(bridge.BridgeError) as cm:
            s.send_message("claude", "agy", "t2", "ready_for_audit", "r2", commit_sha="s2")
        self.assertEqual(cm.exception.code, "max_rounds_reached")
        self.assertEqual(s.get_thread("t2")["thread"]["status"], "needs_human")

        s.reopen_thread("t2", max_rounds=3)
        self.now[0] += 2.0
        res = s.send_message("claude", "agy", "t2", "ready_for_audit", "r2", commit_sha="s2")
        self.assertEqual(res["thread"]["round_count"], 2)

        self.now[0] += 2.0
        with self.assertRaises(bridge.BridgeError) as cd:
            s.send_message("claude", "agy", "t2", "ready_for_audit", "r3", commit_sha="s3")
        self.assertEqual(cd.exception.code, "cooldown_active")

    def test_paused_quota_does_not_burn_rounds(self):
        s = self.make_store(max_rounds=2)
        s.send_message("claude", "agy", "tq", "ready_for_audit", "r1", commit_sha="c1")
        s.send_message("claude", "agy", "tq", "paused_quota", "hit claude 5h limit")
        th = s.get_thread("tq")["thread"]
        self.assertEqual(th["round_count"], 1)
        self.assertEqual(th["status"], "paused_quota")
        self.assertEqual(th["paused_by"], "claude")

    def test_mcp_rpc_both_framings(self):
        s = self.make_store()
        init = {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-03-26"}}
        r_init = bridge.process_rpc(s, init)
        self.assertEqual(r_init["result"]["protocolVersion"], "2025-03-26")
        self.assertIsNone(bridge.process_rpc(s, {"jsonrpc": "2.0", "method": "notifications/initialized"}))

        call = {
            "jsonrpc": "2.0",
            "id": 2,
            "method": "tools/call",
            "params": {
                "name": "send_message",
                "arguments": {
                    "sender": "claude",
                    "recipient": "agy",
                    "thread_id": "mcp-t",
                    "kind": "ready_for_audit",
                    "summary": "via mcp",
                },
            },
        }
        r_call = bridge.process_rpc(s, call)
        self.assertFalse(r_call["result"]["isError"])
        body = json.loads(r_call["result"]["content"][0]["text"])
        self.assertTrue(body["ok"])

        payload = json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/list"}).encode("utf-8")
        buf = io.BytesIO(f"Content-Length: {len(payload)}\r\n\r\n".encode("ascii") + payload)
        req, mode = bridge._read_rpc(buf)
        self.assertEqual(mode, "lsp")
        out = io.BytesIO()
        bridge._write_rpc(out, bridge.process_rpc(s, req), mode)
        self.assertTrue(out.getvalue().startswith(b"Content-Length:"))

    def test_waiter_wakes_in_sandbox_wake_only_mode(self):
        s = self.make_store()
        results = {}

        def waiter():
            results["res"] = bridge_wait.wait_loop(
                recipient="agy",
                after_id=0,
                timeout_sec=3.0,
                poll_sec=0.05,
                wake_dir=self.wake,
                db_path=os.path.join(self.tmp, "hidden", "bridge.db"),
            )

        t = threading.Thread(target=waiter)
        t.start()
        time.sleep(0.15)
        s.send_message("claude", "agy", "wt", "ready_for_audit", "wake up", commit_sha="w1")
        t.join(timeout=3.0)
        self.assertEqual(results["res"]["event"], "wake")
        self.assertEqual(results["res"]["unacked_count"], 1)

    def test_brief_reports_settled_threads_and_wake_fallback(self):
        s = self.make_store()
        m1 = s.send_message("claude", "agy", "w3-done", "ready_for_audit", "wave 3", commit_sha="sha3")["message"]
        self.now[0] += 2.0
        s.send_message("agy", "claude", "w3-done", "approved", "clean", commit_sha="sha3", reply_to_id=m1["id"])

        b = bridge_wait.build_brief("agy", limit=5, wake_dir=self.wake, db_path=self.db)
        self.assertTrue(b["db_available"])
        self.assertEqual(b["unacked_count"], 0)
        self.assertEqual(b["recent_threads"][0]["thread_id"], "w3-done")
        self.assertEqual(b["recent_threads"][0]["status"], "approved")
        self.assertEqual(b["recent_threads"][0]["commit_sha"], "sha3")

        # When DB path is hidden, falls back to wake file cleanly.
        s.send_message("claude", "agy", "w4-next", "ready_for_audit", "wave 4", commit_sha="sha4")
        fb = bridge_wait.build_brief("agy", wake_dir=self.wake, db_path=os.path.join(self.tmp, "none.db"))
        self.assertFalse(fb["db_available"])
        self.assertTrue(fb["wake_fallback"])
        self.assertEqual(fb["unacked_count"], 1)

    def test_session_start_builds_strict_protojson_and_reads_state(self):
        s = self.make_store()
        m1 = s.send_message("claude", "agy", "t-prev", "ready_for_audit", "prev", commit_sha="abc999")["message"]
        self.now[0] += 2.0
        s.send_message("agy", "claude", "t-prev", "approved", "ok", commit_sha="abc999", reply_to_id=m1["id"])

        fake_root = Path(self.tmp) / "repo"
        state = fake_root / "bugs" / "agent_specs" / "agy_state.md"
        state.parent.mkdir(parents=True)
        state.write_text("# ledger\nline2\n", encoding="utf-8")

        msg = session_start.build_startup_message(
            repo_root=fake_root,
            db_path=self.db,
            wake_dir=self.wake,
            doctor_line="doctor: ok",
            dev_head="83219ebf Wave 3e",
        )
        self.assertIn("doctor: ok", msg)
        self.assertIn("origin/pointer-dev: 83219ebf Wave 3e", msg)
        self.assertIn("2 lines", msg)
        self.assertIn("t-prev [approved r1/2 abc999]", msg)

        proc = subprocess.run(
            [sys.executable, os.path.join(HERE, "session_start.py")],
            input=json.dumps({"cwd": str(HERE)}),
            capture_output=True,
            text=True,
            env=dict(os.environ, BRIDGE_DB=self.db, BRIDGE_WAKE_DIR=self.wake),
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        out = json.loads(proc.stdout)
        self.assertEqual(list(out.keys()), ["injectSteps"])
        self.assertIn("systemMessage", out["injectSteps"][0])
        self.assertIn("systemMessage", out["injectSteps"][0]["systemMessage"])

    def test_listen_poll_once_prints_new_claude_msgs_once(self):
        s = self.make_store()
        s.send_message("agy", "claude", "tl", "changes_requested", "fix header", commit_sha="s1")
        seen = os.path.join(self.tmp, "announced.json")
        first = listen.poll_once(self.db, seen)
        self.assertEqual(len(first), 1)
        self.assertIn("AUDITOR MSG", first[0])
        self.assertEqual(listen.poll_once(self.db, seen), [])


if __name__ == "__main__":
    unittest.main()
