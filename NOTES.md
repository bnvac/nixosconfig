# MooreOS NOTES

Running log of decisions and open items. Newest first.

## AI / cyber classification (for model routing)

So non-cyber work stays on the flagship model and isn't pulled toward the
safety model. Default: borderline privacy/defensive tools count as GENERAL
(maximises what stays on the flagship). Ben can move any item between columns
anytime.

* **Cyber (security tooling):** `beef`, `ghost`, `panic`, `osint`, `nmap`.
* **General (everything else), incl. borderline privacy/defensive:** `firejail`,
  `undercover`, `encrypteddns`, `secrets`, `vpn`/`tunnel`, and all the
  system/desktop/files/sync commands (`mod`, `rebuild`, `pkg`, `menu`,
  `wallpapers`, `rice`, `backup`, `tidy`, `site-push`, `neb-*`, etc.).

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-07 (b)
* **Decisions/Changes**: fastfetch spin much slower + smoother: 72 frames (5 deg each) at 0.15s = ~11s per turn (was 36 x 0.10 = 3.6s); `FASTFETCH_SPIN_DELAY` overrides. CachyOS kernel is NOT in nixpkgs 26.05 (only via third-party flakes; repo is channels/no-flakes), so took its real CPU win instead: `settings.cpuScheduler = "lavd"|"bpfland"|"none"` -> `services.scx` sched-ext scheduler on our kernel (watchdog auto-reverts on failure); default none. Added `kernel = "xanmod"` option. `nix2-pull` now warns if /etc/nixos tracks a branch other than the remote's default (suspected reason fixes like undercover/fastfetch "do nothing" on the machine).
* **Known Bugs/Gaps**: Not hardware-tested. Need Ben to confirm `git -C /etc/nixos status -sb` shows the default branch. CachyOS's x86-64-v3 package builds are not reproducible here without rebuilding the world.
<!-- MEMORY_UPDATE_END -->
<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-07
* **Decisions/Changes**: Found the REAL undercover bug after three cosmetic fixes. The "on" marker lived in `~/.local/state/undercover/on` (persistent), and `turn_on` early-returned `"already on"` if it existed — so the *first* `undercover on` applied the look and wrote the marker, and every `on` after that (and the menu toggle, which then only offered `off`) was a permanent no-op, even across reboots where X had already repainted the real desktop. Exactly the "worked once, then nothing ever" symptom. Fix: (1) moved the marker to `$XDG_RUNTIME_DIR/undercover.on` (cleared every boot, so it tracks reality, since the look itself never survives a reboot); (2) made `turn_on` idempotent — dropped the early-return, re-applies the look every run, but snapshots the REAL gtk/xsettingsd/dconf/wallpaper only on the first off→on (`first` guard) so a repeat `on` can't save undercover's own light values as the "originals". Saved snapshots stay in `$XDG_STATE_HOME` so `off` always restores. Stub-tested on/on/off: 2nd `on` keeps the real Dracula backup intact, `off` restores it; neutral wallpaper paints on each `on`. shellcheck + eval (module on) clean. Reaffirmed: undercover is an APPEARANCE feature, classified GENERAL, not cyber.
* **Known Bugs/Gaps**: Still not hardware-tested (no X here). To get the fix on the machine: `menu update` (pulls + rebuilds), then `undercover on`. If anything's still off, `undercover doctor` prints every precondition + does a live test-paint. One behaviour change to be aware of: undercover no longer auto-persists across a reboot (it never actually did visually; now the status bar agrees). If Ben wants it to re-apply on login, that's a separate autostart hook.
<!-- MEMORY_UPDATE_END -->
### Update: 2026-12-06
* **Decisions/Changes**: fastfetch spinner slowed (0.04s -> 0.10s/frame). usbmuxd stop hang fixed with `TimeoutStopSec=5s` (it ignored SIGTERM and stalled shutdown ~4 min). `pkg` reworked from a dmenu bar into a full fzf TUI (type to search live, pick, choose keep-global/keep-local/install-now); deps dmenu -> fzf. Added `vscode` (MS build, unfree already allowed) to devtools base; VSCodium stays in devExtras. Produced the full custom-command inventory and an AI cyber/general split (above); Ben didn't pick the borderline items, so they default to general.
* **Known Bugs/Gaps**: cyber/general split is a doc convention for routing, not enforced anywhere. pkg TUI not hardware-tested (shellcheck + eval only); fzf is a core dep so it's present. usbmuxd 5s timeout assumes the hang is the stop job (the classic cause); if shutdown still stalls, the culprit is a different unit and we'd check `systemd-analyze blame`/the shutdown log.
<!-- MEMORY_UPDATE_END -->
### Update: 2026-12-03
* **Decisions/Changes**: undercover wallpaper still not showing (theme flipped, wallpaper didn't). Real cause: the whole wallpaper block was gated behind `&& have setbg`, and it painted the `~/.local/share/bg` symlink rather than the image. Decoupled it: `paint IMG` now paints the given image directly with `xwallpaper` (the only step that redraws; needs only DISPLAY + xwallpaper), and `setbg` is best-effort persistence only. Added `undercover doctor` that prints every precondition (DISPLAY, setbg/xwallpaper/dconf presence, image exists, current bg, fit, xsettingsd, live service) and does a live test-paint. Verified the undercover-wallpaper derivation builds a valid 3840x2160 PNG, and stub-tested that paint fires with setbg absent.
* **Known Bugs/Gaps**: If it STILL doesn't change on hardware, `undercover doctor` output will say why (most likely DISPLAY unset in the invocation context, or xwallpaper not reaching the session). Repo default branch is `claude/nixos-config-samadams-5g7hbe` (= my PR base), so merged fixes reach the machine via `menu update`/rebuild.
<!-- MEMORY_UPDATE_END -->
### Update: 2026-12-03
* **Decisions/Changes**: Fixed undercover wallpaper for real. Symptom: enabling it only flipped the browser to light mode, wallpaper never changed. Cause: `setbg` only STORES the wallpaper (symlinks `~/.local/share/bg`); it's a following `xwallpaper --<fit> ~/.local/share/bg` call that actually repaints (that's why the picker and displays-refresh always pair them). undercover called `setbg` alone. Added a `paint_wallpaper` helper (reads `~/.config/wallpapers/fit`, defaults zoom) run after setbg in both on/off; added `xwallpaper` to deps. Verified with a stub-PATH test: on → setbg neutral + xwallpaper; off → setbg prev + xwallpaper, bg symlink restored.
* **Known Bugs/Gaps**: Still not run on real hardware, but the repaint path now matches the proven picker/displays-refresh sequence exactly.
<!-- MEMORY_UPDATE_END -->
### Update: 2026-12-03
* **Decisions/Changes**: Removed live snow (xsnow) entirely, it was heavy on CPU/RAM. Dropped `snow` pkg + `scripts/snow.sh`, `liveSnow` setting + setup.sh migration key, autostart/menu/displays-refresh/wallpaper-GUI hooks. Left the dwm `isbackground` Xsnow branch (dead, shares the heredoc with the live-wallpaper handling, zero runtime cost) and the nix2 Rust `game.rs` snow calls (only fire if an xsnow process exists, which never happens now). **Fixed undercover**: the old version painted the desktop with `xsetroot -solid`, which draws on the X root and is hidden by picom (same reason this repo runs the live wallpaper as a window, not on root), so nothing showed. Now it sets a real neutral wallpaper (`pkgs.undercover-wallpaper`, an imagemagick gradient at `/etc/undercover/wallpaper.png`) via `setbg`, saves/restores the previous wallpaper + any live-wallpaper service, and mirrors the light theme into dconf as well as xsettingsd (save/restore). **RAM/perf**: zram set to zstd; sysctl tuned for zram (`vm.swappiness=180`, `vm.page-cluster=0`, watermark_boost=0, watermark_scale=125); systemd-boot `editor=false`.
* **Known Bugs/Gaps**: undercover wallpaper/dconf path not hardware-tested (eval + no-X lifecycle only); if undercover "didn't work" before, it also needs `mod on undercover` + rebuild so the `undercover` command exists. Architecture audit of the overlay/module wiring: sound (sh = writeShellApplication with runtimeInputs + shellcheck; py = writeScriptBin with python3 -I isolation; modules → my.packages → systemPackages minus removePackages). Secure Boot still outstanding (needs lanzaboote, which forces systemd-boot over the default GRUB, plus a pinned external input and hardware enrollment that can't be verified in-container).
<!-- MEMORY_UPDATE_END -->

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
