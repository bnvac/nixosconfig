# undercover — a muted, nothing-to-see-here look you can flip on and off.
#
#   undercover on       plain light theme + plain icons + a flat slate desktop,
#                       and the privacy/home-server glyphs drop off the bar
#   undercover off      put your real look back
#   undercover toggle   the one the menu uses
#   undercover status   on | off
#   undercover is-on    quiet; exit 0 if on (for scripts / the status bar)
#
# It is a disguise, not a different desktop: MooreOS runs bare dwm, so it can't
# pretend to be Windows. What it does is make the screen boring at a glance —
# no custom wallpaper, no dark "rice", no 👻/🔗/🏠 in the corner. Fully
# reversible: `off` restores the exact theme files it saved.

STATE="${XDG_STATE_HOME:-$HOME/.local/state}/undercover"
MARKER="$STATE/on"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
GTK3="$CFG/gtk-3.0/settings.ini"
XS="$CFG/xsettingsd/xsettingsd.conf"
SOLID="#223042"            # muted slate, reads as a stock corporate desktop

have() { command -v "$1" >/dev/null 2>&1; }

refresh_bar() {
  pkill -RTMIN+13 dwmblocks 2>/dev/null || true   # sb-privacy
  pkill -RTMIN+14 dwmblocks 2>/dev/null || true   # sb-homelab
}

reload_theme() {
  # xsettingsd re-reads its config on SIGHUP; running GTK apps update live.
  pkill -HUP xsettingsd 2>/dev/null || true
}

is_on() { [ -e "$MARKER" ]; }

turn_on() {
  is_on && { echo "undercover: already on"; return 0; }
  mkdir -p "$STATE" "$(dirname "$GTK3")" "$(dirname "$XS")"

  # Save the real theme files so `off` restores them exactly. A ".missing"
  # marker remembers a file that didn't exist, so off removes ours instead.
  for f in "$GTK3" "$XS"; do
    b="$STATE/$(basename "$f")"
    if [ -e "$f" ]; then cp -f "$f" "$b"; rm -f "$b.missing"; else : >"$b.missing"; rm -f "$b"; fi
  done

  # Plain light GTK + plain icons, keeping any font/cursor lines already set.
  printf 'Net/ThemeName "Adwaita"\nNet/IconThemeName "Adwaita"\nGtk/ApplicationPreferDarkTheme 0\n' >"$XS"
  keep=""
  [ -e "$GTK3" ] && keep="$(grep -vE '^(\[Settings\]|gtk-theme-name|gtk-icon-theme-name|gtk-application-prefer-dark-theme)' "$GTK3" | grep -v '^[[:space:]]*$' || true)"
  {
    printf '[Settings]\ngtk-theme-name=Adwaita\ngtk-icon-theme-name=Adwaita\ngtk-application-prefer-dark-theme=false\n'
    [ -n "$keep" ] && printf '%s\n' "$keep"
  } >"$GTK3"
  reload_theme

  # Flat desktop instead of the wallpaper (over the top; `off` repaints it).
  [ -n "${DISPLAY:-}" ] && have xsetroot && xsetroot -solid "$SOLID" 2>/dev/null || true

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
  reload_theme

  # Repaint the real wallpaper (setbg re-applies ~/.local/share/bg).
  if [ -n "${DISPLAY:-}" ]; then
    have setbg && setbg >/dev/null 2>&1 || true
    if [ -e "${XDG_CONFIG_HOME:-$HOME/.config}/nixmenu/wallpaper.live" ]; then
      systemctl --user restart wallpaper-live.service 2>/dev/null || true
    fi
  fi

  rm -f "$MARKER"
  refresh_bar
  have notify-send && notify-send -a Undercover "Undercover off" "Your real look is back." || true
  echo "undercover: off"
}

case "${1:-toggle}" in
  on)           turn_on ;;
  off)          turn_off ;;
  toggle)       if is_on; then turn_off; else turn_on; fi ;;
  status)       if is_on; then echo on; else echo off; fi ;;
  is-on)        is_on ;;
  *)            echo "usage: undercover on|off|toggle|status|is-on" >&2; exit 2 ;;
esac
