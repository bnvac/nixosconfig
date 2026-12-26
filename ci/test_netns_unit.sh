#!/usr/bin/env bash
# Runs the built torrent-netns script with exactly the unit's PATH, inside
# throwaway mount+network namespaces (WireGuard faked, IPv6 skipped).
# Needs root, Nix (NIX_PATH set) and ci/hardware-configuration.nix.
# Run from the repo root; it writes and removes settings.local.nix.
set -eu
[ ! -e settings.local.nix ] && [ ! -e hardware-configuration.nix ] || { echo "won't overwrite your settings"; exit 1; }
W=$(mktemp -d); trap 'rm -f settings.local.nix hardware-configuration.nix' EXIT
cp ci/hardware-configuration.nix hardware-configuration.nix
echo '{ device = "desktop"; modules = { homelab = true; ai = true; }; homelab.benos.url = "https://dash.example.com"; }' > settings.local.nix
U=$(nix-build '<nixpkgs/nixos>' -A 'config.systemd.units."torrent-netns.service".unit' -I nixos-config=./configuration.nix --no-out-link)/torrent-netns.service
P=$(sed -n 's/^Environment="PATH=\(.*\)"$/\1/p' "$U"); SC=$(sed -n 's/^ExecStart=\([^ ]*\).*/\1/p' "$U")
nix-store -r "$SC" >/dev/null
IP=$(PATH=$P command -v ip); NFT=$(PATH=$P command -v nft); BASH_BIN=$(command -v bash)
mkdir "$W/bin"
printf '[Interface]\nPrivateKey = x\nAddress = 10.2.0.2/32\nDNS = 10.2.0.1\n' > "$W/proton.conf"
cat > "$W/bin/ip" <<IPW
#!$BASH_BIN
case "\$1" in -6) exit 0;; esac
case "\$*" in *"type wireguard") exec $IP link add wg-proton type veth peer name wg-far;; esac
exec $IP "\$@"
IPW
printf '#!%s\n[ "$1" = setconf ] && cat >/dev/null\nexit 0\n' "$BASH_BIN" > "$W/bin/wg"
chmod +x "$W/bin/"*
sed "s|^ *conf=/.*|conf=$W/proton.conf|" "$SC" > "$W/script"
unshare -m -n --propagation private "$BASH_BIN" -c "
  mkdir -p /run/netns /etc/netns; mount -t tmpfs t /run/netns; mount -t tmpfs t /etc/netns
  env -i PATH=$W/bin:$P $BASH_BIN $W/script || { echo 'FAIL: the script exits non-zero'; exit 1; }
  [ \$($IP netns exec torrentvpn cat /proc/sys/net/ipv4/ip_forward) = 1 ] || { echo 'FAIL: no forwarding'; exit 1; }
  $IP netns exec torrentvpn $NFT list ruleset | grep -q masquerade || { echo 'FAIL: no NAT'; exit 1; }
  echo 'PASS: torrent-netns starts, forwards and NATs'
" </dev/null
