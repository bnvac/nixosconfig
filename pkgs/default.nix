# Custom packages built from source / upstream binaries. One overlay.
final: prev:
let
  gh = prev.fetchFromGitHub;
  # shell tool from pkgs/scripts/NAME.sh: deps on PATH, shellcheck at build
  sh = name: deps: file: final.writeShellApplication { inherit name; runtimeInputs = deps; text = builtins.readFile file; };
  py = name: file: final.writeScriptBin name ("#!${final.python3}/bin/python3 -I\n" + builtins.readFile file);

  # Git-tracked sources (built-ins neb/backoffice/intraweb + settings.gitApps):
  # tracked.nix decides which commit each builds; update-mine keeps them new.
  tracked = import ./tracked.nix;
  settings = import ../settings.nix;

  # settings.screenshotKey: laptops whose screenshot key sends something else
  # (often F10) take screenshots with it too: the key = whole screen,
  # Shift+key = the menu. Print always works.
  shotKey = settings.screenshotKey or "Print";
  shotKeys =
    if shotKey == "Print" then ""
    else if builtins.match "[A-Za-z0-9_]+" shotKey == null
    then throw "settings.screenshotKey = \"${shotKey}\": use a key name like \"F10\" (what xev shows after keysym)"
    else ''
      { 0,         XK_${shotKey}, spawn, {.v = (const char*[]){ "screenshot", "full", NULL } } },
      { ShiftMask, XK_${shotKey}, spawn, {.v = (const char*[]){ "screenshot", NULL } } },
    '';
  basePins = builtins.fromJSON (builtins.readFile ./pins.json);
  fetchPinned = t: p:
    if t.github != null
    then gh { inherit (t.github) owner repo; inherit (p) rev hash; }
    else prev.fetchgit { inherit (t) url; inherit (p) rev hash; };
  # A built-in without a usable pin (you pointed it at a fork and update-mine
  # hasn't run yet) builds the baseline meanwhile, with a note.
  pin = n:
    let t = tracked.${n}; in
    if t.pin != null then t.pin
    else builtins.trace "note: ${n} has no pinned commit from ${t.url} yet; run update-mine (building the built-in one meanwhile)" basePins.${n};
  mine = n:
    let t = tracked.${n}; in
    if t.pin != null then fetchPinned t t.pin
    else let b = basePins.${n}; in gh { inherit (b) owner repo rev hash; };
