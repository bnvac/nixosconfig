# Ham radio: plug the radio's cable in and it's ready. Made for handhelds like
# TIDRADIO (TD-H3, TD-H8), Baofeng and other K1-plug radios.
#
# Plug in a programming cable (CH340, Prolific, FTDI or CP210x chip) or an
# AIOC (All-In-One-Cable) and a notification offers what you can do. Pick an
# action from it (dunst: middle-click, or Ctrl+Shift+. for the list), or use
# menu → Devices → Radio, or `radio`.
#
#   radio            pick an app (what makes sense for what's plugged in)
#   radio status     what's plugged in, and which port to pick in CHIRP
#   radio call       set your callsign (used for APRS)
#   radio aprs       APRS through an AIOC: Direwolf as a modem, with your callsign
#   radio quiet      stop the pop-up for plain USB-serial cables (an Arduino
#                    uses the same chips); `radio quiet off` brings it back
#
# The apps:
#   CHIRP     program channels, names, tones and settings (TD-H3/TD-H8 are in
#             its radio list). Download from radio first, edit, upload back.
#   Direwolf  APRS / packet modem (needs an audio cable, e.g. the AIOC)
#   QSSTV     receive/send SSTV pictures (the ISS sends them on 145.800)
#   Gpredict  when satellites and the ISS pass over you
#   Gqrx / SDR++  listen with an RTL-SDR dongle, if you have one
#
# The cable shows up as /dev/radio too (the newest one plugged in). No sudo
# or permission fiddling: you're in dialout, and the AIOC's push-to-talk
# (a HID device) is yours while you're at the screen.
#
# Turn off: `mod off radio`.
{ pkgs, lib, ... }:
let
  s = import ../settings.nix;
  # USB serial chips that programming cables use, and the AIOC.
  cables = [
    { v = "1a86"; p = "7523"; name = "CH340 programming cable"; }       # TIDRADIO's own cable, most cheap ones
    { v = "067b"; p = "2303"; name = "Prolific programming cable"; }
    { v = "067b"; p = "23a3"; name = "Prolific programming cable"; }
    { v = "0403"; p = "6001"; name = "FTDI programming cable"; }
    { v = "0403"; p = "6015"; name = "FTDI programming cable"; }
    { v = "10c4"; p = "ea60"; name = "CP210x programming cable"; }
    { v = "1209"; p = "7388"; name = "AIOC (All-In-One-Cable)"; }
  ];
  sdrs = [ { v = "0bda"; p = "2838"; } { v = "0bda"; p = "2832"; } ];

  radio = pkgs.writeShellApplication {
    name = "radio";
    runtimeInputs = with pkgs; [ coreutils gnugrep gnused systemd libnotify util-linux usbutils ];   # dmenu/st: the desktop's
    text = ''
      cfg="$HOME/.config/radio"
      mkdir -p "$cfg"
      export DISPLAY="''${DISPLAY:-:0}"
      have() { command -v "$1" >/dev/null 2>&1; }

      # Radio cables plugged in now: "ttyUSB0<TAB>what it is"
      cables() {
        local t d v p
        for t in "''${RADIO_SYSFS:-/sys}"/class/tty/ttyUSB* "''${RADIO_SYSFS:-/sys}"/class/tty/ttyACM*; do
          [ -e "$t" ] || continue
          d=$(readlink -f "$t/device")
          while [ "$d" != / ] && [ "$d" != . ] && [ ! -e "$d/idVendor" ]; do d=$(dirname "$d"); done
          [ -e "$d/idVendor" ] || continue
          v=$(cat "$d/idVendor"); p=$(cat "$d/idProduct")
          case "$v:$p" in
            ${lib.concatMapStringsSep "\n            " (c: ''"${c.v}:${c.p}") printf '%s\t%s\n' "$(basename "$t")" "${c.name}" ;;'') cables}
          esac
        done
      }
      sdr() { lsusb 2>/dev/null | grep -qiE '${lib.concatMapStringsSep "|" (d: "${d.v}:${d.p}") sdrs}'; }
      aioc() { cables | grep -q AIOC; }

      launch() { setsid -f "$@" >/dev/null 2>&1 < /dev/null; }

      pick() {
        local opts choice
        opts="Program the radio (CHIRP)"
        aioc && opts="$opts
APRS modem (Direwolf, via the AIOC)"
        opts="$opts
SSTV pictures (QSSTV)
Satellite & ISS passes (Gpredict)"
        if sdr; then opts="$opts
Listen with the SDR (Gqrx)
Listen with the SDR (SDR++)"; fi
        opts="$opts
What's plugged in"
        choice=$(printf '%s\n' "$opts" | dmenu -i -p "Radio:") || exit 0
        run_choice "$choice"
      }
      run_choice() {
        case "$1" in
          *CHIRP*|chirp)    launch chirp ;;
          *Direwolf*|aprs)  launch st -e radio aprs ;;
          *QSSTV*|sstv)     launch qsstv ;;
          *Gpredict*|sat)   launch gpredict ;;
          *Gqrx*|gqrx)      launch gqrx ;;
          *SDR++*|sdrpp)    launch sdrpp ;;
          *plugged*|status) launch st -e sh -c 'radio status; echo; read -r -p "Enter to close " _' ;;
        esac
      }

      callsign() { cat "$cfg/callsign" 2>/dev/null || true; }

      case "''${1:-pick}" in
        pick) pick ;;

        status)
          found=$(cables)
          if [ -n "$found" ]; then
            echo "Radio cables:"
            while IFS=$'\t' read -r dev what; do
              echo "  /dev/$dev   $what"
            done <<<"$found"
            echo
            echo "In CHIRP: Radio → Download from radio → Port: /dev/$(head -1 <<<"$found" | cut -f1)"
            echo "  → Vendor: TIDRADIO → Model: your radio (e.g. TD-H8 / TD-H3)."
            echo "Not answering? Radio ON, volume up, and push the plug in all the way"
            echo "(the K1 plug on TIDRADIOs needs a firm push until it clicks)."
          else
            echo "No radio cable plugged in."
            echo "(Programming cables use a CH340, Prolific, FTDI or CP210x chip; an AIOC also counts.)"
          fi
          sdr && echo "RTL-SDR dongle: plugged in (Gqrx / SDR++)"
          c=$(callsign); echo "Callsign: ''${c:-not set (radio call)}"
          ;;

        call)
          c=''${2:-}
          [ -n "$c" ] || c=$(printf '%s\n' "$(callsign)" | dmenu -p "Your callsign:") || exit 0
          c=$(tr '[:lower:]' '[:upper:]' <<<"$c" | tr -cd 'A-Z0-9-')
          [ -n "$c" ] || { echo "radio: no callsign given"; exit 1; }
          echo "$c" > "$cfg/callsign"; echo "Callsign: $c"
          ;;

        aprs)
          c=$(callsign)
          if [ -z "$c" ]; then
            read -r -p "Your callsign (for APRS): " c
            "$0" call "$c" >/dev/null; c=$(callsign)
          fi
          conf="$cfg/direwolf.conf"
          if [ ! -e "$conf" ]; then
            # AIOC: its own sound card, and push-to-talk through its HID chip (CM108-style).
            printf '%s\n' \
              "# Made by 'radio aprs' — edit freely; delete it to get a fresh one." \
              "ADEVICE plughw:CARD=AllInOneCable,DEV=0" \
              "ACHANNELS 1" "CHANNEL 0" "MYCALL $c" "MODEM 1200" \
              "PTT CM108" "AGWPORT 8000" "KISSPORT 8001" > "$conf"
          fi
          echo "Direwolf: APRS modem on the AIOC as $c (Ctrl+C to stop)."
          echo "Apps connect to it at localhost:8001 (KISS) or :8000 (AGW), e.g. Xastir or APRSdroid-style clients."
          echo "Tune the radio to your APRS frequency (North America: 144.390)."
          exec direwolf -c "$conf"
          ;;

        quiet)
          if [ "''${2:-on}" = off ]; then rm -f "$cfg/quiet"; echo "Pop-ups for USB-serial cables: on"
          else touch "$cfg/quiet"; echo "Pop-ups for plain USB-serial cables: off (AIOC and SDR still pop up). radio quiet off"; fi
          ;;

        # From udev (via the radio-plugged@ user service), once per device.
        plugged)
          what=''${2:-}
          if [ "$what" = sdr ]; then
            title="SDR dongle plugged in"; body="Listen with Gqrx or SDR++."
            set -- -A gqrx="Gqrx" -A sdrpp="SDR++"
          else
            name=$(cables | grep -P "^$what\t" | cut -f2 || true)
            [ -n "$name" ] || exit 0
            case "$name" in
              AIOC*) ;;
              *) [ -e "$cfg/quiet" ] && exit 0 ;;
            esac
            title="Radio cable plugged in"
            body="$name on /dev/$what. Turn the radio on, then program it with CHIRP."
            set -- -A chirp="Program it (CHIRP)" -A status="Which port?"
            case "$name" in AIOC*) set -- "$@" -A aprs="APRS (Direwolf)" -A sstv="SSTV (QSSTV)" ;; esac
          fi
          a=$(timeout 300 notify-send -a Radio -i radio "$@" "$title" "$body" 2>/dev/null || true)
          [ -n "$a" ] && run_choice "$a"
          exit 0
          ;;

        *) echo "usage: radio [status|call [CALLSIGN]|aprs|quiet [off]]" >&2; exit 2 ;;
      esac
    '';
  };

  rule = c: ''SUBSYSTEM=="tty", ATTRS{idVendor}=="${c.v}", ATTRS{idProduct}=="${c.p}", SYMLINK+="radio", TAG+="systemd", ENV{SYSTEMD_USER_WANTS}+="radio-plugged@%k.service"'';
  sdrRule = d: ''SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="${d.v}", ATTR{idProduct}=="${d.p}", TAG+="systemd", ENV{SYSTEMD_USER_WANTS}+="radio-plugged@sdr.service"'';
