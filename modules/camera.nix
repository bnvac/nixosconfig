# Camera: flip it horizontally (mirror it) with one switch.
#
#   camflip              flip on / off
#   camflip on | off     the same, explicitly
#   camflip status       what it's doing
#   menu → Devices → "Camera: flip horizontally" (a switch)
#
# Picked automatically, depending on the camera:
#   - It can flip itself (many webcams have a "horizontal flip" setting):
#     that's switched on in the camera. Every app sees the flipped picture
#     as your normal camera, nothing to choose, no extra CPU.
#   - It can't: a flipped copy of it appears as a second camera called
#     "Mirrored camera". Pick it once in your video app (Brave/Chromium:
#     site settings → camera; Discord/Zoom/OBS: video settings). The real
#     camera stays on while the copy is running (its light too), and it
#     costs a little CPU; switching the flip off stops it.
# It stays as you left it across logins and reboots, and picks up a camera
# that's unplugged and plugged back in.
{ config, pkgs, lib, ... }:
let
  label = "Mirrored camera";
  loop = "/dev/video42";

  camflip = pkgs.writeShellApplication {
    name = "camflip";
    runtimeInputs = with pkgs; [ v4l-utils ffmpeg-headless coreutils gnugrep gnused systemd ];
    text = ''
      dir="$HOME/.config/camflip"
      loop=${loop}

      # The real camera: a device that captures video and isn't our copy.
      # (USB cameras also make a "metadata" device; that one is skipped.)
      camera() {
        if [ -s "$dir/device" ]; then cat "$dir/device"; return 0; fi
        local s d
        for s in /sys/class/video4linux/video*; do
          [ -e "$s" ] || continue
          d=/dev/$(basename "$s")
          [ "$d" = "$loop" ] && continue
          grep -qx "${label}" "$s/name" 2>/dev/null && continue
          if v4l2-ctl -d "$d" --info 2>/dev/null | sed -n '/Device Caps/,$p' | grep -q 'Video Capture'; then
            echo "$d"; return 0
          fi
        done
        return 1
      }
      can_flip() { v4l2-ctl -d "$1" --list-ctrls 2>/dev/null | grep -qw horizontal_flip; }
      set_flip() { v4l2-ctl -d "$1" --set-ctrl "horizontal_flip=$2" 2>/dev/null; }

      # What the background service runs while the flip is on.
      run() {
        local cam
        until cam=$(camera); do sleep 3; done           # no camera yet: wait for one
        if can_flip "$cam"; then
          set_flip "$cam" 1 || true
          # A camera forgets the setting when it's unplugged or wakes up
          # re-plugged: set it again whenever one (re)appears. No polling.
          udevadm monitor --udev --subsystem-match=video4linux | while read -r line; do
            case "$line" in
              *" add "*) sleep 1; c=$(camera) && can_flip "$c" && set_flip "$c" 1 || true ;;
            esac
          done
        else
          echo "camflip: mirroring $cam to ${loop} (\"${label}\")"
          # MJPEG 720p30 if the camera offers it (light on the CPU), else its default.
          ffmpeg -hide_banner -loglevel error -f v4l2 -input_format mjpeg -video_size 1280x720 -framerate 30 \
              -i "$cam" -vf hflip -pix_fmt yuv420p -f v4l2 "$loop" \
            || ffmpeg -hide_banner -loglevel error -f v4l2 -i "$cam" -vf hflip -pix_fmt yuv420p -f v4l2 "$loop"
        fi
      }

      status() {
        local cam
        if ! cam=$(camera); then echo "No camera found."; return 0; fi
        if [ ! -e "$dir/on" ]; then echo "Off: $cam as it is."; return 0; fi
        if can_flip "$cam"; then
          echo "Flipped in the camera itself ($cam): every app sees it flipped."
        else
          echo "Flipped: pick the camera called \"${label}\" in your video app."
          echo "(The real camera stays on while it's flipped. camflip off to stop.)"
        fi
      }

      case "''${1:-toggle}" in
        toggle) if [ -e "$dir/on" ]; then "$0" off; else "$0" on; fi ;;
        on)
          mkdir -p "$dir"; touch "$dir/on"
          systemctl --user restart camflip.service
          sleep 1.5; status ;;
        off)
          rm -f "$dir/on"
          systemctl --user stop camflip.service 2>/dev/null || true
          if cam=$(camera) && can_flip "$cam"; then set_flip "$cam" 0 || true; fi
          echo "Camera back to normal." ;;
        status) status ;;
        run) run ;;
        reset) if cam=$(camera) && can_flip "$cam"; then set_flip "$cam" 0 || true; fi ;;
        use)
          [ -n "''${2:-}" ] || { echo "usage: camflip use /dev/videoN   (which camera to flip; 'camflip use auto' to pick by itself)"; exit 2; }
          mkdir -p "$dir"
          if [ "$2" = auto ]; then rm -f "$dir/device"; else echo "$2" > "$dir/device"; fi
          echo "Camera: $(camera || echo none)" ;;
        *) echo "usage: camflip [on|off|status|use /dev/videoN]"; exit 2 ;;
      esac
    '';
  };
in
{
  # The flipped copy's virtual camera: one device, /dev/video42, that apps
  # only see while there's a picture on it (exclusive_caps: browsers need it).
  boot.extraModulePackages = [ config.boot.kernelPackages.v4l2loopback ];
  boot.kernelModules = [ "v4l2loopback" ];
  boot.extraModprobeConfig = ''
    options v4l2loopback devices=1 video_nr=42 card_label="${label}" exclusive_caps=1
  '';

  my.packages = [ camflip pkgs.v4l-utils ];

  # Runs only while the flip is on (camflip on/off makes and removes the file).
  systemd.user.services.camflip = {
    description = "Camera flipped horizontally";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    unitConfig.ConditionPathExists = "%h/.config/camflip/on";
    serviceConfig = {
      ExecStart = "${camflip}/bin/camflip run";
      ExecStopPost = "${camflip}/bin/camflip reset";
      Restart = "always";
      RestartSec = 3;
      Nice = 5;
    };
  };

  my.menu."Devices" = [
    { label = "Camera: flip horizontally"; state = ''[ -e "$HOME/.config/camflip/on" ]'';
      run = "camflip on"; off = "camflip off"; }
    { label = "Camera: what's it doing?"; run = "camflip status"; mode = "term"; }
  ];
}
