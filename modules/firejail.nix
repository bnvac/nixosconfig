# firejail — sandbox risky apps: a seccomp + filesystem jail so a compromised
# browser or chat app can't read your whole home directory or spawn anything.
#
# OFF by default (no mods/firejail marker): `mod on firejail`.
#
# Two ways to use it:
#   firejail APP      run any app sandboxed, once (firejail auto-picks its
#                     profile). `box APP` is a shorter alias.
#   settings.firejail.apps = [ "discord" "vesktop" ];
#                     make those apps ALWAYS start sandboxed (a wrapper of the
#                     same name, first on PATH). Electron chat apps sandbox
#                     cleanly; browsers (brave/chromium) are fussier because of
#                     their own sandbox, so add them only if they still work.
{ pkgs, lib, ... }:
let
  s = import ../settings.nix;
  apps = (s.firejail or { }).apps or [ ];
  # Known apps we can wrap transparently (name -> the real binary).
  bin = {
    brave = "${pkgs.brave}/bin/brave";
    chromium = "${pkgs.chromium}/bin/chromium";
    discord = "${pkgs.discord}/bin/discord";
    vesktop = "${pkgs.vesktop}/bin/vesktop";
    signal-desktop = "${pkgs.signal-desktop}/bin/signal-desktop";
    thunderbird = "${pkgs.thunderbird}/bin/thunderbird";
  };
  known = lib.filter (a: bin ? ${a}) apps;
  unknown = lib.filter (a: !(bin ? ${a})) apps;
  box = pkgs.writeShellScriptBin "box" ''exec ${pkgs.firejail}/bin/firejail "$@"'';
in
{
  warnings = lib.optional (unknown != [ ])
    "firejail: no built-in wrapper for ${lib.concatStringsSep ", " unknown} (run it with `firejail <app>` instead, or it must be one of ${lib.concatStringsSep ", " (lib.attrNames bin)}).";

  programs.firejail.enable = true;
  programs.firejail.wrappedBinaries = lib.genAttrs known (a: {
    executable = bin.${a};   # firejail auto-picks the profile from the binary name
  });

  my.packages = [ box ];

  my.menu."Security" = [
    { label = "Run an app sandboxed…"; run = ''a=$(dmenu_path | dmenu -p "Sandbox (firejail):") && exec firejail $a''; }
  ];
}
