# undercover — a muted, nothing-to-see-here look you can flip on and off.
#
#   undercover on       plain light theme + plain icons + a plain grey
#                       wallpaper, and the privacy/home-server glyphs drop off
#                       the bar
#   undercover off      put your real look (theme + wallpaper) back
#   undercover toggle   the one the menu uses
#   undercover status   on | off
#   undercover doctor   print what it would do and why it might not (diagnose)
#   undercover is-on    quiet; exit 0 if on (for scripts / the status bar)
#
# It is a disguise, not a different desktop: MooreOS runs bare dwm, so it can't
# pretend to be Windows. What it does is make the screen boring at a glance —
# a plain wallpaper, a light theme, no 👻/🔗/🏠 in the corner. Fully
# reversible: `off` restores the theme files and the wallpaper it saved.

# Saved real theme/wallpaper live in STATE (persist across reboots so `off`
# can always restore). The "is it on right now" MARKER lives in the runtime
# dir, which the system clears on every boot — because the look itself doesn't
# survive a reboot (X repaints your real wallpaper/theme at login), so the
# marker must reset too, or it'd claim we're undercover when we're not and make
# `on` a permanent no-op.
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/undercover"
MARKER="${XDG_RUNTIME_DIR:-$STATE}/undercover.on"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
GTK3="$CFG/gtk-3.0/settings.ini"
XS="$CFG/xsettingsd/xsettingsd.conf"
WALL="${UNDERCOVER_WALLPAPER:-/etc/undercover/wallpaper.png}"
DCONF_KEYS="gtk-theme icon-theme color-scheme"

have() { command -v "$1" >/dev/null 2>&1; }

refresh_bar() {
  pkill -RTMIN+13 dwmblocks 2>/dev/null || true   # sb-privacy
  pkill -RTMIN+14 dwmblocks 2>/dev/null || true   # sb-homelab
}

reload_theme() {
  # xsettingsd re-reads its config on SIGHUP; running GTK apps update live.
  pkill -HUP xsettingsd 2>/dev/null || true
}

# Repaint a specific image onto the running screen now, honouring the saved
# fit. This (xwallpaper) is the ONLY step that actually redraws the wallpaper;
# setbg just records the choice for next login. So we always paint directly and
# never depend on setbg for the visible change.
paint() {
  local img="$1" fit
  [ -n "${DISPLAY:-}" ] || return 0
  have xwallpaper || return 0
  [ -e "$img" ] || return 0
  fit="$(cat "$CFG/wallpapers/fit" 2>/dev/null || echo zoom)"
  xwallpaper "--${fit:-zoom}" "$img" 2>/dev/null || true
}

is_on() { [ -e "$MARKER" ]; }

turn_on() {
  # Idempotent on purpose: running `on` again just re-applies the look (handy
  # after a reboot repainted your real desktop). We only snapshot the REAL
  # theme/wallpaper on the first off->on; a repeat `on` must NOT re-snapshot, or
  # it'd save undercover's own light values as your "originals" and `off` would
  # restore to light. `first` is that first-transition guard.
  local first=0
  is_on || first=1
  mkdir -p "$STATE" "$(dirname "$GTK3")" "$(dirname "$XS")" "$(dirname "$MARKER")"

  # Save the real theme files so `off` restores them exactly. A ".missing"
  # marker remembers a file that didn't exist, so off removes ours instead.
  if [ "$first" = 1 ]; then
    for f in "$GTK3" "$XS"; do
      b="$STATE/$(basename "$f")"
      if [ -e "$f" ]; then cp -f "$f" "$b"; rm -f "$b.missing"; else : >"$b.missing"; rm -f "$b"; fi
    done
  fi

  # Plain light GTK + plain icons, keeping any font/cursor lines already set.
  printf 'Net/ThemeName "Adwaita"\nNet/IconThemeName "Adwaita"\nGtk/ApplicationPreferDarkTheme 0\n' >"$XS"
  keep=""
  [ -e "$GTK3" ] && keep="$(grep -vE '^(\[Settings\]|gtk-theme-name|gtk-icon-theme-name|gtk-application-prefer-dark-theme)' "$GTK3" | grep -v '^[[:space:]]*$' || true)"
  {
    printf '[Settings]\ngtk-theme-name=Adwaita\ngtk-icon-theme-name=Adwaita\ngtk-application-prefer-dark-theme=false\n'
    [ -n "$keep" ] && printf '%s\n' "$keep"
  } >"$GTK3"

  # Apps that read dconf instead of xsettingsd (GNOME / libadwaita): save the
  # real values, then force light.
  if have dconf; then
    if [ "$first" = 1 ]; then
      for k in $DCONF_KEYS; do dconf read "/org/gnome/desktop/interface/$k" >"$STATE/dconf-$k" 2>/dev/null || true; done
    fi
    dconf write /org/gnome/desktop/interface/gtk-theme "'Adwaita'"            2>/dev/null || true
    dconf write /org/gnome/desktop/interface/icon-theme "'Adwaita'"           2>/dev/null || true
    dconf write /org/gnome/desktop/interface/color-scheme "'prefer-light'"    2>/dev/null || true
  fi
  reload_theme

  # Plain wallpaper. Remember the current one (and a running live wallpaper) so
  # off can restore it, then paint the neutral image directly.
  if [ "$first" = 1 ]; then
    bgfile="$HOME/.local/share/bg"
    if [ -e "$bgfile" ]; then readlink -f "$bgfile" >"$STATE/prevbg" 2>/dev/null || true; else rm -f "$STATE/prevbg"; fi
    if systemctl --user is-active --quiet wallpaper-live.service 2>/dev/null; then
      : >"$STATE/prevlive"; systemctl --user stop wallpaper-live.service 2>/dev/null || true
    else rm -f "$STATE/prevlive"; fi
  else
    # Already on: a live wallpaper would have been stopped on the first `on`,
    # but stop it again in case one got restarted, so our paint isn't overdrawn.
    systemctl --user stop wallpaper-live.service 2>/dev/null || true
  fi
  if [ -e "$WALL" ]; then
    if have setbg; then setbg "$WALL" >/dev/null 2>&1 || true; fi   # persist for next login
    paint "$WALL"                                                   # show it now
  else
    echo "undercover: wallpaper image not found at $WALL (theme changed; wallpaper left as is)" >&2
  fi

  : >"$MARKER"
  refresh_bar
  have notify-send && notify-send -a Undercover "Undercover on" "Plain look. 'undercover off' to switch back." || true
  echo "undercover: on"
}

