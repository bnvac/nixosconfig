#!/usr/bin/env python3
# model-share — models you download elsewhere (Unsloth Studio, LM Studio,
# Hugging Face, ~/Downloads) show up in Ollama, and so in Open WebUI.
#
# Every GGUF found is registered with Ollama. On the same disk the file is
# hard-linked into Ollama's store (no second copy); across disks Ollama has to
# keep its own copy. Only your own files are taken. A model you later remove
# from Ollama stays removed. Runs as root from a timer (model-share.service).
#
#   env: SHARE_DIRS (":"-separated), SHARE_USER_UID, OLLAMA_MODELS,
#        OLLAMA_URL, STATE_FILE
import hashlib
import http.client
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

URL = os.environ.get("OLLAMA_URL", "http://127.0.0.1:11434")
STORE = os.environ["OLLAMA_MODELS"]
STATE = os.environ["STATE_FILE"]
UID = int(os.environ["SHARE_USER_UID"])
DIRS = [d for d in os.environ["SHARE_DIRS"].split(":") if d]
SETTLE = int(os.environ.get("SHARE_SETTLE", "60"))   # still being written: leave it
SPLIT = re.compile(r"^(.*)-(\d{5})-of-(\d{5})\.gguf$", re.I)


def api(method, path, data=None, headers=None):
    req = urllib.request.Request(URL + path, data=data, headers=headers or {}, method=method)
    with urllib.request.urlopen(req, timeout=3600) as r:
        return r.read()


def mine(path):
    """A readable GGUF that belongs to the user (and has finished arriving)."""
    try:
        real = os.path.realpath(path)
        st = os.stat(real)
        if st.st_uid != UID or time.time() - st.st_mtime < SETTLE:
            return None
        with open(real, "rb") as f:
            if f.read(4) != b"GGUF":
                return None
        return real, st
    except OSError:
        return None


def find():
    """{name: [(file name, real path, stat), …]} for every model on disk."""
    folders = {}
    for top in DIRS:
        for root, _, files in os.walk(top):
            for f in files:
                if f.lower().endswith(".gguf") and not f.startswith("ggml-vocab"):
                    got = mine(os.path.join(root, f))
                    if got:
                        folders.setdefault(root, {})[f] = got
    models = {}
    for root, files in sorted(folders.items()):
        projectors = sorted(f for f in files if "mmproj" in f.lower())
        groups = {}
        for f in sorted(files):
            if f in projectors:
                continue
            m = SPLIT.match(f)
            stem = m.group(1) if m else f[:-5]
            groups.setdefault((stem, int(m.group(3)) if m else 1), []).append(f)
        for (stem, parts), names in groups.items():
            if len(names) != parts:
                continue                       # a split model that isn't all here yet
            if projectors:
                names = names + projectors[:1]  # vision models need theirs
            name = re.sub(r"[^a-z0-9._-]+", "-", stem.lower()).strip("-._")[:70]
            if name and name not in models:
                models[name] = [(n, *files[n]) for n in names]
    return models


def digest(path, st, cache):
    base = os.path.basename(path)
    if re.fullmatch(r"[0-9a-f]{64}", base):     # Hugging Face's cache names files by hash
        return base
    key = f"{path}:{st.st_size}:{int(st.st_mtime)}"
    if key not in cache:
        h = hashlib.sha256()
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 22), b""):
                h.update(chunk)
        cache[key] = h.hexdigest()
    return cache[key]


def put_blob(path, st, sha):
    blob = os.path.join(STORE, "blobs", f"sha256-{sha}")
    if os.path.exists(blob):
        return "already there"
    if st.st_mode & 0o004:
        try:
            os.makedirs(os.path.dirname(blob), exist_ok=True)
            os.link(path, blob)
            return "linked"
        except OSError:
            pass                                # another disk: fall through
    u = urllib.parse.urlparse(URL)
    c = http.client.HTTPConnection(u.hostname, u.port, timeout=3600)
    with open(path, "rb") as f:
        c.request("POST", f"/api/blobs/sha256:{sha}", body=f, headers={"Content-Length": str(st.st_size)})
        r = c.getresponse()
        r.read()
    if r.status not in (200, 201):
        raise OSError(f"Ollama refused the file (HTTP {r.status})")
    return "copied (a different disk)"


