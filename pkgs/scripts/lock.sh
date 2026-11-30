# lock — the lock screen: Super+Alt+l, sysact → lock, and automatically on
# suspend or after 10 idle minutes (xss-lock). The tumbling dodecahedron in its
# ring (the load screen's look, played by XSECURELOCK_SAVER, set above by Nix);
# start typing and your username + a password field appear over it.
# (xsecurelock: checks the password through PAM's `login` service, keeps the
# screen covered even if the auth window crashes, never shows your desktop.)
export XSECURELOCK_SHOW_USERNAME=1
export XSECURELOCK_SHOW_HOSTNAME=0
export XSECURELOCK_SHOW_DATETIME=0
export XSECURELOCK_SHOW_KEYBOARD_LAYOUT=0
export XSECURELOCK_PASSWORD_PROMPT=asterisks
export XSECURELOCK_DISCARD_FIRST_KEYPRESS=0     # the first key you press is part of the password
export XSECURELOCK_FONT="JetBrainsMono Nerd Font:size=16"
export XSECURELOCK_BACKGROUND_COLOR="#000000"
export XSECURELOCK_AUTH_BACKGROUND_COLOR="#000000"
export XSECURELOCK_AUTH_FOREGROUND_COLOR="#e6e6e6"
export XSECURELOCK_AUTH_WARNING_COLOR="#ff8a8a"
export XSECURELOCK_AUTH_TIMEOUT=60               # prompt hides after a minute idle; any key brings it back
export XSECURELOCK_BLANK_TIMEOUT=300             # screen off after 5 locked minutes (the animation stops too)
export XSECURELOCK_SAVER_STOP_ON_BLANK=1
# USB lock (settings usbLock; on for laptops): while the screen is locked,
# only USB devices this machine already knows are accepted; anything new
# plugged in is blocked (a "keyboard" stick that types commands, say).
usb=false
if systemctl is-active --quiet usbguard.service 2>/dev/null; then
  usbguard set-parameter ImplicitPolicyTarget block >/dev/null 2>&1 && usb=true
  before=$(usbguard list-devices --blocked 2>/dev/null | wc -l)
fi
xsecurelock "$@"; rc=$?
if $usb; then
  usbguard set-parameter ImplicitPolicyTarget allow >/dev/null 2>&1 || true
  after=$(usbguard list-devices --blocked 2>/dev/null | wc -l)
  if [ "$after" -gt "$before" ]; then
    notify-send -a USB -u critical "USB device blocked" \
      "Something was plugged in while the screen was locked and was kept off. Unplug and plug it back in to use it, or: menu → Devices → USB: trust what's plugged in now." 2>/dev/null || true
  fi
fi
exit "$rc"
