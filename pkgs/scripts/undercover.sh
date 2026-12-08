# undercover — make the screen look ordinary at a glance, then flip it back.
#
#   undercover          toggle (what the menu runs)
#   undercover on       bright "office" look: light terminals and menus, solid
#                       (not see-through) windows, a plain blue wallpaper, and an
#                       ordinary taskbar at the bottom (start menu, pinned apps,
#                       open windows, clock) in place of dwm's bar
#   undercover off      your real look back, exactly as it was
#   undercover status   on | off
#   undercover doctor   show what it sees and why it might not work
#   undercover is-on    quiet; exit 0 if on (for the status bar)
#
# How: the desktop's colours all come from `rice` (bar, borders, dmenu,
# notifications, every terminal, GTK light/dark). So undercover saves your rice
# settings, switches rice to its "office" theme with opacity 1, and paints a
# plain wallpaper. `off` puts your rice settings and wallpaper back and
# re-applies them. Appearance only — nothing about the network or files.

CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/undercover"   # saved real look (survives reboots)
MARKER="${XDG_RUNTIME_DIR:-$STATE}/undercover.on"          # "on right now" (cleared every boot)
RICE_JSON="$CFG/nix2/rice.json"
BG="$HOME/.local/share/bg"
WALL="${UNDERCOVER_WALLPAPER:-/etc/undercover/wallpaper.png}"
DEFAULT_WALL="/run/current-system/sw/share/wallpapers/dodeca.png"
THEME="office"
TASKBAR_RC="${UNDERCOVER_TASKBAR_RC:-/etc/undercover/tint2rc}"
BAR_GAP=46        # dwm's top/bottom outer gap with the taskbar up (taskbar 40 + air)
DWM_GAPPOH=10     # LARBS's own top/bottom gap, when nothing else had set one

have() { command -v "$1" >/dev/null 2>&1; }
is_on() { [ -e "$MARKER" ]; }
# A path that's one of undercover's own pictures (never "your real wallpaper").
is_ours() { case "$1" in *undercover*) return 0 ;; *) return 1 ;; esac; }

refresh_bar() {
  pkill -RTMIN+13 dwmblocks 2>/dev/null || true   # sb-privacy
  pkill -RTMIN+14 dwmblocks 2>/dev/null || true   # sb-homelab
}

# Show IMG on screen now (xwallpaper is what actually draws) and record it as
# the wallpaper (the bg link that setbg / login / rice read).
set_wallpaper() {
  local img="$1" fit
  [ -e "$img" ] || return 0
  mkdir -p "$(dirname "$BG")"
  ln -sfn "$img" "$BG"
  [ -n "${DISPLAY:-}" ] && have xwallpaper || return 0
  fit="$(cat "$CFG/wallpapers/fit" 2>/dev/null || echo zoom)"
  xwallpaper "--${fit:-zoom}" "$img" 2>/dev/null || true
}

# dwm's own bar (class dwm) is on screen? Hiding it (Super+b) moves it to y<0.
dwm_bar_shown() {
  local w y
  for w in $(xdotool search --class '^dwm$' 2>/dev/null); do
    y=$(xdotool getwindowgeometry --shell "$w" 2>/dev/null | sed -n 's/^Y=//p')
    if [ -n "$y" ] && [ "$y" -ge 0 ]; then return 0; fi
  done
  return 1
}
taskbar_running() { pgrep -f "tint2 -c $TASKBAR_RC" >/dev/null 2>&1; }

# The ordinary taskbar along the bottom, in place of dwm's top bar. dwm
# leaves tint2 unmanaged; a wider top/bottom outer gap keeps windows above it.
taskbar_on() {
  local first="$1"
  if [ -z "${DISPLAY:-}" ] || [ ! -e "$TASKBAR_RC" ] || ! have tint2; then return 0; fi
  if [ "$first" = 1 ]; then
    xrdb -query 2>/dev/null | awk '$1 == "dwm.gappoh:" {print $2}' >"$STATE/gappoh" || true
    rm -f "$STATE/barhidden"
  fi
  if dwm_bar_shown; then
    xdotool key --clearmodifiers super+b 2>/dev/null || true
    : >"$STATE/barhidden"
  fi
  printf 'dwm.gappoh: %s\n' "$BAR_GAP" | xrdb -merge 2>/dev/null || true
  pkill -f "tint2 -c $TASKBAR_RC" 2>/dev/null || true
  setsid -f tint2 -c "$TASKBAR_RC" >/dev/null 2>&1 </dev/null
}

taskbar_off() {
  local gap
  pkill -f "tint2 -c $TASKBAR_RC" 2>/dev/null || true
  [ -n "${DISPLAY:-}" ] || return 0
  gap="$(cat "$STATE/gappoh" 2>/dev/null || true)"
  printf 'dwm.gappoh: %s\n' "${gap:-$DWM_GAPPOH}" | xrdb -merge 2>/dev/null || true
  if [ -e "$STATE/barhidden" ] && ! dwm_bar_shown; then
    xdotool key --clearmodifiers super+b 2>/dev/null || true
  fi
  rm -f "$STATE/barhidden" "$STATE/gappoh"
}

