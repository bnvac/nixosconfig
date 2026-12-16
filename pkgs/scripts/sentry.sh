# sentry — tells you when something quietly changes how this machine starts
# up, or someone gets a password wrong. Runs in the background (user service).
#
#   sentry            run the watcher (the service does this)
#   sentry status     is it running, and what it watches
#
# Malware that wants to survive a reboot has to hook in somewhere that runs
# at login: an autostart entry, a systemd user service, a shell or X startup
# file, an SSH key that lets someone in, an app launcher that runs something
# else. sentry watches those places and pops up a notification the moment
# one changes ("if that wasn't you, look at it"). It also watches the system
# log for failed sudo / login password attempts.
#
# It only watches and tells you; it never blocks or deletes anything. Your own
# edits notify too (that's the point: you'll recognise them).

C="${XDG_CONFIG_HOME:-$HOME/.config}"
# Folders: anything created or changed inside is reported.
DIRS=(
  "$C/autostart"                      # XDG autostart entries
  "$C/systemd/user"                   # user services and timers
  "$C/environment.d"                  # session environment
  "$HOME/.ssh"                        # authorized_keys = who can log in
  "$HOME/.local/share/applications"   # launchers (a fake "Firefox" that runs something else)
  "$C/x11"                            # LARBS xprofile / xinitrc
  "$C/shell"                          # LARBS profile / aliases
  "$C/zsh"                            # LARBS .zshrc
)
# Single files in your home folder that run at login.
HOMEFILES='^(\.profile|\.zprofile|\.zshrc|\.zshenv|\.bashrc|\.bash_profile|\.xprofile|\.xinitrc|\.xsession|\.pam_environment)$'
# Editor/tool noise inside the watched places.
NOISE='(\.swp|\.swx|~|\.tmp|\.lock|known_hosts(\.old)?|\.zcompdump.*|\.zsh_history|history)$'

have() { command -v "$1" >/dev/null 2>&1; }
note() {
  have notify-send || return 0
  notify-send -a Sentry -u "${3:-normal}" -i security-medium "$1" "$2" 2>/dev/null || true
}

watch_files() {
  local d path
  for d in "${DIRS[@]}"; do mkdir -p "$d" 2>/dev/null || true; done
  # %w%f = full path. -r on the folders, plain on $HOME (no recursion there).
  inotifywait -m -q -r -e close_write,create,moved_to --format '%w%f' "${DIRS[@]}" 2>/dev/null &
  inotifywait -m -q -e close_write,create,moved_to --format '%w%f' "$HOME" 2>/dev/null \
    | while IFS= read -r path; do
        if [[ $(basename "$path") =~ $HOMEFILES ]]; then echo "$path"; fi
      done &
  wait
}

report_files() {
  local path last="" last_t=0 now
  while IFS= read -r path; do
    [[ $path =~ $NOISE ]] && continue
    now=$(date +%s)
    # One notification per file per minute (editors write several times).
    if [ "$path" = "$last" ] && (( now - last_t < 60 )); then continue; fi
    last=$path last_t=$now
    echo "changed: $path"
    note "Startup file changed" "${path/#$HOME/\~}

Something changed a file that runs at login or lets someone in. If that wasn't you, look at it before you reboot."
  done
}

watch_auth() {
  # sudo, login, polkit and the lock screen log a failed password to the
  # auth/authpriv log (syslog facilities 4 and 10). Read only those: what
  # services print (this one included) is "daemon", so sentry can't match its
  # own output. (It used to read everything and print "auth: <line>", which it
  # then matched again: "auth: auth: auth: …" notifications without end.)
  local line now last_t=0 count=0
  journalctl -f -n0 -o cat SYSLOG_FACILITY=4 SYSLOG_FACILITY=10 2>/dev/null \
    | grep --line-buffered -iE 'authentication failure|incorrect password attempt|FAILED (SU|LOGIN)|Failed password' \
    | grep --line-buffered -v '^auth: ' \
    | while IFS= read -r line; do
        now=$(date +%s)
        count=$((count + 1))
        # One notification that updates in place, at most every 15 s; the
        # count says how many in a row (PAM logs one wrong sudo 2–3 times).
        (( now - last_t < 15 )) && continue
        last_t=$now
        echo "failed password (${count} line(s))"
        if have notify-send; then
          notify-send -a Sentry -u critical -i security-medium \
            -h string:x-canonical-private-synchronous:sentry-auth \
            "Failed password attempt" "${line:0:200}" 2>/dev/null || true
        fi
        count=0
      done
}

case "${1:-run}" in
  run)
    have inotifywait || { echo "sentry: inotifywait missing" >&2; exit 1; }
    echo "sentry: watching ${#DIRS[@]} folders, your login files, and failed passwords"
    watch_files | report_files &
    watch_auth &
    wait
    ;;
  status)
    if systemctl --user is-active --quiet sentry.service 2>/dev/null; then echo "sentry: running"; else echo "sentry: not running (systemctl --user start sentry)"; fi
    echo "watching:"; printf '  %s\n' "${DIRS[@]/#$HOME/\~}"
    echo "  ~/ login files: .profile .zprofile .zshrc .bashrc .xprofile .xinitrc …"
    echo "  failed passwords (sudo, login, lock screen)"
    ;;
  *) echo "usage: sentry [run|status]" >&2; exit 2 ;;
esac
