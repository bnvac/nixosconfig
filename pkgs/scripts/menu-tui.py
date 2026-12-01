# menu-tui — MooreOS's menu, full screen in the terminal: every function the
# system has, in folders, with switches that show whether they're on. What
# `menu` opens when you type it in a terminal (Super+Alt+Space is the pop-up
# version of the same menu).
#
#   ↑ ↓  or j k      move              Enter  or → l   open / run / switch
#   ← h  Backspace   back up           /               search everything
#   q                quit              Esc             back up (quit at the top)
#   ?                keys
#
# The bottom line shows the command behind what's selected, so you can learn
# them, but you never have to.
import curses
import os
import shutil
import subprocess
import sys
import textwrap

SEP = "\x1f"


def load():
    """Everything `menu --list` knows: built-ins, your own entries, generated ones."""
    try:
        out = subprocess.run(["menu", "--list"], capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.TimeoutExpired):
        out = ""
    order, entries = [], []
    for line in out.splitlines():
        f = line.split("\t")
        if f[0] == "#order":
            order = [x for x in f[1:] if x]
        elif len(f) >= 4:
            entries.append({"cat": f[0], "label": f[1], "mode": f[2], "run": "\t".join(f[3:])})
    return order, entries


def toggle_parts(e):
    if not e["mode"].startswith("toggle"):
        return None
    p = e["run"].split(SEP)
    return p if len(p) == 3 else None


def is_on(state):
    try:
        return subprocess.run(["sh", "-c", state], stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL, timeout=3).returncode == 0
    except subprocess.TimeoutExpired:
        return False


def children(entries, order, path):
    if not path:
        return [(f, None) for f in order], []
    folders, items, prefix = [], [], path + "/"
    for e in entries:
        if e["cat"] == path:
            items.append(e)
        elif e["cat"].startswith(prefix):
            f = e["cat"][len(prefix):].split("/")[0]
            if f and f not in folders:
                folders.append(f)
    return [(f, None) for f in folders], items


def search(entries, words):
    words = words.lower().split()
    hits = [e for e in entries if all(w in (e["label"] + " " + e["cat"]).lower() for w in words)]
    if words:
        hits.sort(key=lambda e: not e["label"].lower().startswith(words[0]))
    return hits


def describe(e):
    """The command behind an entry, as you'd type it."""
    t = toggle_parts(e)
    if t:
        return f"on: {t[1]}   off: {t[2]}"
    if e["mode"] == "url":
        return f"opens {e['run']}"
    return e["run"]


