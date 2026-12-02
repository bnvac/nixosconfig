# MooreOS NOTES

Running log of decisions and open items. Newest first.

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-02
* **Decisions/Changes**: Added panic key (Super+Alt+Esc, menu → Security), `encrypteddns` module, and `firejail` module. Panic (`pkgs/scripts/panic.sh`, always on desktop, not a module) is best-effort/guarded: beef unshare+stop, `tailscale funnel reset`, `ghost on`, wipe clipboard+history, usbguard block new devices, then `exec lock`. Keybind compiled into dwm via `larbs-extra-keys.h`. `encrypteddns`: systemd-resolved as NM's DNS backend over DoT; on 26.05 the resolved config moved to `services.resolved.settings.Resolve` (`DNSOverTLS`/`FallbackDNS`/`DNS`/`Domains`), the old `dnsovertls`/`fallbackDns`/`extraConfig` are renamed/removed. `firejail`: `programs.firejail.wrappedBinaries` (profile omitted → auto-detect by binary name); `settings.firejail.apps` wraps known apps, unknown ones emit a `warnings` entry.
* **Known Bugs/Gaps**: Panic/encrypteddns/firejail eval + shellcheck only, untested on hardware. firejail + brave/chromium may fight the browser's own sandbox (left out of the default wrap list). Strict DoT can stall on captive portals. OpenSnitch (pause-on-lock) still deferred. Kali-undercover Windows-look disguise not built (dwm can't mimic a Windows shell, a theme/icon/wallpaper toggle is the realistic version, awaiting the go-ahead).
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-02
* **Decisions/Changes**: Added `ghost` module (off by default): `ghost on/off/status/mac` flips a random MAC on all wifi/ethernet connections, stops sending the hostname over DHCP, and uses IPv6 privacy addressing, all via nmcli (no sudo). 👻 shows in the status bar (`ghost is-on`). `scanRandMacAddress` on by default (safe). Pairs with `beef share` (Funnel) to hide BeEF hosting from the LAN. Also added `nmap` to the `beef` module.
* **Known Bugs/Gaps**: Random MAC can trip captive portals / MAC-whitelisted networks, so ghost is a toggle, not a default. A network joined while ghosted needs `ghost on` re-run so the new profile gets a random MAC. Untested on hardware: MAC actually changes on reconnect, and the status-bar glyph.
<!-- MEMORY_UPDATE_END -->
