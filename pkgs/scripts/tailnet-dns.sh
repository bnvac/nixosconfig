# Point every device on your tailnet at this machine's Pi-hole, without
# clicking through the admin page. Needs a Tailscale API access token
# (login.tailscale.com/admin/settings/keys → Generate access token); it's
# typed in, used once and never saved.
#   env: (none). TS_API overrides the API address (for testing).
api=${TS_API:-https://api.tailscale.com/api/v2/tailnet/-/dns/configuration}
ip=$(tailscale ip -4 | head -n1)
[ -n "$ip" ] || { echo "This machine isn't signed in to Tailscale yet: tailscale login"; exit 1; }
if [ -n "${TS_TOKEN:-}" ]; then token=$TS_TOKEN
else read -r -s -p "Tailscale API access token: " token; echo; fi
[ -n "$token" ] || { echo "No token given."; exit 1; }
call() { curl -sS --fail-with-body --max-time 30 -H @<(printf 'Authorization: Bearer %s' "$token") "$@"; }
manual="Do it by hand instead: login.tailscale.com/admin/dns → Add nameserver → Custom → $ip → Override DNS servers."

now=$(call "$api") || { echo "Tailscale didn't accept that: $now"; echo "$manual"; exit 1; }
# Change only the nameservers and the two switches; keep the rest as it is.
new=$(jq --arg ip "$ip" '
  .nameservers = [{address: $ip}]
  | if has("overrideLocalDNS") then .overrideLocalDNS = true else .preferences.overrideLocalDNS = true end
  | .preferences.magicDNS = true' <<<"$now")
out=$(call -X POST -H 'Content-Type: application/json' --data-binary "$new" "$api") \
  || { echo "Couldn't change it: $out"; echo "$manual"; exit 1; }
if call "$api" | jq -e --arg ip "$ip" \
     'any(.nameservers[]?; .address == $ip) and ((.overrideLocalDNS // .preferences.overrideLocalDNS) == true)' >/dev/null; then
  echo "Done: every device on your tailnet now uses this machine's Pi-hole ($ip)."
else
  echo "Sent, but Tailscale doesn't show it as set. $manual"; exit 1
fi
