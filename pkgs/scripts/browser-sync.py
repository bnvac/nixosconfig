# browser-sync — your bookmarks, the same on every machine, over the tailnet.
#
#   browser-sync                 sync now (a timer does this every 2 minutes,
#                                and new links from your other machines land
#                                in Brave the moment it isn't open)
#   browser-sync apply           just put the synced set into closed browsers
#                                (the `brave` launcher runs this before it starts)
#   browser-sync status          what's synced, and why a browser hasn't got it yet
#   browser-sync export          the synced set as ~/Sync/browser/bookmarks-<host>.html
#   browser-sync import FILE…    add the links in an HTML export (another browser)
#   browser-sync passwords       add browser-exported password CSVs to Proton Pass
#   browser-sync passwords --shred   shred them after importing in the Pass app
#
# How bookmarks sync:
#   Each machine keeps the whole set with a time per link and drops it in
#   ~/Sync/browser; Syncthing carries it to your other machines, only inside
#   your tailnet. Newest change wins — add, rename, move or delete on any
#   machine and the others follow. If two machines disagree about a link (one
#   deleted it while the other changed or re-added it), the link is kept:
#   a conflict never costs you a bookmark. Brave/Chromium/Chrome and Firefox
#   all take part. A browser that's open is updated after it closes (it would
#   overwrite the file otherwise); Firefox picks the set up at its next start.
#   Passwords are NOT synced here — that's Proton Pass.
#
# Passwords: Proton Pass is the password sync. You export from each browser's
# own Passwords screen; `browser-sync passwords` adds those logins with
# `pass-cli` (or tells you how to import the file in the Pass app) and shreds
# the CSV. No plaintext ever reaches the Sync folder.

import html
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HOME = Path.home()
HOST = os.environ.get("BROWSER_SYNC_HOST") or os.uname().nodename
SYNC_DIR = Path(os.environ.get("BROWSER_SYNC_DIR", HOME / "Sync" / "browser"))
# passwords never go near Sync — this is a local-only hand-off folder
PW_INBOX = HOME / ".local" / "share" / "browser-sync" / "passwords-in"

# The three roots every browser agrees on, in import order.
ROOTS = ("toolbar", "menu", "other")
ROOT_TITLE = {"toolbar": "Bookmarks Toolbar", "menu": "Bookmarks Menu", "other": "Other Bookmarks"}


# ── a tiny bookmark tree ────────────────────────────────────────────────────
class Folder:
    __slots__ = ("name", "folders", "links")

    def __init__(self, name=""):
        self.name = name
        self.folders = {}            # name -> Folder (merge by name)
        self.links = {}              # url  -> title (dedupe by url, keep first title)

    def folder(self, name):
        f = self.folders.get(name)
        if f is None:
            f = self.folders[name] = Folder(name)
        return f

    def add_link(self, url, title):
        if url and not url.startswith("place:") and url not in self.links:
            self.links[url] = title or url

    def path(self, parts):           # descend/create a nested path of folder names
        f = self
        for p in parts:
            f = f.folder(p)
        return f

    def merge(self, other):
        for url, title in other.links.items():
            self.add_link(url, title)
        for name, sub in other.folders.items():
            self.folder(name).merge(sub)

    def empty(self):
        return not self.links and all(f.empty() for f in self.folders.values())


def new_tree():
    return {r: Folder(ROOT_TITLE[r]) for r in ROOTS}


def merge_trees(dst, src):
    for r in ROOTS:
        dst[r].merge(src[r])


# ── Firefox: find profiles ──────────────────────────────────────────────────
def firefox_profiles():
    base = HOME / ".mozilla" / "firefox"
    ini = base / "profiles.ini"
    out = []
    if not ini.exists():
        return out
    cur = {}
    for line in ini.read_text(errors="replace").splitlines():
        line = line.strip()
        if line.startswith("["):
            if cur.get("Path"):
                out.append(cur)
            cur = {}
        elif "=" in line:
            k, v = line.split("=", 1)
            cur[k.strip()] = v.strip()
    if cur.get("Path"):
        out.append(cur)
    res = []
    for p in out:
        path = Path(p["Path"])
        if p.get("IsRelative", "1") == "1":
            path = base / p["Path"]
        res.append(path)
    # default-release first
    res.sort(key=lambda p: (0 if "default" in p.name else 1, p.name))
    return [p for p in res if p.exists()]


