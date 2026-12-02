# encrypteddns — DNS over TLS, so your lookups aren't readable on the local
# network (the wifi, the router, the ISP's resolver).
#
# OFF by default (no mods/encrypteddns marker): `mod on encrypteddns`.
#
# How it works: systemd-resolved becomes NetworkManager's DNS backend and talks
# DNS-over-TLS to a privacy resolver (Quad9 by default). This also gives clean
# split-DNS with Tailscale (tailnet names still resolve through Tailscale).
#
# Two modes (settings.dns.strict):
#   false (default) — opportunistic: encrypt when the resolver supports it, fall
#     back to plaintext rather than lose DNS. Never breaks a network, including
#     captive-portal wifi. Safe to leave on everywhere.
#   true — strict: force every lookup through the chosen resolver over TLS. The
#     strongest privacy, but a captive-portal or internal-only-DNS network can
#     stop resolving until you sign in or turn it off.
#
# settings.dns = { provider = "quad9"; strict = false; };
#   provider: quad9 | cloudflare | mullvad | adguard  (or set dns.servers yourself)
{ lib, ... }:
let
  s = import ../settings.nix;
  d = s.dns or { };
  provider = d.provider or "quad9";
  known = {
    quad9      = [ "9.9.9.9#dns.quad9.net" "149.112.112.112#dns.quad9.net" "2620:fe::fe#dns.quad9.net" ];
    cloudflare = [ "1.1.1.1#cloudflare-dns.com" "1.0.0.1#cloudflare-dns.com" "2606:4700:4700::1111#cloudflare-dns.com" ];
    mullvad    = [ "194.242.2.2#dns.mullvad.net" "2a07:e340::2#dns.mullvad.net" ];
    adguard    = [ "94.140.14.14#dns.adguard-dns.com" "94.140.15.15#dns.adguard-dns.com" ];
  };
  servers = d.servers or (known.${provider} or known.quad9);
  strict = d.strict or false;
in
{
  services.resolved = {
    enable = true;
    settings.Resolve = {
      DNSOverTLS = if strict then "true" else "opportunistic";
      # The encrypted resolver. In strict mode it's the DNS for everything
      # (Domains ~.), so no plaintext lookups leak; otherwise it's the fallback.
      FallbackDNS = servers;
    } // lib.optionalAttrs strict {
      DNS = servers;
      Domains = [ "~." ];
    };
  };
  # Hand DNS to resolved so DoT actually applies (and Tailscale split-DNS works).
  networking.networkmanager.dns = "systemd-resolved";
}
