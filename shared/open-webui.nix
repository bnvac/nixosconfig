# Open WebUI: a browser chat for this machine's Ollama. Shared by the
# `assistant` module and the homelab (which puts it on your tailnet).
# No login of its own (WEBUI_AUTH=False): only this machine, or with the
# homelab only your Tailscale devices, can reach it.
{ ... }:
{
  imports = [ ./ollama.nix ];
  services.open-webui = {
    enable = true; port = 8088; openFirewall = false;
    environment = { OLLAMA_API_BASE_URL = "http://127.0.0.1:11434"; WEBUI_AUTH = "False"; };
  };
}
