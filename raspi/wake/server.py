#!/usr/bin/env python3
"""Web page that wakes the PC and starts, lists and stops Claude Remote Control.

It also powers the PC off and reboots it into the other OS of its dual boot.

Listens on the socket systemd passes in (claude-wake.socket: WireGuard only).
The SSH key it uses can only start, list and stop those services, and do
those two power actions. To start one
the PC also asks for a TOTP code, which is typed into the page, used once and
never stored.
"""
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PC = "192.168.11.4"
BROADCAST = "192.168.11.255"
MAC = "a8:a1:59:b3:98:96"
DIRS = ("nix-config", "repo")
# claude-rc-ctl's power commands. Like stopping, they need no code.
POWER = ("poweroff", "switch-os")
HERE = Path(__file__).resolve().parent
STATE = Path(os.environ.get("STATE_DIRECTORY", "/var/lib/claude-wake"))
HOSTS = set(os.environ.get("CLAUDE_WAKE_HOSTS", "10.8.0.1:8080").split())
URL = re.compile(r"https://claude\.ai/code[/?][A-Za-z0-9_=?&/-]+")
# natts-VERSION.apk, put there by android/publish.sh in the natts repository.
APKS = Path("/srv/natts-app")
MAX_FAILURES, LOCK_SECONDS = 3, 600


def wake():
    packet = b"\xff" * 6 + bytes.fromhex(MAC.replace(":", "")) * 16
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        s.sendto(packet, (BROADCAST, 9))


def pc_ready():
    try:
        socket.create_connection((PC, 22), timeout=1.5).close()
        return True
    except OSError:
        return False


def ssh_command(user, command, *options):
    return [
        "ssh", "-F", "none", "-T",
        "-i", str(STATE / "id_ed25519"), "-o", "IdentitiesOnly=yes",
        "-o", "StrictHostKeyChecking=yes",
        "-o", f"UserKnownHostsFile={STATE / 'known_hosts'}",
        "-o", "ConnectTimeout=10", *options, f"{user}@{PC}", command,
    ]


SSH_ENV = {"PATH": "/usr/bin:/bin", "HOME": str(STATE), "LC_ALL": "C.UTF-8"}


def listing(stdout):
    """The reply to /list. os is "nixos", "windows", or None from a PC that predates it."""
    found = json.loads(stdout)
    if isinstance(found, list):
        return {"os": None, "running": found}
    if not isinstance(found, dict) or not isinstance(found.get("running"), list) \
            or found.get("os") not in ("nixos", "windows"):
        raise ValueError(stdout)
    return {"os": found["os"], "running": found["running"]}


def control(command, run=subprocess.run):
    """Run a command of claude-rc-ctl on the PC, which needs no code: (HTTP status, reply)

    "list", "stop NAME", "poweroff", or "switch-os" (reboot into the other OS).
    """
    cmd = ssh_command("claude-rc-ctl", command, "-o", "BatchMode=yes")
    try:
        # Longer than the 90 seconds systemd gives a service to stop.
        r = run(cmd, env=SSH_ENV, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=110)
    except subprocess.TimeoutExpired:
        return 504, {"error": "PC からの応答が時間内に来ませんでした"}
    if r.returncode == 0:
        try:
            return 200, listing(r.stdout) if command == "list" else {}
        except ValueError:
            pass
    print(f"{command} failed ({r.returncode}): {r.stderr.strip()[-300:]}", file=sys.stderr)
    return 502, {"error": "PC に接続できませんでした" if r.returncode == 255 else "PC で実行できませんでした"}


def latest_apk():
    """(version, path) of the newest app, or None"""
    found = [(int(m[1]), p) for p in APKS.glob("natts-*.apk") if (m := re.fullmatch(r"natts-([0-9]+)\.apk", p.name))]
    return max(found, default=None)


