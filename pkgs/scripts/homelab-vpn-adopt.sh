# Give the torrent VPN a WireGuard config without copying files by hand.
#   homelab-vpn-adopt            only if there's none yet: find one
#   homelab-vpn-adopt FILE       use this one
# Looks in ~/Downloads and ~/Sync/vpn (what the `vpn` module shares), and
# prefers one that this machine's everyday VPN isn't using: two connections
# on one WireGuard key knock each other off.
#   env: USER_HOME, CONF
: "${USER_HOME:?}" "${CONF:?}"
field() { sed -n "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*//Ip" "$1" | head -n1 | tr -d ' \r'; }
usable() { [ -r "$1" ] && [ -n "$(field "$1" PrivateKey)" ] && [ -n "$(field "$1" Address)" ] && [ -n "$(field "$1" Endpoint)" ]; }
mine=$(nmcli --show-secrets -g wireguard.private-key connection show moore-vpn 2>/dev/null || true)

if [ $# -ge 1 ]; then
  pick=$1
  usable "$pick" || { echo "$pick isn't a complete WireGuard config (PrivateKey, Address, Endpoint)"; exit 1; }
else
  [ ! -e "$CONF" ] || exit 0
  pick="" same=""
  shopt -s nullglob
  # newest download first, then what the machines share
  downloads=("$USER_HOME"/Downloads/*.conf)
  # (never `ls` with no names: it would list whatever folder we're in)
  [ ${#downloads[@]} -eq 0 ] || mapfile -t downloads < <(ls -t -- "${downloads[@]}")
  for f in "${downloads[@]}" "$USER_HOME"/Sync/vpn/*.conf; do
    usable "$f" || continue
    if [ -n "$mine" ] && [ "$(field "$f" PrivateKey)" = "$mine" ]; then same=${same:-$f}; continue; fi
    pick=$f; break
  done
  pick=${pick:-$same}
  [ -n "$pick" ] || exit 1
fi

install -D -m 600 "$pick" "$CONF"
echo "Torrent VPN now uses $pick"
if [ -n "$mine" ] && [ "$(field "$pick" PrivateKey)" = "$mine" ]; then
  echo "Note: this machine's everyday VPN uses the same key. If both are connected they'll"
  echo "drop each other: download a second config for torrents, then: homelab vpn use FILE"
fi
