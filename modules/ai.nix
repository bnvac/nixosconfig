# Claude and AI coding agents. (Neb, the voice assistant, is the `assistant`
# module.)
#
#   Claude (app)  Anthropic's desktop app for Linux (beta): Chat, Cowork and
#              Claude Code in a window. App menu → Claude, or the MooreOS menu →
#              Code & engineering. Packaged from Anthropic's own .deb
#              (pkgs/default.nix `claude-desktop`); update-mine moves it to
#              each new version. Claude Code inside it needs a paid plan.
#              Cowork runs tasks in a small VM: it uses /dev/kvm (you're in
#              the kvm group) and QEMU, both provided.
#
# The two terminal agents below install themselves the first time you run
# them and then keep themselves up to date — no `menu update` needed for a new
# version, and nothing is downloaded until you use one.
#
#   claude     Claude Code. The first run installs Anthropic's own build into
#              ~/.local (the same as their installer); it updates itself in the
#              background, and `claude update` / `claude doctor` work. (The
#              copy in nixpkgs can't update itself and lags behind.)
#   freebuff   Freebuff, the free version of the Codebuff agent (it shows ads;
#              no account or API key). The first run does
#              `npm install -g freebuff` into ~/.npm-global; it fetches and
#              updates its own program after that.
#
# Both are prebuilt programs: nix-ld (core.nix) lets them run on NixOS, and
# ~/.local/bin and ~/.npm-global/bin come first on PATH (core.nix), so the
# self-updated copy is always the one that runs.
#
# Local models (Ollama, shared/ollama.nix — GPU if you have one, else CPU):
#   ai-local   pick an installed model and chat with it in a terminal; with
#              none installed it offers to download qwen3.5:4b (3.3 GB).
#   ollama     the CLI: `ollama pull <model>`, `ollama list`, `ollama ps`.
#   ai-models  get models from Hugging Face: search, paste a link, pick a
#              size; GGUF ones go straight into Ollama. `ai-models disk` puts
#              all models on their own partition (see shared/ollama.nix).
#   Bigger models / point Neb at one: `modtui` → AI model.
#
# Your repositories, for every agent:
#   agent-git      sign in to GitHub and your Gitea once; Claude Code and
#              OpenCode get tools for both (issues, pull requests, files).
#   claude-local   Claude Code driven by one of your own models (Ollama), with
#              the same tools and settings. `claude-local MODEL` to choose.
#   opencode       an open coding agent with your local models listed.
#   t3         T3 Code: one window over Claude Code, OpenCode, Codex… The
#              first run installs it (npm, into ~/.npm-global).
#              `t3 serve --tailscale-serve` reaches it from your phone.
#
# Unsloth Studio — fine-tune / train your own models in a web UI
# (http://127.0.0.1:8890), export to GGUF and run them in Ollama.
#   unsloth-studio   first run: Unsloth's official installer into
#              ~/.unsloth/studio (several GB: Python, PyTorch for your GPU —
#              CUDA on NVIDIA, ROCm on AMD via /dev/kfd). It updates itself:
#              `unsloth studio update`. Then starts it and opens the browser.
#              Training needs a real GPU (NVIDIA, or Radeon RX 7000/9000);
#              without one it still runs, but only for inference/export.
#
# Menu: Code & engineering → Claude Code / Freebuff asks which project to
# open it in.
{ config, pkgs, lib, ... }:
let
  s = import ../settings.nix;
  claude = pkgs.writeShellScriptBin "claude" ''
    native="$HOME/.local/bin/claude"
    if [ -x "$native" ]; then exec "$native" "$@"; fi
    echo "claude: first run — installing Claude Code (Anthropic's own build, which keeps itself up to date) into ~/.local …" >&2
    # The official installer: downloads the build for this machine, checks its
    # checksum, sets up ~/.local/bin/claude. Not as root: it installs for you.
    if ${pkgs.curl}/bin/curl -fsSL https://claude.ai/install.sh \
       | PATH="${pkgs.lib.makeBinPath (with pkgs; [ curl coreutils gnused gnugrep jq zstd ])}:$PATH" ${pkgs.bash}/bin/bash \
       && [ -x "$native" ]; then
      echo >&2
      exec "$native" "$@"
    fi
    echo "claude: couldn't install it (offline?). Try again later, or by hand:" >&2
    echo "  curl -fsSL https://claude.ai/install.sh | bash" >&2
    exit 1
  '';

  freebuff = pkgs.writeShellScriptBin "freebuff" ''
    prefix="''${NPM_CONFIG_PREFIX:-$HOME/.npm-global}"
    bin="$prefix/bin/freebuff"
    if [ ! -x "$bin" ]; then
      echo "freebuff: first run — installing Freebuff (npm install -g freebuff, into $prefix) …" >&2
      if ! NPM_CONFIG_PREFIX="$prefix" NPM_CONFIG_UPDATE_NOTIFIER=false PATH="${pkgs.nodejs}/bin:$PATH" \
           ${pkgs.nodejs}/bin/npm install -g --no-fund --no-audit --loglevel=error freebuff >&2 \
         || [ ! -x "$bin" ]; then
        echo "freebuff: couldn't install it (offline?). Try again later, or: npm install -g freebuff" >&2
        exit 1
      fi
    fi
    # Its launcher is a node script (#!/usr/bin/env node).
    PATH="$PATH:${pkgs.nodejs}/bin" exec "$bin" "$@"
  '';

  # T3 Code: its releases move faster than nixpkgs, so it installs itself
  # (like claude and freebuff above). node-pty may need compiling.
  t3 = pkgs.writeShellScriptBin "t3" ''
    prefix="''${NPM_CONFIG_PREFIX:-$HOME/.npm-global}"
    bin="$prefix/bin/t3"
    export PATH="$PATH:${pkgs.lib.makeBinPath (with pkgs; [ nodejs python3 gcc gnumake ])}"
    if [ ! -x "$bin" ]; then
      echo "t3: first run — installing T3 Code (npm install -g t3, into $prefix) …" >&2
      NPM_CONFIG_PREFIX="$prefix" NPM_CONFIG_UPDATE_NOTIFIER=false \
        npm install -g --no-fund --no-audit --loglevel=error t3 >&2 && [ -x "$bin" ] \
        || { echo "t3: couldn't install it (offline?). Try again later." >&2; exit 1; }
    fi
    exec "$bin" "$@"
  '';

  # The repositories on your Gitea and GitHub, for the agents.
  h = s.homelab or { };
  server = s.homelabServer or "";
  agentGit = pkgs.writeShellApplication {
    name = "agent-git";
    runtimeInputs = with pkgs; [ gh tea git curl jq yq-go gitea-mcp-server github-mcp-server coreutils gnugrep ];
    runtimeEnv.GITEA_URLS = lib.concatStringsSep " " (
      [ "http://git.${h.domain or "home.arpa"}" ]
      ++ lib.optional (server != "") "http://${server}:3002"
      ++ [ "http://127.0.0.1:3002" ]);
    # `claude` is whichever is on your PATH (the self-updating one above).
    text = builtins.readFile ../pkgs/scripts/agent-git.sh;
  };

  # OpenCode, with the local-model list refreshed each time it starts.
  opencode = lib.hiPrio (pkgs.writeShellScriptBin "opencode" ''
    ${agentGit}/bin/agent-git sync >/dev/null 2>&1 || true
    exec ${pkgs.opencode}/bin/opencode "$@"
  '');

  # Claude Code against this machine's Ollama (it speaks Anthropic's API).
  claudeLocal = pkgs.writeShellScriptBin "claude-local" ''
    model=''${1:-}
    case "$model" in -*|"") model="" ;; *) shift ;; esac
    if [ -z "$model" ]; then
      models=$(ollama list 2>/dev/null | ${pkgs.gawk}/bin/awk 'NR>1 {print $1}')
      [ -n "$models" ] || { echo "claude-local: no local models yet (ai-models)"; exit 1; }
      model=$(printf '%s\n' "$models" | ${pkgs.gum}/bin/gum choose --header "Which local model?") || exit 0
    fi
    export ANTHROPIC_BASE_URL=http://127.0.0.1:11434 ANTHROPIC_AUTH_TOKEN=ollama ANTHROPIC_API_KEY=""
    # its small background tasks must use a local model too
    export ANTHROPIC_DEFAULT_HAIKU_MODEL="$model"
    export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
    # how much the local model holds, so long sessions are trimmed in time
    export CLAUDE_CODE_MAX_CONTEXT_TOKENS=${toString ((s.ai or { }).contextLength or 32768)}
    exec ${claude}/bin/claude --model "$model" "$@"
  '';

  # Pick a project, open the agent there in a terminal.
  agentHere = pkgs.writeShellApplication {
    name = "agent-here";
    runtimeInputs = with pkgs; [ coreutils findutils larbs-dmenu ];
    text = ''
      agent=''${1:?usage: agent-here claude|claude-local|opencode|freebuff}
      base="$HOME/projects"
      dirs=$( { [ -d "$base" ] && find "$base" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -printf '%f\n' | sort; } || true)
      pick=$(printf '%s\n' "$dirs" "~ (home folder)" | sed '/^$/d' | dmenu -i -l 15 -p "$agent in which project?") || exit 0
      case "$pick" in
        "~ (home folder)") dir="$HOME" ;;
        *) dir="$base/$pick" ;;
      esac
      [ -d "$dir" ] || dir="$HOME"
      cd "$dir"
      # When you quit the agent you're left in a shell in that project.
      # shellcheck disable=SC2016  # expanded by the inner sh, on purpose
      exec st -e sh -c '"$1"; exec "''${SHELL:-sh}"' sh "$agent"
    '';
  };
  # Chat with a local model: pick one, open it in a terminal.
  aiLocal = pkgs.writeShellApplication {
    name = "ai-local";
    runtimeInputs = with pkgs; [ coreutils gnused gawk larbs-dmenu libnotify ];
    text = ''
      default=qwen3.5:4b
      models=$(ollama list 2>/dev/null | awk 'NR>1 {print $1}' || true)
      if [ -z "$models" ]; then
        ans=$(printf 'Download %s (3.3 GB)\nCancel\n' "$default" | dmenu -i -p "No local models yet.") || exit 0
        case "$ans" in Download*) ;; *) exit 0 ;; esac
        # shellcheck disable=SC2016  # expanded by the inner sh, on purpose
        exec st -t "ollama" -e sh -c 'ollama pull "$1" && exec ollama run "$1"; echo; echo "Download failed (offline? is ollama running: systemctl status ollama)"; read -r _' sh "$default"
      fi
      m=$(printf '%s\n' "$models" | dmenu -i -l 10 -p "Chat with which local model?") || exit 0
      [ -n "$m" ] || exit 0
      exec st -t "ollama $m" -e ollama run "$m"
    '';
  };
  aiModels = pkgs.writeShellApplication {
    name = "ai-models";
    runtimeInputs = with pkgs; [ gum curl jq gawk gnused gnugrep coreutils util-linux python3Packages.huggingface-hub ];
    text = builtins.readFile ../pkgs/scripts/ai-models.sh;
  };

  # Unsloth Studio: install on first run (their installer, like Claude Code's),
  # then serve on localhost and open it. Build tools are for its llama.cpp
  # (GGUF export); rocminfo lets it pick the right AMD GPU target.
  unslothStudio = pkgs.writeShellApplication {
    name = "unsloth-studio";
    runtimeInputs = with pkgs; [ curl coreutils gnugrep gnused gawk git cmake gcc gnumake pkg-config
                                 pciutils rocmPackages.rocminfo xdg-utils libnotify ];
    text = ''
      home=''${UNSLOTH_STUDIO_HOME:-$HOME/.unsloth/studio}
      bin="$HOME/.local/bin/unsloth"
      port=''${UNSLOTH_PORT:-8890}
      if [ ! -x "$bin" ]; then
        echo "unsloth-studio: first run — installing Unsloth Studio into $home (several GB) …"
        # Theirs, as documented; no autostart service (we start it below), no apt.
        if ! curl -fsSL https://unsloth.ai/install.sh | UNSLOTH_SKIP_AUTOSTART=1 sh || [ ! -x "$bin" ]; then
          echo "unsloth-studio: install failed (offline? out of disk?). Run it again to retry."
          read -r -p "Enter to close" _ || true
          exit 1
        fi
      fi
      # it lists and runs what Ollama has: one store for both
      export OLLAMA_MODELS=${config.services.ollama.models}
      if [ -n "''${UNSLOTH_SERVE:-}" ]; then
        # for your other devices (Tailscale only). Studio asks for its password;
        # its server-side tools run commands as you, so they're off here.
        exec "$bin" studio -H 0.0.0.0 -p "$port" --disable-tools
      fi
      if curl -fs -o /dev/null --max-time 2 "http://127.0.0.1:$port"; then
        xdg-open "http://127.0.0.1:$port" >/dev/null 2>&1 &
        exit 0
      fi
      ( for _ in $(seq 120); do
          sleep 1
          curl -fs -o /dev/null --max-time 2 "http://127.0.0.1:$port" && { xdg-open "http://127.0.0.1:$port" >/dev/null 2>&1; exit 0; }
        done ) &
      echo "Unsloth Studio on http://127.0.0.1:$port — close this window to stop it."
      exec "$bin" studio -H 127.0.0.1 -p "$port"
    '';
  };