class App:
    def __init__(self, scr, start):
        self.scr = scr
        self.order, self.entries = load()
        self.path = start if start and any(e["cat"] == start or e["cat"].startswith(start + "/")
                                           for e in self.entries) else ""
        self.sel, self.top = 0, 0
        self.query = None          # None: browsing; a string: searching
        self.status = ""
        self.states = {}           # toggle label → on?
        curses.curs_set(0)
        curses.use_default_colors()
        self.scr.keypad(True)
        self.refresh_states()

    # what's on screen ---------------------------------------------------------
    def rows(self):
        if self.query is not None:
            return [("item", e) for e in search(self.entries, self.query)]
        folders, items = children(self.entries, self.order, self.path)
        return [("folder", f) for f, _ in folders] + [("item", e) for e in items]

    def refresh_states(self):
        self.states = {}
        for kind, x in self.rows():
            if kind == "item" and toggle_parts(x):
                self.states[x["cat"] + "\0" + x["label"]] = is_on(toggle_parts(x)[0])

    def draw(self):
        s = self.scr
        s.erase()
        h, w = s.getmaxyx()
        if h < 8 or w < 30:
            s.addstr(0, 0, "window too small"[: w - 1])
            s.refresh()
            return
        title = " MOORE  //  menu "
        crumbs = "  ›  ".join(["Home"] + (self.path.split("/") if self.path else []))
        s.addstr(0, 0, title, curses.A_REVERSE | curses.A_BOLD)
        s.addstr(0, len(title) + 1, crumbs[: w - len(title) - 2], curses.A_DIM)
        if self.query is not None:
            s.addstr(1, 0, ("search: " + self.query + "_")[: w - 1], curses.A_BOLD)
        rows = self.rows()
        body = h - 5
        if self.sel >= len(rows):
            self.sel = max(0, len(rows) - 1)
        if self.sel < self.top:
            self.top = self.sel
        if self.sel >= self.top + body:
            self.top = self.sel - body + 1
        for i, (kind, x) in enumerate(rows[self.top:self.top + body]):
            y = 2 + i
            idx = self.top + i
            if kind == "folder":
                text = f"  {x}  ›"
                attr = curses.A_BOLD
            else:
                label = x["label"]
                if self.query is not None:
                    label += f"   · {x['cat'].replace('/', ' › ')}"
                key = x["cat"] + "\0" + x["label"]
                if key in self.states:
                    mark = "● on " if self.states[key] else "○ off"
                    text = f"  {mark}  {label}"
                else:
                    text = f"         {label}" if self.states else f"  {label}"     # line up with switches
                attr = curses.A_NORMAL
            if idx == self.sel:
                attr |= curses.A_REVERSE
                text = text.ljust(w - 1)
            s.addstr(y, 0, text[: w - 1], attr)
        if not rows:
            s.addstr(3, 2, "nothing here" if self.query is None else "no match", curses.A_DIM)
        # bottom: the command behind the selection, a status line, the keys
        if rows:
            kind, x = rows[self.sel]
            cmd = "open the folder" if kind == "folder" else describe(x)
            s.addstr(h - 3, 0, ("$ " + cmd)[: w - 1], curses.A_DIM)
        if self.status:
            s.addstr(h - 2, 0, self.status[: w - 1], curses.A_BOLD)
        keys = "↑↓ move  enter open/run  ← back  / search  ? keys  q quit"
        s.addstr(h - 1, 0, keys[: w - 1], curses.A_DIM)
        s.refresh()

    # doing things -------------------------------------------------------------
    def in_terminal(self, cmd, wait=True):
        """Run a command in this terminal, then come back to the menu."""
        curses.endwin()
        print(f"\n\033[1m$ {cmd}\033[0m\n", flush=True)
        try:
            subprocess.run(["sh", "-c", cmd])
        except KeyboardInterrupt:
            pass
        if wait:
            try:
                input("\n[enter] back to the menu ")
            except (EOFError, KeyboardInterrupt):
                pass
        self.scr.refresh()
        curses.doupdate()

    def run(self, e):
        mode, cmd = e["mode"], e["run"]
        t = toggle_parts(e)
        if t:
            state, on, off = t
            now_on = is_on(state)
            todo = off if now_on else on
            if mode == "toggleterm":
                self.in_terminal(todo)
                self.status = ""
            else:
                r = subprocess.run(["sh", "-c", todo], capture_output=True, text=True)
                out = (r.stdout + r.stderr).strip().splitlines()
                word = "off" if now_on else "on"
                self.status = f"{e['label']}: {word}" + (f"  ({out[-1]})" if out else "") \
                    if r.returncode == 0 else f"{e['label']}: didn't work" + (f"  ({out[-1]})" if out else "")
            self.refresh_states()
        elif mode == "term":
            self.in_terminal(cmd)
        elif mode == "tty":
            self.in_terminal(cmd, wait=False)
        elif mode == "url":
            browser = shutil.which("brave") or shutil.which("chromium")
            argv = [browser, f"--app={cmd}"] if browser else ["xdg-open", cmd]
            subprocess.Popen(argv, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self.status = f"Opened {e['label']}"
        else:   # a program with its own window
            subprocess.Popen(["sh", "-c", cmd], start_new_session=True,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self.status = f"Started {e['label']}"

    def help(self):
        self.in_terminal("cat <<'EOF'\n" + textwrap.dedent("""
            The menu: every function of this system, in folders.

              ↑ ↓  or j k        move
              Enter, → or l      open a folder · run an action · flip a switch
              ← h  or Backspace  back up a folder
              /                  search everything (type, Enter to run, Esc to stop)
              g  G               first · last
              Esc                back up a folder (quits at the top)
              q                  quit

            Switches show ● on / ○ off; Enter flips them.
            The line above the keys shows the command behind what's selected.
            Your own entries: ~/.config/nixmenu/menu (its first lines explain how).
            The pop-up version: Super+Alt+Space.
            """) + "\nEOF")

    def loop(self):
        while True:
            self.draw()
            k = self.scr.get_wch()
            rows = self.rows()
            if self.query is not None:                       # typing a search
                if k in ("\x1b",):
                    self.query, self.sel = None, 0
                elif k in ("\n", "\r", curses.KEY_ENTER):
                    if rows:
                        self.run(rows[self.sel][1])
                elif k in (curses.KEY_BACKSPACE, "\x7f", "\b"):
                    self.query = self.query[:-1]
                    self.sel = 0
                elif k in (curses.KEY_UP,):
                    self.sel = max(0, self.sel - 1)
                elif k in (curses.KEY_DOWN,):
                    self.sel = min(len(rows) - 1, self.sel + 1)
                elif isinstance(k, str) and k.isprintable():
                    self.query += k
                    self.sel = 0
                continue
            if k == "q" or (k == "\x1b" and not self.path):
                return
            if k == "\x1b":                                 # Esc in a folder: back up
                k = curses.KEY_LEFT
            if k in (curses.KEY_UP, "k"):
                self.sel = max(0, self.sel - 1)
            elif k in (curses.KEY_DOWN, "j"):
                self.sel = min(max(0, len(rows) - 1), self.sel + 1)
            elif k == "g":
                self.sel = 0
            elif k == "G":
                self.sel = max(0, len(rows) - 1)
            elif k in (curses.KEY_LEFT, "h", curses.KEY_BACKSPACE, "\x7f", "\b"):
                if self.path:
                    leaving = self.path.split("/")[-1]
                    self.path = self.path.rsplit("/", 1)[0] if "/" in self.path else ""
                    names = [x if kind == "folder" else None for kind, x in self.rows()]
                    self.sel = names.index(leaving) if leaving in names else 0
                    self.status = ""
                    self.refresh_states()
            elif k in ("\n", "\r", curses.KEY_ENTER, curses.KEY_RIGHT, "l"):
                if not rows:
                    continue
                kind, x = rows[self.sel]
                if kind == "folder":
                    self.path = f"{self.path}/{x}" if self.path else x
                    self.sel, self.top, self.status = 0, 0, ""
                    self.refresh_states()
                elif k not in (curses.KEY_RIGHT, "l"):
                    self.run(x)
            elif k == "/":
                self.query, self.sel = "", 0
            elif k == "?":
                self.help()
            elif k == curses.KEY_RESIZE:
                pass


def main():
    start = sys.argv[1] if len(sys.argv) > 1 else ""
    os.environ.setdefault("ESCDELAY", "25")      # Esc reacts at once
    curses.wrapper(lambda scr: App(scr, start).loop())


if __name__ == "__main__":
    main()
