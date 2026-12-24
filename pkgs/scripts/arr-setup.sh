# Connects Sonarr, Radarr and Prowlarr to each other and to Transmission, so
# they work without clicking through each one. Only adds what's missing:
# anything you set up or change yourself is left alone.
#   env: SECRETS (folder), LOGIN_USER, TORRENT_HOST, MOVIES, SHOWS
#        RADARR_URL SONARR_URL PROWLARR_URL
: "${SECRETS:?}" "${LOGIN_USER:?}" "${TORRENT_HOST:?}" "${MOVIES:?}" "${SHOWS:?}"
RADARR_URL=${RADARR_URL:-http://127.0.0.1:7878}
SONARR_URL=${SONARR_URL:-http://127.0.0.1:8989}
PROWLARR_URL=${PROWLARR_URL:-http://127.0.0.1:9696}
failed=0

key() { cat "$SECRETS/$1-apikey"; }
api() { # app method path [json]
  local app=$1 method=$2 path=$3 base
  case $app in radarr) base=$RADARR_URL/api/v3 ;; sonarr) base=$SONARR_URL/api/v3 ;; *) base=$PROWLARR_URL/api/v1 ;; esac
  # the key goes in through a file descriptor, not the process list
  curl -fsS --max-time 60 -X "$method" -H @<(printf 'X-Api-Key: %s' "$(key "$app")") \
    -H 'Content-Type: application/json' ${4:+--data-binary @<(printf '%s' "$4")} "$base$path"
}
wait_for() {
  for _ in $(seq 1 90); do api "$1" GET /system/status >/dev/null 2>&1 && return 0; sleep 2; done
  echo "arr-setup: $1 didn't answer"; return 1
}

# A login (they insist on one), the same user name as the rest of the homelab.
login() {
  local app=$1 cfg
  cfg=$(api "$app" GET /config/host) || return 1
  [ -z "$(jq -r '.username // ""' <<<"$cfg")" ] || return 0
  cfg=$(jq --arg u "$LOGIN_USER" --rawfile p "$SECRETS/arr-password" \
    '.authenticationMethod="forms" | .authenticationRequired="enabled" | .username=$u | .password=($p|rtrimstr("\n")) | .passwordConfirmation=($p|rtrimstr("\n"))' <<<"$cfg")
  api "$app" PUT "/config/host/$(jq -r .id <<<"$cfg")" "$cfg" >/dev/null && echo "$app: login made"
}

root_folder() { # app folder
  api "$1" GET /rootfolder | jq -e --arg p "$2" 'any(.[]; .path == $p or .path == ($p + "/"))' >/dev/null && return 0
  api "$1" POST /rootfolder "$(jq -n --arg p "$2" '{path:$p}')" >/dev/null && echo "$1: library folder $2"
}

torrents() { # app category-field category
  local body
  api "$1" GET /downloadclient | jq -e 'any(.[]; .implementation == "Transmission")' >/dev/null && return 0
  body=$(jq -n --arg h "$TORRENT_HOST" --arg u "$LOGIN_USER" --rawfile p "$SECRETS/transmission-password" \
    --arg cf "$2" --arg c "$3" '{
      enable:true, name:"Transmission", implementation:"Transmission", configContract:"TransmissionSettings",
      protocol:"torrent", priority:1, fields:[
        {name:"host",value:$h}, {name:"port",value:9091}, {name:"urlBase",value:"/transmission/"},
        {name:"username",value:$u}, {name:"password",value:($p|rtrimstr("\n"))}, {name:$cf,value:$c} ]}')
  # forceSave: keep it even while Transmission is down (no VPN config yet)
  api "$1" POST "/downloadclient?forceSave=true" "$body" >/dev/null && echo "$1: connected to Transmission"
}

prowlarr_app() { # Name name url
  local body
  api prowlarr GET /applications | jq -e --arg i "$1" 'any(.[]; .implementation == $i)' >/dev/null && return 0
  body=$(jq -n --arg n "$1" --arg url "$3" --arg me "$PROWLARR_URL" --rawfile k "$SECRETS/$2-apikey" '{
      name:$n, implementation:$n, configContract:($n + "Settings"), syncLevel:"fullSync", fields:[
        {name:"prowlarrUrl",value:$me}, {name:"baseUrl",value:$url}, {name:"apiKey",value:($k|rtrimstr("\n"))} ]}')
  api prowlarr POST "/applications?forceSave=true" "$body" >/dev/null && echo "prowlarr: connected to $1"
}

for app in radarr sonarr prowlarr; do wait_for "$app" || exit 1; done
for app in radarr sonarr prowlarr; do login "$app" || failed=1; done
root_folder radarr "$MOVIES" || failed=1
root_folder sonarr "$SHOWS" || failed=1
torrents radarr movieCategory radarr || failed=1
torrents sonarr tvCategory sonarr || failed=1
prowlarr_app Radarr radarr "$RADARR_URL" || failed=1
prowlarr_app Sonarr sonarr "$SONARR_URL" || failed=1
exit "$failed"