def lock_owner(lock):
    """The PID a browser's lock symlink names, if that process is alive.
    Chromium: SingletonLock → "<host>-<pid>"; Firefox: lock → "<ip>:+<pid>".
    A lock left by a crash or power cut names a dead PID: that's not open."""
    try:
        target = os.readlink(lock)
    except OSError:
        return None
    m = re.search(r"(\d+)$", target)
    if not m:
        return None
    pid = int(m.group(1))
    return pid if Path(f"/proc/{pid}").exists() else None


def firefox_running(profile):
    # (.parentlock stays after Firefox quits, so it says nothing)
    return lock_owner(profile / "lock") is not None


# ── Firefox: read bookmarks from places.sqlite ──────────────────────────────
FF_ROOT_GUID = {
    "toolbar_____": "toolbar",
    "menu________": "menu",
    "unfiled_____": "other",
    "mobile______": "other",
}


def read_firefox(profile, tree):
    db = profile / "places.sqlite"
    if not db.exists():
        return False
    with tempfile.TemporaryDirectory() as td:
        # copy the db (+ wal/shm) so we never touch the live file
        tmp = Path(td) / "places.sqlite"
        for suffix in ("", "-wal", "-shm"):
            s = Path(str(db) + suffix)
            if s.exists():
                shutil.copy2(s, str(tmp) + suffix)
        con = sqlite3.connect(f"file:{tmp}?mode=ro", uri=True)
        try:
            con.execute("PRAGMA query_only=1")
            rows = con.execute("""
                SELECT b.id, b.parent, b.type, b.title, p.url
                FROM moz_bookmarks b LEFT JOIN moz_places p ON p.id = b.fk
                ORDER BY b.parent, b.position
            """).fetchall()
            guid = dict(con.execute("SELECT id, guid FROM moz_bookmarks"))
        finally:
            con.close()

    children = {}
    meta = {}
    for bid, parent, btype, title, url in rows:
        children.setdefault(parent, []).append(bid)
        meta[bid] = (btype, title, url)

    # Map each bookmark to its parent so we can climb to its root folder.
    parent_of = {}
    for parent, kids in children.items():
        for c in kids:
            parent_of[c] = parent

    def root_key(bid):
        while bid is not None:
            g = guid.get(bid)
            if g in FF_ROOT_GUID:
                return FF_ROOT_GUID[g]
            bid = parent_of.get(bid)
        return None

    def folder_path(bid):                  # folder-name path from the root down to bid's parent
        names = []
        node = parent_of.get(bid)
        while node is not None and guid.get(node) not in FF_ROOT_GUID:
            btype, title, _ = meta.get(node, (None, None, None))
            if title:
                names.append(title)
            node = parent_of.get(node)
        names.reverse()
        return names

    for bid, (btype, title, url) in meta.items():
        if btype != 1 or not url:          # 1 = bookmark (2 = folder, 3 = separator)
            continue
        rk = root_key(bid)
        if rk is None:
            continue
        tree[rk].path(folder_path(bid)).add_link(url, title)
    return True


# ── Chromium: read/write Bookmarks JSON ─────────────────────────────────────
CHROMIUM_DIRS = [
    HOME / ".config" / "chromium",
    HOME / ".config" / "google-chrome",
    HOME / ".config" / "BraveSoftware" / "Brave-Browser",
]
CH_ROOT = {"bookmark_bar": "toolbar", "bookmark_menu": "menu", "other": "other", "synced": "other"}


def chromium_profile_dirs(base):
    if not base.exists():
        return []
    dirs = []
    for name in ("Default",):
        if (base / name / "Bookmarks").exists():
            dirs.append(base / name)
    for p in sorted(base.glob("Profile *")):
        if (p / "Bookmarks").exists():
            dirs.append(p)
    return dirs


def chromium_running(base):
    return lock_owner(base / "SingletonLock") is not None


def _ch_walk(node, folder):
    for ch in node.get("children", []):
        if ch.get("type") == "folder":
            _ch_walk(ch, folder.folder(ch.get("name", "")))
        elif ch.get("type") == "url":
            folder.add_link(ch.get("url", ""), ch.get("name", ""))