in
{
  # ── LARBS suckless desktop (Luke Smith's pinned forks) ─────────────────────
  larbs-dwm = prev.stdenv.mkDerivation {
    pname = "larbs-dwm"; version = "6.5-larbs";
    src = gh { owner = "LukeSmithxyz"; repo = "dwm";
      rev = "ee3354d54a51a14449a9ba93fe978c8a3a66db45";
      hash = "sha256-fQyhMa4gDD6EXH0hLDwU8tU7X4KUsuRlQu8saaoxfVM="; };
    nativeBuildInputs = [ prev.pkg-config ];
    buildInputs = with prev; [ libx11 libxinerama libxft libxcb fontconfig freetype ];
    postPatch = ''
      substituteInPlace config.h --replace-fail '#define BROWSER "librewolf"' '#define BROWSER "brave"'
      substituteInPlace config.h --replace-fail "/usr/local/share/dwm/larbs.mom" "$out/share/dwm/larbs.mom"
      substituteInPlace config.h \
        --replace-fail '{ "xbacklight", "-inc", "15", NULL }' '{ "brightnessctl", "set", "10%+", NULL }' \
        --replace-fail '{ "xbacklight", "-dec", "15", NULL }' '{ "brightnessctl", "set", "10%-", NULL }'
      # Stock keys repointed: Super+e opened neomutt (not installed) → Thunar;
      # Super+F9/F10 ran the sudo-based mounter/unmounter → the udisks `drives`.
      # (Super+Space and Super+Enter are stock again: zoom, and a terminal.)
      substituteInPlace config.h \
        --replace-fail 'SHCMD(TERMINAL " -e neomutt ; pkill -RTMIN+12 dwmblocks")' '{.v = (const char*[]){ "thunar", NULL } }' \
        --replace-fail '{ "mounter", NULL }'   '{ "drives", "mount", NULL }' \
        --replace-fail '{ "unmounter", NULL }' '{ "drives", "unmount", NULL }'
      # Background layers: the falling snow (class Xsnow), the live wallpaper
      # (class linux-wallpaperengine) and undercover's taskbar (class Tint2) make ordinary windows, which dwm would
      # tile like apps. They are instead mapped, pushed to the very bottom and
      # never managed. Snow is stretched over the whole screen; the live
      # wallpaper keeps its own size (one window per monitor). It runs as a
      # window, not on the root window, because on X11 a compositor (picom,
      # for the see-through terminals) hides anything drawn on the root.
      # Checked in maprequest (new windows) and scan (dwm restarts).
      substituteInPlace dwm.c \
        --replace-fail $'void\nmaprequest(XEvent *e)\n{' $'static int\nisbackground(Window w)\n{\n\tXClassHint ch = { NULL, NULL };\n\tint bg = 0;\n\n\tif (XGetClassHint(dpy, w, &ch)) {\n\t\tbg = !ch.res_class ? 0 : !strcmp(ch.res_class, "Xsnow") ? 1 : !strcmp(ch.res_class, "linux-wallpaperengine") ? 2 : !strcmp(ch.res_class, "Tint2") ? 2 : 0;\n\t\tif (ch.res_class)\n\t\t\tXFree(ch.res_class);\n\t\tif (ch.res_name)\n\t\t\tXFree(ch.res_name);\n\t}\n\treturn bg;\n}\n\nvoid\nmaprequest(XEvent *e)\n{\n\tint bg;' \
        --replace-fail $'\tif (!wintoclient(ev->window))\n\t\tmanage(ev->window, &wa);' $'\tif ((bg = isbackground(ev->window))) {\n\t\tif (bg == 1)\n\t\t\tXMoveResizeWindow(dpy, ev->window, 0, 0, sw, sh);\n\t\tXMapWindow(dpy, ev->window);\n\t\tXLowerWindow(dpy, ev->window);\n\t\treturn;\n\t}\n\tif (!wintoclient(ev->window))\n\t\tmanage(ev->window, &wa);' \
        --replace-fail '|| wa.override_redirect || XGetTransientForHint(dpy, wins[i], &d1))' '|| wa.override_redirect || XGetTransientForHint(dpy, wins[i], &d1) || isbackground(wins[i]))'
      # Neb's own workspace: his terminal (st -n neb) always lives on tag 9.
      # Steam's notification toasts and friends list, and Proton Mail Bridge
      # (its sign-in link was cut off in a tile), float at their own size
      # instead of being squeezed into the tiling layout (titles: substring).
      substituteInPlace config.h --replace-fail 'static const Rule rules[] = {' 'static const Rule rules[] = {
        { TERMCLASS, "neb", NULL, 1 << 8, 0, 1, 0, -1 },
        { "steam", NULL, "notificationtoasts", 0, 1, 0, 0, -1 },
        { "steam", NULL, "Friends List", 0, 1, 0, 0, -1 },
        { NULL, NULL, "Proton Mail Bridge", 0, 1, 0, 0, -1 },'
      # Colours, gaps and border reload by themselves whenever the X
      # resources change (`rice` runs xrdb; stock dwm waits for Super+F5), and
      # windows that are already open get the new border colour and width too.
      substituteInPlace dwm.c \
        --replace-fail $'\tif ((ev->window == root) && (ev->atom == XA_WM_NAME)) {\n\t\tupdatestatus();\n\t} else if (ev->state == PropertyDelete) {' \
                       $'\tif ((ev->window == root) && (ev->atom == XA_WM_NAME)) {\n\t\tupdatestatus();\n\t} else if ((ev->window == root) && (ev->atom == XA_RESOURCE_MANAGER) && ev->state != PropertyDelete) {\n\t\txrdb(NULL);\n\t} else if (ev->state == PropertyDelete) {' \
        --replace-fail $'        scheme[i] = drw_scm_create(drw, colors[i], 3);\n\n    focus(NULL);' \
                       $'        scheme[i] = drw_scm_create(drw, colors[i], 3);\n\n    for (Monitor *m = mons; m; m = m->next)\n        for (Client *c = m->clients; c; c = c->next) {\n            XSetWindowBorder(dpy, c->win, scheme[SchemeNorm][ColBorder].pixel);\n            if (c->bw != borderpx && !c->isfullscreen) {\n                XWindowChanges wc = { .border_width = borderpx };\n                c->bw = borderpx;\n                XConfigureWindow(dpy, c->win, CWBorderWidth, &wc);\n            }\n        }\n\n    focus(NULL);'
      # btop instead of htop wherever LARBS opens a process viewer.
      sed -i 's/htop/btop/g' config.h
      # Super+F3 (LARBS's displayselect) opens MooreOS's display tool instead.
      substituteInPlace config.h \
        --replace-fail '{.v = (const char*[]){ "displayselect", NULL } }' '{.v = (const char*[]){ "menu", "displays", NULL } }'
      # Screenshots: Print / Shift+Print run `screenshot` (absolute save path,
      # clipboard, a notification — and an error message if it fails) instead
      # of maim with a path relative to wherever the session started.
      substituteInPlace config.h \
        --replace-fail "SHCMD(\"maim pic-full-\$(date '+%y%m%d-%H%M-%S').png\")" '{.v = (const char*[]){ "screenshot", "full", NULL } }' \
        --replace-fail '{.v = (const char*[]){ "maimpick", NULL } }' '{.v = (const char*[]){ "screenshot", NULL } }'
      # All MY OWN functions live under Super+Alt (Mod1). Stock LARBS binds
      # nothing with Mod1Mask, so these can't collide (checked at this rev).
      # Super+Alt+Shift+n is bound twice on purpose: dwm runs every matching
      # binding, so one press switches to tag 9 AND opens Neb's terminal there.
      cat > larbs-extra-keys.h <<'KEYS'
      { MODKEY|Mod1Mask,           XK_space,  spawn, {.v = (const char*[]){ "menu", NULL } } },
      { MODKEY|Mod1Mask,           XK_n,      spawn, {.v = (const char*[]){ "neb-voice", NULL } } },
      { MODKEY|Mod1Mask|ShiftMask, XK_n,      view,  {.ui = 1 << 8} },
      { MODKEY|Mod1Mask|ShiftMask, XK_n,      spawn, {.v = (const char*[]){ "neb-space", NULL } } },
      { MODKEY|Mod1Mask,           XK_a,      spawn, {.v = (const char*[]){ "apps", NULL } } },
      { MODKEY|Mod1Mask,           XK_e,      spawn, {.v = (const char*[]){ "thunar", NULL } } },
      { MODKEY|Mod1Mask,           XK_m,      spawn, {.v = (const char*[]){ "drives", NULL } } },
      { MODKEY|Mod1Mask,           XK_l,      spawn, {.v = (const char*[]){ "lock", NULL } } },
      { MODKEY|Mod1Mask,           XK_d,      spawn, {.v = (const char*[]){ "dash", NULL } } },
      { MODKEY|Mod1Mask,           XK_b,      spawn, {.v = (const char*[]){ "blueman-manager", NULL } } },
      { MODKEY|Mod1Mask,           XK_v,      spawn, {.v = (const char*[]){ "audio", NULL } } },
      { MODKEY|Mod1Mask,           XK_s,      spawn, {.v = (const char*[]){ "screenshot", NULL } } },
      { MODKEY|Mod1Mask,           XK_c,      spawn, {.v = (const char*[]){ "clipmenu", "-i", "-l", "20", "-p", "clipboard:", NULL } } },
      { MODKEY|Mod1Mask,           XK_w,      spawn, {.v = (const char*[]){ "wallpapers", NULL } } },
      { MODKEY|Mod1Mask,           XK_p,      spawn, {.v = (const char*[]){ "menu", "displays", NULL } } },
      { MODKEY|Mod1Mask,           XK_r,      spawn, {.v = (const char*[]){ "rice", NULL } } },
      { MODKEY|Mod1Mask,           XK_o,      spawn, {.v = (const char*[]){ "offtimer", NULL } } },
      { MODKEY|Mod1Mask,           XK_y,      spawn, {.v = (const char*[]){ "wifi", NULL } } },
      { MODKEY|Mod1Mask,           XK_t,      spawn, {.v = (const char*[]){ "tor-browser", NULL } } },
      { MODKEY|Mod1Mask,           XK_Return, spawn, {.v = (const char*[]){ TERMINAL, "-e", "tmux", "new-session", "-A", "-s", "main", NULL } } },
      { MODKEY|Mod1Mask,           XK_i,      spawn, SHCMD(TERMINAL " -e sh -c 'fastfetch; read -r _'") },
      { MODKEY|Mod1Mask,           XK_F1,     spawn, SHCMD(TERMINAL " -e sh -c 'mykeys; read -r _'") },
      { MODKEY|Mod1Mask,           XK_Escape, spawn, {.v = (const char*[]){ "panic", NULL } } },
      { MODKEY,                    XK_slash,  spawn, {.v = (const char*[]){ "stash", "show", NULL } } },
      ${shotKeys}
      KEYS
      substituteInPlace config.h --replace-fail 'static const Key keys[] = {' 'static const Key keys[] = {
      #include "larbs-extra-keys.h"'
    '';
    makeFlags = [ "PREFIX=$(out)" "CC=cc" "FREETYPEINC=${prev.freetype.dev}/include/freetype2"
      "X11INC=${prev.libx11.dev}/include" "X11LIB=${prev.libx11}/lib" ];
    meta.mainProgram = "dwm";
  };

  larbs-st = prev.stdenv.mkDerivation {
    pname = "larbs-st"; version = "0.8.5-larbs";
    src = gh { owner = "LukeSmithxyz"; repo = "st";
      rev = "48b8ee6e181643800fe83353ec554f503020a8fa";
      hash = "sha256-XFf48+6I3IHcRKGHRJIJb9u2sTKWyuWTb5lN+BILYYc="; };
    nativeBuildInputs = [ prev.pkg-config prev.ncurses ];
    buildInputs = with prev; [ libx11 libxft fontconfig freetype harfbuzz libxrender ];
    # Opaque surface: the compositor (picom) owns terminal opacity now, so a
    # fullscreen terminal can be forced fully opaque. See modules/desktop.nix.
    # Colours a program sets while it runs (OSC 4/10/11/12 — how `rice`
    # recolours open terminals) are remembered: this st reloads its colour
    # table on every focus change, which used to throw them away again.
    # Copy & paste like PuTTY / Windows Terminal: selecting text copies it to
    # the clipboard (Ctrl+V pastes it in any app), right-click pastes, and so
    # do Ctrl+Shift+V, Shift+Insert and Alt+V; Ctrl+Shift+C / Alt+C copy.
    # Middle-click still pastes the selection. In programs that use the mouse
    # themselves (vim, htop…) hold Shift to select or right-click-paste.
    # Text a program puts on the clipboard (OSC 52: nvim, tmux, ssh) lands in
    # the real clipboard too.
    postPatch = ''
      substituteInPlace config.h --replace-fail 'float alpha = 0.8;' 'float alpha = 1.0;'
      substituteInPlace config.h --replace-fail \
        $'\t{ XK_ANY_MOD,           Button2, selpaste,       {.i = 0},      1 },' \
        $'\t{ XK_ANY_MOD,           Button2, selpaste,       {.i = 0},      1 },\n\t{ XK_ANY_MOD,           Button3, clippaste,      {.i = 0},      1 },'
      substituteInPlace x.c --replace-fail \
        $'\tif (XGetSelectionOwner(xw.dpy, XA_PRIMARY) != xw.win)\n\t\tselclear();\n}' \
        $'\tif (XGetSelectionOwner(xw.dpy, XA_PRIMARY) != xw.win)\n\t\tselclear();\n\tclipcopy(NULL);\n}'
      # Keep the highlight when only the CLIPBOARD moves on (the clipboard
      # history takes it over so it outlives this window).
      substituteInPlace x.c --replace-fail $'selclear_(XEvent *e)\n{\n\tselclear();\n}' \
        $'selclear_(XEvent *e)\n{\n\tif (e->xselectionclear.selection == XA_PRIMARY)\n\t\tselclear();\n}'
      substituteInPlace x.c --replace-fail $'\tXftColorFree(xw.dpy, xw.vis, xw.cmap, &dc.col[x]);\n\tdc.col[x] = ncolor;\n\n\treturn 0;' \
        $'\tXftColorFree(xw.dpy, xw.vis, xw.cmap, &dc.col[x]);\n\tdc.col[x] = ncolor;\n\tif (name && x == (int)defaultbg)\n\t\tcolorname[background] = strdup(name);\n\telse if (name && x < (int)LEN(colorname))\n\t\tcolorname[x] = strdup(name);\n\n\treturn 0;'
    '';
    makeFlags = [ "PREFIX=$(out)" "CC=cc" ];
    preInstall = ''export TERMINFO=$out/share/terminfo; mkdir -p "$TERMINFO"'';
    meta.mainProgram = "st";
  };

  larbs-dmenu = prev.stdenv.mkDerivation {
    pname = "larbs-dmenu"; version = "5.0-larbs";
    src = gh { owner = "LukeSmithxyz"; repo = "dmenu";
      rev = "c1819f18c07df6984bbfd2ca7207295eec85806f";
      hash = "sha256-QcnsD8h0uDjttqOHZwMWVA3Qp1eH/og5RrSeopnMILM="; };
    nativeBuildInputs = [ prev.pkg-config ];
    buildInputs = with prev; [ libx11 libxinerama libxft fontconfig freetype libxrender ];
    makeFlags = [ "PREFIX=$(out)" "CC=cc" "FREETYPEINC=${prev.freetype.dev}/include/freetype2"
      "X11INC=${prev.libx11.dev}/include" "X11LIB=${prev.libx11}/lib" ];
    # Backspace with nothing typed exits with status 3 — but only when the
    # caller sets DMENU_BACK=1 (nixmenu uses it as "go back"); everywhere
    # else dmenu behaves exactly as before.
    # Menus opened by a key combo (Shift+Print) have to wait for that key to
    # be let go before they can take the keyboard: wait up to 3 s, not 1 s.
    postPatch = ''
      substituteInPlace dmenu.c --replace-fail 'for (i = 0; i < 1000; i++) {' 'for (i = 0; i < 3000; i++) {'
      substituteInPlace dmenu.c --replace-fail $'\tcase XK_BackSpace:\n\t\tif (cursor == 0)\n\t\t\treturn;' \
        $'\tcase XK_BackSpace:\n\t\tif (cursor == 0) {\n\t\t\tif (text[0] == \'\\0\' && getenv("DMENU_BACK")) {\n\t\t\t\tcleanup();\n\t\t\t\texit(3);\n\t\t\t}\n\t\t\treturn;\n\t\t}'
    '';
    meta.mainProgram = "dmenu";
  };

  # Status bar: privacy at a glance. Click opens that menu folder; right-click
  # says what the icons mean. 🔒 VPN connected · 🔓 VPN set up but off (or
  # this network blocks it) · 🧅 everything through Tor · 👻 ghost mode · 🔗 Tailscale up.
  # L0, L1… is the tunnel level (middle-click: the next one).
  # `pkill -RTMIN+13 dwmblocks` refreshes it at once (vpn does that).
  sb-privacy = final.writeShellApplication {
    name = "sb-privacy";
    runtimeInputs = with final; [ networkmanager tailscale jq systemd libnotify util-linux ];
    text = ''
      case "''${BLOCK_BUTTON:-}" in
        1) setsid -f menu "Network & privacy" >/dev/null 2>&1 ;;
        2) command -v tunnel >/dev/null && notify-send -a Tunnel "Tunnel level" "$(tunnel next)" ;;
        3) notify-send "Status bar" "L0, L1… tunnel level (middle-click: next) · 🔒 VPN on · 🔓 VPN off here · 🧅 Tor for everything · 👻 ghost mode (random MAC) · 🔗 Tailscale connected. Click: Network & privacy." ;;
      esac
      if command -v undercover >/dev/null && undercover is-on 2>/dev/null; then printf '\n'; exit 0; fi
      out=""
      if command -v tunnel >/dev/null; then out="$(tunnel short 2>/dev/null || true)"; fi
      if nmcli -t -f NAME connection show --active 2>/dev/null | grep -qx moore-vpn; then out="''${out:+$out }🔒"
      elif nmcli -g connection.uuid connection show id moore-vpn >/dev/null 2>&1; then out="''${out:+$out }🔓"; fi
      if systemctl is-active --quiet tor-transparent 2>/dev/null; then out="$out🧅"; fi
      if command -v ghost >/dev/null && ghost is-on 2>/dev/null; then out="''${out:+$out }👻"; fi
      if tailscale status --json 2>/dev/null | jq -e '.BackendState == "Running"' >/dev/null 2>&1; then
        out="''${out:+$out }🔗"
      fi
      printf '%s\n' "$out"
    '';
  };
  # 🏠 your home server answers · 🏠✗ it doesn't (on the server itself: its
  # own start page). Nothing when there's no home server. Click: Self-hosted.
  sb-homelab = final.writeShellApplication {
    name = "sb-homelab";
    runtimeInputs = with final; [ curl libnotify util-linux ];
    text = let
      server = if settings.modules.homelab or false then "127.0.0.1" else settings.homelabServer or "";
    in ''
      server="${server}"
      [ -n "$server" ] || exit 0
      if command -v undercover >/dev/null && undercover is-on 2>/dev/null; then printf '\n'; exit 0; fi
      case "''${BLOCK_BUTTON:-}" in
        1) setsid -f menu "Self-hosted" >/dev/null 2>&1 ;;
        3) notify-send "Status bar" "🏠 your home server is reachable · 🏠✗ it isn't (off, or you're off Tailscale). Click: Self-hosted." ;;
      esac
      if curl -s -o /dev/null --max-time 3 "http://$server/services.json"; then echo "🏠"; else echo "🏠✗"; fi
    '';
  };

  larbs-dwmblocks = prev.stdenv.mkDerivation {
    pname = "larbs-dwmblocks"; version = "0-unstable";
    src = gh { owner = "LukeSmithxyz"; repo = "dwmblocks";
      rev = "1c9744ac7ded4fff8171169bc0b9736f3acd4cfe";
      hash = "sha256-gT2PXaQ0VdqlA77jpoXBjuFM5UTuGiIZ5eYzXFVm9TU="; };
    buildInputs = [ prev.libx11 ];
    # Status bar blocks. Upstream's reference the voidrice sb-* scripts (now
    # flattened onto PATH by larbs-scripts); the clock is inline `date` so the
    # TIME always shows even if a script is missing. Edit this to taste.
    postPatch = ''
      cat > config.h <<'CFG'
      static const Block blocks[] = {
        {"", "sb-privacy 2>/dev/null",             10, 13},
        {"", "sb-homelab 2>/dev/null",             60, 14},
        {"", "sb-internet 2>/dev/null",            10, 4},
        {"", "sb-volume 2>/dev/null",               0, 10},
        {"", "sb-battery 2>/dev/null",              5, 3},
        {"", "date '+%a %d %b  %H:%M'",            30, 1},
      };
      static char *delim = " | ";
      CFG
    '';
    makeFlags = [ "PREFIX=$(out)" "CC=cc" ];
    meta.mainProgram = "dwmblocks";
  };

  larbs-scripts = prev.stdenv.mkDerivation {
    pname = "larbs-scripts"; version = "0-unstable";
    src = gh { owner = "LukeSmithxyz"; repo = "voidrice";
      rev = "ad944910efb2fd3086255767632ec8f0e8f5c06d";
      hash = "sha256-qu0nK4aWYjMSheA4tUO/C5mdmdyQRMEvLM63ObepZns="; };
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin $out/share/larbs $out/share/larbs-dotfiles
      cp -r .local/bin/. $out/bin/
      cp -r .local/share/larbs/. $out/share/larbs/ 2>/dev/null || true
      # flatten statusbar/sb-* onto PATH so dwmblocks finds them by name
      for f in $out/bin/statusbar/*; do [ -f "$f" ] && ln -sf "$f" "$out/bin/$(basename "$f")"; done
      cp -r .config $out/share/larbs-dotfiles/config
      chmod -R +w $out/share/larbs-dotfiles
      substituteInPlace $out/share/larbs-dotfiles/config/x11/xresources \
        --replace-fail '*.alpha: 0.8' '*.alpha: 1.0'
      chmod -R +w $out/bin
      # btop instead of htop in the status-bar click actions (sb-cpu, sb-memory…).
      { grep -rlI htop $out/bin || true; } | xargs -r sed -i 's/htop/btop/g'
      # sysact's lock used slock (needs a setuid wrapper we don't ship); use
      # our `lock`. Sleep/hibernate no longer wrap in slock: xss-lock locks
      # the screen on every suspend anyway.
      substituteInPlace $out/bin/sysact \
        --replace-fail 'slock $ctl hibernate -i' '$ctl hibernate -i' \
        --replace-fail 'slock $ctl suspend -i' '$ctl suspend -i' \
        --replace-fail $'\tslock' $'\tlock'
      # setbg asks `file` what you picked; without it every picture was "Not a
      # valid image or directory" (the wallpaper picker's error).
      substituteInPlace $out/bin/setbg \
        --replace-fail 'file --mime-type' '${final.file}/bin/file --mime-type'
      find $out/bin -type f -exec sed -i '1s|^#!/usr/bin/sh|#!/bin/sh|' {} +
      patchShebangs $out/bin
      runHook postInstall
    '';
  };

  xp-bliss-grub-theme = prev.stdenvNoCC.mkDerivation {
    pname = "xp-bliss-grub-theme"; version = "0-unstable";
    src = gh { owner = "hashirsajid58200p"; repo = "windows-xp-bliss-grub-theme";
      rev = "4766f2e94f9be8f6b7e890d62c751eedc746c3dc";
      hash = "sha256-Vj2RU1doZGXM+y9MDe1t87jSvdACUULzQImg41o/+P8="; };
    dontBuild = true;
    installPhase = ''
      mkdir -p $out; cp -r . $out/; chmod -R +w $out
      cp "$out/No watermark version – rename and place in assets folder.jpg" "$out/assets/background.jpg"
      rm -f "$out/No watermark version – rename and place in assets folder.jpg" \
            "$out/background.jpg" "$out/preview.jpg" "$out/install.sh" "$out/README.md" "$out/LICENSE"
    '';
  };

  # ── devlink — link two machines over Syncthing, send anything between them ──
  devlink = final.python3Packages.buildPythonApplication {
    pname = "devlink"; version = "0.1.0"; pyproject = true;
    src = ./devlink;
    build-system = [ final.python3Packages.hatchling ];
    dependencies = [ ];           # stdlib only
    doCheck = false;
    meta.mainProgram = "devlink";
  };

  # ── small tools (sources in pkgs/scripts/, shellchecked at build) ─────────
  rebuild         = sh "rebuild" (with final; [ nix-output-monitor nvd git jq util-linux gawk gnugrep gnused coreutils ]) ./scripts/rebuild.sh;
  audio           = sh "audio" (with final; [ larbs-dmenu pulseaudio jq libnotify procps gawk gnugrep gnused coreutils util-linux pavucontrol ]) ./scripts/audio.sh;
  update-mine     = sh "update-mine" (with final; [ git jq curl coreutils util-linux gnugrep gnused gawk ]) ./scripts/update-mine.sh;
  apps-menu       = sh "apps" (with final; [ larbs-dmenu gawk coreutils gnused libnotify util-linux ]) ./scripts/apps.sh;
  neb-space       = sh "neb-space" (with final; [ xdotool util-linux ]) ./scripts/neb-space.sh;
  backoffice-sync = sh "backoffice-sync" (with final; [ sqlite coreutils util-linux libnotify systemd ]) ./scripts/backoffice-sync.sh;
  desk = sh "desk" (with final; [ final.apps-menu final.lock-screen xdotool xprop jq gawk coreutils gnused
                                  procps wireplumber playerctl brightnessctl libnotify maim util-linux ]) ./scripts/desk.sh;
  # The lock screen's picture: the dodecahedron tumbling inside a thin ring
  # with viewfinder corners (the load screen's look), a 3-second seamless
  # loop rendered at build time from branding/dodeca.py.
  lock-video = let
    b = import ../branding/branding.nix;
    c = b.colors;
    mono = "${final.dejavu_fonts}/share/fonts/truetype/DejaVuSansMono.ttf";
    spaced = final.lib.concatStringsSep " " (final.lib.stringToCharacters (final.lib.toUpper b.tagline));
  in final.runCommand "moore-lock.mp4" {
    nativeBuildInputs = [ (final.python3.withPackages (p: [ p.pillow ])) final.imagemagick final.ffmpeg-headless ];
  } ''
    python3 -I ${../branding/dodeca.py} pngs 40 48 frames ${mono} 11
    magick -size 1920x1080 xc:'${c.background}' \
      -fill none -stroke '${c.dim}' -strokewidth 2 -draw "circle 960,500 960,110" \
      -stroke '${c.text}' -strokewidth 2 \
      -draw "polyline 690,270 690,230 730,230" -draw "polyline 1190,230 1230,230 1230,270" \
      -draw "polyline 690,730 690,770 730,770" -draw "polyline 1190,770 1230,770 1230,730" \
      -stroke none -font ${mono} -pointsize 20 -fill '${c.dim}' \
      -gravity north -annotate +0+930 '${spaced}' -depth 8 PNG24:bg.png
    ffmpeg -hide_banner -loglevel error -loop 1 -framerate 16 -i bg.png -framerate 16 -i frames/frame-%03d.png \
      -filter_complex "[1:v]scale=-2:520[s];[0:v][s]overlay=(W-w)/2:(H-h)/2-40:shortest=1,format=yuv420p" \
      -frames:v 48 -c:v libx264 -preset slow -crf 20 -tune animation -movflags +faststart -f mp4 $out
  '';
  # xsecurelock "saver": plays that loop in the lock window, on every screen.
  lock-saver = final.writeShellScript "saver-moore" ''
    exec ${final.mpv}/bin/mpv --wid="$XSCREENSAVER_WINDOW" --loop-file=inf --no-audio --really-quiet \
      --no-input-default-bindings --input-vo-keyboard=no --input-cursor=no --no-osc --osd-level=0 \
      --no-stop-screensaver --hwdec=auto --background=color --background-color='#000000' ${final.lock-video}
  '';
  lock-screen = final.writeShellApplication {
    name = "lock";
    runtimeInputs = with final; [ xsecurelock usbguard systemd libnotify gnugrep coreutils ];
    text = "export XSECURELOCK_SAVER=${final.lock-saver}\n" + builtins.readFile ./scripts/lock.sh;
  };
  nix2-pull = sh "nix2-pull" (with final; [ git coreutils gnused util-linux findutils ]) ./scripts/pull.sh;
  nix2-prebuild = sh "nix2-prebuild" (with final; [ git coreutils util-linux gnutar ]) ./scripts/prebuild.sh;
  screenshot      = sh "screenshot" (with final; [ maim xclip xdotool libnotify tesseract larbs-dmenu coreutils util-linux gnugrep ffmpeg-full slop xwininfo gawk pulseaudio ]) ./scripts/screenshot.sh;   # ffmpeg-full: the plain one can't capture the screen (no x11grab)
  wifi            = sh "wifi" (with final; [ networkmanager larbs-dmenu libnotify gawk gnused gnugrep coreutils ]) ./scripts/wifi.sh;
  wallpaper-live  = sh "wallpaper-live" (with final; [ linux-wallpaperengine xrandr gawk coreutils ]) ./scripts/wallpaper-live.sh;
  steam-setup     = py "steam-setup" ./scripts/steam-setup.py;
  # Publish a folder to its Neocities site (keys in the keyring; see the script).
  site-push = let raw = py "site-push" ./scripts/site-push.py; in final.writeShellScriptBin "site-push" ''
    export PATH="$PATH:${prev.lib.makeBinPath (with final; [ git libsecret zenity libnotify larbs-dmenu ])}"
    exec ${raw}/bin/site-push "$@"
  '';
  # MooreOS's built-in wallpapers, drawn at build time (branding/wallpapers.py):
  # dodeca (the default), ring, signal, grid, void. Monochrome, the boot
  # screens' look. Installed to share/wallpapers, which the system profile
  # links at a path that never changes: /run/current-system/sw/share/wallpapers.
  nix2-wallpapers = final.runCommand "moore-wallpapers" {
    nativeBuildInputs = [ (final.python3.withPackages (ps: [ ps.pillow ])) ];
  } ''
    mkdir -p $out/share/wallpapers
    python3 -I ${../branding/wallpapers.py} $out/share/wallpapers ${../branding/dodeca.py} \
      ${final.dejavu_fonts}/share/fonts/truetype/DejaVuSansMono.ttf
  '';

  # The wallpaper picker (GTK): built-in wallpapers, your pictures, and live
  # Wallpaper Engine wallpapers.
  wallpapers =
    let pyGtk = final.python3.withPackages (ps: [ ps.pygobject3 ]); in
    prev.stdenv.mkDerivation {
      pname = "wallpapers"; version = "2.0";
      dontUnpack = true;
      nativeBuildInputs = [ final.wrapGAppsHook3 final.gobject-introspection ];
      buildInputs = [ final.gtk3 pyGtk ];
      installPhase = ''
        mkdir -p $out/bin
        { echo "#!${pyGtk}/bin/python3"; cat ${./scripts/wallpapers.py}; } > $out/bin/wallpapers
        chmod +x $out/bin/wallpapers
      '';
      preFixup = ''
        gappsWrapperArgs+=(--suffix PATH : ${prev.lib.makeBinPath (with final; [ procps xdg-utils systemd xwallpaper ])}
                           --set-default WALLPAPER_BUILTIN_DIR /run/current-system/sw/share/wallpapers)
      '';
      meta.mainProgram = "wallpapers";
    };
  # `rice`: themes, colours from the wallpaper, opacity, corners, gaps — live.
  rice =
    let pyRice = final.python3.withPackages (ps: [ ps.pygobject3 ps.pillow ]); in
    prev.stdenv.mkDerivation {
      pname = "rice"; version = "1.0";
      dontUnpack = true;
      nativeBuildInputs = [ final.wrapGAppsHook3 final.gobject-introspection ];
      buildInputs = [ final.gtk3 pyRice ];
      installPhase = ''
        mkdir -p $out/bin
        { echo "#!${pyRice}/bin/python3"; cat ${./scripts/rice.py}; } > $out/bin/rice
        chmod +x $out/bin/rice
      '';
      preFixup = ''
        gappsWrapperArgs+=(--suffix PATH : ${prev.lib.makeBinPath (with final; [ xrdb dunst procps xsettingsd dconf picom ])})
      '';
      meta.mainProgram = "rice";
    };
  offtimer        = sh "offtimer" (with final; [ systemd coreutils gnused gawk libnotify larbs-dmenu ]) ./scripts/offtimer.sh;
  # The menu, full screen in a terminal (what `menu` opens when typed there).
  menu-tui        = py "menu-tui" ./scripts/menu-tui.py;
  netfix          = sh "netfix" (with final; [ networkmanager curl util-linux glibc.bin coreutils gnugrep systemd tailscale ]) ./scripts/netfix.sh;
  beef            = sh "beef" (with final; [ docker coreutils gnugrep gnused tailscale jq yq-go ]) ./scripts/beef.sh;
  ghost           = sh "ghost" (with final; [ networkmanager coreutils gnugrep gawk iproute2 procps ]) ./scripts/ghost.sh;
  panic           = sh "panic" (with final; [ coreutils procps xclip clipmenu libnotify usbguard tailscale stash ]) ./scripts/panic.sh;
  sentry          = sh "sentry" (with final; [ coreutils inotify-tools libnotify systemd gnugrep ]) ./scripts/sentry.sh;
  stash           = sh "stash" (with final; [ coreutils wmctrl xdotool libnotify ]) ./scripts/stash.sh;
  monitors        = sh "monitors" (with final; [ arandr xrandr gnugrep zenity libnotify coreutils ]) ./scripts/monitors.sh;
  # undercover's wallpaper: a bright, ordinary blue (sky gradient with a soft
  # glow), generated at build so there's no image in git.
  undercover-wallpaper = prev.runCommand "undercover-wallpaper" { nativeBuildInputs = [ prev.imagemagick ]; } ''
    mkdir -p "$out"
    magick -size 3840x2160 gradient:'#9fd0ff-#1b5fc4' \
      \( -size 3840x2160 radial-gradient:'#ffffffb0-#ffffff00' \) \
      -compose screen -composite "$out/wallpaper.png"
  '';
  undercover      = sh "undercover" (with final; [ coreutils procps gawk gnused util-linux libnotify xwallpaper xdotool xrdb tint2 rice ]) ./scripts/undercover.sh;
  pkg             = sh "pkg" (with final; [ nix jq fzf gnugrep gnused gawk coreutils util-linux libnotify ]) ./scripts/pkg.sh;
  backup          = sh "backup" (with final; [ restic coreutils util-linux libnotify curl git jq ]) ./scripts/backup.sh;
  # fastfetch (also as `neofetch`) with MooreOS's own layout (pkgs/fastfetch/
  # config.jsonc), unless you have ~/.config/fastfetch/config.jsonc. The logo
  # is the tumbling dodecahedron (branding/dodeca.py), spinning for a moment, in the wallpaper's
  # accent colour — except inside a git repo that has its own logo: drop a
  # <reponame>.txt in pkgs/fastfetch-logos/ to add one.
  # Replaces the plain `fastfetch` on PATH, so Super+Alt+i and the shell get it.
  # The logo's frames: the dodecahedron tumbling, 16 rows, one full turn.
  fastfetch-frames = final.runCommand "fastfetch-dodeca-frames" { } ''
    mkdir -p $out
    ${final.python3}/bin/python3 -I ${../branding/dodeca.py} text 16 72 frames.txt
    ${final.python3}/bin/python3 -I - <<'PY'
    import os
    out = os.environ["out"]
    for i, fr in enumerate(open("frames.txt", encoding="utf-8").read().split("\f\n")):
        lines = [l for l in fr.split("\n") if l != ""] if fr.strip() else []
        if lines:
            with open(f"{out}/frame-{i:03d}.txt", "w", encoding="utf-8") as f:
                f.write("".join("$1" + l + "\n" for l in lines))
    PY
  '';
  fastfetch-id = final.writeShellApplication {
    name = "fastfetch";
    runtimeInputs = with final; [ git coreutils ncurses ];
    text = ''
      ff=${final.fastfetch}/bin/fastfetch
      cfg=${./fastfetch/config.jsonc}
      logos=${./fastfetch-logos}
      frames=${final.fastfetch-frames}
    '' + builtins.readFile ./fastfetch/fastfetch.sh;
  };
  neofetch = final.writeShellScriptBin "neofetch" ''exec ${final.fastfetch-id}/bin/fastfetch "$@"'';

  # The system's python3, made so `pip install x` just works like on other
  # Linux systems: outside a venv it installs for you (into ~/.local, commands
  # in ~/.local/bin) instead of refusing, and wheels with compiled code
  # (numpy, opencv, torch…) find the C libraries they expect. venv,
  # virtualenv, pipx and uv work as usual; inside a venv nothing changes.
  python-pip =
    let
      python = final.python3;
      # What prebuilt wheels expect a normal Linux to have. nix-ld gets the
      # same list (core.nix), for Pythons that uv downloads.
      wheelLibs = with final; [
        stdenv.cc.cc.lib zlib zstd bzip2 xz libffi expat libGL glib
        libx11 libxext libxrender libice libsm
        libxkbcommon fontconfig freetype dbus
      ];
      env = python.buildEnv.override {
        extraLibs = with python.pkgs; [ pip setuptools wheel virtualenv ];
        permitUserSite = true;
        makeWrapperArgs = [
          "--suffix" "LD_LIBRARY_PATH" ":" (final.lib.makeLibraryPath wheelLibs)
          "--set-default" "PIP_BREAK_SYSTEM_PACKAGES" "1"
        ];
        # `pip` itself goes through `python3 -m pip`: the stand-alone pip
        # script looks like it's in a venv to pip and refuses user installs.
        postBuild = ''
          for p in pip pip3 pip${python.pythonVersion}; do
            rm -f "$out/bin/$p"
            printf '#!%s\nexec %s -m pip "$@"\n' ${final.runtimeShell} "$out/bin/python3" > "$out/bin/$p"
            chmod +x "$out/bin/$p"
          done
        '';
      };
    in
    env // { inherit wheelLibs; };
  neb-voice       = py "neb-voice" ./scripts/neb-voice.py;
  tidy            = py "tidy" ./scripts/tidy.py;
  tidy-downloads  = final.writeShellScriptBin "tidy-downloads" ''exec ${final.tidy}/bin/tidy --downloads "$@"'';
  browser-sync    = py "browser-sync" ./scripts/browser-sync.py;
  nix2-setup      = sh "nix2-setup" (with final; [ coreutils gnused gnugrep gawk util-linux git ]) ./scripts/setup.sh;
  debloat         = sh "debloat" (with final; [ gawk gnugrep gnused coreutils findutils util-linux ]) ./scripts/debloat.sh;

  # ── menu: this system's own tools in one small, fast Rust binary ────────
  # the menu, doctor (system check), rollback, game-mode hooks and the
  # printer watcher. Source in pkgs/nix2; `nixmenu`, `printer-notify` and
  # `nix2-doctor` are links to it (it picks the tool by the name it's run as).
  nix2 = final.rustPlatform.buildRustPackage {
    pname = "nix2"; version = "0.1.0";
    src = final.lib.cleanSourceWith {
      src = ./nix2;
      filter = path: _type: baseNameOf path != "target";
    };
    cargoLock.lockFile = ./nix2/Cargo.lock;
    # The patched dmenu (Backspace = back) and st, found first at run time.
    env.NIX2_PATH = final.lib.makeBinPath [ final.larbs-dmenu final.larbs-st final.libnotify ];
    postInstall = ''
      # `menu` is the name you use; the others are links it recognises.
      for n in menu nixmenu printer-notify nix2-doctor; do ln -s nix2 $out/bin/$n; done
    '';
    meta.mainProgram = "menu";
  };
  nixmenu         = final.nix2;
  printer-notify  = final.nix2;

  # Claude (desktop app: Chat, Cowork and Claude Code) — Anthropic's official
  # Linux build, a .deb from their apt repository (releases.json pins it;
  # update-mine follows the repository). It runs in a Debian-style view of the
  # system (buildFHSEnv) because it looks for its helpers at Debian's paths:
  # QEMU, the OVMF firmware and virtiofsd for Cowork's sandbox VM (which uses
  # /dev/kvm), bubblewrap/socat/ssh for Claude Code.
  claude-desktop = let
    r = (import ./releases.nix).claude-desktop;
    unpacked = prev.stdenvNoCC.mkDerivation {
      pname = "claude-desktop-unpacked";
      inherit (r) version;
      src = prev.fetchurl { inherit (r) url sha256; };
      nativeBuildInputs = [ prev.dpkg ];
      # Not chrome-sandbox: a setuid helper can't live in the Nix store; Electron
      # sandboxes with user namespaces instead (as Brave and Chromium do here).
      unpackPhase = "dpkg-deb --fsys-tarfile $src | tar -x --no-same-owner --exclude=./usr/lib/claude-desktop/chrome-sandbox";
      installPhase = "mkdir -p $out && cp -a usr/. $out/";
      dontFixup = true;                  # prebuilt: the FHS view supplies its libraries
    };
  in prev.buildFHSEnv {
    pname = "claude-desktop";
    inherit (r) version;
    targetPkgs = p: with p; [
      # Electron's own needs
      gtk3 glib nss nspr dbus at-spi2-atk at-spi2-core cups expat pango cairo
      alsa-lib libpulseaudio pipewire libnotify libsecret libuuid systemd
      libdrm libgbm mesa libGL vulkan-loader libxkbcommon wayland
      libx11 libxcb libxcomposite libxdamage libxext libxfixes libxrandr
      libxshmfence libxtst libxscrnsaver libxkbfile
      libayatana-appindicator xdg-utils trash-cli
      # Claude Code and Cowork
      bubblewrap socat openssh git qemu_kvm virtiofsd
    ];
    runScript = "${unpacked}/lib/claude-desktop/claude-desktop";
    # The firmware where a Debian system keeps it.
    extraBuildCommands = ''
      mkdir -p $out/usr/share/OVMF
      for f in OVMF_CODE.fd OVMF_CODE_4M.fd; do ln -sf ${prev.OVMF.fd}/FV/OVMF_CODE.fd $out/usr/share/OVMF/$f; done
      for f in OVMF_VARS.fd OVMF_VARS_4M.fd; do ln -sf ${prev.OVMF.fd}/FV/OVMF_VARS.fd $out/usr/share/OVMF/$f; done
    '';
    extraInstallCommands = ''
      install -Dm444 ${unpacked}/share/applications/com.anthropic.Claude.desktop -t $out/share/applications
      cp -r ${unpacked}/share/icons $out/share/
    '';
    meta = { description = "Claude desktop app (Chat, Cowork, Claude Code)"; mainProgram = "claude-desktop"; };
  };

  # Apps from any git repo, listed in settings.gitApps (see pkgs/gitapps.nix).
  gitApps = import ./gitapps.nix { inherit final prev tracked fetchPinned; };

  # ── SlowTyper — types text into the focused window at a human pace ─────────
  # Only its command-line half (cli/); the browser extension in the same repo
  # isn't packaged.
  slowtyper = final.python3Packages.buildPythonApplication {
    pname = "slowtyper"; version = "1.0.0"; pyproject = true;
    src = mine "slowtyper";          # pin in pins.json, kept current by update-mine
    sourceRoot = "source/cli";
    build-system = [ final.python3Packages.setuptools ];
    dependencies = with final.python3Packages; [ pynput xlib ];
    nativeCheckInputs = [ final.python3Packages.unittestCheckHook ];
    unittestFlagsArray = [ "-s" "tests" ];
    meta.mainProgram = "slowtyper";
  };

  # ── Neb — the user's local voice assistant (stdlib-only Python) ────────────
  neb = final.python3Packages.buildPythonApplication {
    pname = "neb"; version = "0.1.0"; pyproject = true;
    src = mine "neb";                # pin in pins.json, kept current by update-mine
    # Two small local changes (worth upstreaming to bnvac/neb):
    #  - In Neb's terminal, Enter on an empty line talks out loud (runs
    #    neb-voice: listen → answer in a corner notification).
    #  - Ollama `think` comes from settings, so thinking models (qwen3.5,
    #    gemma4) can answer straight away instead of reasoning first.
    postPatch = ''
      substituteInPlace neb/tui.py \
        --replace-fail 'import shutil' $'import shutil\nimport subprocess' \
        --replace-fail '    ("/tools", "what Neb can call"),' $'    ("Enter (empty line)", "talk out loud: Neb listens, answers in a corner notification"),\n    ("/tools", "what Neb can call"),' \
        --replace-fail $'            if not line:\n                continue' $'            if not line:\n                if shutil.which("neb-voice"):\n                    subprocess.Popen(["neb-voice"], start_new_session=True, stdin=subprocess.DEVNULL,\n                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)\n                continue'
      substituteInPlace neb/backends.py \
        --replace-fail '        self.num_ctx = int(cfg.get("num_ctx") or 0)' $'        self.num_ctx = int(cfg.get("num_ctx") or 0)\n        self.think = cfg.get("think")' \
        --replace-fail '            body["options"] = {"num_ctx": self.num_ctx}' $'            body["options"] = {"num_ctx": self.num_ctx}\n        if self.think is not None:\n            body["think"] = bool(self.think)'
    '';
    build-system = [ final.python3Packages.hatchling ];
    dependencies = [ ];           # stdlib only
    doCheck = false;
    meta.mainProgram = "neb";
  };

  # ── the user's parts-inventory app → `backoffice` ──────────────────────────
  backoffice = prev.buildGoModule {
    pname = "backoffice"; version = "0-unstable";
    src = mine "backoffice";         # pin in pins.json, kept current by update-mine
    inherit (pin "backoffice") vendorHash;
    env.CGO_ENABLED = 0; doCheck = false;
    meta.mainProgram = "backoffice";
  };

  # ── the user's local-first LAN intranet → `intraweb` ──────────────────────
  # One static binary: neighbors on the same Wi-Fi find each other (mDNS + UDP
  # broadcast), visit each other's pages, and send signed mail — no server, no
  # internet. The dashboard is at http://localhost:8420 (http://intranet.local
  # when a hub runs). Dependencies come from the repo's own Cargo.lock (all
  # crates.io, checksummed), so a new commit needs no extra hash; bundled
  # SQLite compiles with the stdenv C toolchain.
  intraweb = let src = mine "intraweb"; in prev.rustPlatform.buildRustPackage {
    pname = "intraweb"; version = "0.1.0";
    inherit src;                     # pin in pins.json, kept current by update-mine
    cargoLock.lockFile = "${src}/Cargo.lock";
    doCheck = false;                 # its tests want live sockets / a LAN
    # Its release profile asks for LTO + one codegen unit (smallest binary,
    # slowest compile). Updates matter more here: ~40% faster to build, the
    # binary is a little bigger.
    env.CARGO_PROFILE_RELEASE_LTO = "false";
    env.CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "16";
    meta.mainProgram = "intraweb";
  };

  # ── OSINT TUI cheat-sheet ──────────────────────────────────────────────────
  osint-tools-cli = prev.rustPlatform.buildRustPackage {
    pname = "osint-tools-cli"; version = "0.2.0";
    src = gh { owner = "Coordinate-Cat"; repo = "osint-tools-cli";
      rev = "dd730b5dcff84eeecb23ffa1c3e796ea2101319f";
      hash = "sha256-wsq+E6f4EnspVsl1Re61Bv4fHf+GIHwKj+X1KgTFaeE="; };
    postPatch = ''[ -f cargo.toml ] && mv cargo.toml Cargo.toml || true'';
    cargoHash = "sha256-ggn+MOfYEKJxuQP14jM0BYjK3/aMT2ddU0YnTx/l4gI=";
    doCheck = false; meta.mainProgram = "osint-tools-cli";
  };

  # ── SpiderFoot from source against current libs ────────────────────────────
  spiderfoot =
    let
      adblockparser = final.python3.pkgs.buildPythonPackage {
        pname = "adblockparser"; version = "0.7"; format = "setuptools";
        src = gh { owner = "scrapinghub"; repo = "adblockparser";
          rev = "4089612d65018d38dbb88dd7f697bcb07814014d";
          hash = "sha256-3Wx/VmOCaEWWvhxKBqA+IBjp67rjqrDTaqpeXaIE8pQ="; };
        doCheck = false;
      };
      pygexf = final.python3.pkgs.buildPythonPackage {
        pname = "pygexf"; version = "0.2.2"; format = "setuptools";
        src = gh { owner = "paulgirard"; repo = "pygexf";
          rev = "4ec08e9b8c381e030c30f86a562712b681d97e55";
          hash = "sha256-tMJSRjZ2sXBmeYLHKUQMG33orBAnTtObb+x2d8IBKNA="; };
        propagatedBuildInputs = with final.python3.pkgs; [ lxml setuptools ];
        doCheck = false;
      };
      pyenv = final.python3.withPackages (ps: with ps; [
        adblockparser pygexf dnspython exifread cherrypy cherrypy-cors mako
        beautifulsoup4 lxml netaddr pysocks requests ipwhois ipaddr phonenumbers
        pypdf2 python-whois secure pyopenssl python-docx python-pptx networkx
        cryptography publicsuffixlist openpyxl pyyaml
      ]);
    in prev.stdenvNoCC.mkDerivation {
      pname = "spiderfoot"; version = "0-unstable";
      src = gh { owner = "smicallef"; repo = "spiderfoot";
        rev = "0f815a203afebf05c98b605dba5cf0475a0ee5fd";
        hash = "sha256-LsaLgz+tZyTUBLxa7FoJusGgMa3sgLUMZMVPZUpvWdY="; };
      nativeBuildInputs = [ prev.makeWrapper ]; dontBuild = true;
      installPhase = ''
        runHook preInstall
        mkdir -p $out/libexec/spiderfoot $out/bin
        cp -r . $out/libexec/spiderfoot/
        for e in sf:spiderfoot sfcli:spiderfoot-cli; do
          makeWrapper ${pyenv}/bin/python $out/bin/''${e##*:} \
            --add-flags "$out/libexec/spiderfoot/''${e%%:*}.py" --chdir "$out/libexec/spiderfoot"
        done
        runHook postInstall
      '';
      meta.mainProgram = "spiderfoot";
    };
}
