#!/usr/bin/env python3
# The warning before a level switch: who is listed, and that "no" changes nothing.
import importlib.util
import os
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "pkgs/scripts/tunnel.py"
spec = importlib.util.spec_from_file_location("tunnel", SCRIPT)
tunnel = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tunnel)


def level(name, **kw):
    return {"name": name, **{k: "clear" for k, _t, _a in tunnel.ROWS}, **kw}


APPS = {"browser": {"brave": ["My bank - Brave"]}, "chat": {"discord": []}}


class Warn(unittest.TestCase):
    def test_only_changed_kinds_with_something_open(self):
        text = "\n".join(tunnel.warning(level("a"), level("b", browser="vpn", games="block"), APPS))
        self.assertIn("brave: My bank - Brave", text)
        self.assertNotIn("discord", text)
        self.assertNotIn("Games", text)
        self.assertEqual(tunnel.warning(level("a"), level("b", games="block"), APPS), [])

    def test_app_name_comes_from_its_scope(self):
        line = "0::/user.slice/x/tunnel.slice/tunnel-chat.slice/tunnel-chat-discord-12-18f90e.scope\n"
        with mock.patch("builtins.open", mock.mock_open(read_data=line)):
            self.assertEqual(tunnel.cgroup_app(1), ("chat", "discord"))

    def test_no_keeps_the_level(self):
        data = {"active": "a", "levels": [level("a"), level("b", chat="vpn")]}
        with mock.patch.object(tunnel, "open_apps", return_value=APPS), mock.patch.object(tunnel, "save") as save, \
                mock.patch.object(sys.stdin, "isatty", return_value=True), mock.patch("builtins.input", return_value=""):
            with self.assertRaises(SystemExit):
                tunnel.switch(data, "b")
        save.assert_not_called()
        self.assertEqual(data["active"], "a")


if __name__ == "__main__":
    os.environ.pop("TUNNEL_YES", None)
    unittest.main()