def read_chromium(profile, tree):
    bm = profile / "Bookmarks"
    if not bm.exists():
        return False
    try:
        data = json.loads(bm.read_text(errors="replace"))
    except Exception:
        return False
    for key, node in data.get("roots", {}).items():
        rk = CH_ROOT.get(key)
        if rk and isinstance(node, dict):
            _ch_walk(node, tree[rk])
    return True


def _ch_node(folder, counter):
    counter[0] += 1
    out = {"type": "folder", "name": folder.name, "id": str(counter[0]), "children": []}
    for name, sub in folder.folders.items():
        out["children"].append(_ch_node(sub, counter))
    for url, title in folder.links.items():
        counter[0] += 1
        out["children"].append({"type": "url", "name": title, "id": str(counter[0]), "url": url})
    return out


def write_chromium(profile, tree):
    """Union `tree` into this profile's existing Bookmarks, in place."""
    bm = profile / "Bookmarks"
    existing = new_tree()
    read_chromium(profile, existing)
    merge_trees(existing, tree)

    try:
        data = json.loads(bm.read_text(errors="replace")) if bm.exists() else {}
    except Exception:
        data = {}
    roots = data.setdefault("roots", {})
    counter = [100]
    name_for = {"toolbar": "Bookmarks bar", "menu": "Bookmarks menu", "other": "Other bookmarks"}
    ckey = {"toolbar": "bookmark_bar", "menu": "bookmark_menu", "other": "other"}
    # fold menu into other for Chromium builds without a menu root
    if "bookmark_menu" not in roots:
        existing["other"].merge(existing["menu"])
        existing["menu"] = Folder(ROOT_TITLE["menu"])
    for rk in ROOTS:
        key = ckey[rk]
        if rk == "menu" and "bookmark_menu" not in roots:
            continue
        node = _ch_node(existing[rk], counter)
        node["name"] = name_for.get(rk, node["name"])
        roots[key] = node
    data.pop("checksum", None)           # Chromium recomputes it; a stale one is ignored
    if bm.exists():
        shutil.copy2(bm, bm.with_suffix(".bak"))
    tmp = bm.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2))
    os.replace(tmp, bm)


# ── Netscape HTML (the export file) ─────────────────────────────────────────
def write_html(tree, path):
    out = [
        "<!DOCTYPE NETSCAPE-Bookmark-file-1>",
        '<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">',
        "<TITLE>Bookmarks</TITLE>",
        "<H1>Bookmarks</H1>",
        "<DL><p>",
    ]

    def emit(folder, depth, toolbar=False):
        pad = "    " * depth
        attr = ' PERSONAL_TOOLBAR_FOLDER="true"' if toolbar else ""
        out.append(f'{pad}<DT><H3{attr}>{html.escape(folder.name)}</H3>')
        out.append(f"{pad}<DL><p>")
        for sub in folder.folders.values():
            emit(sub, depth + 1)
        for url, title in folder.links.items():
            out.append(f'{pad}    <DT><A HREF="{html.escape(url, quote=True)}">{html.escape(title)}</A>')
        out.append(f"{pad}</DL><p>")

    emit(tree["toolbar"], 1, toolbar=True)
    emit(tree["menu"], 1)
    emit(tree["other"], 1)
    out.append("</DL><p>")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(out) + "\n")


A_RE = re.compile(r'<A\s+[^>]*HREF="([^"]*)"[^>]*>(.*?)</A>', re.I | re.S)
H3_RE = re.compile(r'<H3([^>]*)>(.*?)</H3>', re.I | re.S)


