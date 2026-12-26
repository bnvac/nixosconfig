#!/usr/bin/env python3
# model-share's export: Ollama's models as named .gguf links, kept in step.
import importlib.util
import json
import os
import pathlib
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "pkgs/scripts/model-share.py"


class Export(unittest.TestCase):
    def setUp(self):
        self.d = pathlib.Path(tempfile.mkdtemp())
        self.store, self.out = self.d / "models", self.d / "models/gguf"
        os.environ.update(OLLAMA_MODELS=str(self.store), GGUF_DIR=str(self.out), STATE_FILE=str(self.d / "s.json"),
                          SHARE_USER_UID=str(os.getuid()), SHARE_DIRS=str(self.d / "none"))
        spec = importlib.util.spec_from_file_location("model_share", SCRIPT)
        self.m = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.m)

    def model(self, path, digest):
        (self.store / "blobs").mkdir(parents=True, exist_ok=True)
        (self.store / "blobs" / f"sha256-{digest}").write_bytes(b"GGUF" + digest.encode())
        f = self.store / "manifests" / path
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(json.dumps({"layers": [{"mediaType": "application/vnd.ollama.image.model", "digest": f"sha256:{digest}"},
                                            {"mediaType": "application/vnd.ollama.image.license", "digest": "sha256:x"}]}))
        return f

    def test_links_appear_and_go_with_the_model(self):
        a = self.model("registry.ollama.ai/library/qwen/7b", "aa")
        self.model("hf.co/org/Repo-GGUF/Q4_K_M", "bb")
        self.m.export()
        self.m.export()
        self.assertEqual((self.out / "qwen-7b/qwen-7b.gguf").read_bytes(), b"GGUFaa")
        self.assertEqual((self.out / "org-Repo-GGUF-Q4_K_M/org-Repo-GGUF-Q4_K_M.gguf").read_bytes(), b"GGUFbb")
        a.unlink()
        self.m.export()
        self.assertFalse((self.out / "qwen-7b").exists())
        self.assertTrue((self.out / "org-Repo-GGUF-Q4_K_M").exists())


if __name__ == "__main__":
    unittest.main()
