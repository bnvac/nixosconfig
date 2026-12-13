# Tieline — personal relationship graph (bnvac/osintproject): a local API the
# browser extension and agents talk to, exporting into your Obsidian vault.
#
#   http://127.0.0.1:8765     loopback only, no firewall port (app menu: Tieline)
#   token                     tieline token  → paste into the
#                             extension's options, then "Test connection"
#   extension                 chrome://extensions → Developer mode → Load
#                             unpacked → extension/ from a checkout of the repo
#   agents                    `tieline mcp` (stdio bridge)
#
# Runs as you, so it can write into the vault (created if missing).
#
# Research reader. Default: the offline heuristic one, so no key and no
# outbound calls. To use Claude for it instead, set in settings.local.nix
#   tieline.reader = "anthropic";
# This needs the `secrets` module on, with `anthropic-api-key` in
# secrets/secrets.yaml (see modules/secrets.nix). Without the key the service
# refuses to start (exit 2) rather than fail quietly.
# Vault: tieline.vault = "/home/you/Somewhere"; (default ~/Obsidian/Main).
#
# Pinned to a commit of the repo's main branch. To update, change `rev`, set
# sha256 = lib.fakeHash, rebuild, and paste the hash the error prints.
{ config, lib, pkgs, ... }:
let
  s = import ../settings.nix;
  t = s.tieline or { };
  home = "/home/${s.username}";
  vault = t.vault or "${home}/Obsidian/Main";
  claude = (t.reader or "heuristic") == "anthropic";
  secretsOn = lib.elem "secrets" (import ../picker.nix lib).on;
  rev = "b8c4c7206bd355a31a087e81ec25fc4b4d494f64";
  src = builtins.fetchTarball {
    url = "https://github.com/bnvac/osintproject/archive/${rev}.tar.gz";
    sha256 = "sha256-0jluVl2ox2R13d6KFqcxMeawxwSCMwqXLYgqzuMc/Q8=";
  };
in
{
  imports = [ "${src}/nix/nixos.nix" ];

  assertions = [{
    assertion = !claude || secretsOn;
    message = ''settings: tieline.reader = "anthropic" needs the secrets module (mod on secrets) with anthropic-api-key in secrets/secrets.yaml.'';
  }];

  services.tieline = {
    enable = true;
    user = s.username;
    group = "users";
    settings = {
      paths.vault_dir = vault;
      privacy.sensitive_policy = "block";
    } // lib.optionalAttrs (claude && secretsOn) {
      research = {
        provider = "anthropic";
        api_key_file = config.sops.secrets.anthropic-api-key.path;
      };
    };
  };

  # The service bind-mounts the vault, so it must exist before it starts.
  # Made as you ("+" = outside the sandbox), so ~/Obsidian isn't root-owned.
  systemd.services.tieline.serviceConfig.ExecStartPre =
    "+${pkgs.util-linux}/bin/runuser -u ${s.username} -- ${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg vault}";

  # The `tieline` command (token, me, import, export…) uses the service's
  # config and data, not a second copy under ~/.config.
  environment.sessionVariables.TIELINE_CONFIG = "/etc/tieline/config.toml";

  my.selfhosted.Tieline = "http://127.0.0.1:8765";
} // lib.optionalAttrs (claude && secretsOn) {
  sops.secrets.anthropic-api-key.owner = s.username;
}