def read_html(path):
    """Parse a Netscape export into a tree. Top-level H3s map to our roots by
    PERSONAL_TOOLBAR_FOLDER / name; anything else lands under 'other'."""
    text = Path(path).read_text(errors="replace")
    tree = new_tree()
    # token stream: folder-open (H3), list-open/close (DL), link (A)
    tokens = re.split(r'(?i)(<DL>|</DL>|<H3[^>]*>.*?</H3>|<A\s+[^>]*>.*?</A>)', text, flags=re.S)
    stack = [None]           # current Folder; None until first root chosen
    pending = None           # H3 just seen, becomes a folder on the next <DL>
    depth = 0
    for tok in tokens:
        if not tok:
            continue
        t = tok.strip()
        low = t.lower()
        if low.startswith("<h3"):
            m = H3_RE.search(t)
            if m:
                attrs, name = m.group(1), html.unescape(re.sub("<[^>]+>", "", m.group(2))).strip()
                pending = (attrs, name)
        elif low == "<dl>":
            depth += 1
            if depth == 1:
                stack = [None]
            elif pending is not None:
                attrs, name = pending
                parent = stack[-1]
                if parent is None:              # a top-level folder → pick a root
                    if "personal_toolbar_folder" in attrs.lower():
                        f = tree["toolbar"]
                    elif "menu" in name.lower():
                        f = tree["menu"]
                    elif "toolbar" in name.lower() or "bookmarks bar" in name.lower():
                        f = tree["toolbar"]
                    else:
                        f = tree["other"].folder(name) if name and name.lower() not in ("bookmarks", "other bookmarks") else tree["other"]
                else:
                    f = parent.folder(name)
                stack.append(f)
                pending = None
            else:
                stack.append(stack[-1] if stack[-1] is not None else tree["other"])
        elif low == "</dl>":
            depth -= 1
            if len(stack) > 1:
                stack.pop()
        elif low.startswith("<a"):
            m = A_RE.search(t)
            if m:
                url = html.unescape(m.group(1))
                title = html.unescape(re.sub("<[^>]+>", "", m.group(2))).strip()
                (stack[-1] or tree["other"]).add_link(url, title)
    return tree


# ── the synced set ──────────────────────────────────────────────────────────
# Every link is one entry, keyed by URL:
#   {"t": title, "p": [root, folder, …], "ts": when it last changed,
#    "del": true for a deleted link, "seen": (deletes) the version it deleted}
# Each machine keeps the whole set (~/.local/state/browser-sync/state.json) and
# publishes it as ~/Sync/browser/state-<host>.json; Syncthing carries it over
# the tailnet. Merging two sets, per link:
#   · newest change wins (title, folder, deleted or not);
#   · a delete only wins if the machine that deleted it had seen the latest
#     version — if another machine changed or re-added it meanwhile, that's a
#     conflict and the link is KEPT (a link is never lost to a conflict).
LOCAL = Path(os.environ.get("XDG_STATE_HOME", HOME / ".local" / "state")) / "browser-sync"
STATE_FILE = LOCAL / "state.json"            # this machine's merged set
SNAP_FILE = LOCAL / "seen.json"              # what each browser profile held last run
TOMBSTONE_DAYS = 120                         # forget deletes after this long


def load_json(path, default):
    try:
        return json.loads(Path(path).read_text())
    except Exception:
        return default


def save_json(path, data):
    """Write only when it changed (the published file sits in a watched folder:
    rewriting it every run would retrigger the sync forever)."""
    path = Path(path)
    text = json.dumps(data, indent=1, sort_keys=True)
    try:
        if path.read_text() == text:
            return
    except OSError:
        pass
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name("." + path.name + ".tmp")
    tmp.write_text(text)
    os.replace(tmp, path)


def flatten(tree):
    """tree → {url: {"t": title, "p": [root, folders…]}}"""
    out = {}

    def walk(f, path):
        for url, title in f.links.items():
            out.setdefault(url, {"t": title, "p": list(path)})
        for name, sub in f.folders.items():
            walk(sub, path + [name])

    for rk in ROOTS:
        walk(tree[rk], [rk])
    return out


def unflatten(entries):
    tree = new_tree()
    for url in sorted(entries, key=lambda u: (entries[u]["p"], entries[u]["t"].lower(), u)):
        e = entries[url]
        p = e.get("p") or ["other"]
        root = p[0] if p[0] in ROOTS else "other"
        tree[root].path(p[1:]).add_link(url, e.get("t") or url)
    return tree


def same(a, b):
    return a.get("t") == b.get("t") and list(a.get("p") or []) == list(b.get("p") or [])