in
let
  # A desktop shares its AI over Tailscale (ai.serveTailnet = false: no).
  serveTailnet = s.device == "desktop" && ((s.ai or { }).serveTailnet or true);
  # Without the homelab module, a separate home server can use Ollama here
  # (homelab.aiFrom there). Ollama has no password: any tailnet device can use it.
  serveOllama = serveTailnet && !(s.modules.homelab or false);
in
{
  imports = [ ../shared/ollama.nix ];
  services.ollama.host = lib.mkIf serveOllama "0.0.0.0";   # firewall: Tailscale only
  # (with the homelab module, its own port list opens Studio's)
  networking.firewall.interfaces.tailscale0.allowedTCPPorts =
    lib.mkIf serveTailnet ([ 8890 ] ++ lib.optional serveOllama 11434);
  # Unsloth Studio, always on. The first start installs it (several GB).
  systemd.user.services.unsloth-studio = lib.mkIf serveTailnet {
    description = "Unsloth Studio for your tailnet";
    wantedBy = [ "default.target" ];
    unitConfig.ConditionUser = s.username;
    path = [ "/run/current-system/sw" ];       # its installer needs sh, tar, …
    environment = {
      UNSLOTH_SERVE = "1";
      NIX_LD = "/run/current-system/sw/share/nix-ld/lib/ld.so";
      NIX_LD_LIBRARY_PATH = "/run/current-system/sw/share/nix-ld/lib";
    } // lib.optionalAttrs ((s.aiModelsDir or null) != null) { HF_HOME = "${s.aiModelsDir}/huggingface"; };
    serviceConfig = { ExecStart = "${unslothStudio}/bin/unsloth-studio"; Restart = "on-failure"; RestartSec = 300; };
  };
  # PyTorch's ROCm/CUDA wheels (Unsloth) load these through nix-ld.
  programs.nix-ld.libraries = with pkgs; [ libdrm numactl elfutils zlib ];
  users.users.${s.username} = {
    extraGroups = [ "kvm" "render" ];          # Cowork's VM; /dev/kfd (AMD compute)
    linger = lib.mkIf serveTailnet true;       # Studio is up without a login
  };
  my.packages = [ pkgs.claude-desktop claude freebuff agentHere aiLocal aiModels unslothStudio pkgs.nodejs
                  agentGit opencode claudeLocal t3 pkgs.gh pkgs.tea ];

  my.menu."AI" = [
    { label = "Claude (desktop app: Chat, Cowork, Code)"; run = "claude-desktop"; }
    { label = "Claude Code in a terminal (pick a project)"; run = "agent-here claude"; }
    { label = "Freebuff — free coding agent (pick a project)"; run = "agent-here freebuff"; }
    { label = "T3 Code (one window for your coding agents)"; run = "st -t t3code -e t3"; }
    { label = "Claude Code on a local model (pick a project)"; run = "agent-here claude-local"; }
    { label = "OpenCode (pick a project)"; run = "agent-here opencode"; }
    { label = "Connect agents to GitHub and Gitea"; run = "agent-git"; mode = "term"; }
    { label = "Local AI chat (Ollama, offline)"; run = "ai-local"; }
    { label = "Get models from Hugging Face"; run = "ai-models"; mode = "tty"; }
    { label = "Local AI: point Neb at a model"; run = "st -e modtui"; }
    { label = "Unsloth Studio — fine-tune your own models"; run = "st -t unsloth -e unsloth-studio"; }
  ];
}
