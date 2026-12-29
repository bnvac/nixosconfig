# Tunnel levels, and a VPN that never costs you the internet.
#
# A level says where each kind of traffic goes:
#
#                      0 Open    1 Private   2 Paranoid     (the defaults; yours to change)
#   System & updates   normal    normal      VPN
#   Browser            normal    VPN         Tor
#   Chat               normal    VPN         VPN
#   Games              normal    normal      blocked
#   Everything else    normal    VPN         VPN
#
#   tunnel             the levels screen: see and change every level, pick the active one
#   tunnel use 1       switch the whole machine to level 1 (or by name: tunnel use private)
#   tunnel next        the next level (or middle-click the level in the status bar)
#   tunnel status      the active level
#   tunnel pick        choose one from a pop-up list
# Also: menu → Network & privacy. The status bar shows the level (L0, L1…).
#
# Which apps are Browser / Chat / Games: settings tunnels.classes. Those apps
# start in their kind's group whatever the level, so switching levels moves
# them at once. "Tor" starts the app inside its own Tor (oniux: leak-proof),
# so it applies to apps started after the switch. Everything else can't use Tor
# (name lookups go through a shared system helper and would leak).
#
# The VPN (one WireGuard config):
#   (nothing)          the VPN sets itself up: a full-tunnel WireGuard connection you already
#                      have in NetworkManager, or a WireGuard .conf in ~/Downloads,
#                      ~/.config/wireguard, ~/Documents or /etc/wireguard, is found and used
#   vpn detect         look for one now (vpn-auto does it every minute until it finds one)
#   vpn share          put this machine's VPN in ~/Sync/vpn (vpn-auto does it by itself)
#   vpn add ~/Downloads/proton.conf   use this exact file (Proton: account → Downloads → WireGuard configuration)
#   Your other machines: with the `sync` module, the config you add is kept in
#   ~/Sync/vpn/<this machine>.conf (only this machine uses it). A machine with
#   no VPN takes its own file there, or claims a spare (any other .conf no
#   machine uses yet) — so drop one config per machine in ~/Sync/vpn once and
#   every machine sets itself up. One config can't be shared live: WireGuard
#   servers know one address per key, so two machines on it knock each other off.
#   vpn            what's going on (level, this network, your public IP)
#   vpn on / off   shortcuts: the first level that uses the VPN / the first that doesn't
#   vpn retry      try again on networks it gave up on
#   vpn never      never use it on THIS network (school/work Wi-Fi that blocks it)
#   vpn allow      use it on this network again
#   via clear|tor|vpn APP   start one app outside the VPN / through Tor / normally
#
# The VPN connects only while the active level sends something through it.
# "VPN" never means "no internet": on a network where it doesn't work, VPN
# traffic simply takes your normal connection (only "blocked" blocks).
#
# How it behaves (vpn-auto, a small root service):
#   - Whenever you're on a network and the level wants it, the VPN connects.
#   - If nothing gets through it for 30 seconds (settings vpn.giveUpSeconds), it
#     disconnects and checks the network on its own:
#       · the internet works without it → it tries again, 3 times in all
#         (vpn.attempts). Still nothing → this network blocks VPNs (school,
#         work, some cafés): it stays off on THIS network (for 12 hours, or
#         until `vpn retry`) and you get a notification.
#       · the tunnel itself came up (WireGuard handshake) but nothing answered
#         → the network isn't blocking it, the VPN server is: never marked
#         blocked, it just keeps retrying (every 5 minutes after 3 tries).
#       · no internet at all (Wi-Fi gone, or a login page) → it waits, and
#         tries again as soon as the internet is back.
#   - `tormode on`, or another VPN you connected yourself: it stands aside.
#
# Works together with Tailscale: Tailscale's routing rules come before the
# VPN's, so your tailnet goes straight to your devices. No kill switch on
# purpose: a network that blocks VPNs would otherwise leave you with no internet.
#
# How the routing works: the VPN marks its own packets (51820) so they skip
# it; the nftables table `tunnels` gives that same mark to traffic that
# should go "normal" (root, Nix's builders, and each kind of app by its
# group), and rejects "blocked" traffic. Unmarked traffic takes the VPN.
#
# The config's private key is stored by NetworkManager (root-only), not in
# git or the Nix store.
{ pkgs, lib, ... }:
let
  s = import ../settings.nix;
  v = s.vpn or { };
  syncOn = lib.elem "sync" (import ../picker.nix lib).on;
  id = "moore-vpn";         # NetworkManager connection name
  dev = "pjvpn0";              # its network interface
  state = "/var/lib/vpn-auto";
  giveUp = toString (v.giveUpSeconds or 30);
  attempts = toString (v.attempts or 3);
  retryHours = toString (v.retryBlockedHours or 12);
  # Something tiny that always answers: by address (raw connectivity), and by
  # name (connectivity AND DNS: a VPN whose DNS doesn't answer is no VPN).
  probe = "http://1.1.1.1/cdn-cgi/trace";
  probeByName = "https://one.one.one.one/cdn-cgi/trace";
  # The VPN's own mark (and routing table): traffic carrying it skips the
  # VPN. Fixed, so the tunnel rules can use it.
  fwmark = "51820";
  tn = s.tunnels or { };
  classes = {
    browser = [ "brave" "chromium" "firefox" "librewolf" ];
    chat = [ "discord" "vesktop" "slack" "signal-desktop" "element-desktop" ];
    games = [ "steam" "prismlauncher" "lunarclient" "lutris" "heroic" "roblox" ];
  } // (tn.classes or { });
  lvl = name: system: browser: chat: games: other: { inherit name system browser chat games other; };
  levels = tn.levels or [
    (lvl "Open"     "clear" "clear" "clear" "clear" "clear")
    (lvl "Private"  "clear" "vpn"   "vpn"   "clear" "vpn")
    (lvl "Paranoid" "vpn"   "tor"   "vpn"   "block" "vpn")
  ];
  # The level after a fresh install (later, the one you picked is kept).
  firstLevel = tn.default or (if v.auto or false then "Private" else "Open");
  defaults = pkgs.writeText "tunnel-levels.json" (builtins.toJSON { active = firstLevel; inherit levels; });

  tunnel = pkgs.writeScriptBin "tunnel" ("#!${pkgs.python3}/bin/python3 -I\n" + builtins.readFile ../pkgs/scripts/tunnel.py);
  # tunnel, with its defaults and the tools it calls
  tunnelCmd = pkgs.symlinkJoin {
    name = "tunnel";
    paths = [ tunnel ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/tunnel --set TUNNEL_DEFAULTS ${defaults} \
        --prefix PATH : ${lib.makeBinPath (with pkgs; [ networkmanager procps systemd oniux dmenu libnotify xprop ])}
    '';
  };

  vpn = pkgs.writeShellApplication {
    name = "vpn";
    runtimeInputs = with pkgs; [ networkmanager wireguard-tools gawk curl coreutils gnugrep gnused systemd procps getent tunnelCmd ];
    text = ''
      have() { nmcli -g connection.uuid connection show id ${id} >/dev/null 2>&1; }
      net() { nmcli -t -f UUID,TYPE,STATE connection show --active \
                | grep -E ':(802-11-wireless|802-3-ethernet|gsm):activated$' | head -1 | cut -d: -f1; }
      # Make a WireGuard connection the tunnel's VPN: our name and interface
      # (the levels' rules use both), we switch it (autoconnect off), its DNS
      # only while it's up (no leaks), and the mark its own packets carry.
      take_over() {
        nmcli connection modify uuid "$1" connection.id ${id} connection.interface-name ${dev} \
          connection.autoconnect no ipv4.dns-priority -50 ipv6.dns-priority -50 wireguard.fwmark ${fwmark} \
          || return 1
        rm -f ${state}/blocked/* 2>/dev/null || true
      }
      import_conf() {
        local tmp out uuid
        tmp=$(mktemp -d)
        cp -- "$1" "$tmp/${dev}.conf"          # the file name becomes the interface name
        nmcli connection delete id ${id} >/dev/null 2>&1 || true
        out=$(nmcli connection import type wireguard file "$tmp/${dev}.conf" 2>&1) || true
        rm -rf "$tmp"
        uuid=$(grep -oE '[0-9a-f]{8}-[0-9a-f-]{27}' <<<"$out" | head -1)
        [ -n "$uuid" ] || { echo "Import failed: $out" >&2; return 1; }
        take_over "$uuid"
        nmcli connection down "$uuid" >/dev/null 2>&1 || true
      }
      # Your configs, shared between your machines (the sync module carries
      # ~/Sync over the tailnet). <host>.conf is that machine's own; any other
      # .conf is a spare the next machine without a VPN claims. A WireGuard
      # config works on ONE machine at a time (the server knows one address
      # per key), so a config another machine uses is never taken.
      home=$(getent passwd ${s.username} | cut -d: -f6 || true)
      shared="$home/Sync/vpn"
      host=$(cat /proc/sys/kernel/hostname)
      keep_copy() {                            # remember this machine's config for the others / a reinstall
        [ -d "$home/Sync" ] || return 0
        mkdir -p "$shared/.claims"
        [ "$(readlink -f "$1")" = "$(readlink -f "$shared/$host.conf")" ] || install -m 600 -- "$1" "$shared/$host.conf"
        echo "$host" > "$shared/.claims/$host.conf"
        chown -R ${s.username}:users "$shared" 2>/dev/null || true
        chmod 700 "$shared"
      }
      from_shared() {                          # prints the config this machine may use, if any
        [ -d "$shared" ] || return 1
        if [ -r "$shared/$host.conf" ]; then echo "$shared/$host.conf"; return 0; fi
        for f in "$shared"/*.conf; do
          [ -r "$f" ] || continue
          c="$shared/.claims/$(basename "$f")"
          if [ ! -s "$c" ] || [ "$(cat "$c")" = "$host" ]; then echo "$f"; return 0; fi
        done
        return 1
      }
      key_taken() {                            # this file's key is another machine's config
        local k f c
        k=$(sed -n 's/^PrivateKey *= *//p' "$1" | head -1)
        [ -n "$k" ] && [ -d "$shared" ] || return 1
        for f in "$shared"/*.conf; do
          [ -r "$f" ] || continue
          c=$(cat "$shared/.claims/$(basename "$f")" 2>/dev/null || true)
          [ -n "$c" ] && [ "$c" != "$host" ] || continue
          grep -qF "$k" "$f" && return 0
        done
        return 1
      }
      # This machine's VPN as a WireGuard .conf, from NetworkManager's own
      # (root-only) keyfile — for a VPN that was set up without a file.
      export_conf() {
        local uuid kf pk
        uuid=$(nmcli -g connection.uuid connection show id ${id} 2>/dev/null) || return 1
        kf=$(grep -lx "uuid=$uuid" /etc/NetworkManager/system-connections/*.nmconnection \
               /run/NetworkManager/system-connections/*.nmconnection 2>/dev/null | head -1)
        [ -r "$kf" ] || return 1
        pk=$(nmcli --show-secrets -g wireguard.private-key connection show uuid "$uuid" 2>/dev/null || true)
        awk -v pk="$pk" '
          function val() { return substr($0, index($0, "=") + 1) }
          function list(v) { gsub(/;$/, "", v); gsub(/;/, ", ", v); return v }
          /^\[/ { sec = $0; if (sec ~ /^\[wireguard-peer\./) { np++; pub[np] = substr(sec, 17, length(sec) - 17) } next }
          sec == "[wireguard]" && /^private-key=/ { if (pk == "") pk = val() }
          sec ~ /^\[ipv[46]\]/ && /^address[0-9]*=/ { a = val(); sub(/,.*/, "", a); addr = addr (addr == "" ? "" : ", ") a }
          sec ~ /^\[ipv[46]\]/ && /^dns=/ { d = list(val()); if (d != "") dns = dns (dns == "" ? "" : ", ") d }
          sec ~ /^\[wireguard-peer\./ && /^endpoint=/ { ep[np] = val() }
          sec ~ /^\[wireguard-peer\./ && /^allowed-ips=/ { ips[np] = list(val()) }
          sec ~ /^\[wireguard-peer\./ && /^preshared-key=/ { psk[np] = val() }
          sec ~ /^\[wireguard-peer\./ && /^persistent-keepalive=/ { ka[np] = val() }
          END {
            if (pk == "" || np == 0) exit 1
            print "[Interface]"; print "PrivateKey = " pk
            if (addr != "") print "Address = " addr
            if (dns != "") print "DNS = " dns
            for (i = 1; i <= np; i++) {
              print ""; print "[Peer]"; print "PublicKey = " pub[i]
              if (psk[i] != "") print "PresharedKey = " psk[i]
              if (ips[i] != "") print "AllowedIPs = " ips[i]
              if (ep[i] != "") print "Endpoint = " ep[i]
              if (ka[i] != "") print "PersistentKeepalive = " ka[i]
            }
          }' "$kf"
      }
      case "''${1:-status}" in
        share)
          # Put this machine's VPN in ~/Sync/vpn/<host>.conf (vpn-auto does it by itself).
          [ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"
          quiet=false; [ "''${2:-}" = --quiet ] && quiet=true
          [ -d "$home/Sync" ] || { $quiet || echo "No ~/Sync (the sync module is off): nothing to share with."; exit 1; }
          have || { $quiet || echo "No VPN on this machine yet."; exit 1; }
          tmp=$(mktemp)
          if ! export_conf > "$tmp" || ! grep -qE '^AllowedIPs *=.*0\.0\.0\.0/0' "$tmp"; then
            rm -f "$tmp"; $quiet || echo "Couldn't read this machine's VPN config from NetworkManager."; exit 1
          fi
          keep_copy "$tmp"; rm -f "$tmp"
          $quiet || echo "Shared as ~/Sync/vpn/$host.conf — this machine's own; your other machines won't use it (one config per machine)."
          ;;
        add)
          f="''${2:-}"
          [ -r "$f" ] || { echo "usage: vpn add <wireguard-config.conf>   (or: vpn detect)"; exit 2; }
          if key_taken "$f"; then
            echo "That config is already used by another of your machines. One WireGuard config"
            echo "works on one machine at a time — make another one for $host (Proton: account →"
            echo "Downloads → WireGuard configuration)."
            exit 1
          fi
          import_conf "$f" || exit 1
          keep_copy "$f"
          echo "VPN added (off). Switch it on: vpn on  (or menu → Network & privacy → VPN)."
          [ -d "$home/Sync" ] && echo "Shared with your other machines as ~/Sync/vpn/$host.conf (only this machine uses it)."
          echo "The config holds your private key: you can delete $f now (it's stored safely)."
          ;;
        detect)
          # Set the tunnel up from whatever VPN this machine already has, so
          # there's nothing to configure by hand. vpn-auto runs this by itself
          # every minute until a VPN is found. Only full-tunnel WireGuard
          # (AllowedIPs 0.0.0.0/0, i.e. a VPN provider, not a link to one
          # machine) is used: that's what per-app levels can route.
          quiet=false; [ "''${2:-}" = --quiet ] && quiet=true
          if have; then $quiet || echo "VPN already set up (${id})."; exit 0; fi
          # 1. A WireGuard connection NetworkManager already has (imported by
          #    you, or by a provider's app): adopt it. Its file is root-only.
          for kf in /etc/NetworkManager/system-connections/*.nmconnection /run/NetworkManager/system-connections/*.nmconnection; do
            [ -r "$kf" ] || continue
            grep -qx 'type=wireguard' "$kf" || continue
            grep -qE '^allowed-ips=.*0\.0\.0\.0/0' "$kf" || continue
            uuid=$(sed -n 's/^uuid=//p' "$kf" | head -1)
            [ -n "$uuid" ] || continue
            name=$(nmcli -g connection.id connection show uuid "$uuid" 2>/dev/null || echo "?")
            nmcli connection down uuid "$uuid" >/dev/null 2>&1 || true
            take_over "$uuid" || continue
            echo "VPN found: your WireGuard connection '$name' now drives the tunnel levels (renamed ${id})."
            exit 0
          done
          # 2. A config from your other machines (~/Sync/vpn): this machine's
          #    own, or a spare nobody uses yet — claimed so no one else takes it.
          if f=$(from_shared) && import_conf "$f" >/dev/null; then
            mkdir -p "$shared/.claims"; echo "$host" > "$shared/.claims/$(basename "$f")"
            chown -R ${s.username}:users "$shared" 2>/dev/null || true
            echo "VPN found: set up from your synced config $(basename "$f") (the tunnel levels use it now)."
            exit 0
          fi
          # 3. A WireGuard config file lying around (newest first): import it.
          while IFS= read -r f; do
            [ -n "$f" ] || continue
            grep -q '^\[Interface\]' "$f" 2>/dev/null || continue
            grep -q '^PrivateKey' "$f" || continue
            grep -qE '^AllowedIPs *=.*0\.0\.0\.0/0' "$f" || continue
            key_taken "$f" && continue           # another machine's: using it would knock that one off
            if import_conf "$f" >/dev/null; then
              keep_copy "$f"
              echo "VPN found: set up from $f (the tunnel levels use it now)."
              exit 0
            fi
          done < <(ls -t /etc/wireguard/*.conf "$home"/Downloads/*.conf "$home"/.config/wireguard/*.conf \
                     "$home"/Documents/*.conf 2>/dev/null || true)
          $quiet || {
            echo "No VPN found. Get a WireGuard config from your provider (Proton: account →"
            echo "Downloads → WireGuard configuration) into ~/Downloads, then run: vpn detect"
            if ls "$shared"/*.conf >/dev/null 2>&1; then
              echo "(~/Sync/vpn has configs, but each is in use by another machine — one config"
              echo " works on one machine at a time. Make one for $host, or drop a spare in ~/Sync/vpn.)"
            fi
          }
          exit 1
          ;;
        on)
          tunnel use-vpn          # asks first; "no" stops here
          rm -f ${state}/blocked/* 2>/dev/null || true
          echo "The VPN connects within a few seconds (blocked networks get another try)." ;;
        off)
          tunnel use-novpn
          tunnel needs-vpn || nmcli connection down id ${id} >/dev/null 2>&1 || true
          echo "Your normal connection is used. (vpn on, or: tunnel)" ;;
        retry)
          rm -f ${state}/blocked/* 2>/dev/null || true
          echo "Trying the VPN again on every network (except ones set to never)." ;;
        never)
          n=$(net); [ -n "$n" ] || { echo "Not on a network."; exit 1; }
          touch "${state}/never/$n"
          nmcli connection down id ${id} >/dev/null 2>&1 || true
          echo "Never on $(nmcli -g connection.id connection show "$n"): normal connection here, always. (vpn allow undoes it)" ;;
        allow)
          n=$(net); [ -n "$n" ] || { echo "Not on a network."; exit 1; }
          rm -f "${state}/never/$n" "${state}/blocked/$n"
          echo "The VPN may connect on $(nmcli -g connection.id connection show "$n") again." ;;
        is-never)
          n=$(net); [ -n "$n" ] && [ -e "${state}/never/$n" ] ;;
        status)
          if ! have; then
            "$0" detect || exit 0
          fi
          tunnel status | head -1 | sed 's/^/Tunnel:    /'
          if tunnel needs-vpn; then echo "           uses the VPN (it connects by itself)"; else echo "           doesn't use the VPN"; fi
          if nmcli -t -f NAME connection show --active | grep -qx ${id}; then echo "VPN:       connected"
          else echo "VPN:       not connected"; fi
          n=$(net)
          if [ -z "$n" ]; then echo "Network:   none"
          else
            echo "Network:   $(nmcli -g connection.id connection show "$n")"
            [ -e "${state}/blocked/$n" ] && echo "           blocks VPNs: VPN off here (vpn retry)"
            [ -e "${state}/never/$n" ] && echo "           set to never use the VPN here (vpn allow)"
          fi
          ip=$(curl -s --max-time 5 ${probe} | grep -E '^(ip|loc)=' | tr '\n' ' ')
          echo "Public IP: ''${ip:-no internet}"
          systemctl is-active --quiet tailscaled && echo "Tailscale: $(tailscale ip -4 2>/dev/null || echo 'signed out (menu → Network & privacy → Tailscale)')"
          ;;
        *) echo "usage: vpn [status|on|off|retry|never|allow|detect|share|add <file.conf>]   (levels: tunnel)"; exit 2 ;;
      esac
    '';
  };

  # `via LEVEL APP`: start one app at a chosen level.
  via = pkgs.writeShellApplication {
    name = "via";
    runtimeInputs = with pkgs; [ systemd oniux networkmanager coreutils gnugrep ];
    text = ''
      vpn_up() { nmcli -t -f NAME connection show --active 2>/dev/null | grep -qx ${id}; }
      usage() {
        echo "via vpn APP…     through the VPN (when it's on: vpn on)"
        echo "via clear APP…   outside the VPN, on your normal connection"
        echo "via tor APP…     through Tor (its own Tor; leak-proof)"
        echo "(Whole kinds of traffic, per level: tunnel)"
        if vpn_up; then echo "VPN: connected"; else echo "VPN: not connected"; fi
      }
      [ $# -ge 2 ] || { usage; exit 0; }
      level=$1; shift
      case "$level" in
        clear)
          # In the clearnet group (its traffic takes your normal connection).
          exec systemd-run --user --scope --quiet --collect --unit="clearnet-$$-$RANDOM.scope" --slice=clearnet.slice -- "$@" ;;
        tor)
          exec oniux "$@" ;;
        vpn)
          vpn_up || echo "via: the VPN isn't connected (the level doesn't use it), so $1 uses your normal connection." >&2
          exec "$@" ;;
        *) usage; exit 2 ;;
      esac
    '';
  };
  # Browser / Chat / Games apps: a same-named command, first on PATH, that
  # starts the real one in its kind's group (and inside Tor when the level
  # says so).
  # The real app is looked up on PATH minus every copy of these wrappers.
  # (Only stripping a leading /etc/tunnel/bin used to find the wrapper again
  # whenever something else came first on PATH; it then re-ran itself inside
  # its own scope: "Failed to start transient scope unit … already loaded".)
  classBin = cls: name: pkgs.writeShellScriptBin name ''
    self=$(readlink -f "$0")
    real=""
    for c in /run/current-system/sw/bin/${name} /etc/profiles/per-user/"$USER"/bin/${name}; do
      [ -x "$c" ] && [ "$(readlink -f "$c")" != "$self" ] && { real=$c; break; }
    done
    if [ -z "$real" ]; then
      IFS=: read -ra dirs <<<"$PATH"
      for d in "''${dirs[@]}"; do
        [ "$d" = /etc/tunnel/bin ] && continue
        c="$d/${name}"
        [ -x "$c" ] && [ "$(readlink -f "$c")" != "$self" ] && { real=$c; break; }
      done
    fi
    [ -n "$real" ] || { echo "${name} isn't installed" >&2; exit 127; }
    exec ${tunnelCmd}/bin/tunnel launch ${cls} "$real" "$@"
  '';
  wrappers = pkgs.symlinkJoin {
    name = "tunnel-apps";
    paths = lib.concatLists (lib.mapAttrsToList (cls: map (classBin cls)) classes);
  };

  auto = pkgs.writeShellApplication {
    name = "vpn-auto";
    runtimeInputs = with pkgs; [ networkmanager wireguard-tools gawk curl coreutils gnugrep util-linux libnotify systemd procps nftables getent tunnelCmd vpn ];
    text = ''
      user=${s.username}

      # The level's rules (nftables table `tunnels`, from `tunnel nft`):
      # reloaded when the levels change, or a kind's group appears or is
      # re-made (a rule pins its group when it's loaded).
      rules_key=""
      tunnels() {
        local uid nixbld key c
        uid=$(id -u "$user" 2>/dev/null || echo 1000)
        key=$(stat -c %Y ${state}/levels.json 2>/dev/null || echo none)
        for c in clearnet tunnel-browser tunnel-chat tunnel-games; do
          key="$key:$(stat -c %i "/sys/fs/cgroup/user.slice/user-$uid.slice/user@$uid.service/$c.slice" 2>/dev/null || true)"
        done
        [ "$key" = "$rules_key" ] && return 0
        nixbld=$(getent group nixbld | cut -d: -f3 || true)
        tunnel nft "$uid" "$nixbld" | nft -f - || { echo "vpn-auto: couldn't load the tunnel rules"; return 0; }
        rules_key=$key
        echo "tunnel: $(tunnel status | head -1)"
      }
      nft delete table inet vpnsplit 2>/dev/null || true     # the old split's table
      notify() {
        local uid; uid=$(id -u "$user" 2>/dev/null) || return 0
        [ -S "/run/user/$uid/bus" ] || return 0
        runuser -u "$user" -- env DISPLAY=:0 DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
          notify-send -a VPN -i network-vpn "$1" "$2" >/dev/null 2>&1 || true
      }
      # Through the VPN: by name (DNS too), else by address, so a slow or
      # broken VPN DNS alone doesn't count as "nothing gets through".
      through_vpn() {
        curl -s -o /dev/null --max-time 6 --interface ${dev} ${probeByName} \
          || curl -s -o /dev/null --max-time 6 --interface ${dev} ${probe}
      }
      # Without it: two tries, so one dropped packet isn't "no internet".
      direct() {
        curl -s -o /dev/null --max-time 6 ${probe} \
          || { sleep 2; curl -s -o /dev/null --max-time 6 ${probe}; }
      }
      # Did WireGuard complete a handshake since we connected? Then this
      # network lets the VPN through; whatever's wrong is on the server's side.
      shook() {
        local hs; hs=$(wg show ${dev} latest-handshakes 2>/dev/null | awk '{print $2; exit}')
        [ -n "$hs" ] && [ "$hs" -gt 0 ] && [ "$hs" -ge "$up_at" ]
      }
      bar() { pkill -RTMIN+13 dwmblocks 2>/dev/null || true; }   # refresh the status bar's 🔒
      down() { nmcli connection down id ${id} >/dev/null 2>&1 || true; bar; }

      last_net="" fail_since="" waiting="" tries=0 last_ok=0 worked=0 last_detect=0
      strikes=0 up_at=0 pause_until=0
      # No VPN set up yet: look for one you already have, once a minute.
      detect() {
        local now found; now=$(date +%s)
        (( now - last_detect >= 60 )) || return 0
        last_detect=$now
        found=$(vpn detect --quiet 2>/dev/null) || return 0
        echo "$found"; notify "VPN set up by itself" "$found"
      }
      # A VPN this machine has but hasn't shared (set up before sharing
      # existed, or adopted from NetworkManager): write it to ~/Sync/vpn.
      last_share=0
      share() {
        local now home; now=$(date +%s)
        (( now - last_share >= 60 )) || return 0
        last_share=$now
        home=$(getent passwd "$user" | cut -d: -f6 || true)
        [ -d "$home/Sync" ] && [ ! -e "$home/Sync/vpn/$(cat /proc/sys/kernel/hostname).conf" ] || return 0
        vpn share --quiet && echo "shared this machine's VPN config to ~/Sync/vpn" || true
      }
      while sleep 3; do
        tunnels
        vpn_uuid=$(nmcli -g connection.uuid connection show id ${id} 2>/dev/null) || { detect; sleep 7; continue; }
        share
        active=$(nmcli -t -f UUID,TYPE,STATE connection show --active 2>/dev/null) || continue
        net=$(grep -E ':(802-11-wireless|802-3-ethernet|gsm):activated$' <<<"$active" | head -1 | cut -d: -f1 || true)
        up=false; grep -q "^$vpn_uuid:" <<<"$active" && up=true
        now=$(date +%s)

        if [ "$net" != "$last_net" ]; then      # new network (or none): start fresh
          last_net=$net fail_since="" waiting="" tries=0 last_ok=0 worked=0
          strikes=0 pause_until=0
        fi
        [ -n "$net" ] || continue               # no network: nothing to decide yet

        # The level doesn't use the VPN: make sure it's down, and nothing else.
        if ! tunnel needs-vpn; then
          $up && down
          continue
        fi
        # Stand aside: tormode, or another VPN you connected yourself.
        if systemctl is-active --quiet tor-transparent \
           || grep -vE "^$vpn_uuid:" <<<"$active" | grep -qE ':(wireguard|vpn):activated$'; then
          continue
        fi

        if [ -e "${state}/never/$net" ]; then $up && down; continue; fi   # `vpn never` here
        b="${state}/blocked/$net"
        if [ -e "$b" ]; then
          if (( now - $(stat -c %Y "$b") < ${retryHours} * 3600 )); then $up && down; continue; fi
          rm -f "$b"
        fi

        if (( now < pause_until )); then $up && down; continue; fi   # server trouble: resting

        if [ -n "$waiting" ]; then              # no internet here at all: wait for it
          direct || continue
          waiting="" fail_since=""
        fi

        if ! $up; then
          # older profiles: give it the fixed mark the tunnel rules rely on
          [ "$(nmcli -g wireguard.fwmark connection show uuid "$vpn_uuid" 2>/dev/null)" = ${fwmark} ] \
            || nmcli connection modify uuid "$vpn_uuid" wireguard.fwmark ${fwmark} >/dev/null 2>&1 || true
          nmcli --wait 15 connection up uuid "$vpn_uuid" >/dev/null 2>&1 || true; bar
          tries=$((tries + 1)) fail_since=$now last_ok=0 up_at=$now
          continue
        fi

        # Connected: check it every 15 s, every 3 s while it's failing.
        if [ -z "$fail_since" ] && (( now - last_ok < 15 )); then continue; fi
        if through_vpn; then
          [ "$last_ok" = 0 ] && [ "$tries" -gt 0 ] && echo "VPN up on $net"
          fail_since="" last_ok=$now worked=1 strikes=0; continue
        fi
        [ -n "$fail_since" ] || fail_since=$now
        (( now - fail_since >= ${giveUp} )) || continue

        handshake=false; shook && handshake=true
        down; fail_since="" last_ok=0
        name=$(nmcli -g connection.id connection show "$net" 2>/dev/null || echo "this network")
        if direct; then
          strikes=$((strikes + 1))
          if [ "$worked" = 1 ]; then
            # It worked on this network before: the VPN server hiccupped.
            worked=0 strikes=0; echo "VPN stopped answering on $name: reconnecting"
          elif (( strikes < ${attempts} )); then
            echo "VPN: nothing through it on $name (try $strikes of ${attempts}$($handshake && echo ", tunnel did connect")): trying again"
          elif $handshake; then
            # The network let WireGuard through; the server isn't answering.
            strikes=0 pause_until=$((now + 300))
            echo "VPN server not answering (tunnel connects on $name): retrying in 5 min"
            notify "VPN server not answering" "Using your normal connection for now; trying again in 5 minutes."
          else
            strikes=0
            touch "$b"
            echo "$name blocks the VPN: off here"
            notify "VPN off on $name" "This network blocks VPNs, so you're connected without it here. Other networks still use it. (vpn retry)"
          fi
        else
          waiting=1
          echo "$name: no internet, waiting"
          notify "No internet on $name" "VPN paused until the internet works (log in to the Wi-Fi's page if it has one); then it reconnects."
        fi
      done
    '';
  };
in
{
  my.packages = [ vpn via tunnelCmd pkgs.oniux ];

  # Browser / Chat / Games apps come first on PATH (see classBin above).
  environment.etc."tunnel/bin".source = "${wrappers}/bin";
  environment.extraInit = ''
    case ":$PATH:" in *:/etc/tunnel/bin:*) ;; *) export PATH="/etc/tunnel/bin:$PATH" ;; esac
  '';

  # Keep each kind's group (and `via clear`'s) in existence while you're
  # logged in, so the rules can point at them.
  systemd.user.services = lib.listToAttrs (map (slice: lib.nameValuePair "${slice}-anchor" {
    description = "Holds the ${slice} group for tunnel levels";
    wantedBy = [ "default.target" ];
    serviceConfig = { Slice = "${slice}.slice"; ExecStart = "${pkgs.coreutils}/bin/sleep infinity"; };
  }) ([ "clearnet" ] ++ map (c: "tunnel-${c}") (lib.attrNames classes)));

  systemd.services.vpn-auto = {
    description = "Tunnel levels: the routing rules, and the VPN when the level uses it";
    wantedBy = [ "multi-user.target" ];
    after = [ "NetworkManager.service" "systemd-tmpfiles-setup.service" ];
    wants = [ "NetworkManager.service" ];
    serviceConfig = {
      ExecStartPre = [ "${tunnelCmd}/bin/tunnel seed" ];   # first boot: the default levels
      ExecStart = "${auto}/bin/vpn-auto";
      Restart = "always";
      RestartSec = 5;
      Nice = 10;
    };
  };
  # Your user can switch levels and the VPN without sudo: you're in the
  # networkmanager group, which owns this folder.
  systemd.tmpfiles.rules = [
    "d ${state} 2775 root networkmanager -"
    "d ${state}/blocked 2775 root networkmanager -"
    "d ${state}/never 2775 root networkmanager -"
  ] ++ lib.optional syncOn "d /home/${s.username}/Sync/vpn 0700 ${s.username} users -";   # configs shared with your machines

  my.menu."Network & privacy" = lib.mkBefore [
    { label = "Tunnel levels (what goes where)"; run = "tunnel"; mode = "term"; }
    { label = "Switch tunnel level…"; run = "tunnel pick"; }
    { label = "Network status (level, VPN, IP, Tailscale)"; run = "vpn"; mode = "term"; }
  ];
  my.menu."Network & privacy/More" = [
    { label = "VPN on this network"; state = "! vpn is-never"; run = "vpn allow"; off = "vpn never"; }
    { label = "Open an app through Tor…"; run = ''a=$(dmenu_path | dmenu -p "Through Tor:") && exec via tor $a''; }
    { label = "Open an app outside the VPN…"; run = ''a=$(dmenu_path | dmenu -p "Outside the VPN:") && exec via clear $a''; }
  ];
}
