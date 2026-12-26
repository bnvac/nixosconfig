"""The server-chat runner against a fake BenOS, a scripted stand-in model and fake systemctl."""
import importlib.util, json, os, pathlib, tempfile, threading, unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "pkgs/scripts/server-chat.py"


class Fake:
    """BenOS and Ollama in one: records events, hands out scripted model replies."""
    def __init__(self):
        self.events, self.replies, self.polls, self.seen = [], [], [], []
        self.decision, self.pulled, self.pull_total = "approved", [], 1000
        fake = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def send(self, obj, raw=None):
                body = raw if raw is not None else json.dumps(obj).encode()
                self.send_response(200); self.send_header("content-length", str(len(body))); self.end_headers(); self.wfile.write(body)
            def do_GET(self): self.send({"models": [{"name": "qwen:7b"}]})
            def do_POST(self):
                b = json.loads(self.rfile.read(int(self.headers["content-length"])))
                if self.path == "/api/chat":
                    fake.seen.append(b); self.send(fake.replies.pop(0))
                elif self.path == "/api/pull":
                    fake.pulled.append(b["model"])
                    self.send(None, raw=(json.dumps({"status": "pulling", "total": fake.pull_total, "completed": 0}) + "\n" + json.dumps({"status": "success"}) + "\n").encode())
                elif self.path == "/api/agent/chat/poll":
                    fake.polls.append(b); self.send({"job": None, "commands": [], "intervalSec": 1, "decision": fake.decision if b.get("waiting") else None})
                else:
                    fake.events.append(b); self.send({"actionId": "00000000-0000-4000-8000-000000000001"})
        self.srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        self.url = f"http://127.0.0.1:{self.srv.server_address[1]}"


def call(tool, /, **args):
    return {"message": {"role": "assistant", "content": "", "tool_calls": [{"function": {"name": tool, "arguments": args}}]}}


def say(text):
    return {"message": {"role": "assistant", "content": text}}


