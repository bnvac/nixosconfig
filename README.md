# MooreOS

*Moore Performance Industries. Named for Moore's law: more done with the same
machine, every year. Your desktop and your own server, one config.*

**A Linux for people who build things.** Write code, design circuit boards,
flash microcontrollers, 3D print, game — on a fast, private desktop that
sets itself up. Built on [NixOS](https://nixos.org), so the whole system is
a few readable files: nothing breaks for good (every update can be rolled
back), and every feature is a module you switch on with one command.

![The MooreOS desktop: tiled terminals over a snowy wallpaper](site/desktop.webp)

```sh
mod list          # what's on and off
mod on virt       # switch a module on (it rebuilds for you)
```

- **One menu for everything** — Super+Alt+Space. Every feature lives there;
  Super+Alt+F1 lists your keys.
- **Hardware just works** — plug in an Arduino, ESP32, Raspberry Pi Pico, debug
  probe, logic analyser or QMK/Vial keyboard and it's usable straight away, no
  sudo. `menu serial` shows a board's output; `menu new board` starts a
  PlatformIO project you build and flash with `just flash`. KiCad, FreeCAD,
  OpenSCAD and OrcaSlicer are in.
- **Coding without setup** — `menu new` makes a Rust / Python / C++ / Go /
  Node project whose compiler, language server and formatter load when you
  `cd` in. Builds are fast by default: a compile cache (sccache/ccache) and the
  mold linker for every project, and a notification when a long build ends.
  `pip install` works like on any other Linux (into your home folder, wheels
  like numpy and OpenCV included); pipx and uv are there too.
- **Your machines help each other** — one computer can share what it built
  with your others over your home network, so they download instead of
  compiling.
- **Looks after itself** — `menu doctor` checks the things that usually
  break (audio, screenshots, graphics drivers, disk, backups, battery…) and
  tells you the fix; a weekly check only speaks up when something's wrong.
  Updates are pre-built in the background, and `menu rollback` undoes one.
- **Private by default** — firewall on, SSH off, Tor one command away
  (`tormode on`), Proton VPN and Proton Pass, encrypted disk from the installer.
- **Games** — Steam with Proton for every game, controllers, and a game mode
  that pauses notifications and the live wallpaper while you play.

## Install

**New computer (or one you're happy to wipe): the installer USB.**

1. Download `mooreos-installer.iso` from the
   [latest release](https://github.com/bnvac/nixosconfig/releases/latest).
2. Write it to a USB stick (4 GB+) with [balenaEtcher](https://etcher.balena.io)
   or Ventoy, or `sudo dd if=mooreos-installer.iso of=/dev/sdX bs=4M status=progress`.
3. Boot from the stick (UEFI mode; turn off Secure Boot) and type
   `nix2-install`. It asks for your keyboard layout, connects to Wi-Fi, asks
   which disk to use (and erases it), whether to encrypt it, and a few
   questions about you. Then it installs
   — about 15–40 minutes, depending on your internet.

**Already running NixOS:**

```sh
sudo mv /etc/nixos /etc/nixos.orig
sudo git clone https://github.com/bnvac/nixosconfig /etc/nixos
sudo cp /etc/nixos.orig/hardware-configuration.nix /etc/nixos/
sudo bash /etc/nixos/pkgs/scripts/setup.sh     # you, hostname, timezone, laptop/desktop, graphics
sudo nixos-rebuild switch
```

Then log in and press **Super+Alt+Space**. `modtui` walks you through the rest
(modules, an AI model, linking a second machine).

**Hardware:** any x86-64 PC from roughly the last ten years. Graphics: AMD and
Intel work out of the box; NVIDIA gets NVIDIA's own driver
(`gpu = "nvidia"` — the installer picks it for you). Laptops get battery and
thermal tuning.

## Your settings

`settings.nix` lists every setting with its default and what it does — don't
edit it. **Your** values go in `settings.local.nix` next to it: the installer
writes it, it's not in git, so updates never touch it.

```nix
{
  username = "ada";
  gpu = "nvidia";
  liveSnow = false;
  modules.gaming = false;          # mod off gaming does this for you
  removePackages = [ "discord" ];  # debloat remove discord does this for you
}
```

`rebuild` applies changes. `menu update` pulls the newest MooreOS and rebuilds.

## First login

A welcome window opens: pick what you'll use the machine for, sign in to Tailscale, drop in a VPN
config, set up backups, and (on a new computer) bring your files over from another machine's backup.
Menu → System → Welcome / setup opens it again. The boot menu, the load screen and the login screen
(a tumbling ASCII dodecahedron, monochrome) come from `branding/`.

## Tunnel levels: what traffic goes where

A level says where each kind of traffic goes: normal connection, VPN, Tor, or blocked.

|                  | 0 Open | 1 Private | 2 Paranoid |
|------------------|--------|-----------|------------|
| System & updates | normal | normal    | VPN        |
| Browser          | normal | VPN       | Tor        |
| Chat             | normal | VPN       | VPN        |
| Games            | normal | normal    | blocked    |
| Everything else  | normal | VPN       | VPN        |

`tunnel` opens the levels screen: change any cell, add levels, pick the active one. `tunnel use 1`,
`tunnel next` (or middle-click the `L1` in the status bar) switch the whole machine. Which apps count as
Browser / Chat / Games: `tunnels.classes` in settings. The VPN connects only while the level uses it,
and on a network that blocks VPNs that traffic takes the normal connection, so you never lose the
internet (`vpn never` on a network that always blocks it). One app by hand: `via tor|clear APP`.

Before a switch touches anything you have open, it lists those apps and window titles and asks
(`tunnel -y use 1` skips the question).

**USB lock** (laptops; `usbLock`): while the screen is locked, only USB devices the machine already knows
work, so a "keyboard" stick that types commands is kept out. You're told after unlocking.

## One command: `menu`

You don't need to remember commands. Type **`menu`** in a terminal: every function of the system, in
folders, full screen. Arrows (or j/k) to move, Enter to open or run, Esc to go back, `/` to search
everything. Switches show **● on / ○ off** and flip with Enter, and the bottom line shows the command
behind whatever's selected, if you ever want to type it yourself. **Super+Alt+Space** opens the same
menu as a pop-up. (`menu update`, `menu doctor`… still work as shortcuts; `menu help` lists them.)

## Modules

Only the essentials are on by default (desktop, apps, power, vpn, backups, camera), so a fresh install stays small and light on RAM. Turn on what you use: `mod on <name>` / `mod off <name>`.

| module | what |
|---|---|
| desktop | dwm/st/dmenu/dwmblocks (based on LARBS), picom, live wallpaper (Wallpaper Engine), lock screen, Thunar + drives, apps menu, Bluetooth, clipboard history, night light |
| devtools | coding toolkit: lazygit, gh/glab/tea, delta, difftastic, direnv, just, hyperfine, CMake/Ninja/clangd/gdb/valgrind, Meld, Zeal, Qalculate; sccache/ccache + mold for fast builds; `menu new`; shared builds. `devExtras = true` adds VSCodium, Helix, Ghidra, Octave, OBS — **off by default** |
| ee | hardware & electronics: KiCad, ngspice, PulseView/sigrok, PlatformIO, Arduino IDE, picotool, esptool/espflash, probe-rs, OpenOCD, ST-Link, dfu-util, Thonny/mpremote, QMK + Vial, FreeCAD, OpenSCAD, OrcaSlicer — and the device permissions for all of it — **off by default** |
| apps | the lean everyday set: **Brave** (ad/tracker blocking built in, !bangs via Brave Search; wallet, Rewards, VPN, AI chat and News switched off; Proton Pass pre-installed), LibreOffice, mpv, sound and network controls |
| extras | the bigger apps: Chromium, Discord/Slack, music (Cider, mpd), Calibre, torrents + Stremio, Onshape, iPhone tools — **off by default** |
| vpn | an optional VPN, **off until you switch it on** (`vpn on`, or menu → Network & privacy → VPN). Any WireGuard config (e.g. Proton: `vpn add file.conf`). When on it connects by itself, steps aside on any network where it doesn't work, and works alongside Tailscale, so it never costs you the internet |
| camera | flip your camera horizontally with one switch (`camflip`, or menu → Devices → Camera: flip horizontally): in the camera itself when it can, otherwise as a second camera, "Mirrored camera", that every app can pick |
| gaming | native Steam with Steam Play for every game, Proton-GE, NTSYNC, gamescope/gamemode, Xbox controllers, Prism Launcher. If Steam crashes while starting it fixes the usual cause and tries again by itself (`steam-fix` does it by hand) — **off by default** |
| privacy | Tor (Tor Browser, per-app, system-wide — off until you turn it on), Proton (VPN, Mail, Pass, Authenticator, and Mail Bridge running in the background so Thunderbird gets your Proton mail — their own menu section), I2P, nheko — **off by default** |
| platform | Docker, Flatpak/Flathub, AppImage, Distrobox, and apps built from any git repo (`gitApps`) — **off by default** |
| paper | printers and scanners: most work with no driver (network or USB), plus HP/Brother/Canon/Epson/Samsung/Gutenprint drivers for older ones. Menu → Printers & scanners — **off by default** |
| printing | 3D printers: mDNS + printrun for Klipper printers on the network; a notification when a print ends — **off by default** |
| backups | daily encrypted restic backups of your home folder + this machine's own settings (not what your config or the internet gives back): to your home server over Tailscale, or an external drive. `backup setup`, `backup bring <machine>` for a new computer |
| power | laptop battery/thermal tuning (TLP); does nearly nothing on a desktop. `batteryLimit = 80;` stops charging at 80% (longer battery life), `fingerprint = true;` turns on the fingerprint reader for login and sudo |
| virt | QEMU/KVM + virt-manager — **off by default** |
| sync | your machines (two or more): Syncthing, DeviceLink (send files, tabs, screen), bookmarks. Link with `devlink pin <code>`, or list them in `syncDevices` — **off by default** |
| ai | Claude: the official desktop app (Chat, Cowork, Claude Code; Linux beta, kept on its newest version by `update-mine`) and the terminal agents Claude Code and Freebuff (free, ad-supported), which install themselves the first time you run them and keep themselves up to date; menu → AI opens one in a project — **off by default** |
| assistant | Neb, a local voice assistant, + Ollama / Open-WebUI on your GPU — **off by default** |
| backoffice | a parts-inventory web app — **off by default** |
| intraweb | a local-first neighborhood web on your LAN (no server, no internet) — **off by default** |
| slowtyper | SlowTyper: types the clipboard (or any text) into the focused window at a human pace, from the menu: pick how long it should take (or type 7, 1h30, 60wpm) — **off by default** |
| secrets | passwords/keys encrypted in git with sops-nix — **off by default** |
| osint | security / OSINT toolkit — **off by default** |
| beef | BeEF (Browser Exploitation Framework) in a container, with `beef share` to put the hook on a public `https://…ts.net` link — **off by default; authorised testing only** |
| ghost | ghost mode: one toggle for a random MAC, no hostname leak, and IPv6 privacy, so you're not identifiable on the local network (`ghost on`/`off`, 👻 in the status bar) — **off by default** |
| encrypteddns | DNS over TLS via systemd-resolved, so lookups aren't readable on the wifi/router/ISP (`settings.dns.provider`, `settings.dns.strict`) — **off by default** |
| firejail | sandbox risky apps (seccomp + filesystem jail): `firejail APP` / `box APP` once, or `settings.firejail.apps` to always launch sandboxed — **off by default** |
| undercover | a muted "nothing to see here" look you toggle on/off (plain theme + icons + plain wallpaper, privacy glyphs off the bar) — **off by default** |

## Ghost mode (`ghost` module)

`ghost on` makes you hard to identify on the local network: a random MAC on every wifi/ethernet connection, your hostname no longer sent over DHCP, and IPv6 privacy addresses (so the MAC doesn't leak into the v6 address). `ghost off` restores your real MAC and normal behaviour, `ghost mac` rolls a fresh one, and 👻 shows in the status bar while it's on. All through NetworkManager, no sudo.

Off by default, because a random MAC can trip captive portals and MAC-whitelisted networks; plain wifi works whether it's on or off. A network you join while ghosted: run `ghost on` again so the new connection gets a random MAC too.

It hides *which device* you are. To also hide *what you're doing* while hosting BeEF, serve the hook with `beef share` (Tailscale Funnel): the target connects out to your `ts.net` over HTTPS and the reply rides WireGuard, so nothing on the LAN sees a local box serving it. Ghost + `beef share` is the hidden setup.

## Installing software (`pkg`)

Try a package without a full rebuild. `pkg` (menu → Apps & files → "Install software") pops up a search box, you pick a package, then choose what to do:

- **Install now** (`pkg add NAME`): into your user profile, instant, no sudo, no rebuild. Just for you, and it won't survive a fresh install or appear on your other machines. Good for "do I even want this".
- **Keep on this machine** (`pkg keep NAME`): installs now *and* writes the name to `packages.local.list`, which `core.nix` reads into the system on every rebuild. Survives rebuilds; stays on this machine (the file is gitignored).
- **Add for all my machines** (`pkg keep -g NAME`): writes to `packages.list`, tracked in git. Commit, push, and `menu update` on another machine installs it there too.

`pkg search TERM` lists matches (the left column is the name to use, e.g. `ripgrep`, `python3Packages.httpie`). `pkg rm NAME` removes it from your profile and both lists. `pkg list` shows what's kept and what's installed just-for-now. The first search builds a package index (about a minute, once); `pkg refresh` rebuilds it. Names in a list that aren't real packages are skipped with a build warning, so a typo never breaks a rebuild.

## Panic key (Super+Alt+Esc)

One key to go dark, on every desktop (no module to enable). It runs, best-effort, in order: take any BeEF public link down and stop BeEF, reset Tailscale Funnel, turn `ghost on` (random MAC, hostname hidden), wipe the clipboard and its history, block new USB devices (so a plugged-in "keyboard" can't type), then lock the screen. It does **not** cut your internet, you stay connected, just hidden. Also under menu → Security → Panic. Undo after unlocking: `ghost off`, bring tunnels back as you like.

## Encrypted DNS (`encrypteddns` module)

DNS over TLS so your lookups aren't readable on the wifi, router, or ISP resolver. systemd-resolved becomes NetworkManager's DNS backend and talks DoT to a privacy resolver (Quad9 by default); Tailscale split-DNS still works. `settings.dns.provider` is `quad9` | `cloudflare` | `mullvad` | `adguard` (or set `settings.dns.servers` yourself). `settings.dns.strict`: `false` (default) encrypts when the resolver supports it and falls back to plaintext rather than lose DNS (safe everywhere, including captive-portal wifi); `true` forces every lookup over TLS (strongest, but a captive portal can stall until you sign in or turn it off).

## Firejail (`firejail` module)

Sandbox risky apps in a seccomp + filesystem jail, so a compromised browser or chat app can't read your whole home directory. `firejail APP` (or the shorter `box APP`) runs anything sandboxed once; `settings.firejail.apps = [ "discord" "vesktop" ];` makes those apps always start sandboxed (a wrapper of the same name, first on PATH). Electron chat apps sandbox cleanly; browsers have their own sandbox and are fussier, so add `brave`/`chromium` only if they still work for you. Also under menu → Security.

## Undercover (`undercover` module)

A muted look you can flip on and off so the screen doesn't advertise what it is at a glance. `undercover on` switches to a plain light GTK theme with plain icons (in xsettingsd and dconf), sets a plain grey wallpaper through `setbg`, and drops the privacy / home-server glyphs (👻 🔗 🏠) off the status bar. `undercover off` restores the exact theme files and the wallpaper it saved. Also under menu → Look (a toggle that shows its state). Enable it first with `mod on undercover` and a rebuild.

It's a disguise, not a different desktop: MooreOS runs bare dwm, so it can't pretend to be a Windows or macOS shell, there's no taskbar or start menu to repaint. What it does is make the screen boring, which is usually the point. Off by default; `mod on undercover`.

## BeEF (`beef` module)

> **Authorised testing only.** A hooked browser runs your commands. Only point it at browsers you own or have **written permission** to test (your lab, a CTF, a paid engagement). You are responsible for how you use it.

Off by default. `mod on beef`, rebuild, then it's one command:

| | |
|---|---|
| `beef start` / `stop` | run BeEF in a container (off at boot); prints the panel, hook and a demo page |
| `beef` | status + the hook URLs |
| `beef passwd` | set the admin panel password (do this before sharing) |
| `beef hook` | the hook URL + a ready-to-paste `<script>` tag |
| `beef share` | put the hook on a public **`https://<host>.<tailnet>.ts.net`** link (Tailscale Funnel) so a target on any network can reach it |
| `beef unshare` | take the public link down |

It listens only on this machine and your tailnet — the firewall never opens port 3000. `beef share` is the one way out, it needs Funnel allowed for the machine in your tailnet's access controls, and it **refuses until you've set a real admin password** (the share reaches the login-protected panel too). The image is `settings.beef.image` (`beefproject/beef`, or `parrotsec/beef` for a fresher build). Config and password live in `~/.local/state/beef` (so `beef` needs no sudo), never in git or the Nix store. Also under menu → Security.

## Commands

| command | what |
|---|---|
| `modtui` | TUI: onboarding, modules, settings, AI model (with download bar), update |
| `menu setup` | this machine's settings (you, hostname, timezone, laptop/desktop, graphics) → `settings.local.nix`; `menu setup set KEY VALUE` changes one |
| `rebuild` | apply your config + update your own git apps (seconds when nothing is new), live progress bar. `--upgrade` also moves to the newest NixOS packages — normally pre-built for you weekly in the background; `--no-update` just applies config |
| `update-mine` | move your git-built apps (neb, backoffice, intraweb, slowtyper + `gitApps`) to their latest commit, and the Claude desktop app to its newest release, only if it builds; runs daily too. `--status` to just look |
| `debloat` | what's using space, and clean it; `debloat junk` finds old build folders (target/, node_modules/…) in projects you haven't touched for a month; `debloat remove <app>` drops an app from every module, or uninstalls a Flatpak by id (`org.gimp.GIMP`) and trims runtimes nothing else uses |
| `menu update` | update /etc/nixos from git + rebuild (`autoUpdate = true` does it weekly). Every 6 hours (on mains power, at idle priority) the update is fetched and built in the background (`nix2-prebuild`), so `menu update` usually just switches. Your own edits there are kept: committed locally first and put back on top of the update; if one clashes, nothing changes and it names the file. `nix2-pull --mine` lists them |
| `menu doctor` | system check: failed services, disk, memory, clock, network, screenshots, audio, Vulkan/Steam libraries, updates, backups, battery health, temperature — each problem with its fix. Menu: System → System check; runs weekly and notifies only if something's wrong |
| `menu doctor --fix` | fixes what's safe to fix by itself — restarts failed services and the sound server, resyncs the clock, turns networking back on, unmutes — then checks again. Menu: System → Fix problems |
| `menu rollback` | go back to an earlier system version if an update broke something (Enter = the one before); menu: System → Roll back |
| `menu new` | start a project in `~/projects` with its tools ready — Rust, Python, C/C++, Go, Node, a microcontroller board (PlatformIO: Pico, ESP32, Arduino) or MicroPython: shell.nix + direnv + git + `just` commands (`just watch` reruns on every save, `just flash` for boards) |
| `menu serial` | pick a plugged-in board by name and see its serial output (reconnects when you reflash) |
| `menu` | this system's actions by category — **Super+Alt+Space** (Backspace = back, Esc = close). Add/hide/reorder with `menu` in your settings, or `~/.config/nixmenu/menu` (no rebuild) |
| `mykeys` | your keybind cheat sheet — **Super+Alt+F1** |
| `apps` | every app, by category — **Super+Alt+a** |
| `audio` | pick output/mic device (speakers, headset, Bluetooth, HDMI), volume, mute — **Super+Alt+v** |
| `drives` | mount / unlock / unmount drives, never automatic — **Super+Alt+m** |
| `tidy` | clean up: loose files in your home folder go to Pictures / Videos / Music / Documents (screenshots and recordings get their own folders), the rest to Downloads, which is sorted into type folders; catches duplicates, never deletes, `--undo` (`--home`, `--downloads`, `--dry-run`) |
| `wifi` | pick a Wi-Fi network from a menu: saved ones connect straight away, new ones ask for the password; forget a network, join a hidden one, Wi-Fi off/on — **Super+Alt+y** |
| `offtimer` | shutdown timer: turn off, suspend or restart in 30 min, 1h30, or at 23:30; warns 5 and 1 minute before, `offtimer cancel` stops it — **Super+Alt+o** |
| `rice` | look & feel, live: 16 themes (Nord, Gruvbox, Catppuccin, Tokyo Night, Dracula…, light ones too) or colours taken from your wallpaper; see-through terminals, rounded corners, gaps, borders, dark/light apps. Recolours the bar, menus, notifications and open terminals without logging out; `rice reset` goes back — **Super+Alt+r** |
| `menu displays` | screens: mirror, extend, only one, resolution, refresh rate, rotation, main screen. Asks "Keep this layout?" and goes back after 15 s if you don't answer; a layout you keep comes back whenever those monitors are plugged in — **Super+Alt+p** |
| `screenshot` | **Print** = whole screen, **Shift+Print** (or **Super+Alt+s**) = area / window / clipboard / text (OCR) / screen recording (video with sound, to `~/Videos/recordings`; the same menu stops it); saved to `~/Pictures/screenshots` and copied to the clipboard. Laptop whose screenshot key is really F10 (or anything else)? `menu setup set screenshotKey F10` |
| `lock` | lock screen: just your username + password — **Super+Alt+l** (also on suspend / 10 idle min) |
| `site-push` | publish a folder to its Neocities site — menu: Apps & files → "Publish a folder to Neocities". The site comes from the repo's `.neocities` file; only changed files upload |
| `wallpapers` | the wallpaper picker — six built-in wallpapers (snowy night, aurora, dusk ridge, blueprint, topography, circuit board), your pictures, or live **Wallpaper Engine** ones from the Steam Workshop; fit and shuffle — **Super+Alt+w** |
| `neofetch` / `fastfetch` | system summary with the MooreOS dodecahedron, spinning until you press a key, and layout (version you can roll back from, modules on); your own `~/.config/fastfetch/config.jsonc` takes over — **Super+Alt+i** |
| `clipmenu` | clipboard history — **Super+Alt+c**. Copied text stays pasteable after you close the window it came from. In the terminal: **select = copy, right-click = paste** (Ctrl+Shift+C/V too) |
| `nightlight` | night light on/off for now (warmer screen after sunset; `menu setup` sets where you are from your timezone) |
| `steam-setup` | turns on Steam Play for all games (runs at login; Steam must be closed) |
| `thunar` | GUI file manager — **Super+Alt+e** (`lf` is still Super+r) |
| `dash` | the menu's Self-hosted section (your web apps + running Docker containers) — **Super+Alt+d** |
| `neb-voice` | talk to Neb, answer in a corner notification — **Super+Alt+n** |
| `neb-space` | Neb's workspace (tag 9) + his terminal — **Super+Alt+Shift+n** |
| `devlink …` | `pin` to pair, `send`, `tabs` (your browser tabs → the other machine), `screen` / `view` |
| `backoffice-sync` | inventory hand-off between machines (`--status`) |
| `browser-sync` | export bookmarks to ~/Sync + merge the other machine's back (runs at login too) |
| `browser-sync passwords` | add each browser's own password export to Proton Pass |
| `torrun <app>` / `tormode on\|off\|status` | one app / everything through Tor (`status` proves it via check.torproject.org) |
| `protonvpn-app` / `protonvpn` | Proton VPN (app / CLI) |
| `backoffice` | parts-inventory web app on :8080 |
| `intraweb` | neighborhood web on the LAN; dashboard on :8420 (runs at login) |
| `backup` | restic snapshot to the external drive; `backup now`, `backup snapshots`, `backup restore …` |

## Notes

- **Speed & space**: zen kernel (`settings.kernel`), compressed RAM swap, and
  automatic de-prioritising of background work keep it snappy; no HTML docs
  are built, the journal is capped, old generations go after 14 days. Every
  module installs through one list, so `removePackages = [ "discord" ];` (or
  `debloat remove discord`) drops an app everywhere.
- **Your apps from git**: add `name = { repo = "owner/repo"; type = "rust"; };`
  (or `url = "https://…"` for any git server) under `gitApps` in `settings.local.nix`.
  Types: rust, go, node, python, make, script, docker. `update-mine` keeps them
  on their newest commit and only switches to one that builds. The same works
  to point neb/backoffice/intraweb at a fork. Forking this whole config? Clone
  your fork to /etc/nixos and `menu update` pulls from it.
- **Tor**: `tormode on` waits until Tor has connected and shows the exit IP.
  While it's on, anything that can't go through Tor — IPv6, QUIC, your LAN,
  Docker, a VPN — is refused instantly instead of leaking or hanging.
- **Proton VPN**: open it from the menu (Network & privacy) and sign in once;
  the login is kept in your keyring, which unlocks when you log in. Turn the
  VPN off before `tormode on`.

- **Keys**: Super+Enter is the terminal and Super+Space is stock again; everything
  of yours is under Super+Alt (`mykeys` lists it).
- **Neb** (`mod on assistant`): on a desktop with a GPU his brain is Ollama on
  the GPU — Vulkan on AMD/Intel (ROCm skips many Radeon cards and silently falls
  back to the CPU), CUDA on NVIDIA; laptops use an API key. Default model
  `qwen3.5:9b` with thinking off; `modtui` → AI model to pick another. He can act
  on the desktop through `desk`; typing, keys and closing windows ask first.
- **Passwords/bookmarks**: Proton Pass is pre-installed in Brave (and as an
  app) — sign in once; it's the password vault
  and syncs itself. Bookmarks
  move with `browser-sync`: no live sync service, it just exports them to an
  HTML file in `~/Sync` (Syncthing carries it over) and merges the other
  machine's file back, at login and whenever you run it. To pull in your
  browser-saved passwords, export them from each browser's own Passwords screen
  and run `browser-sync passwords` — it adds them to Proton Pass (with
  `pass-cli`, or walks you through the Pass app's import) and shreds the CSV. It never touches a browser's encrypted password store itself, and
  no password ever lands in the Sync folder.
- **Neighborhood (intraweb)**: joins the LAN's neighborhood web at login — a
  dashboard on `:8420`, with pages, files, signed mail and channels, no server
  and no internet. Your identity is a key in `~/.intraweb`; copy that folder to
  stay yourself on another machine. menu → Network & privacy → **Neighborhood** opens it. To host
  a hub (claims `intranet.local`), run `sudo intraweb up --hub` by hand.
- **Backups**: the `backups` module takes daily restic snapshots of `~` and
  `/etc/nixos` to the drive at `backupRepo` (settings). Set it up once — plug in
  the drive, put a passphrase in `~/.config/restic/password` (or use the
  `secrets` module), run `backup now`. It skips quietly with a reminder when the
  drive isn't plugged in, so the daily timer never nags with failures. **Keep a
  copy of the passphrase** — without it the backup can't be restored.
- **Secrets**: off by default. `mod on secrets` sets up sops-nix so passwords
  and keys live encrypted in `secrets/` (safe to commit) and decrypt to
  `/run/secrets/*` with a machine-local age key that never enters git. See
  `secrets/README.md`.
- **Power (laptop)**: the `power` module runs TLP — powersave governor on
  battery, performance on AC, USB autosuspend. On the desktop it does almost
  nothing. `powertop` is there for a look at what's drawing power.
- **3D printers**: list your printers' Moonraker URLs in `settings.printers` and
  you get a desktop notification when a print finishes or fails.
- **Drives**: nothing mounts by itself. `drives`, or click the drive in Thunar's
  sidebar — both use udisks2 as you (no sudo), mount under
  `/run/media/<your user>/<label>`, and handle LUKS. Phones show up in Thunar.
- **Top bar**: clock + net/volume/battery — `pkgs/default.nix` → `larbs-dwmblocks`.
- **Terminal transparency**: `termOpacity` in settings; fullscreen is always opaque.
- **Minecraft**: Prism Launcher; Feather/Fabric install into it from Modrinth.
- **Neocities**: menu → Apps & files → "Publish a folder to Neocities" (or
  `site-push [folder]`). Pick a folder; the first time, say which site and
  which subfolder is the website — that's saved in a `.neocities` file at the
  repo root (commit it; no secrets), so next time it just goes. Paste the
  site's API key once (neocities.org → Settings → your site → API key); it's
  kept in your keyring and checked against the site before every upload, so
  a folder can't end up on the wrong site. Optional `build = "…"` runs first.
  `--dry-run` previews, `--prune` also removes files you deleted locally.
- **Wallpaper Engine**: own it on Steam and install it (Steam Play is already
  on, so Steam will install the Windows app — you never run it), subscribe to
  wallpapers in the Workshop, then pick them in `wallpapers` → Wallpaper Engine.
  They play on every screen, muted, at 30 fps, and pause while a game is
  fullscreen. Picking a picture switches the live one off.
- **Wallpaper**: a snowy night; `setbg /path/to/image.png` to change it.

## How it's put together

```
configuration.nix     imports core + every module that's on
picker.nix            which modules exist / are on (mods/ + your settings)
settings.nix          every setting, its default and what it does
settings.local.nix    YOUR machine's values (not in git; menu setup writes it)
options.nix           shared options modules fill in (menu entries, packages…)
modules/core.nix      always on: boot, network, user, audio, shell, updates
modules/*.nix         one feature each (table above)
mods/<name>           an empty file = that module is on by default
pkgs/default.nix      everything built from source (dwm/st/dmenu, nix2, …)
pkgs/nix2/          `menu`: menu, doctor, rollback, game mode, new,
                      serial, printer alerts — one small Rust program
pkgs/scripts/         the smaller tools (rebuild, setup, debloat, screenshot…)
pkgs/tracked.nix      which commit every git-built app uses
installer/            the installer USB (iso.nix) and nix2-install
ci/                   stand-ins CI uses to check the config builds
```

## Contributing

Ideas, bug reports and pull requests are welcome — see
[CONTRIBUTING.md](CONTRIBUTING.md). Every pull request is checked
automatically: the config must evaluate for an AMD desktop, an Intel laptop
and an NVIDIA desktop, nix2's tests must pass, and every script must pass
shellcheck.

## Website

`site/` is the homepage. GitHub publishes it with Pages on every change
(`.github/workflows/site.yml`; turn it on once under Settings → Pages →
Source: GitHub Actions).

## Credits & license

MooreOS is MIT-licensed ([LICENSE](LICENSE)). The desktop is built on Luke
Smith's [LARBS](https://larbs.xyz) builds of the suckless tools
(dwm, st, dmenu), and on [NixOS](https://nixos.org) and nixpkgs. MooreOS is an
independent project, not affiliated with the NixOS Foundation.
