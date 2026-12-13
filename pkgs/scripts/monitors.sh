# monitors — external monitors in a window: drag screens around, set
# resolution, refresh rate, rotation, primary and on/off (arandr). When you
# close it, it offers to remember the layout for this set of screens, so it
# comes back by itself whenever they're plugged in (autorandr, same as
# `menu displays`). Quick presets (mirror/extend/only) stay on Super+Alt+p.
before=$(xrandr --query 2>/dev/null | grep -E ' connected' || true)
arandr "$@" || true
after=$(xrandr --query 2>/dev/null | grep -E ' connected' || true)

# Nothing changed: nothing to keep.
[ "$before" != "$after" ] || exit 0

if zenity --question --title "Monitors" --width 360 \
     --text "Keep this layout?\n\nIt will come back by itself whenever these screens are plugged in." \
     --ok-label "Keep" --cancel-label "Not now" 2>/dev/null; then
  menu displays save
  notify-send -a Monitors -i video-display "Layout kept" "Restored automatically for these screens." || true
else
  # Still refresh the wallpaper for the new screen size.
  displays-refresh >/dev/null 2>&1 || true
fi