def pick(a, b):
    """Merge two versions of one link (see the rules above)."""
    if a is None:
        return b
    if b is None:
        return a
    ad, bd = a.get("del", False), b.get("del", False)
    if ad != bd:
        dead, live = (a, b) if ad else (b, a)
        if dead["ts"] > live["ts"] and dead.get("seen", 0) >= live["ts"]:
            return dead
        return live                                  # re-added / changed elsewhere: keep it
    # both live or both deleted: newest wins (ties: a stable choice)
    return max(a, b, key=lambda e: (e["ts"], json.dumps(e, sort_keys=True)))


def merge_sets(dst, src):
    changed = False
    for url, e in src.items():
        if not isinstance(e, dict) or "ts" not in e:
            continue
        got = pick(dst.get(url), e)
        if got is not dst.get(url) and got != dst.get(url):
            dst[url] = got
            changed = True
    return changed


def live(entries):
    return {u: e for u, e in entries.items() if not e.get("del")}


# ── browser profiles: read the set / write the set ──────────────────────────
def profiles():
    """[(key, kind, path, base)] for every Chromium-family and Firefox profile."""
    out = []
    for base in CHROMIUM_DIRS:
        for prof in chromium_profile_dirs(base):
            out.append((f"{base.name}/{prof.name}", "chromium", prof, base))
    for prof in firefox_profiles():
        out.append((f"firefox/{prof.name}", "firefox", prof, prof))
    return out


def read_profile(kind, prof):
    tree = new_tree()
    ok = read_chromium(prof, tree) if kind == "chromium" else read_firefox(prof, tree)
    return flatten(tree) if ok else None


def running(kind, base):
    return chromium_running(base) if kind == "chromium" else firefox_running(base)


def chromium_data(prof, tree):
    """The Bookmarks JSON this profile would hold with exactly `tree`."""
    bm = prof / "Bookmarks"
    try:
        data = json.loads(bm.read_text(errors="replace")) if bm.exists() else {}
    except Exception:
        data = {}
    roots = data.setdefault("roots", {})
    tree = {r: tree[r] for r in ROOTS}
    if "bookmark_menu" not in roots:               # most Chromiums: no menu root
        other = Folder(ROOT_TITLE["other"])
        other.merge(tree["other"])
        other.merge(tree["menu"])
        tree["other"], tree["menu"] = other, Folder(ROOT_TITLE["menu"])
    counter = [100]
    name_for = {"toolbar": "Bookmarks bar", "menu": "Bookmarks menu", "other": "Other bookmarks"}
    ckey = {"toolbar": "bookmark_bar", "menu": "bookmark_menu", "other": "other"}
    for rk in ROOTS:
        if rk == "menu" and "bookmark_menu" not in roots:
            continue
        node = _ch_node(tree[rk], counter)
        node["name"] = name_for[rk]
        roots[ckey[rk]] = node
    data.pop("checksum", None)                     # Chromium recomputes it
    return data


def as_browser_sees(kind, prof, entries):
    """`entries` as this profile would read them back (Chromium folds the menu
    root into Other bookmarks), so a written profile isn't seen as changed."""
    if kind != "chromium":
        return {u: {"t": e["t"], "p": list(e["p"])} for u, e in entries.items()}
    tree = new_tree()
    for key, node in chromium_data(prof, unflatten(entries)).get("roots", {}).items():
        rk = CH_ROOT.get(key)
        if rk and isinstance(node, dict):
            _ch_walk(node, tree[rk])
    return flatten(tree)


def write_profile(kind, prof, entries):
    if kind == "chromium":
        bm = prof / "Bookmarks"
        if bm.exists():
            shutil.copy2(bm, bm.with_suffix(".bak"))
        tmp = bm.with_suffix(".tmp")
        tmp.write_text(json.dumps(chromium_data(prof, unflatten(entries)), indent=2))
        os.replace(tmp, bm)
    else:                                          # Firefox imports it (replacing all) at next start
        html_path = prof / "bookmarks.html"
        if html_path.exists():
            shutil.copy2(html_path, html_path.with_suffix(".html.bak"))
        write_html(unflatten(entries), html_path)
        set_ff_import_pref(prof)


def count(tree):
    def c(f):
        return len(f.links) + sum(c(s) for s in f.folders.values())
    return sum(c(tree[r]) for r in ROOTS)


