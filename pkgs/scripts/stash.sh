# stash — hide every open window in one go, and bring them all back.
#
#   stash show     bring the hidden windows back   (Super+/)
#   stash hide     hide every open window          (panic does this)
#   stash toggle   hide if nothing's hidden, else bring back
#   stash status   how many windows are hidden
#
# Hidden windows keep running; they're just taken off the screen, the tags and
# the bar, so a glance (or Super+Tab through the tags) shows an empty desktop.
# How: each window is unmapped, which makes dwm let go of it; mapping it again
# hands it back to dwm, which puts it on the tag you're looking at.
# The list lives in the runtime dir, so it's gone after a reboot/logout (and so
# are the windows by then).

LIST="${XDG_RUNTIME_DIR:-/tmp}/stash.windows"

have() { command -v "$1" >/dev/null 2>&1; }
[ -n "${DISPLAY:-}" ] || { echo "stash: no desktop here (DISPLAY isn't set)" >&2; exit 1; }

hidden() { [ -s "$LIST" ] && wc -l <"$LIST" || echo 0; }

hide() {
  local n=0 w
  # Every window dwm manages (_NET_CLIENT_LIST), as decimal ids.
  while read -r w _; do
    [ -n "$w" ] || continue
    w=$((w))
    if xdotool windowunmap "$w" 2>/dev/null; then echo "$w" >>"$LIST"; n=$((n + 1)); fi
  done < <(wmctrl -l 2>/dev/null)
  echo "stash: hid $n window(s) — Super+/ brings them back"
}

show() {
  local n=0 w
  [ -s "$LIST" ] || { echo "stash: nothing hidden"; return 0; }
  # Swap the list out first, so a second press can't map things twice.
  mv -f "$LIST" "$LIST.restoring"
  while read -r w; do
    [ -n "$w" ] || continue
    xdotool windowmap "$w" 2>/dev/null && n=$((n + 1))   # closed meanwhile: skipped
  done <"$LIST.restoring"
  rm -f "$LIST.restoring"
  echo "stash: brought back $n window(s)"
  have notify-send && [ "$n" -gt 0 ] && notify-send -a Stash "Windows back" "$n window(s) restored" || true
}

case "${1:-show}" in
  hide)    hide ;;
  show)    show ;;
  toggle)  if [ "$(hidden)" -gt 0 ]; then show; else hide; fi ;;
  status)  echo "$(hidden) window(s) hidden" ;;
  *)       echo "usage: stash [show|hide|toggle|status]" >&2; exit 2 ;;
esac