turn_off() {
  is_on || { echo "undercover: already off"; return 0; }

  for f in "$GTK3" "$XS"; do
    b="$STATE/$(basename "$f")"
    if [ -e "$b.missing" ]; then rm -f "$f" "$b.missing"
    elif [ -e "$b" ]; then cp -f "$b" "$f"
    fi
  done
  if have dconf; then
    for k in $DCONF_KEYS; do
      v="$(cat "$STATE/dconf-$k" 2>/dev/null || true)"
      if [ -n "$v" ]; then dconf write "/org/gnome/desktop/interface/$k" "$v" 2>/dev/null || true
      else dconf reset "/org/gnome/desktop/interface/$k" 2>/dev/null || true; fi
      rm -f "$STATE/dconf-$k"
    done
  fi
  reload_theme

  # Put the real wallpaper back (or restart a live wallpaper that was running).
  if [ -e "$STATE/prevlive" ]; then
    systemctl --user restart wallpaper-live.service 2>/dev/null || true
  else
    prev="$(cat "$STATE/prevbg" 2>/dev/null || true)"
    if [ -n "$prev" ] && [ -e "$prev" ]; then
      if have setbg; then setbg "$prev" >/dev/null 2>&1 || true; fi
      paint "$prev"
    else
      paint "$HOME/.local/share/bg"
    fi
  fi
  rm -f "$STATE/prevlive"

  rm -f "$MARKER"
  refresh_bar
  have notify-send && notify-send -a Undercover "Undercover off" "Your real look is back." || true
  echo "undercover: off"
}

# One run that tells us what's wrong: every precondition, then an actual paint.
doctor() {
  yn() { if [ -e "$1" ]; then echo yes; else echo no; fi; }
  loc() { command -v "$1" 2>/dev/null || echo "<MISSING>"; }
  echo "undercover doctor"
  echo "  on right now:    $(is_on && echo yes || echo no)"
  echo "  DISPLAY:         ${DISPLAY:-<UNSET — run this inside your graphical session>}"
  echo "  xwallpaper:      $(loc xwallpaper)   (this is what paints the wallpaper)"
  echo "  setbg:           $(loc setbg)   (only persists it across logins)"
  echo "  dconf:           $(loc dconf)"
  echo "  wallpaper image: $WALL  (exists: $(yn "$WALL"))"
  echo "  current bg ->    $(readlink -f "$HOME/.local/share/bg" 2>/dev/null || echo '<none>')"
  echo "  fit:             $(cat "$CFG/wallpapers/fit" 2>/dev/null || echo 'zoom (default)')"
  if pgrep -x xsettingsd >/dev/null 2>&1; then echo "  xsettingsd:      running"; else echo "  xsettingsd:      NOT running (GTK apps may not pick up the theme)"; fi
  echo "  wallpaper-live:  $(systemctl --user is-active wallpaper-live.service 2>/dev/null || echo inactive)"
  if [ -n "${DISPLAY:-}" ] && have xwallpaper && [ -e "$WALL" ]; then
    echo "  -> painting the neutral wallpaper now as a test…"
    paint "$WALL"
    echo "     if the wallpaper did NOT just change, xwallpaper can't reach your X session"
  else
    echo "  -> skipped the live paint test (need DISPLAY set, xwallpaper present, and the image to exist)"
  fi
}

case "${1:-toggle}" in
  on)           turn_on ;;
  off)          turn_off ;;
  toggle)       if is_on; then turn_off; else turn_on; fi ;;
  status)       if is_on; then echo on; else echo off; fi ;;
  doctor)       doctor ;;
  is-on)        is_on ;;
  *)            echo "usage: undercover on|off|toggle|status|doctor|is-on" >&2; exit 2 ;;
esac
