# Ollama — local models — shared by the `ai` and `assistant` modules. Both
# import this file by path, so NixOS loads it once even with both on.
#
# Backend by settings `gpu`:
#   nvidia      → CUDA
#   amd / intel → Vulkan on the stock Mesa driver (not ROCm: many Radeon cards,
#                 e.g. the RX 6700 series, aren't ROCm targets and Ollama then
#                 silently falls back to the CPU)
#   none        → CPU (works; pick a small model, e.g. qwen3.5:4b)
#
# API on http://127.0.0.1:11434. With the `ai` module a desktop also answers on
# Tailscale, so the home server can use its models (ai.serveTailnet = false: no).
#
# Models downloaded elsewhere (Unsloth Studio, LM Studio, Hugging Face,
# ~/Downloads) are added to Ollama by themselves, within a couple of minutes
# (pkgs/scripts/model-share.py; `ai-models share` does it now). So they show
# up in Open WebUI too. Off: ai.shareModels = false.
#
# Models on their own partition (settings, or just run `ai-models disk`):
#   aiModelsDir = "/mnt/models";                          # where models live
#   aiModelsDevice = "/dev/disk/by-uuid/…";               # optional: mount it there
# Ollama's models go to <dir>/ollama, Hugging Face downloads (Unsloth,
# transformers, `hf download`) to <dir>/huggingface. Mounted with nofail: a
# missing disk never stops the machine booting (Ollama just waits for it).
{ config, pkgs, lib, ... }:
let
  s = import ../settings.nix;
  gpu = s.gpu or "none";
  dir = s.aiModelsDir or null;
  dev = s.aiModelsDevice or null;
  own = dir != null;
  home = "/home/${s.username}";
  share = (s.ai or { }).shareModels or true;
  shareDirs = lib.optional own "${dir}/huggingface/hub" ++ map (d: "${home}/${d}") [
    ".cache/huggingface/hub" ".lmstudio/models" ".cache/lm-studio/models" ".unsloth" "Downloads"
  ];
in {
  services.ollama = {
    enable = true;
    package = if gpu == "nvidia" then pkgs.ollama-cuda
              else if gpu == "none" then pkgs.ollama
              else pkgs.ollama-vulkan;
    environmentVariables = {
      # How much a model can hold at once. Ollama's default (4k on most cards)
      # is far too small for coding agents; more needs more GPU memory.
      OLLAMA_CONTEXT_LENGTH = toString ((s.ai or { }).contextLength or 32768);
    } // lib.optionalAttrs (gpu != "nvidia" && gpu != "none") { OLLAMA_VULKAN = "1"; };
    # A fixed user: files keep one owner (the default throwaway user gets a new
    # id now and then), and the store is readable, so Unsloth Studio can use it
    # too (the throwaway user's is hidden under /var/lib/private).
    user = "ollama";
  } // lib.optionalAttrs own {
    models = "${dir}/ollama";
  };

  fileSystems = lib.mkIf (own && dev != null && config.services.ollama.enable) {
    ${dir} = { device = dev; fsType = "auto"; options = [ "nofail" "x-systemd.device-timeout=10s" ]; };
  };
  systemd.services.ollama.unitConfig.RequiresMountsFor = lib.mkIf (own && config.services.ollama.enable) [ dir ];
  systemd.tmpfiles.rules = lib.optionals (own && config.services.ollama.enable) [
    "d ${dir}/ollama 0755 ollama ollama -"
    "d ${dir}/huggingface 0775 ${s.username} users -"
  ];
  systemd.services.model-share = lib.mkIf (share && config.services.ollama.enable) {
    description = "Add models downloaded elsewhere to Ollama";
    after = [ "ollama.service" ];
    path = [ pkgs.coreutils ];
    environment = {
      SHARE_DIRS = lib.concatStringsSep ":" shareDirs;
      OLLAMA_MODELS = config.services.ollama.models;
      STATE_FILE = "/var/lib/model-share/state.json";
      GGUF_DIR = "${config.services.ollama.models}/gguf";
    };
    script = ''
      # LM Studio sees them under "ollama"
      if [ -d ${home}/.lmstudio/models ] && [ ! -e ${home}/.lmstudio/models/ollama ]; then
        ln -s ${config.services.ollama.models}/gguf ${home}/.lmstudio/models/ollama
      fi
      SHARE_USER_UID=$(id -u ${s.username}) exec ${pkgs.python3}/bin/python3 ${../pkgs/scripts/model-share.py}
    '';
    serviceConfig = { Type = "oneshot"; StateDirectory = "model-share"; Nice = 15; IOSchedulingClass = "idle"; };
  };
  systemd.timers.model-share = lib.mkIf share {
    wantedBy = [ "timers.target" ];
    timerConfig = { OnBootSec = "2min"; OnUnitInactiveSec = "2min"; };
  };

  environment.sessionVariables = lib.mkIf own {
    HF_HOME = "${dir}/huggingface";
    AI_MODELS_DIR = dir;
  };
}
