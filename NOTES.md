# MooreOS NOTES

Running log of decisions and open items. Newest first.

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-02
* **Decisions/Changes**: Added `pkg` (in-OS package search/install) and the `undercover` module (muted-look toggle). `pkg` (core.nix base tool, always on): `search` builds a cached nixpkgs index (`nix-env -f '<nixpkgs>' -qaP --meta --json` → jq TSV, `~/.cache/mooreos/pkgs.tsv`); `add` = `nix-env -iA` (instant, per-user, no rebuild); `keep` appends to `/etc/nixos/packages.local.list` (this machine, gitignored) and `keep -g` to `packages.list` (git-tracked, all machines). core.nix reads both lists (`readPkgList` → `lib.attrByPath` with tryEval, dotted paths OK) into `my.packages`; unknown names skipped with a `warnings` entry. `undercover on/off/toggle` (module off by default): forces Adwaita light GTK + Adwaita icons (saves/restores the real `gtk-3.0/settings.ini` + `xsettingsd.conf`, keeps font lines), `xsetroot -solid` flat desktop, and sb-privacy/sb-homelab print nothing when `undercover is-on` (guarded by `command -v undercover`). Lists live in `/etc/nixos` so keep/global writes use sudo.
* **Known Bugs/Gaps**: `pkg`/`undercover` eval + shellcheck + offline lifecycle test only, not on hardware. `pkg search` first run is slow (evaluates all nixpkgs) — index is cached after. `pkg keep` cleans up the duplicate per-user copy with `nix-env -e` only for top-level attrs (dotted paths just no-op). undercover doesn't hide the Security *menu category* (that needs the rebuild/settings path, not runtime) and doesn't touch a live wallpaper service beyond a best-effort restart. Kali-undercover Windows-*look* is explicitly not attempted (bare dwm can't); this is the muted-look version the user approved.
<!-- MEMORY_UPDATE_END -->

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
