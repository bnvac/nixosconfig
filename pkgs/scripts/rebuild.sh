# rebuild [switch|boot|test|build …] [--upgrade] [--no-update] [extra nixos-rebuild flags]
# nixos-rebuild with a live progress display (nix-output-monitor). Not on a
# terminal (scripts, timers) it prints plainly.
#
# Kept fast on purpose:
#   rebuild              your config + your own git apps (update-mine — a few
#                        seconds when nothing's new). Stays on the NixOS
#                        package set you have, so nothing else rebuilds.
#   rebuild --upgrade    also move to the newest NixOS packages (the channel).
#                        Rarely needed by hand: a weekly background job
#                        downloads and pre-builds the new set at idle priority,
#                        so the next plain `rebuild` switches to it in seconds.
#   rebuild --no-update  just apply config changes (mod on/off uses this)
# After switching, services that a module just added are started right away.
dir=${NIXOS_DIR:-/etc/nixos}
mine=true; channel=false
args=()
for a in "$@"; do
  case "$a" in
    --no-update) mine=false ;;
    --upgrade) channel=true ;;
    *) args+=("$a") ;;
  esac
done
set -- "${args[@]}"
action=${1:-switch}
[ "$#" -gt 0 ] && shift

# This machine's settings live in settings.local.nix (not in git). A machine
# set up before that existed gets one made from what it had — once.
if [ ! -e "$dir/settings.local.nix" ] && [ -r "$dir/pkgs/scripts/setup.sh" ]; then
  echo ":: this machine has no settings.local.nix yet — making it from your current setup …"
  sudo env "PATH=$PATH" bash "$dir/pkgs/scripts/setup.sh" --migrate \
    || { echo "rebuild: couldn't make settings.local.nix — run: sudo bash $dir/pkgs/scripts/setup.sh"; exit 1; }
  echo ":: check it looks right (edit $dir/settings.local.nix if not); building …"
fi

if $channel; then
  echo ":: updating the NixOS channel …"
  sudo nix-channel --update || echo "rebuild: channel update failed — building with the current one"
fi
if $mine; then
  echo ":: checking your git apps …"
  # Always the repo's copy, so a freshly pulled updater is the one that runs.
  if [ -r "$dir/pkgs/scripts/update-mine.sh" ]; then
    sudo env "PATH=$PATH" bash "$dir/pkgs/scripts/update-mine.sh" \
      || echo "rebuild: some of your packages kept their old version (see above)"
  fi
fi

build() {
  set -o pipefail
  if [ -t 1 ] && command -v nom >/dev/null; then
    sudo nixos-rebuild "$action" --log-format internal-json -v "$@" |& nom --json
  else
    sudo nixos-rebuild "$action" "$@"
  fi
}
old_sys=$(readlink -f /run/current-system 2>/dev/null || true)
status=0
build "$@" || status=$?

# What changed: packages added, removed and version bumps (nvd).
if [ "$status" -eq 0 ] && [ "$action" = switch ] && [ -n "$old_sys" ]; then
  new_sys=$(readlink -f /run/current-system 2>/dev/null || true)
  if [ -n "$new_sys" ] && [ "$new_sys" != "$old_sys" ] && command -v nvd >/dev/null; then
    echo ":: what changed:"
    nvd diff "$old_sys" "$new_sys" | tail -n +3 || true
  fi
fi

# Tailscale: NixOS doesn't restart tailscaled on switch (that would cut you off
# mid-update), so after a Tailscale update the old daemon keeps running next to
# the new `tailscale` command ("client version != tailscaled server version")
# and new fixes don't apply. Restart it once the switch is done. A second or
# two offline on the tailnet; an SSH session over it reconnects.
if [ "$status" -eq 0 ] && [ "$action" = switch ] && command -v tailscale >/dev/null \
   && systemctl is-active -q tailscaled 2>/dev/null; then
  cli=$(tailscale version 2>/dev/null | head -n1 || true)
  daemon=$(tailscale status --json 2>/dev/null | jq -r '.Version // empty' || true)
  cli=${cli%%-*}; daemon=${daemon%%-*}
  if [ -n "$cli" ] && [ -n "$daemon" ] && [ "$cli" != "$daemon" ]; then
    echo ":: Tailscale updated ($daemon → $cli): restarting tailscaled"
    sudo systemctl restart tailscaled || echo ":: couldn't restart tailscaled — run: sudo systemctl restart tailscaled"
  fi
fi

# Bring up user services that modules added (intraweb, printer alerts, …).
if [ "$status" -eq 0 ] && [ "$action" = switch ] && [ "$(id -u)" -ne 0 ]; then
  systemctl --user daemon-reload 2>/dev/null || true
  systemctl --user start default.target 2>/dev/null || true
  if [ -n "${DISPLAY:-}" ]; then systemctl --user start graphical-session.target 2>/dev/null || true; fi
fi
exit "$status"
