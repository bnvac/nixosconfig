# MooreOS's settings: every value you can change, with its default.
#
# DON'T EDIT THIS FILE for your own machine. Your values live in
# settings.local.nix next to it (not in git, so updates never clash with
# them). `menu setup` writes it for you, and `modtui` → Edit settings, `mod`
# and `debloat remove` change it. Any name below can go there, one per line:
#
#   username = "ada";
#   gpu = "nvidia";
#   location.latitude = 51.5;
#   modules.virt = true;          # switch a module on (or false: off)
#
# Values from settings.local.nix replace the defaults here; nested ones
# (location, menu, modules…) merge key by key.
let
  defaults = {
    # ── You and this machine (menu setup asks for these) ────────────────────
    username = "user";
    fullName = "MooreOS user";
    hostName = "moore";
    timeZone = "UTC";
    # "desktop" or "laptop" — laptops get battery/thermal tuning (`power`).
    device = "desktop";
    # Keyboard layout: "us", "gb", "de", "fr", "es", "it", "se", "br"… plus an
    # optional variant ("dvorak", "colemak", "intl", "nodeadkeys"). It applies
    # everywhere you type: the desktop, the login screen and, on an encrypted
    # disk, the password prompt at start-up.
    keyboardLayout = "us";
    keyboardVariant = "";
    # Language and formats (dates, numbers, paper size): "en_US.UTF-8",
    # "en_GB.UTF-8", "de_DE.UTF-8"…
    locale = "en_US.UTF-8";
    # Graphics: "amd", "intel", "nvidia" (adds NVIDIA's own driver) or "none".
    gpu = "amd";
    # NVIDIA only: the open kernel module (RTX 20-series / GTX 16-series and
    # newer). false = the older closed one, for GTX 10-series and before.
    nvidiaOpen = true;
    # Laptops: stop charging at this % to make the battery last more years
    # (e.g. 80; null = charge to full). Works on ThinkPads, Framework, ASUS,
    # Lenovo, Huawei, LG, Samsung, Dell and others the kernel supports.
    batteryLimit = null;
    # Unlock and sudo with a fingerprint reader as well as the password.
    fingerprint = false;
    # USB lock: while the screen is locked, only USB devices this machine
    # already knows work (blocks "keyboard" sticks that type commands).
    # Default: on for laptops. usbLock = true / false to choose.
    # usbLock = true;
    # Run AI models on this machine's GPU (the `assistant` module). Default:
    # on for a desktop with a GPU; laptops use an API key instead.
    # localAI = true;
    # Keep AI models (Ollama + Hugging Face) on their own partition — easiest
    # with `ai-models disk`, which picks one and fills these in:
    # aiModelsDir = "/mnt/models";
    # aiModelsDevice = "/dev/disk/by-uuid/…";   # mount it there (optional)

    # ── Look ──────────────────────────────────────────────────────────────────
    # Terminal opacity, 0.0–1.0 (1.0 = fully opaque). The compositor (picom)
    # applies it; a FULLSCREEN terminal (Super+f) is always forced fully opaque.
    termOpacity = "0.72";
    # Night light: warmer screen colours after sunset (`nightlight` toggles it).
    # Sunset is worked out from where you are — rough is fine (city level).
    nightLight = true;
    # Clipboard history (Super+Alt+c) forgets each thing you copied this many
    # minutes later, so it stays short and fast. 0 = keep the last 50 forever.
    clipboardForgetMinutes = 30;
    location = { latitude = 40.7; longitude = -74.0; };
    # The key that takes screenshots (with Shift: the screenshot menu). Print
    # always does; set this when your laptop's screenshot key sends something
    # else. Find out with: nix-shell -p xorg.xev --run "xev -event keyboard"
    # (press it; the name after "keysym 0x…," is what goes here, e.g. "F10").
    screenshotKey = "Print";

    # ── VPN (`vpn` module): connects by itself, steps aside where it's blocked ──
    # Set up once with `vpn add <wireguard-config.conf>` (Proton: account →
    # Downloads → WireGuard configuration).
    vpn = {
      auto = false;            # true: a fresh install starts on level Private (VPN) instead of Open
      giveUpSeconds = 30;      # nothing through the VPN this long counts as one failed try
      attempts = 3;            # this many failed tries in a row → off on that network
      retryBlockedHours = 12;  # then try that network again after this long (or `vpn retry`)
    };

    # ── Tunnel levels (`tunnel`): where each kind of traffic goes, per level ──
    # Edit the levels in the `tunnel` screen (they're kept in
    # /var/lib/vpn-auto/levels.json); here only which apps are which kind.
    tunnels = {
      # classes.browser = [ "brave" "chromium" "firefox" "librewolf" ];
      # classes.chat    = [ "discord" "vesktop" "slack" "signal-desktop" "element-desktop" ];
      # classes.games   = [ "steam" "prismlauncher" "lutris" "heroic" ];
      # default = "Open";        # the level on a fresh install
    };

    # ── BeEF (`beef` module, off by default) ───────────────────────────────────
    # Browser Exploitation Framework, for AUTHORISED testing only. `mod on beef`.
    beef = {
      image = "beefproject/beef:latest";   # the container image (parrotsec/beef is a fresher build)
      # configPath = "/beef/config.yaml";   # where that image reads its config (set if you change image)
    };

    # ── Modules ───────────────────────────────────────────────────────────────
    # Which are on comes from the marker files in mods/ (MooreOS's defaults),
    # and here you override any of them: modules.gaming = false;
    modules = { };

    # ── Updates ───────────────────────────────────────────────────────────────
    # `menu update` pulls this repo (cloned at /etc/nixos) and rebuilds — no re-cloning.
    # autoUpdate = true adds a weekly timer that pulls + rebuilds on its own.
    autoUpdate = false;
    # Apps built from git (settings.gitApps, and the optional neb, backoffice,
    # intraweb) check for new commits daily and update when one builds.
    autoUpdateMine = true;
    # New NixOS packages (the channel) are fetched and pre-built in the background
    # at idle priority on this schedule, so `rebuild` stays quick: "weekly",
    # "daily", or "never" (then only `rebuild --upgrade` moves you forward).
    channelUpdates = "weekly";

    # ── Speed & space ─────────────────────────────────────────────────────────
    # Kernel: "zen" (tuned for desktop snappiness), "xanmod", "latest", or "lts".
    kernel = "zen";
    # CPU scheduler (CachyOS-style sched-ext): "lavd" (games/desktop — the
    # CachyOS pick), "bpfland" (general interactive), or "none" (the kernel's
    # own). If it ever misbehaves the kernel drops back to its own by itself.
    cpuScheduler = "lavd";
    # Apps to leave out of EVERY module, by name (`debloat list` shows them;
    # `debloat remove <name>` adds to this for you).
    removePackages = [ ];
    # Coding toolkit (devtools module): the lean set is always in. true adds the
    # big apps too — VSCodium, Helix, Ghidra, Octave, gnuplot, OBS (~3 GB).
    devExtras = false;
    # Share builds between your machines (`devtools` module): one machine
    # builds, the others download the result over your home network instead of
    # compiling it again. On the machine that builds: shareBuilds.serve = true;
    # then `menu setup share` prints the two lines to put on the others.
    shareBuilds = { serve = false; from = ""; key = ""; };

    # Folders made in your home on boot (never deleted). Nested is fine: "projects/work".
    homeFolders = [ "projects" "notes" "junk" ];

    # ── The menu (Super+Alt+Space) ─────────────────────────────────────────────
    # Every module adds its own entries. Here you can reorder the categories,
    # hide entries by label, and add your own. (Or edit ~/.config/nixmenu/menu —
    # same idea, no rebuild; its header explains the format.)
    menu = {
      order = [ ];             # e.g. [ "Self-hosted" "System" ] — listed ones go first
      hide = [ ];              # e.g. [ "Live wallpaper" ]
      extra = {
        # "My stuff" = [
        #   { label = "Notes";        run = "nvim ~/notes"; mode = "tty"; }
        #   { label = "Home server";  run = "http://192.168.1.10:9000"; mode = "url"; }
        #   { label = "Disk usage";   run = "df -h"; mode = "term"; }
        # ];
      };
    };
    # Web apps you run elsewhere, added to the menu's Self-hosted section
    # (this machine's own are added by their modules, and running Docker
    # containers show up by themselves).
    selfhosted = {
      # "Jellyfin" = "http://192.168.1.10:8096";
    };

    # ── Apps from any git repo (`platform` module) ─────────────────────────────
    # name = { repo = "owner/repo"; type = "…"; } — or url = "https://any.git/server/repo"
    # for GitLab/Codeberg/self-hosted. update-mine keeps each on its newest
    # commit (`rebuild` runs it first, plus a daily timer) and only switches to a
    # commit that builds. Types: rust · go · node · python · make · script ·
    # docker (runs the repo's compose file). Optional: branch, bin (command
    # name), url (adds it to Self-hosted), service = true (keep it running),
    # args, pythonDeps / buildInputs / nativeBuildInputs (nixpkgs names),
    # subPackages (go), files (script), compose (docker), enable = false.
    # Point a built-in at your fork the same way: neb = { repo = "you/neb"; };
    gitApps = {
      # tldr-pages = { repo = "tldr-pages/tlrc"; type = "rust"; bin = "tldr"; };
      # uptime     = { repo = "louislam/uptime-kuma"; type = "docker"; url = "http://127.0.0.1:3001"; };
    };

    # ── Boot ──────────────────────────────────────────────────────────────────
    # espMountPoint must match hardware-configuration.nix (checked at build).
    espMountPoint = "/boot";
    useGrub = true;            # GRUB = themeable; false = systemd-boot
    # Windows shows up in the GRUB menu by itself. osProber = true also lists
    # other Linux installs, but scans every disk on each rebuild (slower).
    osProber = false;

    # ── Backups (`backups` module, on): encrypted, daily ──────────────────────
    # With homelabServer set: to your home server over Tailscale, from anywhere.
    # Otherwise: a drive labelled BACKUP (/run/media/<username>/BACKUP/restic)
    # whenever it's plugged in. `backup setup` once (the passphrase). Set this
    # only to back up somewhere else (any restic repository).
    # backupRepo = "/run/media/ada/BACKUP/restic";

    # ── Boot screen (branding/): the splash while it starts, and the boot menu ──
    bootSplash = true;         # false: plain scrolling text at boot

    # ── 3D printers (`printing` module): Moonraker URLs to watch ───────────────
    # A desktop notification when a print finishes or fails. Empty = none.
    #   e.g. [ "http://ender.local:7125" "http://voron.local:7125" ]
    printers = [ ];

    # ── Using a home server from this machine ──────────────────────────────────
    # The name of the machine running the `homelab` module (its Tailscale name),
    # e.g. "live". Its services then appear in this machine's menu (Super+Alt+d)
    # by themselves, refreshed every 30 minutes. "" = none.
    homelabServer = "";

    # ── Home server (`homelab` module, off until `mod on homelab`) ────────────
    # Runs Pi-hole, Gitea, Nextcloud, FreshRSS, Transmission, SearXNG, Jellyfin,
    # Immich and the backup server 24/7,
    # reachable from your devices over Tailscale. Each is on unless set false.
    homelab = {
      # pihole = true; git = true; cloud = true; rss = true; torrent = true; search = true;
      # media = true;          # Jellyfin: films, shows, music (put them in <dataDir>/media)
      # photos = true;         # Immich: your own Google Photos (phone app backs up automatically)
      # photosAI = true;       # Immich's faces + "search by what's in it" (~1 GB RAM)
      # arr = true;            # Radarr + Sonarr + Prowlarr (needs media and torrent)
      # seerr = true;          # the request page for films/shows
      # ai = true;             # Open WebUI on your tailnet (default: on if the ai/assistant module is)
      # backups = true;        # receives your other machines' daily backups (Tailscale only)
      # backupsAppendOnly = false;  # true: machines can add backups but never delete them
      # address = "nix2";      # how other devices reach this machine (MagicDNS name); default: hostName
      # lan = false;           # true: web pages also open to the home network, not just the tailnet
      # dataDir = "/srv";      # where torrents land
      # lanSubnet = "192.168.1.0/24"; # Tailscale bridge: reach your home network from anywhere ("" = off)
      # exitNode = false;      # let your devices send all their traffic through home (approve in Tailscale admin)
      # proxy = true;          # nice names (http://git.home.arpa …) via Caddy + Pi-hole; ports keep working
      # domain = "home.arpa";  # the names' suffix (home.arpa is reserved for home networks)
      # minecraft = true;      # Crafty control panel installed; the server stays OFF until `homelab minecraft on`
      # chat = true;           # BenOS server chat + Tunnels (on once benos.url is set and ai is on)
      # aiFrom = "auto";       # whose models the server uses: "auto", your desktop's Tailscale name, or "local"
      # searchVpn = true;      # SearXNG and the AI's web reading use that VPN too
      # torrentVpn = true;     # Transmission only through Proton VPN (kill switch); false = home IP
      # vpnPortForward = true; # ask Proton for a forwarded port (P2P servers, NAT-PMP on in the config)
      # dnsUpstreams = [ "9.9.9.9" "149.112.112.112" ];   # Pi-hole's upstream DNS (Quad9)
      # searchLanguage = "en-US";   # SearXNG's default results language ("auto" = from your browser)
      # searchEngines = [ { name = "yandex"; disabled = false; } { name = "google"; disabled = true; } ];
      # BenOS dashboard: the agent reports these services to your Lab page.
      # benos.url = "https://your-benos.example";
      # More tiles for the Lab page (anything else this machine runs):
      # dashboard = [ { key = "jellyfin"; name = "Jellyfin"; url = "http://nix2:8096"; check = "http://127.0.0.1:8096/health"; } ];
    };

    # ── Local AI (`ai` module) ─────────────────────────────────────────────────
    # ai = {
    #   contextLength = 32768;   # what a model holds at once; 65536 suits coding agents if the GPU has room
    #   shareModels = true;      # add models downloaded in Unsloth/LM Studio to Ollama
    # };

    # ── Your machines (`sync` module) ──────────────────────────────────────────
    # Easiest: `devlink pin <code>` on two machines links them (no IDs needed).
    # To declare them instead, list every machine's Syncthing ID by its host
    # name (`devlink id` prints it) — the same list on every machine; each one
    # leaves itself out:
    #   syncDevices = { live = "ABC1234-…"; desktop = "XYZ9876-…"; den-pc = "…"; };
    syncDevices = { };
    # Sync, DeviceLink and screen sharing only over Tailscale (encrypted, from
    # anywhere, no public discovery or relay servers). false = also on the LAN.
    syncOverTailscale = true;
    # Use the routes your home server shares (homelab.lanSubnet: reach your
    # printer/router from anywhere). Off by default: on a Wi-Fi with the same
    # addresses as home it would break that Wi-Fi.
    # tailscaleDns = true;     # use the tailnet's DNS (your Pi-hole); false: keep the network's
    tailscaleAcceptRoutes = false;
    syncIds = { desktop = ""; laptop = ""; };   # older two-machine form, still works
  };

  localFile = ./settings.local.nix;
  hasLocal = builtins.pathExists localFile;
  local = if hasLocal then import localFile else { };

  # Recursive merge: attribute sets merge key by key; anything else replaces.
  merge = a: b: a // builtins.mapAttrs
    (k: v: if builtins.isAttrs v && builtins.isAttrs (a.${k} or null) then merge a.${k} v else v) b;
in
merge defaults local // { inherit hasLocal; }
