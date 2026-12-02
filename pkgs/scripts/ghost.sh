# ghost — go dark on the local network: random MAC, no hostname, IPv6 privacy.
#
#   ghost on       random MAC on every wifi/ethernet connection, stop telling
#                  the network your hostname, IPv6 privacy addresses
#   ghost off      back to your real MAC and normal behaviour
#   ghost          what's on now (MAC per interface, hostname sent or not)
#   ghost mac      roll a fresh random MAC right now (stay ghosted)
#
# All through NetworkManager, so no sudo. Off by default: a random MAC can trip
# captive portals and MAC-whitelisted networks, so turn it on when you want to
# be unidentifiable, not all the time (plain wifi keeps working either way).
#
# It hides WHICH DEVICE you are (no fixed hardware address, no "moore" in DHCP).
# To also hide WHAT you're doing while hosting BeEF, serve the hook with
# `beef share` (Tailscale Funnel): the target connects out to your ts.net over
# HTTPS and the reply rides WireGuard, so nothing on the LAN sees a local box
# serving it.
#
# A network you join WHILE ghosted: run `ghost on` again (or `ghost mac`) so the
# new connection gets a random MAC too.

set -euo pipefail

# UUIDs of every wifi/ethernet connection profile.
conns() { nmcli -t -f UUID,TYPE connection show | awk -F: '$2 ~ /wireless|ethernet/ {print $1}'; }
# The connection that's up right now (to reconnect so a change takes effect).
active() { nmcli -t -f UUID,TYPE,STATE connection show --active | awk -F: '$2 ~ /wireless|ethernet/ && $3=="activated" {print $1; exit}'; }
macprop() { case "$(nmcli -g connection.type connection show "$1")" in
              *wireless*) echo 802-11-wireless.cloned-mac-address ;;
              *) echo 802-3-ethernet.cloned-mac-address ;; esac; }
is_on() { local a; a=$(active) || return 1; [ -n "$a" ] || return 1
          [ "$(nmcli -g "$(macprop "$a")" connection show "$a" 2>/dev/null)" = random ]; }
bar() { pkill -RTMIN+13 dwmblocks 2>/dev/null || true; }

reconnect() {
  local a; a=$(active) || return 0; [ -n "$a" ] || return 0
  nmcli connection up "$a" >/dev/null 2>&1 || true
}

set_all() {
  # $1 = mac value ("random" or "" for your real one); $2 = send hostname (yes/no)
  local u
  for u in $(conns); do
    nmcli connection modify "$u" \
      "$(macprop "$u")" "$1" \
      ipv4.dhcp-send-hostname "$2" ipv6.dhcp-send-hostname "$2" \
      ipv6.addr-gen-mode "$([ "$1" = random ] && echo stable-privacy || echo eui64)" \
      >/dev/null 2>&1 || true
  done
}

macs() {
  local d m
  for d in /sys/class/net/*; do
    d=$(basename "$d"); case "$d" in lo|tailscale*|pjvpn*|veth*|docker*|br-*) continue ;; esac
    m=$(cat "/sys/class/net/$d/address" 2>/dev/null || true)
    [ -n "$m" ] && printf '  %-8s %s\n' "$d" "$m"
  done
}

case "${1:-status}" in
  on)
    set_all random no
    reconnect; bar
    echo "Ghost mode ON. Random MAC, hostname hidden from the network."
    macs ;;
  off)
    set_all "" yes
    reconnect; bar
    echo "Ghost mode OFF. Back to your real MAC and normal DHCP."
    macs ;;
  mac)
    is_on || { echo "Not ghosted (ghost on first)."; exit 1; }
    reconnect; bar          # with cloned-mac=random, reconnecting picks a new one
    echo "New random MAC:"; macs ;;
  is-on) is_on ;;
  status)
    if is_on; then echo "Ghost: ON (random MAC, hostname hidden)"; else echo "Ghost: off (your real MAC)"; fi
    echo "Interfaces:"; macs ;;
  *) echo "usage: ghost [on|off|status|mac]"; exit 2 ;;
esac
