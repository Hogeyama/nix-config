import http.client, json, sys, tempfile, threading, unittest
from http.server import ThreadingHTTPServer
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parents[1] / "raspi/wake"))
import server

class AppTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(); self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        old = server.APKS; server.APKS = self.dir; self.addCleanup(setattr, server, "APKS", old)
        class Quiet(server.Handler):
            def log_message(self, *a): pass
        self.srv = ThreadingHTTPServer(("127.0.0.1", 0), Quiet)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        self.addCleanup(self.srv.server_close); self.addCleanup(self.srv.shutdown)
    def get(self, path, host="10.8.0.1:8080"):
        c = http.client.HTTPConnection(*self.srv.server_address, timeout=5); self.addCleanup(c.close)
        c.request("GET", path, headers={"Host": host}); r = c.getresponse()
        return r.status, r.read()
    def test_none(self):
        self.assertEqual(json.loads(self.get("/app")[1]), {"version": None})
        self.assertEqual(self.get("/natts.apk")[0], 404)
    def test_newest_by_number(self):
        for name, data in (("natts-9.apk", b"old"), ("natts-10.apk", b"new" * 100000), ("natts-11.apk.part", b""), ("natts-x.apk", b"")):
            (self.dir / name).write_bytes(data)
        self.assertEqual(json.loads(self.get("/app")[1]), {"version": 10})
        self.assertEqual(self.get("/natts.apk"), (200, b"new" * 100000))
    def test_foreign_host(self):
        self.assertEqual(self.get("/natts.apk", "evil.example")[0], 403)

if __name__ == "__main__":
    unittest.main()
