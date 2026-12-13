# xmr — Monero at a glance.
#
#   xmr                 price of 1 XMR (in settings monero.fiat, default USD)
#   xmr 0.25            what 0.25 XMR is worth
#   xmr usd 40          how much XMR $40 is (any fiat code: eur 40, gbp 12 …)
#   xmr node            your own node: synced? height, peers (monero.node = true)
#
# Prices: CoinGecko, falling back to Kraken. Read-only public price APIs —
# nothing about your wallet is ever sent anywhere.
fiat=${XMR_FIAT:-usd}
rpc=${XMR_NODE_RPC:-http://127.0.0.1:18081}

price() {            # price of 1 XMR in $1 (lowercase fiat code)
  local f=$1 p
  p=$(curl -fsS --max-time 8 "https://api.coingecko.com/api/v3/simple/price?ids=monero&vs_currencies=$f" 2>/dev/null \
        | jq -r --arg f "$f" '.monero[$f] // empty' 2>/dev/null || true)
  if [ -z "$p" ]; then
    local pair="XMR${f^^}"
    p=$(curl -fsS --max-time 8 "https://api.kraken.com/0/public/Ticker?pair=$pair" 2>/dev/null \
          | jq -r '.result | to_entries[0].value.c[0] // empty' 2>/dev/null || true)
  fi
  [ -n "$p" ] || { echo "xmr: couldn't get a price (offline?)" >&2; return 1; }
  echo "$p"
}

isnum() { [[ $1 =~ ^[0-9]*\.?[0-9]+$ ]]; }

case "${1:-}" in
  ""|price)
    p=$(price "$fiat") || exit 1
    printf '1 XMR = %s %.2f\n' "${fiat^^}" "$p" ;;
  node)
    info=$(curl -fsS --max-time 5 "$rpc/get_info" 2>/dev/null) || {
      echo "xmr: no node answering at $rpc (settings monero.node = true runs one)"; exit 1; }
    jq -r '"height \(.height) of \(.target_height // .height) · " +
           (if .synchronized then "synced" else "syncing" end) +
           " · peers \(.outgoing_connections_count) out / \(.incoming_connections_count) in" +
           (if .pruned? then " · pruned" else "" end)' <<<"$info" ;;
  -h|--help|help)
    echo "xmr                 price of 1 XMR (settings monero.fiat, default USD)"
    echo "xmr 0.25            what 0.25 XMR is worth"
    echo "xmr usd 40          how much XMR \$40 is (eur 40, gbp 12 …)"
    echo "xmr node            your own node's sync status" ;;
  *)
    if isnum "$1"; then                                    # xmr 0.25
      p=$(price "$fiat") || exit 1
      awk -v a="$1" -v p="$p" -v f="${fiat^^}" 'BEGIN { printf "%s XMR = %s %.2f\n", a, f, a * p }'
    elif [[ $1 =~ ^[A-Za-z]{3}$ ]] && isnum "${2:-}"; then  # xmr usd 40
      f=${1,,}; p=$(price "$f") || exit 1
      awk -v a="$2" -v p="$p" -v f="${f^^}" 'BEGIN { printf "%s %.2f = %.6f XMR\n", f, a, a / p }'
    else
      echo "usage: xmr | xmr AMOUNT | xmr usd AMOUNT | xmr node"; exit 2
    fi ;;
esac
