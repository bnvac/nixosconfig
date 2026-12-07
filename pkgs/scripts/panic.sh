# panic — one key to go dark. Super+Alt+Escape, or menu → Security → Panic.
#
# In one go, best-effort (missing pieces are skipped):
#   1. close any public exposure  (beef unshare + stop, Tailscale Funnel reset)
#   2. go dark on the network      (ghost on: random MAC, hostname hidden)
#   3. wipe the clipboard          (history + current selections)
#   4. block new USB devices       (usbguard: a plugged-in "keyboard" can't type)
#   5. hide every open window      (stash: Super+/ brings them all back)
#   6. lock the screen
#
# It does NOT cut your internet (you stay connected, just hidden). Undo after
# unlocking: ghost off, vpn/tunnel as you like, usbguard allows devices again
# when you next unlock normally.

did=""
have() { command -v "$1" >/dev/null 2>&1; }
note() { did="$did"$'\n'"• $1"; }

# 1. kill anything exposed to the outside
if have beef; then
  beef unshare >/dev/null 2>&1 || true
  beef stop    >/dev/null 2>&1 || true
  note "BeEF stopped, public link down"
fi
have tailscale && { tailscale funnel reset >/dev/null 2>&1 || true; }

# 2. random MAC, hostname hidden
if have ghost; then ghost on >/dev/null 2>&1 && note "ghost mode on (random MAC)" || true; fi

# 3. wipe the clipboard and its history
have clipdel && { clipdel -d '.*' >/dev/null 2>&1 || true; }
if have xclip; then
  for sel in clipboard primary secondary; do printf '' | xclip -selection "$sel" >/dev/null 2>&1 || true; done
fi
note "clipboard wiped"

# 4. block new USB devices (same switch the lock screen uses)
if have usbguard; then
  usbguard set-parameter ImplicitPolicyTarget block >/dev/null 2>&1 && note "new USB devices blocked" || true
fi

# 5. take every window off the screen (they keep running; Super+/ = back)
if have stash; then stash hide >/dev/null 2>&1 && note "windows hidden (Super+/ brings them back)" || true; fi

pkill -RTMIN+13 dwmblocks 2>/dev/null || true     # refresh the status bar (ghost glyph)
have notify-send && notify-send -u critical -a Panic "Gone dark" "$(printf '%b' "${did:-nothing to do}")" || true

# 6. lock the screen (blocks here)
if have lock; then exec lock; fi
echo "panic: done (no lock command found)"
