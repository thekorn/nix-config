{
  config,
  lib,
  ...
}: {
  imports = [
    ../common.nix
    ../common.packages.server.nix
    ../common.programs.server.nix
    ../devel.nix
  ];

  programs.home-manager.enable = true;
  home.stateVersion = "25.05";

  custom.btop.theme = "Default";
  custom.tmux.statusBarBackgroundColor = "#A3BE8C";

  services.ssh-agent.enable = true;
  # Keep an SSH_AUTH_SOCK the shell inherits, such as the socket a Rex terminal
  # gets for `rex forward ssh-agent`; home-manager only keeps forwarded sockets
  # from ssh logins and would otherwise replace it with the local agent.
  sshAuthSock.initialization.bash = lib.mkForce ''export SSH_AUTH_SOCK="''${SSH_AUTH_SOCK:-$XDG_RUNTIME_DIR/${config.services.ssh-agent.socket}}"'';
  programs.ssh.settings."*".AddKeysToAgent = "yes";
}