in
{
  my.packages = (with pkgs; [ chirp direwolf qsstv gpredict gqrx sdrpp rtl-sdr xastir ]) ++ [ radio ];

  users.users.${s.username}.extraGroups = [ "dialout" "plugdev" ];
  hardware.rtl-sdr.enable = true;            # RTL-SDR dongles, without root

  services.udev.extraRules = ''
    # Radio programming cables and the AIOC: /dev/radio, and a pop-up (radio plugged).
    ${lib.concatMapStringsSep "\n    " rule cables}
    # RTL-SDR dongles: a pop-up too.
    ${lib.concatMapStringsSep "\n    " sdrRule sdrs}
    # AIOC push-to-talk (its HID chip): yours while you're at the screen.
    SUBSYSTEM=="hidraw", ATTRS{idVendor}=="1209", ATTRS{idProduct}=="7388", TAG+="uaccess"
  '';

  # Started by udev (SYSTEMD_USER_WANTS) for each cable plugged in.
  systemd.user.services."radio-plugged@" = {
    description = "Radio cable plugged in (%i)";
    serviceConfig = {
      Type = "simple";
      ExecStart = "${radio}/bin/radio plugged %i";
      TimeoutStopSec = 5;
    };
    path = [ "/run/current-system/sw" "/etc/profiles/per-user/${s.username}" ];
  };

  my.menu."Devices/Radio" = [
    { label = "Program the radio (CHIRP)"; run = "chirp"; needs = "chirp"; }
    { label = "What's plugged in (and which port)"; run = "radio status"; mode = "term"; }
    { label = "APRS modem (Direwolf, AIOC cable)"; run = "radio aprs"; mode = "term"; }
    { label = "SSTV pictures (QSSTV)"; run = "qsstv"; needs = "qsstv"; }
    { label = "Satellite & ISS passes (Gpredict)"; run = "gpredict"; needs = "gpredict"; }
    { label = "APRS map (Xastir)"; run = "xastir"; needs = "xastir"; }
    { label = "Listen with an SDR (Gqrx)"; run = "gqrx"; needs = "gqrx"; }
    { label = "Set my callsign"; run = "radio call"; }
  ];
}
