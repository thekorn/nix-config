{
  config,
  pkgs,
  lib,
  ...
}: let
  minimalTmuxStatus = pkgs.tmuxPlugins.minimal-tmux-status;
  sshTmuxConfig = pkgs.writeText "tmux-ssh.conf" ''
    source-file "${config.home.homeDirectory}/.config/tmux/tmux.conf"

    unbind C-a
    set -g prefix C-b
    bind C-b send-prefix

    set -g @minimal-tmux-fg "#2E3440"
    set -g @minimal-tmux-bg "#D08770"
    set -g @minimal-tmux-status-right-extra " (SSH #h)"
    run-shell ${minimalTmuxStatus.rtp}
  '';
  workstation = config.custom.profile == "workstation";
in {
  options.custom.zsh.enable = lib.mkEnableOption "Zsh";

  config = lib.mkIf config.custom.zsh.enable (lib.mkMerge [
    {
      home.packages = with pkgs; [curl];
      programs.zsh = {
        enable = true;
        enableCompletion = true;
        completionInit = lib.mkAfter ''
          zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|=*' 'l:|=* r:|=*'
        '';
        autosuggestion.enable = true;
        autocd = true;
        syntaxHighlighting.enable = true;

        shellAliases = {
          # eza vs ls
          ls = "eza";
          ll = "eza --long --header --git --icons auto";
          tree = "ll --tree --level=4 -a -I=.git --git-ignore";

          # git
          ## Goes up the tree to the git root dir
          "g-" = ''cd $(git rev-parse --show-toplevel || echo ".")'';
          "cm" = "git cm"; # alternatively use "ocm" for opencommit
          "cma" = "git add . && cm";
          "cmap" = "cma && git push";

          # lazygit
          lg = "lazygit";

          ## git
          cbr = ''git branch --sort=-committerdate | fzf --header "Checkout Recent Branch" --preview "git diff --color=always {1}" --pointer="" | xargs git checkout'';

          ## neovim
          vi = "nvim";
          vim = "nvim";

          ## CTF
          akacurl = "curl -H '$APH' -H 'bf-debug: true'";
          akastgcurl = "curl -H '$APH' -H 'bf-debug: true' --resolve '*:443:23.50.55.49'";
        };

        zprof.enable = false;

        initContent = lib.mkAfter ''
          setopt AUTO_PUSHD
          setopt PUSHD_IGNORE_DUPS
          setopt PUSHD_MINUS

          # HIST_IGNORE_SPACE only skips a leading space; also skip tabs and other whitespace
          _skip_whitespace_led_history() { [[ $1 != [[:space:]]* ]] }
          autoload -Uz add-zsh-hook
          add-zsh-hook zshaddhistory _skip_whitespace_led_history
        '';

        sessionVariables = {
          # CTF
          APH = "Pragma: akamai-x-get-cache-tags, akamai-x-cache-on, akamai-x-cache-remote-on, akamai-x-check-cacheable, akamai-x-get-cache-key, akamai-x-get-extracted-values, akamai-x-get-nonces, akamai-x-get-ssl-client-session-id, akamai-x-get-true-cache-key, akamai-x-serial-no, akamai-x-get-request-id, akamai-x-request-trace, akamai-x--meta-trace, akama-xi-get-extracted-values";
        };

        dirHashes = {
          nix = "$HOME/.config/nix";
          devel = "$HOME/devel";
          github = "$HOME/devel/github.com";
          bitbucket = "$HOME/devel/bitbucket.org";
          thekorn = "$HOME/devel/github.com/thekorn";
          burdastudios = "$HOME/devel/bitbucket.org/burdastudios";
          bfops = "$HOME/devel/gitlab.bfops.io";
        };

        oh-my-zsh.enable = false;

        siteFunctions = {
          mkcd = ''
            mkdir --parents "$1" && cd "$1"
          '';
          ccd = ''
            setopt localoptions errreturn

            if (( $# != 1 )); then
              echo "usage: ccd <git-remote-url>" >&2
              return 1
            fi

            local url="$1"
            local host repo_path target

            if [[ "$url" =~ '^https?://([^/]+)/(.+)$' ]]; then
              host="$match[1]"
              repo_path="$match[2]"
            elif [[ "$url" =~ '^git@([^:]+):(.+)$' ]]; then
              host="$match[1]"
              repo_path="$match[2]"
            elif [[ "$url" =~ '^ssh://git@([^/]+)/(.+)$' ]]; then
              host="$match[1]"
              repo_path="$match[2]"
            elif [[ "$url" =~ '^git://([^/]+)/(.+)$' ]]; then
              host="$match[1]"
              repo_path="$match[2]"
            else
              echo "ccd: unsupported git remote url: $url" >&2
              return 1
            fi

            repo_path="''${repo_path%.git}"
            repo_path="''${repo_path%/}"

            target="$HOME/devel/$host/$repo_path"

            if [[ -d "$target" ]]; then
              cd "$target"
              return 0
            fi

            mkdir -p "''${target:h}"
            git clone "$url" "$target"
            cd "$target"
          '';
        };
      };
    }

    (lib.mkIf workstation {
      programs.oh-my-posh.enableZshIntegration = false;

      programs.zsh = {
        initContent = lib.mkMerge [
          (lib.mkBefore ''
            if [[ -n "$SSH_CONNECTION" && -z "$TMUX" && "$TERM" != "dumb" ]] && [[ -t 0 && -t 1 ]]; then
              exec ${pkgs.tmux}/bin/tmux -L ssh -f ${sshTmuxConfig} new-session -A -s default
            fi
          '')
          (lib.mkAfter ''
            if [[ -n "$SSH_CONNECTION" ]]; then
              eval "$(${lib.getExe config.programs.oh-my-posh.package} init zsh --config ${./dotfiles/oh-my-posh/material.omp.json})"
            else
              eval "$(${lib.getExe config.programs.oh-my-posh.package} init zsh --config ${config.xdg.configHome}/oh-my-posh/config.json)"
            fi
          '')
        ];

        siteFunctions = {
          nixswitch = ''
            sudo -H nix run nix-darwin/master#darwin-rebuild -- switch --flake ~/.config/nix#$(hostname)
          '';
          update-server = ''
            local host failed=0

            for host in thekorn-server thekorn-server-2 thekorn-mini; do
              echo "Deploying $host..."
              if ! nix run ~/.config/nix#deploy-$host; then
                echo "update-server: failed to deploy $host" >&2
                failed=1
              fi
            done

            return $failed
          '';
          update = ''
            setopt localoptions errreturn
            unsetopt auto_pushd
            local oldpwd=$PWD
            cd ~/.config/nix || return
            {
              git pull
              nix flake update --commit-lock-file
              # Push the new lock only after every host evaluates and this one switched.
              # Not `nix flake check --no-build`: Lix then refuses to copy changed
              # sources into the store, so skills checked by path fail to evaluate.
              nix eval --json .#checks --apply 'builtins.mapAttrs (_: builtins.mapAttrs (_: drv: drv.drvPath))' >/dev/null
              nixswitch
              git pu
            } always {
              cd "$oldpwd"
            }
            updateBrew
          '';
          updateBrew = ''
            setopt localoptions errreturn
            brew update
            brew upgrade --greedy --yes
          '';
        };
      };
    })

    (lib.mkIf (!workstation) {
      programs.zsh = {
        initContent = lib.mkBefore ''
          if [[ -n "$SSH_CONNECTION" && -z "$TMUX" && "$TERM" != "dumb" ]] && [[ -t 0 && -t 1 ]]; then
            exec ${pkgs.tmux}/bin/tmux new-session -A -s default
          fi
        '';
      };
    })

    (lib.mkIf workstation {
      programs.oh-my-posh = {
        enable = true;
        settings = builtins.fromJSON (builtins.readFile ./dotfiles/oh-my-posh/powerlevel10k_rainbow.omp.json);
      };
    })

    (lib.mkIf (!workstation) {
      programs.oh-my-posh = {
        enable = true;
        settings = builtins.fromJSON (builtins.readFile ./dotfiles/oh-my-posh/material.omp.json);
      };
    })
  ]);
}
