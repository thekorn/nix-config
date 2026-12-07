{
  config,
  lib,
  pkgs,
  users,
  ...
}: let
  enabled = config.home.username != users.work;
  cfg = config.custom.attic;
  atticConfig = "${config.xdg.configHome}/attic/config.toml";
  watchStore = pkgs.writeShellScript "attic-watch-store" ''
    while [[ ! -s "${atticConfig}" ]]; do
      sleep 60
    done

    exec ${lib.getExe pkgs.attic-client} watch-store home:home
  '';
in {
  # Off where untrusted builds share the Nix store (thekorn-mini's bare-metal
  # CI runners): their output must not reach the trusted `home` cache.
  options.custom.attic.watchStore = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Upload every new Nix store path to the home Attic cache.";
  };

  config = lib.mkIf enabled (lib.mkMerge [
    {
      home.packages = [pkgs.attic-client];
    }

    (lib.mkIf (cfg.watchStore && pkgs.stdenv.hostPlatform.isLinux) {
      systemd.user.services.attic-watch-store = {
        Unit = {
          Description = "Upload new Nix store paths to the home Attic cache";
          After = ["network-online.target"];
        };
        Service = {
          ExecStart = watchStore;
          Restart = "on-failure";
          RestartSec = 60;
        };
        Install.WantedBy = ["default.target"];
      };
    })

    (lib.mkIf (cfg.watchStore && pkgs.stdenv.hostPlatform.isDarwin) {
      launchd.agents.attic-watch-store = {
        enable = true;
        config = {
          ProgramArguments = [(toString watchStore)];
          RunAtLoad = true;
          KeepAlive = true;
          ProcessType = "Background";
          ThrottleInterval = 60;
        };
      };
    })
  ]);
}