# ── one sync pass ────────────────────────────────────────────────────────────
def notify(title, body):
    if have("notify-send"):
        subprocess.run(["notify-send", "-a", "Bookmarks", "-i", "bookmark-new", title, body],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def sync(quiet=False, apply_only=False):
    now = time.time()
    state = load_json(STATE_FILE, {})
    seen = load_json(SNAP_FILE, {})
    first = not STATE_FILE.exists()
    say = (lambda *a: None) if quiet else print

    # 1. What changed in this machine's browsers since last time.
    current = {}
    for key, kind, prof, base in profiles():
        got = read_profile(kind, prof)
        if got is not None:
            current[key] = (kind, prof, base, got)
    changes = 0
    for key, (kind, prof, base, now_set) in current.items():
        before = seen.get(key)
        if before is None:
            before = {} if first else None         # a profile we've never read: only adds
        for url, e in now_set.items():
            old = state.get(url)
            if old and not old.get("del") and same(old, e):
                continue                           # already what the set says
            if before is not None and url in before and same(before[url], e):
                continue                           # unchanged here; the set moved on elsewhere
            state[url] = {"t": e["t"], "p": e["p"], "ts": now}
            changes += 1
        for url in (before or {}):
            if url not in now_set and url in state and not state[url].get("del"):
                state[url] = {"del": True, "ts": now, "seen": state[url]["ts"],
                              "t": state[url].get("t", ""), "p": state[url].get("p", [])}
                changes += 1

    # 2. Merge every other machine's set (and any Syncthing conflict copies).
    incoming = 0
    if SYNC_DIR.exists():
        for f in sorted(SYNC_DIR.glob("state-*.json")):
            if f.name == f"state-{HOST}.json":
                continue
            if merge_sets(state, load_json(f, {})):
                incoming += 1
        for f in sorted(SYNC_DIR.glob(f"state-{HOST}.sync-conflict-*.json")):
            merge_sets(state, load_json(f, {}))
            f.unlink(missing_ok=True)

    # 3. Forget old deletes; save and publish.
    cutoff = now - TOMBSTONE_DAYS * 86400
    state = {u: e for u, e in state.items() if not (e.get("del") and e["ts"] < cutoff)}
    save_json(STATE_FILE, state)
    if not apply_only:
        save_json(SYNC_DIR / f"state-{HOST}.json", state)

    # 4. Put the set into every browser that's closed; open ones get it later.
    want = live(state)
    wrote, waiting = [], []
    for key, (kind, prof, base, now_set) in current.items():
        target = as_browser_sees(kind, prof, want)
        if target == now_set:
            seen[key] = now_set
            continue
        if running(kind, base):
            waiting.append(key)
            seen[key] = now_set                    # what it really holds: no false deletes
            continue
        write_profile(kind, prof, want)
        seen[key] = target if kind == "chromium" else now_set   # Firefox imports at its next start
        wrote.append(key)
    save_json(SNAP_FILE, seen)

    say(f"browser-sync: {len(want)} bookmarks · {changes} changed here · "
        f"{incoming} machine(s) had news")
    if wrote:
        say(f"  updated: {', '.join(wrote)}")
    if waiting:
        say(f"  open, updates when closed: {', '.join(waiting)}")
    return 0


def do_status():
    """Where everything stands — to see why a browser didn't get the links."""
    state = load_json(STATE_FILE, {})
    files = sorted(SYNC_DIR.glob("state-*.json")) if SYNC_DIR.exists() else []
    for f in files:                                # what the next sync would hold
        merge_sets(state, load_json(f, {}))
    want = live(state)
    print(f"Synced set (all machines merged): {len(want)} bookmarks "
          f"({sum(1 for e in state.values() if e.get('del'))} deletes remembered)")
    if SYNC_DIR.exists():
        for f in files:
            age = (time.time() - f.stat().st_mtime) / 60
            mine = "  ← this machine" if f.name == f"state-{HOST}.json" else ""
            print(f"  {f.name}: {len(live(load_json(f, {})))} bookmarks, updated {age:.0f} min ago{mine}")
        if len(files) < 2:
            print("  only one machine's file here: the other hasn't synced over yet (paired? devlink status)")
    else:
        print(f"  no {SYNC_DIR} yet")
    print()
    for key, kind, prof, base in profiles():
        got = read_profile(kind, prof) or {}
        target = as_browser_sees(kind, prof, want)
        missing = len(set(target) - set(got))
        lock = (base / "SingletonLock") if kind == "chromium" else (prof / "lock")
        pid = lock_owner(lock)
        if pid:
            how = f"OPEN (pid {pid}) — gets them when it quits"
            if kind == "chromium":
                how += "; if no window is open it's running in the background: turn off Settings → System → Continue running background apps"
        elif lock.is_symlink():
            how = "closed (old lock from a crash, ignored)"
        else:
            how = "closed"
        print(f"{key}: {len(got)} in the browser, {missing} still to add · {how}")
    if not profiles():
        print("No Brave/Chromium/Chrome/Firefox profile found.")
    return 0


def do_export_html():
    """A plain HTML export of the synced set (any browser can import it)."""
    out = SYNC_DIR / f"bookmarks-{HOST}.html"
    write_html(unflatten(live(load_json(STATE_FILE, {}))), out)
    print(f"browser-sync: wrote {out}")
    return 0


def do_import_html(files):
    """Add the links in Netscape HTML export(s) (another browser, an old
    machine) to the synced set, then sync."""
    now = time.time()
    state = load_json(STATE_FILE, {})
    added = 0
    for f in files:
        for url, e in flatten(read_html(f)).items():
            if url not in state or state[url].get("del"):
                state[url] = {"t": e["t"], "p": e["p"], "ts": now}
                added += 1
    save_json(STATE_FILE, state)
    print(f"browser-sync: added {added} bookmarks from {len(files)} file(s)")
    return sync()


FF_PREF = 'user_pref("browser.places.importBookmarksHTML", true);'


def set_ff_import_pref(profile):
    """Tell Firefox to import profile/bookmarks.html once on next launch. Firefox
    resets the pref to false after it imports, so this only fires once."""
    prefs = profile / "prefs.js"
    lines = []
    if prefs.exists():
        lines = [ln for ln in prefs.read_text(errors="replace").splitlines()
                 if "browser.places.importBookmarksHTML" not in ln]
    lines.append(FF_PREF)
    tmp = prefs.with_suffix(".js.tmp")
    tmp.write_text("\n".join(lines) + "\n")
    os.replace(tmp, prefs)


# ── passwords → Proton Pass ──────────────────────────────────────────────────
EXPORT_HELP = """How to export your saved passwords from each browser (do this once
per machine; it's the browser's own export, which is why it asks for your
login/OS password):

  Brave /    ⋮ → Settings → Autofill and passwords → Password Manager
  Chromium     → Settings → Export passwords
  Firefox    menu ≡ → Passwords → ··· (top-right) → Export Logins…

Save each CSV into:  {inbox}
then run:  browser-sync passwords

It adds the logins to Proton Pass (your vault, on every device) and shreds the
CSV. The CSV is only ever on this disk, never in the Sync folder.
"""

APP_IMPORT_HELP = """Proton Pass's command line isn't signed in, so import with the app instead
(it reads browser exports directly):

  1. Open Proton Pass (menu → Network & privacy → Proton → Proton Pass)
  2. Settings → Import → choose the browser → pick the file:
{files}
  3. When it says it's done:  browser-sync passwords --shred

(To let this command do it next time: pass-cli login — needs Pass Plus or
a Proton bundle.)
"""

STATE = Path(os.environ.get("XDG_STATE_HOME", HOME / ".local" / "state")) / "nix2"
IMPORTED = STATE / "pass-imported"        # hashes of url+username already added


def have(cmd):
    return shutil.which(cmd) is not None


def pass_cli_ready():
    """pass-cli installed and signed in (`pass-cli info` succeeds only then)."""
    if not have("pass-cli"):
        return False
    try:
        return subprocess.run(["pass-cli", "info"], capture_output=True, timeout=60).returncode == 0
    except Exception:
        return False


def shred(path):
    try:
        size = path.stat().st_size
        with open(path, "r+b") as f:
            f.write(os.urandom(size))
            f.flush()
            os.fsync(f.fileno())
    except Exception:
        pass
    try:
        path.unlink()
    except Exception:
        pass


def guess_source(path):
    """Firefox's export has httpRealm/formActionOrigin/guid; Chromium's (and
    Helium's) is name,url,username,password[,note]."""
    head = ""
    try:
        head = path.read_text(errors="replace").splitlines()[0].lower()
    except Exception:
        pass
    if "httprealm" in head or "formactionorigin" in head or "guid" in head:
        return "Firefox"
    return "Chrome"


def read_logins(path):
    """[(title, url, username, password)] from a browser's CSV export."""
    import csv
    from urllib.parse import urlparse
    out = []
    with open(path, newline="", encoding="utf-8", errors="replace") as f:
        for row in csv.DictReader(f):
            row = {(k or "").strip().lower(): (v or "") for k, v in row.items()}
            url = row.get("url", "").strip()
            user = row.get("username", "")
            pw = row.get("password", "")
            if not pw and not user:
                continue
            title = row.get("name", "").strip() or urlparse(url).hostname or url or "Imported login"
            out.append((title, url, user, pw))
    return out


def seen_key(url, user):
    import hashlib
    return hashlib.sha256(f"{url}\0{user}".encode()).hexdigest()


def import_with_cli(csv_path):
    """Add each login with pass-cli (the JSON goes in on stdin, so no password
    is ever on a command line). Returns (added, skipped, failed)."""
    STATE.mkdir(parents=True, exist_ok=True)
    done = set(IMPORTED.read_text().split()) if IMPORTED.exists() else set()
    added = skipped = failed = 0
    for title, url, user, pw in read_logins(csv_path):
        key = seen_key(url, user)
        if key in done:
            skipped += 1
            continue
        item = {"title": title, "username": user, "email": None, "password": pw,
                "totp_uri": None, "urls": [url] if url else [], "extra_fields": []}
        r = subprocess.run(["pass-cli", "item", "create", "login", "--from-template", "-"],
                           input=json.dumps(item), capture_output=True, text=True)
        if r.returncode == 0:
            added += 1
            done.add(key)
            with open(IMPORTED, "a") as f:
                f.write(key + "\n")
        else:
            failed += 1
            if failed == 1:
                print(f"             pass-cli said: {(r.stderr or r.stdout).strip()[:300]}")
    return added, skipped, failed


def do_passwords(args):
    PW_INBOX.mkdir(parents=True, exist_ok=True)
    csvs = sorted(PW_INBOX.glob("*.csv"))
    if "--shred" in args:
        for c in csvs:
            shred(c)
        print(f"browser-sync: shredded {len(csvs)} export(s)." if csvs else "browser-sync: nothing to shred.")
        return 0
    if not csvs:
        print(EXPORT_HELP.format(inbox=PW_INBOX))
        return 0
    if not pass_cli_ready():
        files = "\n".join(f"       {c}   (choose {guess_source(c)})" for c in csvs)
        print(APP_IMPORT_HELP.format(files=files))
        return 0
    for c in csvs:
        print(f"browser-sync: adding the logins in {c.name} to Proton Pass…")
        added, skipped, failed = import_with_cli(c)
        print(f"             {added} added, {skipped} already there, {failed} failed")
        if failed:
            print(f"             left {c.name} in place so you can retry.")
        else:
            shred(c)
            print(f"             shredded {c.name}")
    return 0


# ── main ─────────────────────────────────────────────────────────────────────
def main(argv):
    cmd = argv[0] if argv else "sync"
    if cmd in ("-h", "--help", "help"):
        with open(__file__, encoding="utf-8") as f:       # the comment block at the top
            for line in f:
                if line.startswith("#!"):
                    continue
                if not line.startswith("#"):
                    break
                print(line[2:].rstrip())
        return 0
    quiet = "--quiet" in argv
    if cmd in ("sync", "bookmarks", "--quiet"):
        return sync(quiet)
    if cmd == "apply":                       # before a browser starts: no publish
        return sync(quiet, apply_only=True)
    if cmd == "status":
        return do_status()
    if cmd == "export":
        return do_export_html()
    if cmd == "import":
        files = [Path(f) for f in argv[1:] if not f.startswith("-")]
        if not files:
            print("usage: browser-sync import FILE.html…")
            return 2
        return do_import_html(files)
    if cmd in ("passwords", "pw"):
        return do_passwords(argv[1:])
    print(f"browser-sync: unknown command '{cmd}'. Try: sync | apply | status | export | import FILE | passwords")
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except KeyboardInterrupt:
        sys.exit(130)