turn_on() {
  local first=0
  is_on || first=1
  mkdir -p "$STATE" "$(dirname "$MARKER")"
  have rice || { echo "undercover: 'rice' isn't installed, so there's no look to switch" >&2; return 1; }

  # Snapshot the real look only on the first off->on. Running `on` again just
  # re-applies (e.g. after a reboot); re-snapshotting then would save the
  # office look as "yours".
  if ! is_on; then
    if [ -e "$RICE_JSON" ]; then cp -f "$RICE_JSON" "$STATE/rice.json"; rm -f "$STATE/rice.missing"
    else : >"$STATE/rice.missing"; rm -f "$STATE/rice.json"; fi
    cur="$(readlink "$BG" 2>/dev/null || true)"
    # Never remember one of our own pictures as your wallpaper.
    if [ -n "$cur" ] && ! is_ours "$cur" && ! is_ours "$(readlink -f "$BG" 2>/dev/null || true)"; then
      printf '%s\n' "$cur" >"$STATE/prevbg"
    fi
    if systemctl --user is-active --quiet wallpaper-live.service 2>/dev/null; then : >"$STATE/prevlive"
    else rm -f "$STATE/prevlive"; fi
  fi
  systemctl --user stop wallpaper-live.service 2>/dev/null || true

  # Wallpaper first, then colours.
  if [ -e "$WALL" ]; then set_wallpaper "$WALL"
  else echo "undercover: wallpaper image missing at $WALL" >&2; fi
  rice theme "$THEME" >/dev/null
  rice opacity 1 >/dev/null || true
  taskbar_on "$first"

  : >"$MARKER"
  refresh_bar
  have notify-send && notify-send -a Undercover "Undercover on" "Run 'undercover' again to switch back." || true
  echo "undercover: on (open terminals recolour now; GTK apps may need reopening)"
}

turn_off() {
  # Wallpaper: a live one that was running, else the one you had, else the
  # MooreOS default (also covers a saved wallpaper lost by an older version).
  prev="$(cat "$STATE/prevbg" 2>/dev/null || true)"
  if [ -e "$STATE/prevlive" ]; then
    [ -n "$prev" ] && [ -e "$prev" ] && ln -sfn "$prev" "$BG"
    systemctl --user restart wallpaper-live.service 2>/dev/null || true
  elif [ -n "$prev" ] && [ -e "$prev" ] && ! is_ours "$prev"; then
    set_wallpaper "$prev"
  else
    set_wallpaper "$DEFAULT_WALL"
  fi

  # Colours: your saved rice settings back, then make everything take them.
  if [ -e "$STATE/rice.json" ]; then
    mkdir -p "$(dirname "$RICE_JSON")"; cp -f "$STATE/rice.json" "$RICE_JSON"
    have rice && rice apply >/dev/null 2>&1 || true
  elif [ -e "$STATE/rice.missing" ]; then
    rm -f "$RICE_JSON"; have rice && rice reset >/dev/null 2>&1 || true
  else
    have rice && rice auto >/dev/null 2>&1 || true   # nothing saved: the default look
  fi
  rm -f "$STATE/prevlive" "$STATE/rice.json" "$STATE/rice.missing"
  taskbar_off

  rm -f "$MARKER"
  refresh_bar
  have notify-send && notify-send -a Undercover "Undercover off" "Your real look is back." || true
  echo "undercover: off"
}

doctor() {
  loc() { command -v "$1" 2>/dev/null || echo "<MISSING>"; }
  echo "undercover doctor"
  echo "  on right now:     $(is_on && echo yes || echo no)"
  echo "  DISPLAY:          ${DISPLAY:-<UNSET — run this in your desktop session>}"
  echo "  rice:             $(loc rice)"
  echo "  rice theme now:   $(rice list 2>/dev/null | awk '/^\*/ {print $2; exit}')"
  echo "  xwallpaper:       $(loc xwallpaper)"
  echo "  office wallpaper: $WALL  ($([ -e "$WALL" ] && echo exists || echo MISSING))"
  echo "  wallpaper now:    $(readlink "$BG" 2>/dev/null || echo '<none>')"
  echo "  saved wallpaper:  $(cat "$STATE/prevbg" 2>/dev/null || echo "<none — off uses $DEFAULT_WALL>")"
  echo "  saved rice:       $([ -e "$STATE/rice.json" ] && echo yes || echo no)"
  echo "  live wallpaper:   $(systemctl --user is-active wallpaper-live.service 2>/dev/null || true)"
  echo "  tint2 (taskbar):  $(loc tint2)   running: $(taskbar_running && echo yes || echo no)"
  echo "  dwm's own bar:    $(dwm_bar_shown && echo shown || echo hidden)"
  echo "  dwm top/bottom gap: $(xrdb -query 2>/dev/null | awk '$1 == "dwm.gappoh:" {print $2}')"
}

case "${1:-toggle}" in
  on)      turn_on ;;
  off)     turn_off ;;
  toggle)  if is_on; then turn_off; else turn_on; fi ;;
  status)  if is_on; then echo on; else echo off; fi ;;
  doctor)  doctor ;;
  is-on)   is_on ;;
  *)       echo "usage: undercover [on|off|toggle|status|doctor|is-on]" >&2; exit 2 ;;
esac