class Starter:
    """Runs one SSH login at a time and pauses after repeated failures."""

    def __init__(self, run=subprocess.run, clock=time.monotonic):
        self.run, self.clock = run, clock
        self.lock = threading.Lock()
        self.failures, self.locked_until = 0, 0.0

    def start(self, name, code):
        """(HTTP status, reply)"""
        if name not in DIRS or not re.fullmatch(r"[0-9]{6}", code, re.ASCII):
            return 400, {"error": "ディレクトリか 6 桁コードが正しくありません"}
        if not self.lock.acquire(blocking=False):
            return 409, {"error": "ほかの起動処理が終わるのを待ってください"}
        try:
            wait = self.locked_until - self.clock()
            if wait > 0:
                return 429, {"error": f"失敗が続いたので、あと {int(wait // 60) + 1} 分は受け付けません"}
            return self._ssh(name, code)
        finally:
            self.lock.release()

    def _ssh(self, name, code):
        cmd = ssh_command("hogeyama", f"start {name}", "-o", "NumberOfPasswordPrompts=1")
        env = {
            **SSH_ENV,
            "SSH_ASKPASS": str(HERE / "askpass"), "SSH_ASKPASS_REQUIRE": "force",
            "CLAUDE_WAKE_CODE": code,
        }
        try:
            r = self.run(cmd, env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=75)
        except subprocess.TimeoutExpired:
            return 504, {"error": "PC からの応答が時間内に来ませんでした"}
        # 255 is ssh's own failure; anything else came from the start command.
        if r.returncode == 255:
            print(f"ssh failed: {r.stderr.strip()[-300:]}", file=sys.stderr)
            if "Permission denied" not in r.stderr:
                return 502, {"error": "PC に接続できませんでした"}
            self.failures += 1
            if self.failures >= MAX_FAILURES:
                self.failures, self.locked_until = 0, self.clock() + LOCK_SECONDS
            return 403, {"error": "ログインできませんでした。新しいコードで試してください"}
        self.failures = 0
        url = URL.fullmatch(r.stdout.strip())
        if r.returncode == 0 and url:
            return 200, {"url": url.group()}
        print(f"start failed ({r.returncode}): {r.stderr.strip()[-300:]}", file=sys.stderr)
        return 502, {"error": f"PC で起動できませんでした: {r.stderr.strip()[-200:]}"}


class Handler(BaseHTTPRequestHandler):
    starter = Starter()
    control = staticmethod(control)
    timeout = 20
    server_version, sys_version = "claude-wake", ""

    def reply(self, status, body, ctype="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode()
        self.send_response(status)
        for k, v in {
            "Content-Type": f"{ctype}; charset=utf-8", "Content-Length": str(len(data)),
            "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff",
            "Referrer-Policy": "no-referrer",
            "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; script-src 'self'; "
                                       "connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
        }.items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)

    def send_apk(self):
        apk = latest_apk()
        if not apk:
            return self.reply(404, {"error": "アプリが置かれていません"})
        with apk[1].open("rb") as f:
            self.send_response(200)
            self.send_header("Content-Type", "application/vnd.android.package-archive")
            self.send_header("Content-Length", str(os.fstat(f.fileno()).st_size))
            self.send_header("Content-Disposition", 'attachment; filename="natts.apk"')
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            # In pieces: the timeout applies to each write, and all of it at
            # once could take longer than that on a phone.
            shutil.copyfileobj(f, self.wfile)

    def host_ok(self):  # DNS rebinding
        return self.headers.get("Host") in HOSTS

    def do_GET(self):
        if not self.host_ok():
            return self.reply(403, {"error": "wrong host"})
        if self.path == "/":
            return self.reply(200, (HERE / "index.html").read_bytes(), "text/html")
        if self.path == "/app.js":
            return self.reply(200, (HERE / "app.js").read_bytes(), "text/javascript")
        if self.path == "/status":
            return self.reply(200, {"ready": pc_ready()})
        if self.path == "/list":
            return self.reply(*self.control("list"))
        if self.path == "/app":
            apk = latest_apk()
            return self.reply(200, {"version": apk and apk[0]})
        if self.path == "/natts.apk":
            return self.send_apk()
        self.reply(404, {"error": "not found"})

    def do_POST(self):
        # Another site cannot send this Origin, so it cannot press the buttons.
        if not self.host_ok() or self.headers.get("Origin") != f"http://{self.headers['Host']}":
            return self.reply(403, {"error": "wrong origin"})
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 <= size <= 1000:
                raise ValueError
            body = json.loads(self.rfile.read(size) or b"{}")
            name, code = str(body.get("dir", "")), str(body.get("code", ""))
            action = str(body.get("action", ""))
        except (ValueError, AttributeError):
            return self.reply(400, {"error": "bad request"})
        if self.path == "/wake":
            wake()
            return self.reply(200, {})
        if self.path == "/start":
            return self.reply(*self.starter.start(name, code))
        if self.path == "/stop":
            if name not in DIRS:
                return self.reply(400, {"error": "ディレクトリが正しくありません"})
            return self.reply(*self.control(f"stop {name}"))
        if self.path == "/power":
            if action not in POWER:
                return self.reply(400, {"error": "操作が正しくありません"})
            return self.reply(*self.control(action))
        self.reply(404, {"error": "not found"})


def main():
    if os.environ.get("LISTEN_FDS") != "1":
        sys.exit("start this through claude-wake.socket")
    server = ThreadingHTTPServer(("", 0), Handler, bind_and_activate=False)
    server.socket.close()
    server.socket = socket.socket(fileno=3)
    server.serve_forever()


if __name__ == "__main__":
    main()
