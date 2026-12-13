import json, os, subprocess, sys, tempfile, time, unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parents[1] / "modules/networking/claude-rc"))
import idle

H = 3600


class Idle(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory(); self.addCleanup(t.cleanup)
        self.d = Path(t.name); self.now = time.time()
        self.age("started", 0)

    def age(self, name, hours, text=None):
        p = self.d / name
        if text is not None: p.write_text(text)
        else: p.touch()
        os.utime(p, (self.now - hours * H,) * 2)

    def ev(self, name, sid="s1", **k):
        idle.record(self.d, {"hook_event_name": name, "session_id": sid, **k})

    def test_never_used(self):
        self.age("started", 1.9); self.assertFalse(idle.unused(self.d, self.now))
        self.age("started", 2.1); self.assertTrue(idle.unused(self.d, self.now))

    def test_not_running(self):
        (self.d / "started").unlink(); self.assertFalse(idle.unused(self.d, self.now))

    def test_long_command_is_not_idle(self):
        self.age("started", 8); self.age("a.session", 3, "busy")
        self.assertFalse(idle.unused(self.d, self.now))

    def test_stale_busy(self):
        self.age("started", 8); self.age("a.session", 6.1, "busy")
        self.assertTrue(idle.unused(self.d, self.now))

    def test_all_sessions_must_be_idle(self):
        self.age("started", 8); self.age("a.session", 3, "idle"); self.age("b.session", 1, "idle")
        self.assertFalse(idle.unused(self.d, self.now))
        self.age("b.session", 2.1, "idle"); self.assertTrue(idle.unused(self.d, self.now))

    def test_events(self):
        f = self.d / "s1.session"
        self.ev("UserPromptSubmit"); self.assertEqual(f.read_text(), "busy")
        self.ev("Notification", notification_type="permission_prompt"); self.assertEqual(f.read_text(), "idle")
        self.ev("PostToolUse"); self.assertEqual(f.read_text(), "busy")
        self.ev("Stop"); self.assertEqual(f.read_text(), "idle")
        self.age("s1.session", 1)
        before = f.stat().st_mtime
        self.ev("Notification", notification_type="idle_prompt")
        self.assertEqual(f.stat().st_mtime, before)
        self.ev("SessionEnd"); self.assertFalse(f.exists())

    def test_bad_session_id(self):
        self.ev("Stop", sid="../evil"); self.assertEqual([p.name for p in self.d.iterdir()], ["started"])

    def test_running(self):
        run = lambda: idle.running([("x", self.d), ("off", self.d / "none")], self.now)
        self.age("started", 0.5)
        self.assertEqual(run(), [{"name": "x", "busy": 0, "idle": 0, "stops_in": 5400}])
        self.age("a.session", 1, "busy"); self.age("b.session", 0.25, "idle"); self.age("c.session", 7, "busy")
        self.assertEqual(run(), [{"name": "x", "busy": 1, "idle": 1, "stops_in": None}])
        self.age("a.session", 3, "idle"); self.age("b.session", 3, "idle"); self.age("started", 3)
        self.assertEqual(run()[0]["stops_in"], 0)

    def test_cli(self):
        s = str(Path(idle.__file__))
        for bad in ("", "[]", "null", "{}"):
            r = subprocess.run([sys.executable, s, "hook", str(self.d)], input=bad, text=True, capture_output=True)
            self.assertEqual((r.returncode, r.stdout), (0, ""))
        self.age("started", 3)
        r = subprocess.run([sys.executable, s, "check", f"x={self.d}"], text=True, capture_output=True)
        self.assertEqual(r.stdout, "x\n")
        r = subprocess.run([sys.executable, s, "list", f"x={self.d}"], text=True, capture_output=True)
        self.assertEqual([x["name"] for x in json.loads(r.stdout)], ["x"])


if __name__ == "__main__":
    unittest.main()
