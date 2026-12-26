#!/usr/bin/env python3
# ai-link against a fake tailscale and fake Ollamas on loopback addresses.
import http.server
import json
import os
import pathlib
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.request

SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "pkgs/scripts/ai-link.py"


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def ollama(ip, port, name):
    class H(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            body = json.dumps({"version": "1", "who": name}).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *a):
            pass
    srv = http.server.ThreadingHTTPServer((ip, port), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


def peer(name, ip, user=1, online=True, tags=None):
    return {"HostName": name, "DNSName": f"{name}.t.ts.net.", "TailscaleIPs": [ip], "UserID": user,
            "Online": online, **({"Tags": tags} if tags else {})}


class Link(unittest.TestCase):
    def setUp(self):
        self.dir = pathlib.Path(tempfile.mkdtemp())
        self.far, self.near = free_port(), free_port()
        self.servers, self.proc = [], None

    def tearDown(self):
        if self.proc:
            self.proc.kill()
            self.proc.wait()
        for s in self.servers:
            s.shutdown()
            s.server_close()

    def start(self, peers, want="auto"):
        (self.dir / "status.json").write_text(json.dumps({"Self": {"UserID": 1}, "Peer": {str(i): p for i, p in enumerate(peers)}}))
        ts = self.dir / "tailscale"
        ts.write_text(f"#!/bin/sh\ncat {self.dir}/status.json\n")
        ts.chmod(0o755)
        env = {**os.environ, "PATH": f"{self.dir}:{os.environ['PATH']}", "AI_FROM": want,
               "LISTEN_PORT": str(self.near), "OLLAMA_PORT": str(self.far)}
        self.proc = subprocess.Popen([sys.executable, str(SCRIPT)], env=env, stdout=subprocess.DEVNULL)
        for _ in range(100):
            with socket.socket() as s:
                if s.connect_ex(("127.0.0.1", self.near)) == 0:
                    return
            time.sleep(0.05)
        self.fail("ai-link didn't start")

    def who(self):
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{self.near}/api/version", timeout=10) as r:
                return json.load(r)["who"]
        except OSError:
            return None

    def test_auto_takes_only_my_own_online_untagged_devices(self):
        for ip, name in (("127.0.0.2", "friend"), ("127.0.0.3", "tagged"), ("127.0.0.4", "desktop")):
            self.servers.append(ollama(ip, self.far, name))
        self.start([peer("a-friend", "127.0.0.2", user=2), peer("b-tagged", "127.0.0.3", tags=["tag:x"]),
                    peer("c-phone", "127.0.0.9"), peer("mpi", "127.0.0.4")])
        self.assertEqual(self.who(), "desktop")

    def test_a_named_desktop_wins(self):
        self.servers += [ollama("127.0.0.2", self.far, "other"), ollama("127.0.0.3", self.far, "chosen")]
        self.start([peer("aaa", "127.0.0.2"), peer("mpi", "127.0.0.3")], want="MPI")
        self.assertEqual(self.who(), "chosen")

    def test_desktop_off_then_back(self):
        self.start([peer("mpi", "127.0.0.4")])
        self.assertIsNone(self.who())
        self.servers.append(ollama("127.0.0.4", self.far, "desktop"))
        self.assertEqual(self.who(), "desktop")


if __name__ == "__main__":
    unittest.main()
