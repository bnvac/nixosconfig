# tunnel — tunnel levels: presets that say where each kind of traffic goes.
#
#   tunnel                 the levels screen (edit, and pick the active level)
#   tunnel use NAME|N      switch to a level (by name, or its number: 0, 1, 2…)
#   tunnel next            the next level (wraps around)
#   tunnel status          the active level and where everything goes
#   tunnel pick            choose a level from a pop-up list (dmenu)
#
# Before anything changes, you're shown the open apps and windows it would
# affect and asked (-y skips the question).
#
# Kinds of traffic (rows) and where each can go:
#   System & updates   normal, VPN                  (root and Nix: packages, updates)
#   Browser            normal, VPN, Tor, blocked    (the apps listed in settings tunnels.classes)
#   Chat               normal, VPN, Tor, blocked
#   Games              normal, VPN, Tor, blocked
#   Everything else    normal, VPN, blocked         (Tor here would leak names: lookups
#                                                    go through a shared system helper)
# "Tor" starts those apps inside their own Tor (oniux): leak-proof, and it
# applies to apps started after you switch. Everything else switches at once.
# "VPN" falls back to your normal connection on networks where the VPN can't
# connect, so a level never costs you the internet.
#
# Internal (used by the system): needs-vpn, dest CLASS, launch CLASS APP…,
# nft UID, short, seed.
import curses
import json
import os
import re
import subprocess
import sys
import tempfile

STATE = os.environ.get("TUNNEL_STATE", "/var/lib/vpn-auto")
FILE = os.path.join(STATE, "levels.json")
DEFAULTS = os.environ.get("TUNNEL_DEFAULTS", "")
FWMARK = os.environ.get("TUNNEL_FWMARK", "51820")
VPN_ID = os.environ.get("TUNNEL_VPN_ID", "moore-vpn")

ROWS = [
    ("system", "System & updates", ["clear", "vpn"]),
    ("browser", "Browser", ["clear", "vpn", "tor", "block"]),
    ("chat", "Chat", ["clear", "vpn", "tor", "block"]),
    ("games", "Games", ["clear", "vpn", "tor", "block"]),
    ("other", "Everything else", ["clear", "vpn", "block"]),
]
CLASSES = ["browser", "chat", "games"]          # the ones apps are sorted into
WORD = {"clear": "normal", "vpn": "VPN", "tor": "Tor", "block": "blocked"}


# ── the levels file ────────────────────────────────────────────────────────
def defaults():
    if DEFAULTS and os.path.exists(DEFAULTS):
        with open(DEFAULTS, encoding="utf-8") as f:
            return json.load(f)
    return {"active": "open", "levels": [
        {"name": "Open", "system": "clear", "browser": "clear", "chat": "clear", "games": "clear", "other": "clear"}]}


