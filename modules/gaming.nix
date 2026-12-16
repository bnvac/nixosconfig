# Steam (native) + Proton-GE, Minecraft (Prism Launcher + Lunar Client), game tooling.
#
# Steam is the nixpkgs build (not Flatpak): 32-bit graphics, controller rules
# and the larger memory-map limit some games need come with programs.steam.
# On top of that:
#   - Steam Play is switched on for every title at login (steam-setup), so
#     Windows-only games — and Wallpaper Engine — install and run directly.
#   - Proton-GE is in each game's compatibility dropdown.
#   - gamemode + gamescope (and a "Steam Big Picture" session at the login
#     screen) for smoother frame pacing; Remote Play and LAN game transfers
#     are let through the firewall.
#   - NTSYNC is loaded: newer Proton (10+, GE) uses it for faster, more
#     Windows-accurate syncing — fewer stutters and hangs in some games.
#   - Roblox (`roblox`): through Sober, which runs Roblox's Android build.
#     Real (Windows) Roblox can't run on Linux: its Hyperion anti-cheat
#     refuses Wine/Proton. Sober is Flatpak-only, so the first `roblox`
#     installs it from Flathub (a few hundred MB, once), then it just starts.
#     It's the mobile client: games that block mobile players won't show.
#   - Xbox controllers work over Bluetooth (xpadneo: proper buttons, rumble,
#     battery) and with the Xbox Wireless Adapter dongle (xone).
{ config, pkgs, lib, ... }:
let
  # `steam` itself: starts the real Steam and, when it crashes while
  # starting (a known NixOS problem), fixes the usual cause and tries again.
  # See pkgs/scripts/steam-launch.sh. It wins over the plain `steam` command
  # (hiPrio), so the app menu and a terminal both use it.
  steamLaunch = pkgs.writeShellApplication {
    name = "steam";
    runtimeInputs = with pkgs; [ procps coreutils gnugrep libnotify systemd ];
    runtimeEnv.NIX2_REAL_STEAM = "${config.programs.steam.package}/bin/steam";
    text = builtins.readFile ../pkgs/scripts/steam-launch.sh;
  };
  steamFix = pkgs.writeShellScriptBin "steam-fix" ''
    case "''${1:-}" in
      --gpu) shift; exec ${steamLaunch}/bin/steam --nix2-gpu "$@" ;;
      *) exec ${steamLaunch}/bin/steam --nix2-fix "$@" ;;
    esac
  '';
  sober = "org.vinegarhq.Sober";
  roblox = pkgs.writeShellApplication {
    name = "roblox";
    runtimeInputs = with pkgs; [ flatpak libnotify coreutils ];
    text = ''
      installed() { flatpak info ${sober} >/dev/null 2>&1; }
      say() { if [ -t 1 ]; then echo "$1: $2"; else notify-send -a Roblox -i applications-games "$1" "$2" || true; fi; }
      get() {
        flatpak remote-add --user --if-not-exists flathub ${../pkgs/flathub.flatpakrepo}
        if installed; then
          flatpak update --noninteractive -y ${sober}
        else
          say "Installing Roblox" "Downloading Sober from Flathub (first time only, a few minutes)…"
          flatpak install --user --noninteractive -y flathub ${sober} \
            || { say "Roblox didn't install" "Run 'roblox --update' in a terminal to see why."; exit 1; }
        fi
      }
      case "''${1:-}" in
        --update|--install) get; exit 0 ;;
      esac
      installed || get
      exec flatpak run ${sober} "$@"
    '';
  };
in
{
  # Sober comes from Flathub (also on without the platform module).
  services.flatpak.enable = true;
  # roblox:// links from the website ("Play") open in Sober.
  xdg.mime.defaultApplications = {
    "x-scheme-handler/roblox" = "${sober}.desktop";
    "x-scheme-handler/roblox-player" = "${sober}.desktop";
  };

  programs.steam = {
    enable = true;
    protontricks.enable = true;
    extraCompatPackages = [ pkgs.proton-ge-bin ];   # GE in the compat dropdown
    remotePlay.openFirewall = true;
    localNetworkGameTransfers.openFirewall = true;
    gamescopeSession.enable = true;
  };
  # No capSysNice: it swaps gamescope for a privileged wrapper, which Steam's
  # sandbox can't start — "gamescope %command%" in a game's launch options
  # then just fails. Plain gamescope works everywhere.
  programs.gamescope.enable = true;
  programs.gamemode.enable = true;
  # When a game starts (gamemode sets the CPU to performance itself):
  # notifications wait and the live wallpaper freezes, so the
  # GPU is all the game's. Everything comes back as it was when you quit.
  # Steam: add `gamemoderun %command%` to a game's launch options.
  programs.gamemode.settings.custom = {
    start = "${pkgs.nix2}/bin/menu game start";
    end = "${pkgs.nix2}/bin/menu game end";
  };
  # /dev/ntsync (built into the zen kernel; the kernel makes it usable by
  # everyone). Only asked for on kernels that have it (6.14+).
  boot.kernelModules = lib.mkIf (lib.versionAtLeast config.boot.kernelPackages.kernel.version "6.14") [ "ntsync" ];
  hardware.xpadneo.enable = true;             # Xbox controllers over Bluetooth
  hardware.xone.enable = true;                # Xbox Wireless Adapter + wired Xbox controllers

  # Steam Play for all titles (only while Steam is closed; keeps a backup,
  # never overrides a tool you already chose). `steam-setup` runs it by hand.
  systemd.user.services.steam-setup = {
    description = "Turn on Steam Play (Proton) for all titles";
    wantedBy = [ "default.target" ];
    path = [ pkgs.procps ];
    serviceConfig = { Type = "oneshot"; ExecStart = "${pkgs.steam-setup}/bin/steam-setup"; };
  };

  my.menu."Games" = [
    { label = "Steam"; run = "steam"; }
    { label = "Minecraft (Prism Launcher)"; run = "prismlauncher"; }
    { label = "Minecraft (Lunar Client: PvP, FPS boost, cosmetics)"; run = "lunarclient"; }
    { label = "Roblox (Sober)"; run = "roblox"; }
  ];
  my.menu."Games/Fix & setup" = [
    { label = "Steam won't start? Fix it"; run = "steam-fix"; mode = "term"; }
    { label = "Steam: play Windows games (Steam Play setup)"; run = "steam-setup"; mode = "term"; }
    { label = "Proton versions (ProtonUp-Qt)"; run = "protonup-qt"; }
    { label = "Roblox: install / update Sober"; run = "roblox --update"; mode = "term"; }
  ];

  environment.systemPackages = [ (lib.hiPrio steamLaunch) steamFix roblox ];
  my.packages = with pkgs; [
    steam-setup
    protonup-qt mangohud winetricks steam-run
    # Minecraft:
    #  - Prism Launcher: every version, Fabric/Forge/NeoForge/Quilt, modpacks
    #    from Modrinth and CurseForge, Microsoft login. Brings its own Java
    #    25/21/17/8, so any Minecraft version runs with no setup.
    #  - Lunar Client: the PvP/performance client (FPS boost, built-in mods,
    #    cosmetics). It downloads its own Java on first start.
    prismlauncher lunar-client
    temurin-bin jdk8                       # plain Java, for servers and other tools
  ];
}
