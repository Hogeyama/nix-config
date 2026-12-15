import http.client, json, subprocess, sys, threading, types, unittest
from http.server import ThreadingHTTPServer
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parents[1] / "raspi/wake"))
import server

def result(rc, out="", err=""): return lambda cmd, **k: types.SimpleNamespace(returncode=rc, stdout=out, stderr=err)
URL = "https://claude.ai/code/session_01Abc?from=cli"
DENIED = result(255, err=f"hogeyama@{server.PC}: Permission denied (keyboard-interactive).")

class StarterTest(unittest.TestCase):
    def setUp(self):
        self.t = 0.0; self.s = server.Starter(clock=lambda: self.t)
    def test_ok_and_code_not_in_argv(self):
        seen = {}
        def run(cmd, **k): seen.update(cmd=cmd, **k); return result(0, URL + "\n")(cmd)
        self.s.run = run
        self.assertEqual(self.s.start("repo", "123456"), (200, {"url": URL}))
        self.assertNotIn("123456", " ".join(seen["cmd"])); self.assertEqual(seen["cmd"][-1], "start repo")
    def test_rejects_input(self):
        self.s.run = lambda *a, **k: self.fail("ran ssh")
        for a in (("etc", "123456"), ("repo", "12345"), ("repo", "１２３４５６"), ("repo", "123456\n")):
            self.assertEqual(self.s.start(*a)[0], 400)
    def test_bad_url(self):
        for u in ("https://evil.example/", "javascript:alert(1)", "https://claude.ai.evil/code/x", ""):
            self.s.run = result(0, u); self.assertEqual(self.s.start("repo", "123456")[0], 502)
    def test_lockout(self):
        self.s.run = DENIED
        self.assertEqual([self.s.start("repo", "123456")[0] for _ in range(4)], [403, 403, 403, 429])
        self.t = 601; self.assertEqual(self.s.start("repo", "123456")[0], 403)
    def test_unreachable_is_not_a_failure(self):
        self.s.run = result(255, err="ssh: connect to host: No route to host")
        self.assertEqual([self.s.start("repo", "123456")[0] for _ in range(5)], [502] * 5)
    def test_timeout(self):
        def run(*a, **k): raise subprocess.TimeoutExpired("ssh", 75)
        self.s.run = run; self.assertEqual(self.s.start("repo", "123456")[0], 504)
    def test_one_at_a_time(self):
        self.s.lock.acquire(); self.assertEqual(self.s.start("repo", "123456")[0], 409)

class ControlTest(unittest.TestCase):
    def test_list(self):
        seen = []
        def run(cmd, **k): seen.append(cmd); return result(0, '{"os": "windows", "running": [{"name": "repo"}]}\n')(cmd)
        self.assertEqual(server.control("list", run), (200, {"os": "windows", "running": [{"name": "repo"}]}))
        self.assertEqual(seen[0][-2:], [f"claude-rc-ctl@{server.PC}", "list"]); self.assertIn("BatchMode=yes", seen[0])
    def test_list_from_an_older_pc(self):
        self.assertEqual(server.control("list", result(0, '[]')), (200, {"os": None, "running": []}))
    def test_stop(self): self.assertEqual(server.control("stop repo", result(0)), (200, {}))
    def test_power(self):
        for c in server.POWER: self.assertEqual(server.control(c, result(0)), (200, {}))
    def test_failures(self):
        for r in (result(0, "junk"), result(1), DENIED, result(0, '{"os": "mac", "running": []}'),
                  result(0, '{"os": "nixos"}'), result(0, '"x"')):
            self.assertEqual(server.control("list", r)[0], 502)
        def slow(*a, **k): raise subprocess.TimeoutExpired("ssh", 110)
        self.assertEqual(server.control("stop repo", slow)[0], 504)

class HttpTest(unittest.TestCase):
    def setUp(self):
        self.h = ThreadingHTTPServer(("127.0.0.1", 0), server.Handler); self.addCleanup(self.h.server_close)
        self.host = f"127.0.0.1:{self.h.server_port}"; server.HOSTS = {self.host}
        self.woken = []; server.wake = lambda: self.woken.append(1)
        server.Handler.starter = server.Starter(run=result(0, URL))
        server.Handler.log_message = lambda *a: None
        threading.Thread(target=self.h.serve_forever, daemon=True).start(); self.addCleanup(self.h.shutdown)
    def req(self, m, p, body=None, **h):
        c = http.client.HTTPConnection(self.host); c.request(m, p, body, h); r = c.getresponse(); d = r.read(); c.close(); return r.status, d
    def test_pages(self):
        for p in ("/", "/app.js"): self.assertEqual(self.req("GET", p)[0], 200)
        self.assertEqual(self.req("GET", "/../server.py")[0], 404)
    def test_foreign_host_and_origin(self):
        self.assertEqual(self.req("GET", "/", Host="evil.example")[0], 403)
        self.assertEqual(self.req("POST", "/wake", "{}")[0], 403)
        self.assertEqual(self.req("POST", "/wake", "{}", Origin="http://evil.example")[0], 403)
        self.assertEqual(self.woken, [])
    def test_actions(self):
        o = {"Origin": f"http://{self.host}"}
        self.assertEqual(self.req("POST", "/wake", "{}", **o)[0], 200); self.assertEqual(self.woken, [1])
        s, d = self.req("POST", "/start", json.dumps({"dir": "repo", "code": "123456"}), **o)
        self.assertEqual((s, json.loads(d)), (200, {"url": URL}))
        ran = []; self.addCleanup(setattr, server.Handler, "control", staticmethod(server.control))
        server.Handler.control = staticmethod(lambda c: (ran.append(c), (200, {}))[1])
        self.assertEqual(self.req("GET", "/list")[0], 200)
        self.assertEqual(self.req("POST", "/stop", '{"dir": "repo"}')[0], 403)
        self.assertEqual(self.req("POST", "/stop", '{"dir": "sshd"}', **o)[0], 400)
        self.assertEqual(self.req("POST", "/stop", '{"dir": "repo"}', **o)[0], 200)
        self.assertEqual(self.req("POST", "/power", '{"action": "switch-os"}')[0], 403)
        for bad in ('{"action": "reboot"}', '{"action": "stop repo"}', '{}'):
            self.assertEqual(self.req("POST", "/power", bad, **o)[0], 400)
        self.assertEqual(self.req("POST", "/power", '{"action": "switch-os"}', **o)[0], 200)
        self.assertEqual(self.req("POST", "/power", '{"action": "poweroff"}', **o)[0], 200)
        self.assertEqual(ran, ["list", "stop repo", "switch-os", "poweroff"])
        for bad in ("x", "[]", "x" * 2000): self.assertEqual(self.req("POST", "/start", bad, **o)[0], 400)

if __name__ == "__main__": unittest.main()
