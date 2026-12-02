# BeEF — the Browser Exploitation Framework, for AUTHORISED testing only.
#
# OFF by default (no mods/beef marker): turn it on with `mod on beef`, or
# modules.beef = true in settings.local.nix. It's a red-team tool — a browser
# you hook runs your commands, so only ever point it at browsers you own or
# have written permission to test (your lab, a CTF, a paid engagement).
#
# It runs in a container (Docker), off at boot, and listens only on this
# machine and your tailnet — the firewall never opens its port. Everything is
# driven by one command:
#
#   beef start / stop / status      run it; see the panel + hook URLs
#   beef passwd                      set the admin password
#   beef hook                        the hook URL + a <script> tag to paste
#   beef share / unshare            put the hook on a public https://…ts.net
#                                    link (Tailscale Funnel) and take it down
#
# The admin panel is http://127.0.0.1:3000/ui/panel (user "beef"). The config
# and password live in ~/.local/state/beef (so beef never needs sudo — you're
# in the docker group), never in git or the Nix store.
#
# "Forward a link to a domain": `beef share` uses Tailscale Funnel to expose
# the hook on your own https://<host>.<tailnet>.ts.net domain, and sets BeEF's
# public host so the hook.js it hands out points there. It refuses to share
# until you've set a real admin password, because the share reaches the panel
# too (login-protected).
{ pkgs, lib, ... }:
let
  s = import ../settings.nix;
  b = s.beef or { };
  image = b.image or "beefproject/beef:latest";
  configPath = b.configPath or "/beef/config.yaml";
  # settings can redirect the image/config without changing the script text
  beefWrapped = pkgs.runCommand "beef" { nativeBuildInputs = [ pkgs.makeWrapper ]; } ''
    makeWrapper ${pkgs.beef}/bin/beef $out/bin/beef \
      --set BEEF_IMAGE ${lib.escapeShellArg image} \
      --set BEEF_CONFIG_PATH ${lib.escapeShellArg configPath}
  '';
in
{
  virtualisation.docker.enable = true;
  virtualisation.docker.enableOnBoot = lib.mkDefault false;   # starts when you run beef, not at boot
  users.users.${s.username}.extraGroups = [ "docker" ];

  # nmap too: the first thing you reach for before hooking anything — find the
  # hosts and open ports on a network. (The fuller kit is the `osint` module.)
  my.packages = [ beefWrapped pkgs.nmap ];

  # The panel is a local web app: it shows in the menu's Self-hosted list and
  # `dash` once BeEF is running.
  my.selfhosted.BeEF = "http://127.0.0.1:3000/ui/panel";

  my.menu."Security" = [
    { label = "BeEF: running"; needs = "beef";
      state = "docker inspect -f '{{.State.Running}}' beef 2>/dev/null | grep -q true";
      run = "beef start"; off = "beef stop"; mode = "term"; }
    { label = "BeEF status + hook URL"; needs = "beef"; run = "beef"; mode = "term"; }
    { label = "BeEF: set admin password"; needs = "beef"; run = "beef passwd"; mode = "term"; }
    { label = "BeEF: share on a public link (Funnel)"; needs = "beef"; run = "beef share"; mode = "term"; }
    { label = "BeEF: take the public link down"; needs = "beef"; run = "beef unshare"; mode = "term"; }
    { label = "Open BeEF panel"; needs = "beef"; run = "http://127.0.0.1:3000/ui/panel"; mode = "url"; }
  ];

  # State (config + admin password) lives in the user's ~/.local/state/beef, so
  # `beef` needs no sudo and nothing can create it root-owned. No tmpfiles here.
}
