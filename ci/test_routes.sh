#!/usr/bin/env bash
# homelab-routes in real network namespaces (needs root, ip, nft, curl, python3):
#   h = the server, home = your router's side, vns = the VPN namespace, proton = beyond the tunnel.
# The same test address answers "home" from one side and "vpn" from the other.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd); tmp=$(mktemp -d); chmod 755 "$tmp"; n="rt$$"
h=$n-h home=$n-home vns=$n-vns proton=$n-proton
cleanup() { for p in $(jobs -p); do kill "$p" 2>/dev/null || true; done
            for x in "$h" "$home" "$vns" "$proton"; do ip netns del "$x" 2>/dev/null || true; done; }
trap cleanup EXIT
for x in "$h" "$home" "$vns" "$proton"; do ip netns add "$x"; ip -n "$x" link set lo up; done

link() { ip -n "$1" link add "$2" type veth peer name "$4" netns "$3"; ip -n "$1" link set "$2" up; ip -n "$3" link set "$4" up; }
link "$h" eth0 "$home" lan; ip -n "$h" addr add 192.168.7.2/24 dev eth0; ip -n "$home" addr add 192.168.7.1/24 dev lan
ip -n "$h" route add default via 192.168.7.1
link "$h" vpn-host "$vns" vpn-ns; ip -n "$h" addr add 10.200.200.1/30 dev vpn-host; ip -n "$vns" addr add 10.200.200.2/30 dev vpn-ns
link "$vns" wg-proton "$proton" wg; ip -n "$vns" addr add 10.2.0.2/24 dev wg-proton; ip -n "$proton" addr add 10.2.0.1/24 dev wg
ip -n "$vns" route add default via 10.2.0.1
ip netns exec "$vns" sysctl -qw net.ipv4.ip_forward=1
ip netns exec "$vns" nft 'add table ip homelab; add chain ip homelab out { type nat hook postrouting priority 100; }; add rule ip homelab out oifname "wg-proton" masquerade'

for side in home proton; do
  ns=$n-$side; ip -n "$ns" addr add 203.0.113.9/32 dev lo
  mkdir -p "$tmp/$side"; echo "$([ $side = home ] && echo home || echo vpn)" > "$tmp/$side/who"
  ip netns exec "$ns" python3 -m http.server 80 --bind 203.0.113.9 -d "$tmp/$side" >/dev/null 2>&1 &
done
sleep 1

export ROUTABLE_USERS='{"demo":"nobody"}' ROUTES_FILE=$tmp/routes.json
apply() { ip netns exec "$h" python3 "$repo/pkgs/scripts/homelab-routes.py" >/dev/null; }
as() { ip netns exec "$h" setpriv --reuid="$1" --regid="$1" --clear-groups curl -s --max-time 3 http://203.0.113.9/who || echo blocked; }
expect() { got=$(as "$1"); [ "$got" = "$2" ] && echo "ok   $3" || { echo "FAIL $3: got '$got', wanted '$2'"; exit 1; }; }
demo=65534

apply;                                             expect $demo home "nothing chosen: direct"
echo '{"demo":"vpn"}' > "$ROUTES_FILE"; apply;     expect $demo vpn  "switched: leaves through the VPN"
expect 0 home "other users are unaffected"
apply;                                             expect $demo vpn  "running twice changes nothing"
[ "$(ip -n "$h" rule show | grep -c uidrange)" = 2 ] && echo "ok   no duplicate rules" || { echo "FAIL duplicate rules"; exit 1; }
# someone on the home network can still be answered
ip netns exec "$h" setpriv --reuid=$demo --regid=$demo --clear-groups python3 -m http.server 8000 -d "$tmp/home" >/dev/null 2>&1 &
sleep 1
[ "$(ip netns exec "$home" curl -s --max-time 3 http://192.168.7.2:8000/who)" = home ] && echo "ok   still reachable from home" || { echo "FAIL not reachable"; exit 1; }
ip -n "$h" link del vpn-host;                      expect $demo blocked "VPN gone: blocked, not sent from home"
apply;                                             expect $demo blocked "re-applied with the VPN gone: still blocked"
echo '{"demo":"home","sshd":"vpn"}' > "$ROUTES_FILE"; apply; expect $demo home "switched back; unknown names ignored"
[ "$(ip -n "$h" rule show | grep -c uidrange || true)" = 0 ] && echo "ok   rules removed" || { echo "FAIL rules left"; exit 1; }
