# beef — BeEF (Browser Exploitation Framework) in a container, for AUTHORISED
# testing only: your own lab, a CTF, or an engagement you have permission for.
# Hooking a browser you don't own or have written permission to test is illegal.
#
#   beef start        start it (prints the panel, the hook, and a demo page)
#   beef stop         stop it
#   beef              what's running, and the URLs
#   beef passwd       set the admin password (do this before sharing)
#   beef hook         the hook URLs + a ready-to-paste <script> tag
#   beef share        put the hook on a public https://…ts.net link (Tailscale
#                     Funnel), so a target on any network can reach it
#   beef unshare      take the public link down again (back to local only)
#
# Only your apps/panel on this machine (and your tailnet) can reach it: the
# firewall never opens port 3000. `beef share` is the one way out, and it
# needs a password you set (not the default) first.
#
# State (root/you only, never git or the Nix store): $DIR
#   secret      the admin password        public      the shared domain, if any

set -euo pipefail
# In your home, so beef never needs sudo (you're in the docker group). The dir
# is yours and private (0700); the config inside is world-readable so the
# container's non-root beef user can read the bind-mount — the 0700 dir still
# keeps other people on the box out.
DIR="${BEEF_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/beef}"
IMAGE="${BEEF_IMAGE:-beefproject/beef:latest}"
CFG_IN_IMAGE="${BEEF_CONFIG_PATH:-/beef/config.yaml}"
PANEL="http://127.0.0.1:3000/ui/panel"
mkdir -p "$DIR"; chmod 700 "$DIR"

banner() {
  printf '\033[1;31m%s\033[0m\n' "BeEF — authorised testing only."
  printf '%s\n' "Hook only browsers you own or have written permission to test. You are responsible for how you use this."
}
running() { docker inspect -f '{{.State.Running}}' beef 2>/dev/null | grep -q true; }
have_image() { docker image inspect "$IMAGE" >/dev/null 2>&1; }
pubhost() { cat "$DIR/public" 2>/dev/null || true; }
secret() {
  if [ ! -s "$DIR/secret" ]; then
    head -c 12 /dev/urandom | base64 | tr -d '/+=' | head -c 16 > "$DIR/secret"
    chmod 600 "$DIR/secret"
    echo "made a random admin password (beef passwd to change it): $(cat "$DIR/secret")" >&2
  fi
  cat "$DIR/secret"
}

# config.yaml for the container. When shared, http.public is the ts.net domain,
# so the hook.js BeEF generates points at the public https link. The admin UI
# is only reachable from localhost by source IP; over a share it rides the same
# port, so it stays password-locked and we warn about it.
write_config() {
  local pub="$1" pw; pw=$(secret)
  { echo "beef:"
    echo "    version: '0.5.4.0'"
    echo "    debug: false"
    echo "    crypto_default_value_length: 80"
    echo "    restrictions:"
    echo "        permitted_hooking_subnet: [\"0.0.0.0/0\", \"::/0\"]"
    echo "        permitted_ui_subnet: [\"127.0.0.1/32\", \"::1/128\"]"
    echo "    http:"
    echo "        host: \"0.0.0.0\""
    echo "        port: \"3000\""
    if [ -n "$pub" ]; then
      echo "        public: \"$pub\""
      echo "        public_port: \"443\""
      echo "        https:"
      echo "            enable: false"   # Tailscale terminates TLS in front of us
    fi
    echo "    credentials:"
    echo "        user: \"beef\""
    echo "        passwd: \"$pw\""
    echo "    database:"
    echo "        driver: \"sqlite\""
    echo "        db_file: \"/beef/beef.db\""
  } > "$DIR/config.yaml"
  chmod 644 "$DIR/config.yaml"   # the container's beef user reads it; the 0700 dir hides it from others
}

hooks() {
  local host="$1" proto="$2" tag
  echo "Hook:  $proto://$host/hook.js"
  echo "Demo:  $proto://$host/demos/basic.html   (a page that's already hooked, to test with)"
  tag="<script src=\"$proto://$host/hook.js\"></script>"
  echo "Tag:   $tag"
}

