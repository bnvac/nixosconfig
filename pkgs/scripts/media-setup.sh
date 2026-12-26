# Sets up Jellyfin and plugs everything into it, so nothing needs clicking:
#   - Jellyfin: your account and the Films and Shows libraries
#   - Radarr / Sonarr: tell Jellyfin to rescan when something arrives
#   - Seerr: signed in to Jellyfin, with Radarr and Sonarr added
# Only adds what's missing. A Jellyfin you already set up yourself keeps your
# accounts and libraries: it gets an API key of its own (written to Jellyfin's
# database) and, for Seerr, a hidden "homelab" admin account.
# Runs after arr-setup (same env), plus:
#   JELLYFIN_URL SEERR_URL (empty: no Seerr)  JELLYFIN_FROM_ARR (address the
#   arr apps reach Jellyfin on)  ARR (1: Radarr/Sonarr are there)
#   JELLYFIN_DB (its database, for the case above)
: "${SECRETS:?}" "${LOGIN_USER:?}" "${MOVIES:?}" "${SHOWS:?}"
JELLYFIN_URL=${JELLYFIN_URL:-http://127.0.0.1:8096}
SEERR_URL=${SEERR_URL-http://127.0.0.1:5055}
JELLYFIN_FROM_ARR=${JELLYFIN_FROM_ARR:-127.0.0.1}
ARR=${ARR:-1}
RADARR_URL=${RADARR_URL:-http://127.0.0.1:7878}
SONARR_URL=${SONARR_URL:-http://127.0.0.1:8989}
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
failed=0

secret() { tr -d '\n' < "$SECRETS/$1"; }
up() { for _ in $(seq 1 "${2:-90}"); do curl -fs -o /dev/null --max-time 5 "$1" && return 0; sleep 2; done; return 1; }
client='MediaBrowser Client="homelab", Device="setup", DeviceId="homelab-setup", Version="1"'
token=""
jf() { # method path [json]   (the token and body go in through file descriptors)
  local auth=$client; [ -z "$token" ] || auth="$client, Token=\"$token\""
  curl -fsS --max-time 60 --retry 8 --retry-delay 3 -X "$1" -H @<(printf 'Authorization: %s' "$auth") \
    -H 'Content-Type: application/json' ${3:+--data-binary @<(printf '%s' "$3")} "$JELLYFIN_URL$2"
}

# Jellyfin calls itself healthy while still starting: wait until it can say
# whether it has been set up, and don't guess if it can't.
wizard=""
for _ in $(seq 90); do
  wizard=$(curl -fs --max-time 5 "$JELLYFIN_URL/System/Info/Public" | jq -r '.StartupWizardCompleted' 2>/dev/null) || wizard=""
  [ "$wizard" = true ] || [ "$wizard" = false ] && break
  sleep 2
done
[ "$wizard" = true ] || [ "$wizard" = false ] || { echo "media-setup: Jellyfin didn't answer"; exit 1; }
[ -s "$SECRETS/jellyfin-password" ] || { echo "media-setup: no jellyfin-password yet"; exit 1; }
creds=$(jq -n --arg u "$LOGIN_USER" --rawfile p "$SECRETS/jellyfin-password" '{u:$u, p:($p|rtrimstr("\n"))}')

if [ "$wizard" = false ]; then
  jf POST /Startup/Configuration '{"UICulture":"en-US","MetadataCountryCode":"US","PreferredMetadataLanguage":"en"}' >/dev/null
  jf GET /Startup/User >/dev/null          # makes the first user, which the next call names
  jf POST /Startup/User "$(jq -c '{Name:.u, Password:.p}' <<<"$creds")" >/dev/null
  jf POST /Startup/RemoteAccess '{"EnableRemoteAccess":true,"EnableAutomaticPortMapping":false}' >/dev/null
  jf POST /Startup/Complete >/dev/null
  echo "jellyfin: account '$LOGIN_USER' made"
fi

ours=0
if token=$(jf POST /Users/AuthenticateByName "$(jq -c '{Username:.u, Pw:.p}' <<<"$creds")" 2>/dev/null | jq -r '.AccessToken // empty') && [ -n "$token" ]; then
  ours=1
  if [ ! -s "$SECRETS/jellyfin-apikey" ]; then
    jf POST "/Auth/Keys?app=homelab" >/dev/null
    jf GET /Auth/Keys | jq -r '[.Items[] | select(.AppName == "homelab")][0].AccessToken' > "$work/key"
    install -m 600 "$work/key" "$SECRETS/jellyfin-apikey"
  fi
elif [ -s "$SECRETS/jellyfin-apikey" ]; then
  token=$(secret jellyfin-apikey)
elif [ -f "${JELLYFIN_DB:-}" ]; then
  # Your own account: we don't know its password, so make ourselves a key.
  head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$work/key"
  printf ".timeout 10000\nINSERT INTO ApiKeys (DateCreated, DateLastActivity, Name, AccessToken) VALUES (datetime('now'), datetime('now'), 'homelab', '%s');\n" \
    "$(cat "$work/key")" | sqlite3 -bail "$JELLYFIN_DB"
  token=$(cat "$work/key")
  jf GET /Auth/Keys >/dev/null || { echo "jellyfin: the new key wasn't accepted"; exit 1; }
  install -m 600 "$work/key" "$SECRETS/jellyfin-apikey"
  echo "jellyfin: you have your own account, so it was left alone; made an API key for the connections"
else
  echo "jellyfin: already set up and its database wasn't found (${JELLYFIN_DB:-unset})"
  exit 1
fi

# Seerr needs an account it can sign in with. Yours stays yours: add a second one.
if [ "$ours" = 0 ] && [ -n "$SEERR_URL" ]; then
  [ -s "$SECRETS/jellyfin-homelab-password" ] \
    || (umask 077; head -c 18 /dev/urandom | base64 | tr -d '/+=\n' > "$SECRETS/jellyfin-homelab-password")
  creds=$(jq -n --rawfile p "$SECRETS/jellyfin-homelab-password" '{u:"homelab", p:($p|rtrimstr("\n"))}')
  if ! jf GET /Users | jq -e 'any(.[]; .Name == "homelab")' >/dev/null; then
    new=$(jf POST /Users/New "$(jq -c '{Name:.u, Password:.p}' <<<"$creds")")
    jf POST "/Users/$(jq -r .Id <<<"$new")/Policy" "$(jq -c '.Policy + {IsAdministrator:true, IsHidden:true}' <<<"$new")" >/dev/null
    echo "jellyfin: added the hidden 'homelab' account for Seerr"
  fi
  # as that account: if it signs in, it's the one we made
  if (token=""; jf POST /Users/AuthenticateByName "$(jq -c '{Username:.u, Pw:.p}' <<<"$creds")" >/dev/null 2>&1); then ours=2; fi
fi

library() { # name type folder
  jf GET /Library/VirtualFolders | jq -e --arg p "$3" 'any(.[]; .Locations | index($p))' >/dev/null && return 0
  # You already have a library of that name: give it this folder as well.
  if jf GET /Library/VirtualFolders | jq -e --arg n "$1" 'any(.[]; .Name == $n)' >/dev/null; then
    jf POST "/Library/VirtualFolders/Paths?refreshLibrary=true" "$(jq -nc --arg n "$1" --arg p "$3" '{Name:$n, Path:$p}')" >/dev/null \
      && echo "jellyfin: added $3 to your $1 library"
    return
  fi
  jf POST "/Library/VirtualFolders?name=$1&collectionType=$2&refreshLibrary=true&paths=$(jq -rn --arg p "$3" '$p|@uri')" \
    '{}' >/dev/null && echo "jellyfin: library $1 ($3)"
}
library Films movies "$MOVIES" || failed=1
library Shows tvshows "$SHOWS" || failed=1
library Music music "$MUSIC" || failed=1

[ "$ARR" = 1 ] || exit "$failed"
arr() { # app method path [json]
  local base=$RADARR_URL; [ "$1" = sonarr ] && base=$SONARR_URL
  curl -fsS --max-time 60 -X "$2" -H @<(printf 'X-Api-Key: %s' "$(secret "$1-apikey")") \
    -H 'Content-Type: application/json' ${4:+--data-binary @<(printf '%s' "$4")} "$base/api/v3$3"
}
# Without a VPN config they aren't running: this runs again once they are.
if ! up "$RADARR_URL/ping" 60 || ! up "$SONARR_URL/ping" 30; then
  echo "media-setup: Radarr/Sonarr aren't running yet (torrent VPN set up? 'homelab vpn')"; exit "$failed"
fi

notify_jellyfin() { # app
  local body
  arr "$1" GET /notification | jq -e 'any(.[]; .implementation == "MediaBrowser")' >/dev/null && return 0
  body=$(jq -n --arg h "$JELLYFIN_FROM_ARR" --rawfile k "$SECRETS/jellyfin-apikey" '{
    name:"Jellyfin", implementation:"MediaBrowser", configContract:"MediaBrowserSettings",
    onDownload:true, onUpgrade:true, onRename:true, fields:[
      {name:"host",value:$h}, {name:"port",value:8096}, {name:"useSsl",value:false},
      {name:"apiKey",value:($k|rtrimstr("\n"))}, {name:"updateLibrary",value:true} ]}')
  arr "$1" POST "/notification?forceSave=true" "$body" >/dev/null && echo "$1: tells Jellyfin about new files"
}
notify_jellyfin radarr || failed=1
notify_jellyfin sonarr || failed=1

# ── Seerr ──
[ -n "$SEERR_URL" ] && [ "$ours" != 0 ] || exit "$failed"
up "$SEERR_URL/api/v1/status" || { echo "media-setup: Seerr didn't answer"; exit 1; }
seerr() { # method path [json]
  curl -fsS --max-time 90 -X "$1" -b "$work/jar" -c "$work/jar" -H 'Content-Type: application/json' \
    ${3:+--data-binary @<(printf '%s' "$3")} "$SEERR_URL/api/v1$2"
}
[ "$(seerr GET /settings/public | jq -r .initialized)" = true ] && exit "$failed"

# The first sign-in makes Seerr's owner from the Jellyfin account. (Once that
# has happened, the server details mustn't be sent again.)
login=$(jq -c '{username:.u, password:.p, email:"\(.u)@localhost"}' <<<"$creds")
seerr POST /auth/jellyfin "$(jq -c '. + {hostname:"127.0.0.1", port:8096, useSsl:false, urlBase:"", serverType:2}' <<<"$login")" >/dev/null 2>&1 \
  || seerr POST /auth/jellyfin "$login" >/dev/null || { echo "seerr: couldn't sign in to Jellyfin"; exit 1; }
libs=$(seerr GET "/settings/jellyfin/library?sync=true" | jq -r '[.[].id] | join(",")')
[ -z "$libs" ] || seerr GET "/settings/jellyfin/library?enable=$libs" >/dev/null

profile() { arr "$1" GET /qualityprofile | jq -c '(map(select(.name == "HD-1080p"))[0] // .[0]) | {activeProfileId:.id, activeProfileName:.name}'; }
add() { # app port folder extra-json
  local body
  seerr GET "/settings/$1" | jq -e 'length > 0' >/dev/null && return 0
  body=$(jq -n --arg n "${1^}" --argjson port "$2" --arg dir "$3" --rawfile k "$SECRETS/$1-apikey" \
    --argjson p "$(profile "$1")" --argjson extra "$4" \
    '{name:$n, hostname:"127.0.0.1", port:$port, apiKey:($k|rtrimstr("\n")), useSsl:false, baseUrl:"",
      activeDirectory:$dir, is4k:false, isDefault:true, syncEnabled:true, preventSearch:false, tags:[]} + $p + $extra')
  seerr POST "/settings/$1" "$body" >/dev/null && echo "seerr: connected to ${1^}"
}
# Your own Jellyfin admins become Seerr admins too, so you sign in as yourself.
if [ "$ours" = 2 ]; then
  mine=$(jf GET /Users | jq -c '[.[] | select(.Policy.IsAdministrator and .Name != "homelab") | .Id]')
  imported=$(seerr POST /user/import-from-jellyfin "$(jq -nc --argjson i "$mine" '{jellyfinUserIds:$i}')") || { failed=1; imported='[]'; }
  for id in $(jq -r '.[].id' <<<"$imported"); do
    seerr POST "/user/$id/settings/permissions" '{"permissions":2}' >/dev/null || failed=1
  done
fi

add radarr 7878 "$MOVIES" '{"minimumAvailability":"released"}' || failed=1
add sonarr 8989 "$SHOWS" '{"enableSeasonFolders":true}' || failed=1
[ "$failed" = 0 ] && seerr POST /settings/initialize '{}' >/dev/null && echo "seerr: ready"
exit "$failed"
