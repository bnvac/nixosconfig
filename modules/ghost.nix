# ghost — go dark on the local network (random MAC, no hostname leak).
#
# OFF by default (no mods/ghost marker): `mod on ghost`, or modules.ghost = true.
# It's a toggle you flip when you want to be unidentifiable, not a permanent
# setting — a random MAC can trip captive portals and MAC-whitelisted networks,
# and plain wifi keeps working whether it's on or off.
#
# Turn it on from menu → Network & privacy → Ghost mode, or `ghost on`. See the
# head of pkgs/scripts/ghost.sh for what it changes and how it pairs with
# `beef share` to hide BeEF hosting from the local network.
{ pkgs, ... }:
{
  my.packages = [ pkgs.ghost pkgs.macchanger ];

  # Randomise the MAC used while SCANNING for networks (safe, doesn't affect
  # which MAC you associate with) — a free privacy win that never breaks a
  # connection. The connection MAC only randomises when ghost mode is on.
  networking.networkmanager.wifi.scanRandMacAddress = true;

  my.menu."Network & privacy" = [
    { label = "Ghost mode (random MAC, hide hostname)"; needs = "ghost";
      state = "ghost is-on"; run = "ghost on"; off = "ghost off"; mode = "term"; }
    { label = "New random MAC now"; needs = "ghost"; run = "ghost mac"; mode = "term"; }
  ];
}