start() {
  command -v docker >/dev/null || { echo "Docker isn't available (the beef module brings it in)."; exit 1; }
  if ! have_image; then
    echo "Pulling $IMAGE (first time only)…"
    docker pull "$IMAGE" || { echo "Couldn't pull $IMAGE. Set a different one with beef.image in settings"; echo "(e.g. \"parrotsec/beef\"), rebuild, and try again."; exit 1; }
  fi
  write_config "$(pubhost)"
  docker rm -f beef >/dev/null 2>&1 || true
  # Host networking: binds 127.0.0.1/tailnet:3000. The firewall keeps 3000 off
  # the LAN and the internet; `beef share` is the only way out.
  docker run -d --name beef --network host --restart no \
    -v "$DIR/config.yaml:$CFG_IN_IMAGE:ro" "$IMAGE" >/dev/null
  echo "Starting… (a few seconds)"; sleep 4
  running || { echo "It didn't stay up. Logs:"; docker logs --tail 20 beef 2>&1 || true; exit 1; }
  status
}

status() {
  banner; echo
  if running; then
    echo "BeEF:  running"
    echo "Panel: $PANEL   (user: beef, password: beef passwd / $DIR/secret)"
    local pub; pub=$(pubhost)
    if [ -n "$pub" ]; then
      echo "Shared on a public link:"
      hooks "$pub" https
    else
      hooks "127.0.0.1:3000" http
      echo "(share it to a real domain: beef share)"
    fi
  else
    echo "BeEF:  stopped   (beef start)"
    have_image || echo "       image not pulled yet; beef start pulls $IMAGE"
  fi
}

case "${1:-status}" in
  start) start ;;
  status) status ;;
  stop)
    pub=$(pubhost); [ -n "$pub" ] && { tailscale funnel --https=443 off >/dev/null 2>&1 || true; rm -f "$DIR/public"; }
    docker rm -f beef >/dev/null 2>&1 && echo "Stopped." || echo "Wasn't running." ;;
  restart) docker rm -f beef >/dev/null 2>&1 || true; start ;;
  passwd)
    printf 'New admin password (for the panel, user "beef"): '; read -rs pw; echo
    [ -n "$pw" ] || { echo "Nothing entered."; exit 1; }
    printf '%s' "$pw" > "$DIR/secret"; chmod 600 "$DIR/secret"
    echo "Set. Restarting BeEF to use it…"; running && { docker rm -f beef >/dev/null 2>&1 || true; start; } || true ;;
  hook)
    pub=$(pubhost)
    if [ -n "$pub" ]; then hooks "$pub" https; else hooks "127.0.0.1:3000" http; fi ;;
  share)
    command -v tailscale >/dev/null || { echo "Tailscale isn't set up (menu → Network & privacy → Tailscale)."; exit 1; }
    tailscale status >/dev/null 2>&1 || { echo "Sign in to Tailscale first (menu → Network & privacy → Tailscale)."; exit 1; }
    pw=$(cat "$DIR/secret" 2>/dev/null || true)
    if [ -z "$pw" ] || [ "$pw" = beef ]; then
      echo "Set an admin password first: beef passwd"
      echo "(Sharing puts the panel on the internet too — login-protected, but only"
      echo " as strong as that password. Never share with the default.)"; exit 1
    fi
    dom=$(tailscale status --json 2>/dev/null | jq -r '.Self.DNSName' | sed 's/\.$//')
    [ -n "$dom" ] && [ "$dom" != null ] || { echo "Couldn't read your Tailscale domain. Is Tailscale up?"; exit 1; }
    echo "$dom" > "$DIR/public"
    echo "Pointing the hook at https://$dom and restarting BeEF…"
    docker rm -f beef >/dev/null 2>&1 || true; start >/dev/null
    echo "Opening the public link (Tailscale Funnel: this needs Funnel allowed for"
    echo "this machine in your tailnet's access controls — it'll say if it isn't)…"
    if tailscale funnel --bg --https=443 3000 2>&1; then
      echo
      banner; echo
      printf '\033[1m%s\033[0m\n' "Live on the internet:"
      hooks "$dom" https
      echo
      echo "The panel (https://$dom/ui/panel) is reachable too — login-protected."
      echo "Take it all down when you're done:  beef unshare"
    else
      rm -f "$DIR/public"; docker rm -f beef >/dev/null 2>&1 || true; start >/dev/null
      echo "Funnel wouldn't start (usually: it isn't allowed for this machine yet)."
      echo "Allow it at login.tailscale.com/admin/acls (nodeAttrs → funnel), then retry."
      exit 1
    fi ;;
  unshare)
    tailscale funnel --https=443 off >/dev/null 2>&1 || tailscale funnel reset >/dev/null 2>&1 || true
    rm -f "$DIR/public"
    running && { docker rm -f beef >/dev/null 2>&1 || true; start >/dev/null; echo "Public link down; BeEF is local-only again."; } \
            || echo "Public link down." ;;
  *) echo "usage: beef [start|stop|restart|status|passwd|hook|share|unshare]"; exit 2 ;;
esac