class RunnerTest(unittest.TestCase):
    def setUp(self):
        self.fake = Fake()
        self.dir = pathlib.Path(tempfile.mkdtemp())
        self.calls = self.dir / "calls"
        for name, body in [("systemctl", 'echo active'), ("journalctl", 'echo "started ok"; echo "password=hunter2"; echo "Authorization: Bearer abcdef123456"')]:
            p = self.dir / name
            p.write_text(f'#!/bin/sh\necho "{name} $*" >> {self.calls}\n{body}\n'); p.chmod(0o755)
        os.environ.update(
            BENOS_URL=self.fake.url, BENOS_AGENT_TOKEN="benos_agent_test", OLLAMA_URL=self.fake.url,
            PATH=f"{self.dir}:{os.environ['PATH']}", SERVICES=json.dumps({"jellyfin": ["jellyfin.service"]}),
            ROUTABLE=json.dumps(["jellyfin"]), FIXED_ROUTES=json.dumps({"transmission": "vpn"}),
            ROUTES_FILE=str(self.dir / "routes.json"), VPN_STATE=str(self.dir / "vpn"), DISK_PATH=str(self.dir), MIN_FREE_GB="0")
        spec = importlib.util.spec_from_file_location("runner", SCRIPT)
        self.r = importlib.util.module_from_spec(spec); spec.loader.exec_module(self.r)

    def tearDown(self): self.fake.srv.shutdown(); self.fake.srv.server_close()

    def run_job(self, *replies):
        self.fake.replies = list(replies)
        self.r.handle_job({"messageId": "00000000-0000-4000-8000-0000000000aa", "model": "qwen:7b", "history": [{"role": "user", "content": "fix it"}]})
        return [e["type"] for e in self.fake.events]

    def ran(self): return self.calls.read_text() if self.calls.exists() else ""

    def test_reads_run_without_approval_and_secrets_are_blanked(self):
        self.assertEqual(self.run_job(call("service_logs", service="jellyfin"), say("Looks fine.")), ["step", "message", "done"])
        out = self.fake.events[0]["result"]
        self.assertIn("started ok", out)
        self.assertNotIn("hunter2", out)
        self.assertNotIn("abcdef123456", out)
        self.assertNotIn("hunter2", json.dumps(self.fake.seen[-1]))

    def test_restart_waits_for_approval_then_runs(self):
        self.assertEqual(self.run_job(call("restart_service", service="jellyfin"), say("Done.")), ["propose", "result", "message", "done"])
        self.assertIn("systemctl restart jellyfin.service", self.ran())

    def test_rejected_means_nothing_runs(self):
        self.fake.decision = "rejected"
        self.assertEqual(self.run_job(call("restart_service", service="jellyfin"), say("Ok, leaving it.")), ["propose", "message", "done"])
        self.assertNotIn("restart", self.ran())

    def test_unknown_service_tool_and_bad_model_name_do_nothing(self):
        types = self.run_job(call("restart_service", service="sshd"), call("run_shell", cmd="rm -rf /"),
                             call("pull_model", name="evil.example.com/x/y"), call("pull_model", name="--help"),
                             {"message": {"tool_calls": [{"function": {"name": "restart_service", "arguments": "junk"}}]}}, say("Sorry."))
        self.assertEqual(types, ["message", "done"])
        self.assertEqual(self.ran(), "")
        self.assertEqual(self.fake.pulled, [])

    def test_stops_after_eight_actions(self):
        types = self.run_job(*[call("service_status", service="jellyfin")] * 9)
        self.assertEqual(types.count("step"), 8)
        self.assertEqual(types[-2:], ["message", "done"])

    def test_download_refused_when_disk_would_drop_below_the_floor(self):
        self.r.MIN_FREE = 0
        self.fake.pull_total = 10**18
        self.run_job(call("pull_model", name="qwen2.5-coder:7b"), say("No room."))
        result = next(e for e in self.fake.events if e["type"] == "result")
        self.assertFalse(result["ok"])
        self.assertIn("disk", result["result"])

    def test_route_command_writes_only_known_services(self):
        self.r.run_command({"id": "a", "name": "set_route", "args": {"service": "jellyfin", "route": "vpn"}})
        self.assertEqual(json.loads((self.dir / "routes.json").read_text()), {"jellyfin": "vpn"})
        self.assertIn("systemctl restart homelab-routes.service", self.ran())
        self.assertIn({"service": "jellyfin", "route": "vpn", "switchable": True}, self.r.routes())
        for bad in [{"service": "transmission", "route": "home"}, {"service": "jellyfin", "route": "tor"}]:
            self.r.run_command({"id": "b", "name": "set_route", "args": bad})
            self.assertFalse(self.fake.events[-1]["ok"])
        self.r.run_command({"id": "c", "name": "restart_service", "args": {"service": "jellyfin"}})
        self.assertFalse(self.fake.events[-1]["ok"], "only route switches come from the Tunnels page")
        self.assertEqual(json.loads((self.dir / "routes.json").read_text()), {"jellyfin": "vpn"})

    def test_a_switch_that_fails_to_apply_is_not_shown_as_switched(self):
        (self.dir / "systemctl").write_text("#!/bin/sh\necho nope; exit 1\n")
        self.r.run_command({"id": "a", "name": "set_route", "args": {"service": "jellyfin", "route": "vpn"}})
        self.assertFalse(self.fake.events[-1]["ok"])
        self.assertIn({"service": "jellyfin", "route": "home", "switchable": True}, self.r.routes())

    def test_a_download_from_the_page_runs_beside_the_chat_and_only_once(self):
        calls = []
        self.r.pull_model = lambda name: (calls.append(name), __import__("time").sleep(0.3), (True, "success"))[2]
        cmd = {"id": "d", "name": "pull_model", "args": {"name": "hf.co/org/repo-GGUF"}}
        self.r.run_command(cmd)
        self.r.run_command(cmd)                 # listed again while still running
        self.r.downloading["d"].join(5)
        self.assertEqual(calls, ["hf.co/org/repo-GGUF"])
        self.assertTrue(self.fake.events[-1]["ok"])

    def test_a_download_of_anything_else_is_refused(self):
        self.r.run_command({"id": "e", "name": "pull_model", "args": {"name": "http://evil/x"}})
        self.r.downloading["e"].join(5)
        self.assertFalse(self.fake.events[-1]["ok"])


if __name__ == "__main__":
    unittest.main()