def export():
    """Every Ollama model as a plainly named .gguf (a link, no second copy) in
    GGUF_DIR, so LM Studio and other GGUF apps can read the same store."""
    out = os.environ.get("GGUF_DIR")
    if not out:
        return
    manifests, want = os.path.join(STORE, "manifests"), {}
    for root, _, files in os.walk(manifests):
        for f in files:
            parts = os.path.relpath(os.path.join(root, f), manifests).split(os.sep)[1:]   # drop the registry host
            if parts[:1] == ["library"]:
                parts = parts[1:]
            name = re.sub(r"[^A-Za-z0-9._-]+", "-", "-".join(parts)).strip("-.")
            try:
                with open(os.path.join(root, f)) as fh:
                    layers = json.load(fh)["layers"]
                for layer in layers:
                    kind = {"application/vnd.ollama.image.model": "",
                            "application/vnd.ollama.image.projector": "-mmproj"}.get(layer["mediaType"])
                    blob = os.path.join(STORE, "blobs", layer["digest"].replace(":", "-"))
                    if name and kind is not None and os.path.isfile(blob):
                        want[os.path.join(out, name, f"{name}{kind}.gguf")] = blob
            except (OSError, ValueError, KeyError, TypeError):
                continue
    for link, blob in want.items():
        os.makedirs(os.path.dirname(link), exist_ok=True)
        if not os.path.islink(link):
            os.symlink(blob, link)
        elif os.readlink(link) != blob:
            os.unlink(link)
            os.symlink(blob, link)
    for root, _, files in os.walk(out, topdown=False):          # removed models
        for f in files:
            path = os.path.join(root, f)
            if os.path.islink(path) and path not in want:
                os.unlink(path)
        if root != out and not os.listdir(root):
            os.rmdir(root)


def main():
    export()
    try:
        have = {m["name"] for m in json.loads(api("GET", "/api/tags"))["models"]}
    except (OSError, ValueError, KeyError):
        print("model-share: Ollama isn't answering; trying again later")
        return 0
    try:
        with open(STATE) as f:
            state = json.load(f)
    except (OSError, ValueError):
        state = {}
    done, cache = state.setdefault("models", {}), state.setdefault("hashes", {})
    failed = 0

    def save():
        with open(STATE + ".new", "w") as f:
            json.dump(state, f)
        os.replace(STATE + ".new", STATE)

    for name, files in find().items():
        sig = "|".join(f"{n}:{st.st_size}" for n, _, st in files)
        if done.get(name) == sig:
            continue
        if f"{name}:latest" in have and name not in done:
            continue                            # you already have a model by this name
        try:
            refs, how = {}, []
            for fname, path, st in files:
                sha = digest(path, st, cache)
                how.append(put_blob(path, st, sha))
                refs[fname] = f"sha256:{sha}"
            body = json.dumps({"model": name, "files": refs, "stream": False}).encode()
            out = json.loads(api("POST", "/api/create", body, {"Content-Type": "application/json"}))
            if out.get("status") != "success":
                raise OSError(out.get("error", "not created"))
            done[name] = sig
            print(f"model-share: added {name} ({', '.join(sorted(set(how)))})")
        except (OSError, ValueError) as e:
            detail = e.read().decode(errors="replace")[:300] if isinstance(e, urllib.error.HTTPError) else e
            print(f"model-share: couldn't add {name}: {detail}")
            failed = 1
        save()
    save()
    return failed


if __name__ == "__main__":
    sys.exit(main())