def load():
    try:
        with open(FILE, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        data = defaults()
    data.setdefault("levels", defaults()["levels"])
    for lv in data["levels"]:                      # fill gaps, keep only allowed values
        for key, _t, allowed in ROWS:
            if lv.get(key) not in allowed:
                lv[key] = "clear"
    names = [lv["name"] for lv in data["levels"]]
    if data.get("active") not in names:
        data["active"] = names[0]
    return data


def save(data):
    try:
        fd, tmp = tempfile.mkstemp(dir=STATE, prefix=".levels.")
    except OSError as e:
        sys.exit(f"tunnel: can't save the levels ({e.strerror}). Your user needs the "
                 "networkmanager group (log out and in after a rebuild).")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
    os.chmod(tmp, 0o664)
    os.replace(tmp, FILE)
    subprocess.run(["pkill", "-RTMIN+13", "dwmblocks"], stderr=subprocess.DEVNULL)


def active(data):
    return next(lv for lv in data["levels"] if lv["name"] == data["active"])


def find(data, key):
    if key.isdigit() and int(key) < len(data["levels"]):
        return data["levels"][int(key)]["name"]
    for lv in data["levels"]:
        if lv["name"].lower() == key.lower():
            return lv["name"]
    return None


def describe(data):
    lv = active(data)
    i = data["levels"].index(lv)
    out = [f"Level {i}: {lv['name']}"]
    for key, title, _a in ROWS:
        out.append(f"  {title:<17} {WORD[lv[key]]}")
    return "\n".join(out)


def vpn_up():
    r = subprocess.run(["nmcli", "-t", "-f", "NAME", "connection", "show", "--active"],
                       capture_output=True, text=True)
    return VPN_ID in r.stdout.split()


# ── the firewall rules for the active level (root runs this) ───────────────
def nft_rules(data, uid, nixbld):
    """nftables for the active level. Traffic marked with the VPN's own mark
    takes the normal connection; unmarked traffic takes the VPN when it's up."""
    lv = active(data)
    base = f"user.slice/user-{uid}.slice/user@{uid}.service"
    def cg(name):
        path = f"{base}/{name}.slice"
        return path if os.path.isdir(f"/sys/fs/cgroup/{path}") else None
    mark = f"meta mark set {FWMARK}"
    route = ["meta mark != 0 return",
             'socket cgroupv2 level 2 "system.slice/vpn-auto.service" return']
    filt = ['oifname "lo" accept', 'oifname "tailscale0" accept']   # your own devices: always
    if lv["system"] == "clear":
        route.append(f"meta skuid 0 {mark}")
        if nixbld:
            route.append(f"meta skgid {nixbld} {mark}")
    adhoc = cg("clearnet")                       # `via clear APP`: always normal
    if adhoc:
        route.append(f'socket cgroupv2 level 4 "{adhoc}" {mark}')
        filt.append(f'socket cgroupv2 level 4 "{adhoc}" accept')
    for c in CLASSES:
        path = cg(f"tunnel-{c}")
        if not path:
            continue
        sel = f'socket cgroupv2 level 4 "{path}"'
        route.append(f"{sel} {mark}" if lv[c] == "clear" else f"{sel} return")
        filt.append(f"{sel} reject" if lv[c] == "block" else f"{sel} accept")
    if lv["other"] == "clear":
        route.append(f"meta skuid {uid} {mark}")
    elif lv["other"] == "block":
        filt.append(f"meta skuid {uid} reject")
    return "\n".join([
        "table inet tunnels",
        "delete table inet tunnels",
        "table inet tunnels {",
        "  chain route {",
        "    type route hook output priority mangle; policy accept;",
        *["    " + r for r in route],
        "  }",
        "  chain filter {",
        "    type filter hook output priority 0; policy accept;",
        *["    " + r for r in filt],
        "  }",
        "}",
    ]) + "\n"


# ── warn before switching ──────────────────────────────────────────────────
def windows():
    """(pid, title) of every window the window manager knows."""
    def xprop(*a):
        try:
            return subprocess.run(["xprop", *a], capture_output=True, encoding="utf-8", errors="replace", timeout=3,
                                  env=dict(os.environ, LC_ALL="C.UTF-8")).stdout       # or titles come out escaped
        except (OSError, subprocess.SubprocessError):
            return ""
    found = []
    for wid in re.findall(r"0x[0-9a-f]+", xprop("-root", "_NET_CLIENT_LIST")):
        info = xprop("-id", wid, "-notype", "_NET_WM_PID", "_NET_WM_NAME", "WM_NAME")
        pid = re.search(r"_NET_WM_PID = (\d+)", info)
        title = re.search(r'^(?:_NET_)?WM_NAME = "(.*)"$', info, re.M)
        if pid and title:
            found.append((int(pid.group(1)), title.group(1).replace('\\"', '"')))
    return found


def cgroup_app(pid):
    """(class, app) from the scope `tunnel launch` started the process in."""
    try:
        with open(f"/proc/{pid}/cgroup") as f:
            path = f.read()
    except OSError:
        return "other", None
    m = re.search(r"/tunnel-(\w+)\.slice/(?:tunnel-\w+-(.+)-\d+-[0-9a-f]+\.scope)?", path)
    return (m.group(1), m.group(2)) if m else ("other", None)


def open_apps():
    """{class: {app: [window titles]}} — apps with no window (in the tray) too."""
    apps = {}
    for d in os.listdir("/proc"):
        try:
            if d.isdigit() and os.stat(f"/proc/{d}").st_uid == os.getuid():
                cls, app = cgroup_app(int(d))
                if app:
                    apps.setdefault(cls, {}).setdefault(app, [])
        except OSError:
            continue
    for pid, title in windows():
        cls, app = cgroup_app(pid)
        if not app:
            try:
                with open(f"/proc/{pid}/comm") as f:
                    app = f.read().strip().lstrip(".")
            except OSError:
                continue
        apps.setdefault(cls, {}).setdefault(app, []).append(title)
    return apps


def effect(before, after):
    if after == "block":
        return "loses its network"
    if after == "tor":
        return "only goes through Tor after you close and reopen it"
    if before == "tor":
        return "stays on Tor until you close and reopen it"
    return f"connections drop and reconnect ({WORD[before]} → {WORD[after]})"


def warning(old, new, apps):
    """What switching would do to what's open now; empty if nothing open is touched."""
    lines = []
    for key, title, _a in ROWS:
        if old[key] == new[key] or not apps.get(key):
            continue
        lines.append(f"{title}: {effect(old[key], new[key])}")
        for app, titles in sorted(apps[key].items()):
            lines += [f"   {app}: {x[:90]}" for x in titles[:8]] or [f"   {app} (running)"]
            if len(titles) > 8:
                lines.append(f"   {app}: and {len(titles) - 8} more windows")
    if lines and any("Browser" in x for x in lines):
        lines.append("(Only the front tab of each browser window can be seen; check your other tabs.)")
    return lines


def confirm(old, new):
    lines = warning(old, new, open_apps())
    if not lines or os.environ.get("TUNNEL_YES"):
        return True
    if sys.stdin.isatty():
        print(f"Switching to {new['name']} affects what you have open:\n  " + "\n  ".join(lines), file=sys.stderr)
        try:
            return input("Switch anyway? [y/N] ").strip().lower() in ("y", "yes")
        except (EOFError, KeyboardInterrupt):
            return False
    if os.environ.get("DISPLAY"):                   # first entry is what Enter picks: stay
        r = subprocess.run(["dmenu", "-i", "-l", str(min(len(lines) + 2, 25)), "-p", f"Switch to {new['name']}?"],
                           input="\n".join(["No, stay", "Yes, switch"] + lines), capture_output=True, text=True)
        return r.returncode == 0 and r.stdout.strip() == "Yes, switch"
    return True                                     # nobody there to ask


def switch(data, name):
    new = next(lv for lv in data["levels"] if lv["name"] == name)
    if not confirm(active(data), new):
        print(f"tunnel: stayed on {data['active']}")
        sys.exit(1)
    data["active"] = name
    save(data)


# ── the levels screen ──────────────────────────────────────────────────────
class Screen:
    def __init__(self, scr):
        self.scr, self.row, self.col = scr, 0, 0
        self.data = load()
        self.col = self.data["levels"].index(active(self.data))
        self.msg = ""
        curses.curs_set(0)
        curses.use_default_colors()
        scr.keypad(True)

    def ask(self, prompt, initial=""):
        h, w = self.scr.getmaxyx()
        curses.curs_set(1)
        curses.echo()
        self.scr.addstr(h - 2, 0, (prompt + " ").ljust(w - 1))
        self.scr.move(h - 2, len(prompt) + 1)
        try:
            text = self.scr.getstr(h - 2, len(prompt) + 1, 30).decode().strip()
        except Exception:
            text = ""
        curses.noecho()
        curses.curs_set(0)
        return text or initial

    def confirm(self, old, new):
        lines = warning(old, new, open_apps())
        if not lines:
            return True
        h, w = self.scr.getmaxyx()
        self.scr.erase()
        lines = [f"Switching to {new['name']} affects what you have open:", ""] + lines
        for y, line in enumerate(lines[: h - 2]):
            self.scr.addstr(y, 1, line[: w - 2])
        self.scr.addstr(h - 1, 0, "Switch anyway? y / N"[: w - 1], curses.A_BOLD)
        return self.scr.get_wch() in ("y", "Y")

    def draw(self):
        s, d = self.scr, self.data
        s.erase()
        h, w = s.getmaxyx()
        lv_act = active(d)
        s.addstr(0, 0, " MOORE  //  tunnel levels ", curses.A_REVERSE | curses.A_BOLD)
        info = f"  active: {d['levels'].index(lv_act)} {lv_act['name']}  ·  VPN {'connected' if vpn_up() else 'not connected'}"
        s.addstr(0, 27, info[: max(0, w - 28)], curses.A_DIM)
        cw = 13
        x0 = 20
        for j, lv in enumerate(d["levels"]):
            head = f"{'●' if lv is lv_act else ' '} {j} {lv['name']}"[: cw - 1]
            x = x0 + j * cw
            if x + cw < w:
                s.addstr(2, x, head, curses.A_BOLD | (curses.A_UNDERLINE if j == self.col else 0))
        for i, (key, title, _a) in enumerate(ROWS):
            y = 4 + i * 2
            s.addstr(y, 1, title, curses.A_BOLD if i == self.row else curses.A_NORMAL)
            for j, lv in enumerate(d["levels"]):
                x = x0 + j * cw
                if x + cw >= w:
                    break
                cell = WORD[lv[key]]
                attr = curses.A_REVERSE if (i, j) == (self.row, self.col) else \
                    (curses.A_NORMAL if lv is lv_act else curses.A_DIM)
                s.addstr(y, x, f" {cell} ".ljust(cw - 2), attr)
        y = 4 + len(ROWS) * 2 + 1
        notes = ["Tor starts the app inside its own Tor: apps started after you switch.",
                 "VPN falls back to your normal connection where the VPN can't connect."]
        for n in notes:
            if y < h - 3:
                s.addstr(y, 1, n[: w - 2], curses.A_DIM)
                y += 1
        if self.msg:
            s.addstr(h - 3, 1, self.msg[: w - 2], curses.A_BOLD)
        keys = "←→↑↓ move  enter change  space use level  n new  r rename  d delete  q quit"
        s.addstr(h - 1, 0, keys[: w - 1], curses.A_DIM)
        s.refresh()

    def loop(self):
        while True:
            self.draw()
            k = self.scr.get_wch()
            d = self.data
            n = len(d["levels"])
            if k in ("q", "\x1b"):
                return
            if k in (curses.KEY_UP, "k"):
                self.row = (self.row - 1) % len(ROWS)
            elif k in (curses.KEY_DOWN, "j"):
                self.row = (self.row + 1) % len(ROWS)
            elif k in (curses.KEY_LEFT, "h"):
                self.col = (self.col - 1) % n
            elif k in (curses.KEY_RIGHT, "l"):
                self.col = (self.col + 1) % n
            elif k in ("\n", "\r", curses.KEY_ENTER):
                key, title, allowed = ROWS[self.row]
                lv = d["levels"][self.col]
                new = dict(lv, **{key: allowed[(allowed.index(lv[key]) + 1) % len(allowed)]})
                if lv["name"] == d["active"] and not self.confirm(lv, new):    # changes traffic now
                    self.msg = "Left as it was."
                    continue
                lv[key] = new[key]
                save(d)
                self.msg = f"{lv['name']}: {title} → {WORD[lv[key]]}"
            elif k in (" ", "u"):
                if not self.confirm(active(d), d["levels"][self.col]):
                    self.msg = f"Stayed on {d['active']}."
                    continue
                d["active"] = d["levels"][self.col]["name"]
                save(d)
                self.msg = f"Now on level {self.col}: {d['active']} (takes a few seconds)"
            elif k == "n":
                new = dict(d["levels"][self.col])
                new["name"] = self.ask("Name of the new level:", f"Level {n}")
                d["levels"].append(new)
                self.col = n
                save(d)
                self.msg = f"Made {new['name']} (a copy of the one you were on); change its cells."
            elif k == "r":
                lv = d["levels"][self.col]
                old = lv["name"]
                lv["name"] = self.ask(f"New name for {old}:", old)
                if d["active"] == old:
                    d["active"] = lv["name"]
                save(d)
            elif k == "d":
                if n == 1:
                    self.msg = "That's the only level."
                    continue
                if d["levels"][self.col]["name"] == d["active"]:
                    fallback = next(lv for j, lv in enumerate(d["levels"]) if j != self.col)
                    if not self.confirm(d["levels"][self.col], fallback):
                        continue
                gone = d["levels"].pop(self.col)
                if d["active"] == gone["name"]:
                    d["active"] = d["levels"][0]["name"]
                self.col = min(self.col, len(d["levels"]) - 1)
                save(d)
                self.msg = f"Deleted {gone['name']}."


# ── commands ───────────────────────────────────────────────────────────────
def main(a):
    if "-y" in a[:2]:
        os.environ["TUNNEL_YES"] = "1"
        a = [x for x in a if x != "-y"]
    cmd = a[0] if a else ("screen" if sys.stdin.isatty() and sys.stdout.isatty() else "status")
    if cmd == "screen":
        os.environ.setdefault("ESCDELAY", "25")
        curses.wrapper(lambda scr: Screen(scr).loop())
        print(describe(load()))
    elif cmd == "status":
        print(describe(load()))
        print(f"  VPN: {'connected' if vpn_up() else 'not connected'}")
    elif cmd == "use":
        d = load()
        name = find(d, a[1]) if len(a) > 1 else None
        if not name:
            sys.exit("tunnel: no such level. Levels: " + ", ".join(
                f"{i} {lv['name']}" for i, lv in enumerate(d["levels"])))
        switch(d, name)
        print(describe(d))
    elif cmd == "next":
        d = load()
        i = d["levels"].index(active(d))
        switch(d, d["levels"][(i + 1) % len(d["levels"])]["name"])
        print(describe(d))
    elif cmd == "pick":
        d = load()
        rows = [f"{i} {lv['name']}" + ("  ●" if lv is active(d) else "") for i, lv in enumerate(d["levels"])]
        r = subprocess.run(["dmenu", "-i", "-p", "Tunnel level:"], input="\n".join(rows),
                           capture_output=True, text=True)
        choice = r.stdout.strip().split(" ")[0]
        if r.returncode == 0 and choice.isdigit() and int(choice) < len(d["levels"]):
            switch(d, d["levels"][int(choice)]["name"])
            subprocess.run(["notify-send", "-a", "Tunnel", "Tunnel level", describe(d)])
    elif cmd == "use-vpn":                          # `vpn on`: the first level that uses it
        d = load()
        lv = next((x for x in d["levels"] if "vpn" in [x[k] for k, _t, _a in ROWS]), None)
        if lv:
            switch(d, lv["name"])
        print(describe(d))
    elif cmd == "use-novpn":                        # `vpn off`: the first level without it
        d = load()
        lv = next((x for x in d["levels"] if "vpn" not in [x[k] for k, _t, _a in ROWS]), None)
        if lv:
            switch(d, lv["name"])
        print(describe(d))
    elif cmd == "needs-vpn":
        lv = active(load())
        sys.exit(0 if "vpn" in [lv[k] for k, _t, _a in ROWS] or lv["system"] == "vpn" else 1)
    elif cmd == "dest":
        print(active(load()).get(a[1], "clear"))
    elif cmd == "short":
        d = load()
        print(f"L{d['levels'].index(active(d))}")
    elif cmd == "nft":
        print(nft_rules(load(), a[1], a[2] if len(a) > 2 else ""), end="")
    elif cmd == "launch":                           # tunnel launch CLASS APP ARGS…
        cls, argv = a[1], a[2:]
        dest = active(load()).get(cls, "clear")
        if dest == "tor":
            argv = ["oniux"] + argv
        if not os.path.exists(f"/run/user/{os.getuid()}/bus"):     # no user session: just start it
            os.execvp(argv[0], argv)
        try:                                        # already in its group: don't nest a scope
            if f"/tunnel-{cls}.slice/" in open("/proc/self/cgroup").read():
                os.execvp(argv[0], argv)
        except OSError:
            pass
        # Our own unit name: systemd-run's default (run-p<PID>-i<…>) clashes
        # when the same process runs it twice (an app's launcher re-exec'ing).
        name = re.sub(r"[^A-Za-z0-9_.-]", "_", os.path.basename(argv[-1] if argv[0] == "oniux" else argv[0]))
        unit = f"tunnel-{cls}-{name}-{os.getpid()}-{os.urandom(3).hex()}.scope"
        os.execvp("systemd-run", ["systemd-run", "--user", "--scope", "--quiet", "--collect",
                                  f"--unit={unit}", f"--slice=tunnel-{cls}.slice", "--"] + argv)
    elif cmd == "seed":                             # first start: the presets from settings
        if not os.path.exists(FILE):
            d = defaults()
            if os.path.exists(os.path.join(STATE, "on")):    # VPN was switched on before
                lv = next((x for x in d["levels"] if "vpn" in x.values()), None)
                if lv:
                    d["active"] = lv["name"]
            os.makedirs(STATE, exist_ok=True)
            save(d)
    else:
        sys.exit("usage: tunnel [use NAME|N | next | pick | status]")


if __name__ == "__main__":
    main(sys.argv[1:])
