# undercover — a muted, nothing-to-see-here look you can flip on and off.
#
#   undercover on       plain light theme + plain icons + a plain grey
#                       wallpaper, and the privacy/home-server glyphs drop off
#                       the bar
#   undercover off      put your real look (theme + wallpaper) back
#   undercover toggle   the one the menu uses
#   undercover status   on | off
#   undercover is-on    quiet; exit 0 if on (for scripts / the status bar)
#
# It is a disguise, not a different desktop: MooreOS runs bare dwm, so it can't
# pretend to be Windows. What it does is make the screen boring at a glance —
# a plain wallpaper, a light theme, no 👻/🔗/🏠 in the corner. Fully
# reversible: `off` restores the theme files and the wallpaper it saved.

STATE="${XDG_STATE_HOME:-$HOME/.local/state}/undercover"
MARKER="$STATE/on"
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

# Repaint the stored wallpaper (~/.local/share/bg) onto the running screen,
# honouring the saved fit. setbg only stores the choice; this makes it show.
paint_wallpaper() {
  local bg="$HOME/.local/share/bg" fit
  [ -n "${DISPLAY:-}" ] || return 0
  have xwallpaper || return 0
  [ -e "$bg" ] || return 0
  fit="$(cat "$CFG/wallpapers/fit" 2>/dev/null || echo zoom)"
  xwallpaper "--${fit:-zoom}" "$bg" 2>/dev/null || true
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

  # Apps that read dconf instead of xsettingsd (GNOME / libadwaita): save the
  # real values, then force light.
  if have dconf; then
    for k in $DCONF_KEYS; do dconf read "/org/gnome/desktop/interface/$k" >"$STATE/dconf-$k" 2>/dev/null || true; done
    dconf write /org/gnome/desktop/interface/gtk-theme "'Adwaita'"            2>/dev/null || true
    dconf write /org/gnome/desktop/interface/icon-theme "'Adwaita'"           2>/dev/null || true
    dconf write /org/gnome/desktop/interface/color-scheme "'prefer-light'"    2>/dev/null || true
  fi
  reload_theme

  # A plain wallpaper. setbg only STORES the choice (symlinks ~/.local/share/bg);
  # xwallpaper is what actually repaints the running screen, so we do both, the
  # same two steps the wallpaper picker and displays-refresh use. (Drawing a
  # flat colour on the X root instead would be hidden by the compositor, picom.)
  if [ -n "${DISPLAY:-}" ] && have setbg; then
    bgfile="$HOME/.local/share/bg"
    if [ -e "$bgfile" ]; then readlink -f "$bgfile" >"$STATE/prevbg" 2>/dev/null || true; else rm -f "$STATE/prevbg"; fi
    if systemctl --user is-active --quiet wallpaper-live.service 2>/dev/null; then
      : >"$STATE/prevlive"; systemctl --user stop wallpaper-live.service 2>/dev/null || true
    else rm -f "$STATE/prevlive"; fi
    if [ -e "$WALL" ]; then
      setbg "$WALL" >/dev/null 2>&1 || true
      paint_wallpaper
    fi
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
  if [ -n "${DISPLAY:-}" ]; then
    if [ -e "$STATE/prevlive" ]; then
      systemctl --user restart wallpaper-live.service 2>/dev/null || true
    else
      if [ -s "$STATE/prevbg" ] && have setbg; then setbg "$(cat "$STATE/prevbg")" >/dev/null 2>&1 || true; fi
      paint_wallpaper
    fi
    rm -f "$STATE/prevlive"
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
