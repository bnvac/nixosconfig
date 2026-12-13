# Monero — your everyday money: wallets, swaps, your own node.
#
# Wallets (all keep your keys on this machine; write the 25-word seed down on
# paper the first time — it's the only way back into a wallet):
#   Feather        the everyday wallet: light, quick, Tor built in, hardware
#                  wallets, coin control. monero: links open in it.
#   Monero GUI     the official wallet (also runs a local node if you like).
#   monero-wallet-cli / monerod    the command-line wallet and node.
#
# Swaps:
#   eigenwallet    trustless BTC ⇄ XMR atomic swaps in a window (the
#                  UnstoppableSwap successor): no account, no custodian —
#                  either the swap completes or both sides get their coins back.
#   Other coins: swap to BTC first, or use a no-KYC aggregator in Tor Browser.
#
# Helpers:
#   xmr                 price of 1 XMR in your currency (settings monero.fiat)
#   xmr 0.25 / xmr usd 40   convert either way
#   xmr node            your node's sync status
#
# Your own node (settings monero.node = true; best on the desktop): monerod,
# pruned (~100 GB instead of ~250 GB; the first sync takes a day or more).
# Wallets on THIS machine use 127.0.0.1:18081; your other machines can use it
# over the tailnet at <this host>:18089 (restricted RPC: wallet use only, not
# reachable outside your tailnet). Where it keeps the chain: monero.dataDir.
#
# Hardware wallets (Ledger, Trezor) work: their udev rules are in.
#
#   settings.local.nix:  monero = { node = true; fiat = "eur"; dataDir = "/mnt/big/monero"; };
{ config, pkgs, lib, ... }:
let
  s = import ../settings.nix;
  m = s.monero or { };
  node = m.node or false;
  fiat = m.fiat or "usd";
  dataDir = m.dataDir or "/var/lib/monero";

  xmr = pkgs.writeShellApplication {
    name = "xmr";
    runtimeInputs = with pkgs; [ curl jq gawk gnused coreutils ];
    text = ''
      export XMR_FIAT=''${XMR_FIAT:-${fiat}}
    '' + builtins.readFile ../pkgs/scripts/xmr.sh;
  };
in
{
  my.packages = with pkgs; [ feather monero-gui monero-cli eigenwallet xmr ];

  services.udev.packages = with pkgs; [ ledger-udev-rules trezor-udev-rules ];
  users.groups.plugdev = { };               # the rules grant hardware wallets to plugdev (you're in it)

  # monero: links (payment requests, "Pay with Monero" buttons) open in Feather.
  xdg.mime.defaultApplications."x-scheme-handler/monero" = "feather.desktop";

  services.monero = lib.mkIf node {
    enable = true;
    inherit dataDir;
    prune = true;
    rpc = { address = "127.0.0.1"; port = 18081; restricted = false; };   # this machine: full RPC
    limits.threads = 2;
    # Restricted RPC for your other machines' wallets, on the tailnet only (firewall below).
    extraConfig = ''
      rpc-restricted-bind-ip=0.0.0.0
      rpc-restricted-bind-port=18089
      confirm-external-bind=1
      no-igd=1
    '';
  };
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = lib.mkIf node [ 18089 ];
  # Peers find you on 18080 only if you open it yourself; outgoing-only is fine.
  systemd.services.monero.serviceConfig = lib.mkIf node { Nice = 10; IOSchedulingClass = "idle"; };

  my.menu."Money" = [
    { label = "Feather wallet"; run = "feather"; }
    { label = "Monero GUI wallet (official)"; run = "monero-wallet-gui"; }
    { label = "Swap BTC ⇄ XMR (eigenwallet)"; run = "unstoppableswap-gui-rs"; }
    { label = "XMR price"; run = "xmr"; mode = "term"; }
  ] ++ lib.optional node
    { label = "My Monero node: status"; run = "xmr node"; mode = "term"; };
}
