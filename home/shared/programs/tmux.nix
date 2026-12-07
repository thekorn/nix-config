{
  config,
  lib,
  osConfig ? {},
  pkgs,
  ...
}: let
  cfg = config.custom.tmux;
  workstation = config.custom.profile == "workstation";

  configuredHostName = lib.attrByPath ["networking" "hostName"] null osConfig;
  extraHostname =
    if configuredHostName != null && configuredHostName != ""
    then configuredHostName
    else "default";
in {
  options.custom.tmux = {
    enable = lib.mkEnableOption "tmux";
    statusBarBackgroundColor = lib.mkOption {
      type = lib.types.str;

      # green: #A3BE8C
      # red: #BF616A
      # blue: #5E81AC
      default = "#A3BE8C";

      description = "Background color for the tmux status bar on server profiles.";
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      programs.zsh = {
        enable = true;
        sessionVariables = {
          TMUX_SESSIONIZER_DIRS = "${config.home.homeDirectory}/devel";
          TMUX_SESSIONIZER_DEPTH = 4;
          TMUX_SESSIONIZER_BIND = "S";
          TMUX_SESSIONIZER_GIT_ONLY = "1";
        };
      };
      programs.tmux = {
        enable = true;
        historyLimit = 5000;
        secureSocket = false;
        terminal = "screen-256color";
        newSession = false;

        plugins = with pkgs; [tmuxPlugins.pain-control];

        extraConfig = ''
          set -g default-terminal "screen-256color" # colors!
          set -as terminal-features ",xterm-256color:RGB"
          setw -g xterm-keys on
          set -s escape-time 10                     # faster command sequences
          set -sg repeat-time 600                   # increase repeat timeout
          set -s focus-events on

          bind-key r source-file ~/.config/tmux/tmux.conf \; display-message "~/.config/tmux/tmux.conf reloaded"
          bind-key N run-shell "zsh -i -c 'ts $1' _ ~/.config/nix"

          bind Enter copy-mode # enter copy mode

          set-option -g detach-on-destroy off       # dont quit the terminal session if there is at least one other tmux session running
        '';
      };
    }

    (lib.mkIf workstation {
      programs.zsh = {
        sessionVariables = {
          TMUX_SESSIONIZER_EXTRA_DIRS = "/tmp ${config.home.homeDirectory}/.config/nix";
        };
      };

      programs.tmux = {
        shortcut = "a";

        plugins = with pkgs; [tmuxPlugins.nord];

        extraConfig = ''
          set -g status-right "#{prefix_highlight}#[fg=brightblack,bg=black,nobold,noitalics,nounderscore]#[fg=white,bg=brightblack] %Y-%m-%d #[fg=white,bg=brightblack,nobold,noitalics,nounderscore]#[fg=white,bg=brightblack] %H:%M #[fg=cyan,bg=brightblack,nobold,noitalics,nounderscore]#[fg=black,bg=cyan,bold] #h "
          set -g status-left-length 32              # we have more space on the session name field

          # workmux
          #bind C-d display-popup -h 30 -w 100 -E "workmux dashboard"
          #bind C-s run-shell "workmux sidebar"
        '';
      };
    })

    (lib.mkIf (!workstation) {
      programs.zsh = {
        sessionVariables = {
          TMUX_SESSIONIZER_EXTRA_DIRS = "/tmp";
        };
      };

      programs.tmux = {
        shortcut = "b";

        plugins = with pkgs; [
          {
            plugin = tmuxPlugins.minimal-tmux-status; # as now available in nixpkgs
            extraConfig = ''
              set -g @minimal-tmux-fg "#2E3440"
              set -g @minimal-tmux-bg "${cfg.statusBarBackgroundColor}"
              set -g @minimal-tmux-status-right-extra " (${lib.escapeShellArg extraHostname})"
            '';
          }
        ];
      };
    })
  ]);
}
