# A VPN that's OFF unless you switch it on, and then never costs you the
# internet: it steps aside on any network where it doesn't work.
#
#   vpn add ~/Downloads/proton.conf   once: a WireGuard config (Proton: account
#                                     page → Downloads → WireGuard configuration)
#   vpn on         switch it on (from then on it connects by itself, on every
#                  network, and retries the ones it gave up on)
#   vpn off        switch it off (stays off, also after a reboot)
#   vpn            what's going on (on/off, this network, your public IP)
#   vpn retry      try again on networks it gave up on
#   vpn never      never use it on THIS network (school/work Wi-Fi that blocks it)
#   vpn allow      use it on this network again
#   vpn split on|off   system + updates skip the VPN (on, the default) or not
#
# Levels, per app (the `via` command):
#   via APP              however it's set (below), else normally
#   via vpn APP          through the VPN (when it's on)
#   via clear APP        outside the VPN, on your normal connection
#   via tor APP          through Tor (its own Tor, leak-proof: oniux)
# settings: vpn.clearApps = [ "steam" ]; vpn.torApps = [ "…" ]; make those
# apps always start that way (menu → Network & privacy → Per-app rules
# switches all of them off/on at once).
#
# With the VPN on, only your apps use it: the system itself (root) and Nix
# builds and downloads (packages, updates) keep your normal connection, so
# updates never depend on the VPN. `vpn split off` puts everything through it.
#
# Plain Wi-Fi always works without it: nothing here runs until `vpn on`
# (settings vpn.auto = true makes "on" the default after every boot).
#
# How it behaves when on (vpn-auto, a small root service):
#   - Whenever you're on a network, the VPN connects.
#   - If nothing gets through it for 10 seconds (settings vpn.giveUpSeconds), it
#     disconnects and checks the network on its own:
#       · the internet works without it → this network blocks VPNs (school,
#         work, some cafés): it stays off on THIS network (for 12 hours, or
#         until `vpn retry`) and you get a notification. Other networks still
#         get the VPN.
#       · no internet at all (Wi-Fi gone, or a login page) → it waits, and
#         tries again as soon as the internet is back.
#   - `tormode on`, or another VPN you connected yourself (the Proton app):
#     it stands aside.
#
# Works together with Tailscale: Tailscale's routing rules come before the
# VPN's, so your tailnet (home server, sync, DeviceLink) goes straight to your
# devices and Tailscale's own connections use the real network; everything
# else goes through the VPN. No kill switch on purpose: a network that blocks
# VPNs would otherwise leave you with no internet at all.
#
# The config's private key is stored by NetworkManager (root-only), not in
# git or the Nix store. The Proton app (privacy module) still works, but use
# one or the other: its kill switch blocks Tailscale.
{ pkgs, lib, ... }:
let
  s = import ../settings.nix;
  v = s.vpn or { };
  id = "moore-vpn";         # NetworkManager connection name
  dev = "pjvpn0";              # its network interface
  state = "/var/lib/vpn-auto";
  giveUp = toString (v.giveUpSeconds or 10);
  retryHours = toString (v.retryBlockedHours or 12);
  # Something tiny that always answers: by address (raw connectivity), and by
  # name (connectivity AND DNS: a VPN whose DNS doesn't answer is no VPN).
  probe = "http://1.1.1.1/cdn-cgi/trace";
  probeByName = "https://one.one.one.one/cdn-cgi/trace";
  # The VPN's own mark (and routing table): traffic carrying it skips the
  # VPN. Fixed, so the split rules below can use it.
  fwmark = "51820";
  clearApps = v.clearApps or [ ];
  torApps = v.torApps or [ ];

  vpn = pkgs.writeShellApplication {
    name = "vpn";
    runtimeInputs = with pkgs; [ networkmanager curl coreutils gnugrep systemd procps ];
    text = ''
      have() { nmcli -g connection.uuid connection show id ${id} >/dev/null 2>&1; }
      net() { nmcli -t -f UUID,TYPE,STATE connection show --active \
                | grep -E ':(802-11-wireless|802-3-ethernet|gsm):activated$' | head -1 | cut -d: -f1; }
      case "''${1:-status}" in
        add)
          f="''${2:-}"
          [ -r "$f" ] || { echo "usage: vpn add <wireguard-config.conf>"; exit 2; }
          tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
          cp -- "$f" "$tmp/${dev}.conf"          # the file name becomes the interface name
          nmcli connection delete id ${id} >/dev/null 2>&1 || true
          out=$(nmcli connection import type wireguard file "$tmp/${dev}.conf")
          uuid=$(grep -oE '[0-9a-f]{8}-[0-9a-f-]{27}' <<<"$out" | head -1)
          [ -n "$uuid" ] || { echo "Import failed: $out"; exit 1; }
          # Ours to switch (autoconnect off), and its DNS only while it's up (no DNS leaks).
          nmcli connection modify "$uuid" connection.id ${id} connection.autoconnect no \
            ipv4.dns-priority -50 ipv6.dns-priority -50 wireguard.fwmark ${fwmark}
          nmcli connection down "$uuid" >/dev/null 2>&1 || true
          rm -f ${state}/blocked/* 2>/dev/null || true
          echo "VPN added (off). Switch it on: vpn on  (or menu → Network & privacy → VPN)."
          echo "The config holds your private key: you can delete $f now (it's stored safely)."
          ;;
        on)
          touch ${state}/on; rm -f ${state}/paused ${state}/blocked/* 2>/dev/null || true
          pkill -RTMIN+13 dwmblocks 2>/dev/null || true
          echo "Automatic: connects within a few seconds (blocked networks get another try)." ;;
        off)
          rm -f ${state}/on
          nmcli connection down id ${id} >/dev/null 2>&1 || true
          pkill -RTMIN+13 dwmblocks 2>/dev/null || true
          echo "Off. Your normal connection is used; vpn on switches it back on." ;;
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
        split)
          case "''${2:-}" in
            on) rm -f ${state}/no-split; echo "System and updates skip the VPN (your apps use it)." ;;
            off) touch ${state}/no-split; echo "Everything goes through the VPN, updates too." ;;
            *) if [ -e ${state}/no-split ]; then echo "split: off (everything through the VPN)"; else echo "split: on (system + updates skip the VPN)"; fi ;;
          esac ;;
        status)
          if ! have; then
            echo "No VPN set up yet: download a WireGuard config (Proton: account → Downloads →"
            echo "WireGuard configuration), then: vpn add ~/Downloads/<file>.conf"; exit 0
          fi
          if [ -e ${state}/on ]; then echo "Mode:      on (connects by itself; vpn off)"; else echo "Mode:      off (vpn on)"; fi
          if nmcli -t -f NAME connection show --active | grep -qx ${id}; then echo "VPN:       connected"
          else echo "VPN:       not connected"; fi
          n=$(net)
          if [ -z "$n" ]; then echo "Network:   none"
          else
            echo "Network:   $(nmcli -g connection.id connection show "$n")"
            [ -e "${state}/blocked/$n" ] && echo "           blocks VPNs: VPN off here (vpn retry)"
            [ -e "${state}/never/$n" ] && echo "           set to never use the VPN here (vpn allow)"
          fi
          if [ -e ${state}/no-split ]; then echo "Split:     off (everything through the VPN)"; else echo "Split:     system + updates skip the VPN"; fi
          ip=$(curl -s --max-time 5 ${probe} | grep -E '^(ip|loc)=' | tr '\n' ' ')
          echo "Public IP: ''${ip:-no internet}"
          systemctl is-active --quiet tailscaled && echo "Tailscale: $(tailscale ip -4 2>/dev/null || echo 'signed out (menu → Network & privacy → Tailscale)')"
          ;;
        *) echo "usage: vpn [status|on|off|retry|never|allow|split on|off|add <file.conf>]"; exit 2 ;;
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
        echo
        echo "Always outside the VPN (settings vpn.clearApps): ${if clearApps == [ ] then "none" else lib.concatStringsSep ", " clearApps}"
        echo "Always through Tor (settings vpn.torApps): ${if torApps == [ ] then "none" else lib.concatStringsSep ", " torApps}"
        if vpn_up; then echo "VPN: connected"; else echo "VPN: not connected"; fi
      }
      [ $# -ge 2 ] || { usage; exit 0; }
      level=$1; shift
      case "$level" in
        clear)
          # In the clearnet group (its traffic takes your normal connection).
          exec systemd-run --user --scope --quiet --collect --slice=clearnet.slice -- "$@" ;;
        tor)
          exec oniux "$@" ;;
        vpn)
          vpn_up || echo "via: the VPN isn't connected (vpn on), so $1 uses your normal connection." >&2
          exec "$@" ;;
        *) usage; exit 2 ;;
      esac
    '';
  };
  # Per-app rules (settings vpn.clearApps / vpn.torApps): a same-named
  # command, first on PATH, that starts the real one at its level, unless
  # Per-app rules are switched off (menu, or ~/.config/via/off).
  ruleBin = level: name: pkgs.writeShellScriptBin name ''
    real=/run/current-system/sw/bin/${name}
    [ -x "$real" ] || real=$(PATH=''${PATH#/etc/via/bin:} command -v ${name})
    if [ -e "$HOME/.config/via/off" ]; then exec "$real" "$@"; fi
    exec ${via}/bin/via ${level} "$real" "$@"
  '';
  rules = pkgs.symlinkJoin {
    name = "via-rules";
    paths = map (ruleBin "clear") clearApps ++ map (ruleBin "tor") torApps;
  };

  auto = pkgs.writeShellApplication {
    name = "vpn-auto";
    runtimeInputs = with pkgs; [ networkmanager curl coreutils gnugrep util-linux libnotify systemd procps nftables getent ];
    text = ''
      user=${s.username}

      # The split: traffic from root (the system), Nix's builders (packages)
      # and anything you start with `via clear` gets the VPN's own mark, so it
      # takes your normal connection. This service's own checks are left
      # alone (they test the VPN). Reloaded when the clear-apps group appears
      # or is re-made (the rule pins that group's cgroup).
      split_state=""
      split() {
        local want="off" uid cg ino="" nixbld
        if [ ! -e ${state}/no-split ]; then
          uid=$(id -u "$user" 2>/dev/null || echo 1000)
          cg="user.slice/user-$uid.slice/user@$uid.service/clearnet.slice"
          [ -d "/sys/fs/cgroup/$cg" ] && ino=$(stat -c %i "/sys/fs/cgroup/$cg")
          want="on:$ino"
        fi
        [ "$want" = "$split_state" ] && return 0
        if [ "$want" = off ]; then
          nft delete table inet vpnsplit 2>/dev/null || true
        else
          nixbld=$(getent group nixbld | cut -d: -f3 || true)
          {
            echo "table inet vpnsplit"
            echo "delete table inet vpnsplit"
            echo "table inet vpnsplit {"
            echo "  chain out {"
            echo "    type route hook output priority mangle; policy accept;"
            echo "    meta mark != 0 return"
            echo "    socket cgroupv2 level 2 \"system.slice/vpn-auto.service\" return"
            echo "    meta skuid 0 meta mark set ${fwmark}"
            [ -n "$nixbld" ] && echo "    meta skgid $nixbld meta mark set ${fwmark}"
            [ -n "$ino" ] && echo "    socket cgroupv2 level 4 \"$cg\" meta mark set ${fwmark}"
            echo "  }"
            echo "}"
          } | nft -f - || { echo "vpn-auto: couldn't load the split rules"; return 0; }
        fi
        split_state=$want
      }
      notify() {
        local uid; uid=$(id -u "$user" 2>/dev/null) || return 0
        [ -S "/run/user/$uid/bus" ] || return 0
        runuser -u "$user" -- env DISPLAY=:0 DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
          notify-send -a VPN -i network-vpn "$1" "$2" >/dev/null 2>&1 || true
      }
      through_vpn() { curl -s -o /dev/null --max-time 4 --interface ${dev} ${probeByName}; }
      direct() { curl -s -o /dev/null --max-time 4 ${probe}; }
      bar() { pkill -RTMIN+13 dwmblocks 2>/dev/null || true; }   # refresh the status bar's 🔒
      down() { nmcli connection down id ${id} >/dev/null 2>&1 || true; bar; }

      # The connection's old name (before the MooreOS rename): renamed once.
      if nmcli -g connection.uuid connection show id parajynx-vpn >/dev/null 2>&1; then
        nmcli connection modify id parajynx-vpn connection.id ${id} >/dev/null 2>&1 && echo "renamed the VPN connection to ${id}"
      fi
      last_net="" fail_since="" waiting="" tries=0 last_ok=0 worked=0
      while sleep 3; do
        split
        vpn_uuid=$(nmcli -g connection.uuid connection show id ${id} 2>/dev/null) || { sleep 7; continue; }
        active=$(nmcli -t -f UUID,TYPE,STATE connection show --active 2>/dev/null) || continue
        net=$(grep -E ':(802-11-wireless|802-3-ethernet|gsm):activated$' <<<"$active" | head -1 | cut -d: -f1 || true)
        up=false; grep -q "^$vpn_uuid:" <<<"$active" && up=true
        now=$(date +%s)

        if [ "$net" != "$last_net" ]; then      # new network (or none): start fresh
          last_net=$net fail_since="" waiting="" tries=0 last_ok=0 worked=0
        fi
        [ -n "$net" ] || continue               # no network: nothing to decide yet

        # Off (the default): make sure it's really off, and nothing else.
        if [ ! -e ${state}/on ]; then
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

        if [ -n "$waiting" ]; then              # no internet here at all: wait for it
          direct || continue
          waiting="" fail_since=""
        fi

        if ! $up; then
          # older profiles: give it the fixed mark the split relies on
          [ "$(nmcli -g wireguard.fwmark connection show uuid "$vpn_uuid" 2>/dev/null)" = ${fwmark} ] \
            || nmcli connection modify uuid "$vpn_uuid" wireguard.fwmark ${fwmark} >/dev/null 2>&1 || true
          nmcli --wait 15 connection up uuid "$vpn_uuid" >/dev/null 2>&1 || true; bar
          tries=$((tries + 1)) fail_since=$now last_ok=0
          continue
        fi

        # Connected: check it every 15 s, every 3 s while it's failing.
        if [ -z "$fail_since" ] && (( now - last_ok < 15 )); then continue; fi
        if through_vpn; then
          [ "$last_ok" = 0 ] && [ "$tries" -gt 0 ] && echo "VPN up on $net"
          fail_since="" last_ok=$now worked=1; continue
        fi
        [ -n "$fail_since" ] || fail_since=$now
        (( now - fail_since >= ${giveUp} )) || continue

        down; fail_since="" last_ok=0
        name=$(nmcli -g connection.id connection show "$net" 2>/dev/null || echo "this network")
        if direct && [ "$worked" = 1 ]; then
          # It worked on this network before: the VPN server hiccupped. Reconnect once.
          worked=0; echo "VPN stopped answering on $name: reconnecting"; continue
        elif direct; then
          touch "$b"
          echo "$name blocks the VPN: off here"
          notify "VPN off on $name" "This network blocks VPNs, so you're connected without it here. Other networks still use it. (vpn retry)"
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
  my.packages = [ vpn via pkgs.oniux ];

  # Per-app rules come first on PATH (only the apps you listed).
  environment.etc."via/bin".source = "${rules}/bin";
  environment.extraInit = lib.mkIf (clearApps ++ torApps != [ ]) ''
    case ":$PATH:" in *:/etc/via/bin:*) ;; *) export PATH="/etc/via/bin:$PATH" ;; esac
  '';

  # Keeps the "outside the VPN" group (clearnet.slice) in existence while
  # you're logged in, so the split rules can point at it.
  systemd.user.services.clearnet-anchor = {
    description = "Holds the group for apps outside the VPN (via clear)";
    wantedBy = [ "default.target" ];
    serviceConfig = { Slice = "clearnet.slice"; ExecStart = "${pkgs.coreutils}/bin/sleep infinity"; };
  };

  systemd.services.vpn-auto = {
    description = "Turn the VPN on by itself, off on networks that block it";
    wantedBy = [ "multi-user.target" ];
    after = [ "NetworkManager.service" ];
    wants = [ "NetworkManager.service" ];
    serviceConfig = {
      ExecStart = "${auto}/bin/vpn-auto";
      Restart = "always";
      RestartSec = 5;
      Nice = 10;
    };
  };
  # Your user can switch it (vpn on/off/retry) without sudo: you're in the
  # networkmanager group, which owns this folder.
  systemd.tmpfiles.rules = [
    "d ${state} 2775 root networkmanager -"
    "d ${state}/blocked 2775 root networkmanager -"
    "d ${state}/never 2775 root networkmanager -"
  ] ++ lib.optionals (v.auto or false) [
    "f ${state}/on 0664 root networkmanager -"           # settings vpn.auto = true: on after every boot
  ];

  my.menu."Network & privacy" = lib.mkBefore [
    { label = "VPN"; state = "[ -e ${state}/on ]"; run = "vpn on"; off = "vpn off"; }
    { label = "Network status (VPN, IP, Tailscale)"; run = "vpn"; mode = "term"; }
  ];
  my.menu."Network & privacy/Levels" = [
    { label = "VPN on this network"; state = "! vpn is-never"; run = "vpn allow"; off = "vpn never"; }
    { label = "System & updates skip the VPN"; state = "[ ! -e ${state}/no-split ]";
      run = "vpn split on"; off = "vpn split off"; }
    { label = "Per-app rules (vpn.clearApps / torApps)"; state = ''[ ! -e "$HOME/.config/via/off" ]'';
      run = ''rm -f "$HOME/.config/via/off" && echo "Apps start at their set level."'';
      off = ''mkdir -p "$HOME/.config/via" && touch "$HOME/.config/via/off" && echo "Apps start normally."''; }
    { label = "Open an app through Tor…"; run = ''a=$(dmenu_path | dmenu -p "Through Tor:") && exec via tor $a''; }
    { label = "Open an app outside the VPN…"; run = ''a=$(dmenu_path | dmenu -p "Outside the VPN:") && exec via clear $a''; }
    { label = "Open an app through the VPN…"; run = ''a=$(dmenu_path | dmenu -p "Through the VPN:") && exec via vpn $a''; }
  ];
}
