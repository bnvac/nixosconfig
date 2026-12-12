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
# API on http://127.0.0.1:11434 only (not opened in the firewall).
{ pkgs, lib, ... }:
let s = import ../settings.nix; gpu = s.gpu or "none";
in {
  services.ollama = {
    enable = true;
    package = if gpu == "nvidia" then pkgs.ollama-cuda
              else if gpu == "none" then pkgs.ollama
              else pkgs.ollama-vulkan;
    environmentVariables = lib.mkIf (gpu != "nvidia" && gpu != "none") { OLLAMA_VULKAN = "1"; };
  };
}
