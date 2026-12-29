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
### Update: 2026-12-29 (switch warnings, Discord)
* **Decisions/Changes**: Every `tunnel` switch (and `vpn on/off`) lists affected open apps/window titles and asks; `tunnel -y` skips.
* **Known Bugs/Gaps**: Not run on the machine. Browser warning sees only each window's front tab. Discord crashes (SIGTRAP) and something flooding its IPC socket: cause unknown.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-27 (Transmission)
* **Decisions/Changes**: Root cause from `live`: `<dataDir>/torrents/.incomplete` missing (status 226/NAMESPACE). Nothing starts nixpkgs' `transmission-setup`, so tmpfiles now makes the folder.
* **Known Bugs/Gaps**: Fix not yet confirmed on `live`.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-26 (music, one model folder)
* **Decisions/Changes**: User chose Jellyfin for music: `<dataDir>/media/Music` + Music library. model-share also exports every Ollama model as `<models>/gguf/<name>/<name>.gguf` (LM Studio sees it as `ollama`).
* **Known Bugs/Gaps**: Not run on NixOS. Transmission cause unknown (needs its journal).
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-26 (live is both desktop and server; VPN services fix)
* **Decisions/Changes**: The user has ONE machine, `live`: aiFrom now defaults to "local". Unsloth Studio is on 8890 (8888 is SearXNG), always on, on the Lab page. torrent-netns used bare `sh` (not on a unit's PATH), which left every VPN-side service stopped; fixed and covered by `ci/test_netns_unit.sh`.
* **Known Bugs/Gaps**: Transmission was already down before this bug; needs its journal. Studio's install under a user service is untested on NixOS.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-26 (Unsloth shared, one store, downloads from BenOS)
* **Decisions/Changes**: Ollama runs as a fixed user so Unsloth Studio can read its store (OLLAMA_MODELS). Desktop user service shares Studio on tailscale0:8888 with `--disable-tools`. The runner accepts `pull_model` commands from BenOS and downloads in a thread. homelab.chat stays on by default.
* **Known Bugs/Gaps**: Not run on NixOS: the /var/lib/private/ollama migration, Studio user service, Studio listing Ollama models.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-26 (models on the desktop)
* **Decisions/Changes**: The server runs no models: `homelab-ai-link` forwards 127.0.0.1:11434 to the desktop's Ollama over Tailscale (`homelab.aiFrom`, default "auto"). Desktops with `ai` open 11434 on tailscale0.
* **Known Bugs/Gaps**: Not run on NixOS. AI on the server is unavailable while the desktop is off or asleep.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-26
* **Decisions/Changes**: `homelab.chat` now defaults to true (still needs `benos.url` and the ai module).
* **Known Bugs/Gaps**: Model sharing is between apps on one machine only; desktop models don't reach the server.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-25
* **Decisions/Changes**: media-setup needs no clicks even if Jellyfin already has the user's own account: it inserts an API key into jellyfin.db, adds a hidden "homelab" admin for Seerr and makes the user's admins Seerr admins. It now waits for Jellyfin to finish starting (a 503 while booting could skip the setup wizard).
* **Known Bugs/Gaps**: Not run on `live`. Prowlarr search sources are still the user's to add.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-24 (server chat and Tunnels)
* **Decisions/Changes**: `homelab.chat = true` runs `pkgs/scripts/server-chat.py` (BenOS chat: fixed actions, approval for restart/download) and `homelab-routes.py` (per-user policy routing into the VPN namespace for Jellyfin, Immich, Nextcloud, Gitea, FreshRSS). `benos-agent.mjs` is now vendored in pkgs/scripts (keep in step with BenOS); it used to be downloaded from BenOS and run.
* **Known Bugs/Gaps**: Not run on NixOS: systemd units, polkit, netns NAT with the firewall, IPv6 rules. Small local models are weak at diagnosis. SearXNG/AI reading are fixed on VPN (design said switchable).
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-24
* **Decisions/Changes**: With the torrent VPN on, SearXNG runs inside it and Open WebUI searches via SearXNG and reads pages through tinyproxy in the namespace; IPAddressDeny stops it going round (`homelab.searchVpn = false` to opt out). Transmission now restarts with the namespace.
* **Known Bugs/Gaps**: Not run on a machine. Engines may CAPTCHA VPN addresses. Hostname lookups by Open WebUI itself may still use normal DNS. Without a VPN config, search is off. Transmission's down cause unconfirmed.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-24
* **Decisions/Changes**: `ai` module adds `agent-git` (GitHub + Gitea for Claude Code and OpenCode via MCP; tokens stay in gh/tea), `claude-local` (Claude Code on an Ollama model), `opencode` (local models listed), `t3` (installs npm `t3` on first run). Ollama context now 32768 (`ai.contextLength`).
* **Known Bugs/Gaps**: Not run with a real local model, a real GitHub sign-in, or on NixOS. Small local models are weak at tool use; 65536 context is better if VRAM allows.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-24
* **Decisions/Changes**: New `homelab-media-setup` (pkgs/scripts/media-setup.sh): makes the Jellyfin account and Films/Shows libraries, adds the Jellyfin notification to Radarr/Sonarr, signs Seerr in and adds both. `homelab dns` (tailnet-dns.sh) sets the tailnet's nameserver to this Pi-hole with override, via a Tailscale API token typed once. MooreOS clients now run `--accept-dns=true` (off: `tailscaleDns = false`); dns-guard still falls back.
* **Known Bugs/Gaps**: `homelab dns` only stub-tested: the Tailscale request shape is unconfirmed; manual fallback is printed. Prowlarr indexers are still added by hand. A Jellyfin the user already set up is left alone (needs an API key file).
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-24
* **Decisions/Changes**: New `model-share` timer (shared/ollama.nix, pkgs/scripts/model-share.py): GGUFs from Unsloth Studio, LM Studio, the HF cache and ~/Downloads are registered in Ollama (hard link on the same disk, copy across disks), so Open WebUI lists them; `ai-models share` runs it now; off with `ai.shareModels = false`. Radarr, Sonarr and Prowlarr now run inside the torrent VPN namespace (PrivateUsers forced off), with socket proxies for their web pages; no VPN config means they don't run.
* **Known Bugs/Gaps**: One direction only (studio → Ollama). Model sharing tested against real Ollama; the namespace setup is only built/evaluated, not run. "AI studio" was taken to mean Unsloth Studio. Chat templates for imported GGUFs are Ollama's best guess. Seerr's TMDB lookups stay on the normal connection.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-24
* **Decisions/Changes**: The user's server is `live` running the MooreOS `homelab` module (not the nixserver repo). Added to homelab: Radarr, Sonarr, Prowlarr (`homelab.arr`) and Seerr (`homelab.seerr`), wired by `homelab-arr-setup` (logins, library folders, Transmission, Prowlarr apps); Open WebUI on the tailnet at ai.home.arpa (`homelab.ai`, shared/open-webui.nix); torrent VPN config is picked up from ~/Downloads or ~/Sync/vpn, or `homelab vpn use FILE`. Transmission umask 002 so hardlinks work.
* **Known Bugs/Gaps**: Not yet run on `live`; Transmission/Torrent VPN tiles being down is presumed to be the missing /etc/homelab/protonvpn.conf (need `homelab vpn`). Indexers and Seerr sign-in are manual. Prowlarr searches over the normal connection, not the VPN. Open WebUI has no login. Open, user's call: keep Immich, notes app (Obsidian+Syncthing suggested; SilverBullet needs HTTPS), what "NOCA" means. nixserver repo appears unused.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-16
* **Decisions/Changes**: New `radio` module (ON by default) for handheld ham radios; the user has a TIDRADIO. A udev rule matches programming-cable chips (CH340/Prolific/FTDI/CP210x) and the AIOC, makes `/dev/radio`, and starts the user unit `radio-plugged@%k` via SYSTEMD_USER_WANTS. That shows a notification with actions: CHIRP, plus Direwolf/QSSTV for the AIOC. RTL-SDR plug-ins get their own pop-up. `radio` = dmenu picker; `radio status` (which port to pick in CHIRP), `call`, `aprs` (writes a Direwolf config for the AIOC with PTT CM108), `quiet` (silences plain-cable pop-ups, since Arduinos share the chips). Apps: chirp, direwolf, qsstv, gpredict, gqrx, sdrpp, rtl-sdr, xastir.
* **Known Bugs/Gaps**: Tested only against a fake sysfs with stub notify/launch, never with a real cable or real udev. Not yet confirmed: SYSTEMD_USER_WANTS firing, whether dunst's action UI suits the user (middle-click or Ctrl+Shift+.), and the AIOC's ALSA card name (`AllInOneCable`). No HF/CAT tools (wsjtx/fldigi/rigctld) on purpose; the TIDRADIO has no CAT port.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-16
* **Decisions/Changes**: Added Roblox to the gaming module through Sober (org.vinegarhq.Sober, Flatpak-only; nixpkgs has no package). The `roblox` command installs it per-user from Flathub on first run, then runs it; `roblox --update` updates it. roblox:// links open in Sober. Menu: Games → Roblox, plus Fix & setup → install/update. `roblox` is in the VPN module's games class. Native Roblox is impossible: Hyperion blocks Wine/Proton.
* **Known Bugs/Gaps**: Sober is the mobile client, so games that block mobile players don't appear. The gaming module must be on (`mod on gaming`). Not run against real Flathub here (launcher tested with a stub).
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-15
* **Decisions/Changes**: Fixed a feedback loop in sentry's failed-password watcher. It read the whole journal and echoed `auth: <line>` to its own log, then matched that echo again, so notifications became "auth: auth: auth: …" without end. It now reads only syslog facilities auth/authpriv (4/10), ignores `auth: ` lines, and shows at most one notification every 15 s, replacing the previous one in place.
* **Known Bugs/Gaps**: Fresh containers need the Tieline tarball seeded before the system evaluates (`git archive` of osintproject@b8c4c72 → `nix-store --add-fixed --recursive sha256 <dir named source>`); otherwise GitHub returns 403. `live`'s switch exit 4 is still unexplained.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-14
* **Decisions/Changes**: `tunnel launch` and `via clear` give systemd-run an explicit unique scope name (tunnel-<kind>-<app>-<pid>-<random>.scope), so a launcher re-running itself in one process can't hit "Failed to start transient scope unit … already loaded" (systemd's default name is run-p<PID>-i<pidfd inode>).
* **Known Bugs/Gaps**: The chromium error was reported again after PR #53; it's unconfirmed whether the machine had rebuilt yet. If it recurs, get `head -3 /etc/tunnel/bin/chromium`, `type -a chromium`, `bash -x /etc/tunnel/bin/chromium 2>&1 | head -40`.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-14
* **Decisions/Changes**: vpn-auto is slower to call a network "blocks VPNs": giveUpSeconds 10→30, new `vpn.attempts` (3 failed tries in a row), the through-VPN probe falls back from by-name to by-IP, the direct probe tries twice, and a WireGuard handshake since connecting means the server is at fault, not the network (never marked blocked; rests 5 min after 3 tries). Tunnel app wrappers (chromium, brave, …) now search PATH skipping every copy of themselves (they used to strip only a leading /etc/tunnel/bin and re-run themselves → "Failed to start transient scope unit … already loaded"); `tunnel launch` won't nest a scope when already in its slice.
* **Known Bugs/Gaps**: The new vpn-auto failure logic passed shellcheck/build but wasn't run against a real blocking network. On a real block, the first detection now takes ~1.5–2 min instead of ~10 s.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-13
* **Decisions/Changes**: browser-sync no longer trusts a lock file alone: the Brave/Chromium `SingletonLock` and Firefox `lock` symlinks name a PID, and a browser only counts as open if that PID is alive (a lock left by a crash or power cut used to block writes forever). The brave wrapper always runs `browser-sync apply` before launching. New `browser-sync status` shows the merged set, each machine's state file, and per profile how many are in the browser / still to add / open (pid) / closed.
* **Known Bugs/Gaps**: Brave's "Continue running background apps" keeps a live process with no window, so the set waits until it really quits; turn it off. Lock PID check assumes the same host (no NFS homes).
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-13 (Monero module, Hugging Face models partition)
* **Decisions/Changes**: `modules/monero.nix` ON (mods/monero): feather (monero: handler), monero-gui, monero-cli, eigenwallet (BTC⇄XMR atomic swaps; binary unstoppableswap-gui-rs), ledger/trezor udev, `xmr` (CoinGecko→Kraken price/convert, node status), "Money" menu folder. Opt-in `monero.node` (pruned monerod, idle IO, restricted RPC 18089 on tailscale0 only; `monero.dataDir`, `monero.fiat`). AI: `ai-models` (HF search filter=gguf → quant picker, Q4_K_M first → `ollama pull hf.co/owner/name:Q`; non-GGUF → `hf download`; `disk` picks a partition from lsblk JSON, never formats; mounted → folder on it, unmounted → aiModelsDevice + nofail mount). shared/ollama.nix: aiModelsDir → static `ollama` user, models in <dir>/ollama, RequiresMountsFor, HF_HOME=<dir>/huggingface.
* **Known Bugs/Gaps**: Existing models aren't moved to the new partition (re-pull). Haveno not in nixpkgs. Node first sync ~1 day+, ~100 GB.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-13 (bookmark sync v2, VPN config sharing, cleanup)
* **Decisions/Changes**: `sync` module now ON (mods/sync). browser-sync rewritten: per-URL entries {t,p,ts,del,seen}; each host publishes its merged set to ~/Sync/browser/state-<host>.json; newest wins; a delete wins only if `seen` ≥ the live version's ts (else conflict → link kept). Open browsers aren't written (snapshot = what they hold, so no false deletes); `brave` launcher (hiPrio) runs `browser-sync apply` first; user timer 2 min + path unit on ~/Sync/browser; save_json skips unchanged writes (else path-unit loop). VPN: ~/Sync/vpn/<host>.conf + .claims/; detect prefers own, else claims an unclaimed spare; `key_taken` refuses a key another host claimed. Cleanup: nixup → /etc/moore/update (menu update only); binary renamed menu (no nix2/nixmenu/nix2-doctor commands); `nrs` alias, parajynx-vpn rename shim, stale nixmenu.sh comments removed; .gitignore pkgs/*/target/.
* **Known Bugs/Gaps**: Bookmark sync needs devlink pairing once; without an always-on peer, machines only exchange while both are on. Keyed by URL (same URL in two folders → one). Firefox only re-imports at its next start.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-13 (Monitors GUI)
* **Decisions/Changes**: `monitors` (pkgs/scripts/monitors.sh): opens arandr; if the connected-output lines changed, zenity asks "Keep this layout?" → `menu displays save` (new nix2 subcommand → settle(true): autorandr profile nix2-<fnv hash of fingerprint>, + displays-refresh). App launcher entry "Monitors" + Devices menu. `menu displays` presets unchanged (Super+Alt+p).
* **Known Bugs/Gaps**: arandr itself only tested via stub (Xvfb can't change RandR); real multi-monitor test pending on hardware.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-13 (Tieline module)
* **Decisions/Changes**: `modules/tieline.nix`, ON via `mods/tieline`. Imports bnvac/osintproject `nix/nixos.nix` (channels entry) pinned to main@b8c4c72 with sha256. Runs as the user, group users, loopback :8765, app-menu link. Vault defaults to ~/Obsidian/Main (`tieline.vault`) and is created as the user in ExecStartPre (tmpfiles would make ~/Obsidian root-owned). Offline heuristic reader by default; `tieline.reader = "anthropic"` needs the secrets module (assertion) and wires sops `anthropic-api-key`.
* **Known Bugs/Gaps**: Not yet rebuilt on real hardware. Extension is a manual load-unpacked. nixosconfig has no `main`; PRs still target claude/nixos-config-samadams-5g7hbe.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-12 (Ollama + Unsloth in ai; tailscaled restart)
* **Decisions/Changes**: Ollama config moved to `shared/ollama.nix` (outside modules/ so the picker ignores it); imported by `ai` (always) and `assistant` (desktop) — import-by-path dedupes. Backend: nvidia→cuda, none→CPU, else vulkan. `ai-local` (dmenu pick → `ollama run` in st; offers qwen3.5:4b when empty). `unsloth-studio`: first run pipes Unsloth's official installer (UNSLOTH_SKIP_AUTOSTART=1) into ~/.unsloth/studio, then `unsloth studio -H 127.0.0.1 -p 8888` + opens browser. ai adds nix-ld libdrm/numactl/elfutils/zlib and `render` group for ROCm wheels. `rebuild` restarts tailscaled after switch when CLI ≠ daemon version.
* **Known Bugs/Gaps**: Unsloth on AMD only tested by stubs (ROCm wheels via nix-ld unverified on real hardware; its installer skips apt-only optional deps on NixOS). Training needs RX 7000/9000 or NVIDIA. homelabServer still unset on the laptop.
<!-- MEMORY_UPDATE_END -->

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-12
* **Decisions/Changes**: Laptop lost *.home.arpa / server apps. Ben's diagnostics: Tailscale fine (server active, direct), VPN none, level Open, but /var/lib/dns-guard/took-over present and resolv.conf = Comcast DNS. Root cause: dns-guard latched. Once it set --accept-dns=false, its recovery test (dig @100.100.100.100) can't succeed while tailnet DNS is off, so it never handed back. Fix: while took-over, every 5 min actually set --accept-dns=true, test real lookups, keep on if they work (notify "Home DNS back"), else back off and re-touch the flag. Stub-tested both outcomes.
* **Known Bugs/Gaps**: Laptop settings.local.nix has no homelabServer, so no Self-hosted menu entries (set homelabServer = "server"). Tailscale CLI 1.104.6 vs daemon 1.104.5 (daemon not restarted after an update; harmless). Unknown why the server's DNS failed originally (server reboot/rebuild most likely).
<!-- MEMORY_UPDATE_END -->
<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-11
* **Decisions/Changes**: Minecraft: added Lunar Client (`lunar-client`, binary `lunarclient`, unfree AppImage wrapped with appimageTools, so its self-downloaded JRE runs in an FHS env) next to Prism Launcher in the gaming module; Games menu entry; added to the tunnel "games" class. Prism's nixpkgs wrapper already bundles JDK 25/21/17/8, so every MC version works with no Java setup; temurin-bin + jdk8 kept as plain Java for servers/tools. Both built, and both launched on Xvfb to their main window (Prism first-run wizard; Lunar "Home - Lunar Client" login screen).
* **Known Bugs/Gaps**: Only on with the gaming module (`mod on gaming`). Lunar's launcher is pinned to the nixpkgs version (3.6.11) and can't self-update from the read-only store; if Lunar ever says the launcher is too old, a channel update (`rebuild --upgrade`) brings the newer one. Login/gameplay not testable here.
<!-- MEMORY_UPDATE_END -->
<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-08
* **Decisions/Changes**: btop replaces htop (core base tools; zsh alias htop=btop; LARBS dwm config.h and status-bar scripts sed htop->btop, guarded with `|| true` because stdenv runs pipefail). Undercover now adds a normal bottom taskbar: tint2 (start button -> jgmenu app menu, pinned Brave/Files/Terminal, open-window buttons, tray, 12h clock + date) from /etc/undercover/tint2rc; dwm leaves class Tint2 unmanaged via the existing isbackground hook (edited only our own replacement text, no new --replace-fail anchor); undercover hides dwm's bar (Super+b, only if shown, remembered) and sets dwm.gappoh 46 so windows stop above the taskbar; `off` restores the saved gappoh (default 10) and re-shows the bar. Pinned icons use absolute Papirus SVG paths (tint2 didn't resolve theme names). Rendered on Xvfb to check. New `sentry` module (ON via mods/sentry): extra sysctls (kexec off, unprivileged BPF off, protected fifos/regular 2, ldisc autoload 0, no redirects/source-route, syncookies, rfc1337); `sentry` user service (inotify on autostart, systemd/user, environment.d, ~/.ssh, ~/.local/share/applications, ~/.config/{x11,shell,zsh} + home login dotfiles; journal for failed passwords) -> notifications; lynis check-up in menu -> Security. New `appfirewall` module (OFF): OpenSnitch daemon + UI user service, unanswered prompts allow.
* **Known Bugs/Gaps**: The dwm Tint2 change needs dwm restarted (log out/in once) after the rebuild, or the old dwm tiles the taskbar. Clicking a taskbar window button can't switch to it (dwm only marks _NET_ACTIVE_WINDOW requests urgent). The top gap equals the bottom one while undercover (vanitygaps outer gap is symmetric). larbs-dwm/larbs-scripts couldn't be built here (GitHub fetch blocked). OpenSnitch untested alongside the tunnel's nftables marks.
<!-- MEMORY_UPDATE_END -->
<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-07 (d)
* **Decisions/Changes**: `cpuScheduler` now defaults to "lavd" (sched-ext). Added fwupd, smartd (systembus-notify pop-ups + wall; x11 notifications conflicted with earlyoom over services.systembus-notify), and nvd ("what changed" after `rebuild switch`). Wi-Fi hardening: NetworkManager wifi.powersave = false, TLP WIFI_PWR_ON_AC/BAT = off, USB_EXCLUDE_BTUSB. VPN auto-config: `vpn detect` (vpn-auto runs it once a minute while no moore-vpn exists; `vpn status` runs it too) adopts a full-tunnel (AllowedIPs 0.0.0.0/0) WireGuard NM connection from the keyfiles, or imports a full-tunnel .conf from ~/Downloads, ~/.config/wireguard, ~/Documents, /etc/wireguard (newest first); site links are skipped; shared take_over/import_conf helpers (also used by `vpn add`) set id moore-vpn, interface pjvpn0, autoconnect no, dns-priority -50, fwmark 51820. New `stash` (hide/show/toggle/status): unmaps every _NET_CLIENT_LIST window (dwm unmanages it), list in $XDG_RUNTIME_DIR; panic step 5 = `stash hide`; Super+/ = `stash show` (only binding outside the Super+Alt convention, by request); menu + mykeys updated. Tested: vpn detect 3 cases with stubbed nmcli; stash hide/show on Xvfb+openbox (3 -> 0 -> 3 managed).
* **Known Bugs/Gaps**: Ctrl+V lag NOT changed: needs `pastecheck` output (run right after copying the thing that lags). Secure Boot still on hold. Wi-Fi fix is the classic power-save cause, unconfirmed against Ben's actual failure (need `journalctl -b -u NetworkManager` + `lspci -k | grep -A3 -i net` if it persists). Couldn't verify LARBS dwm has no existing Super+/ binding (GitHub fetch blocked here); dwm would run both. OpenVPN connections aren't adopted (per-app levels need WireGuard's fwmark).
<!-- MEMORY_UPDATE_END -->
<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-07 (c)
* **Decisions/Changes**: undercover rebuilt on top of `rice`. Ben's `undercover doctor` showed the real causes: (1) the visible desktop (dwm bar, borders, dmenu, dunst, st terminals) is coloured by `rice` via xrdb, so undercover's GTK/xsettingsd edits only ever reached GTK apps (the browser), and (2) an older version had saved the undercover image as his "real" wallpaper, and it was a dark slate gradient anyway, so on/off looked identical. Now: `on` snapshots `~/.config/nix2/rice.json` + the bg link target (never one of undercover's own images), sets the wallpaper (link + xwallpaper), then `rice theme office` + `rice opacity 1`; `off` restores the wallpaper (saved one, a live one, or the MooreOS default dodeca.png if none saved) then copies rice.json back and runs `rice apply`. Added rice theme `office` (white/grey/blue, light). Wallpaper is now a bright blue sky gradient with a soft glow. Verified end-to-end with the built binaries on Xvfb: root goes black -> blue on `on`, back to the real wallpaper on `off`; rice dracula -> office -> dracula; rice.json restored byte-for-byte; a repeat `on` doesn't re-snapshot.
* **Known Bugs/Gaps**: GTK apps that are already open may need reopening. Ben's original pre-undercover wallpaper was lost by the older version; the first `off` falls back to the MooreOS default.
<!-- MEMORY_UPDATE_END -->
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
