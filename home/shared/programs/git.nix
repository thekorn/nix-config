{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.custom.git;
  workstation = config.custom.profile == "workstation";

  gitHelpers = pkgs.writeShellScriptBin "git-helpers" ''
    HASH="%C(always,yellow)%h%C(always,reset)"
    RELATIVE_TIME="%C(always,green)%ar%C(always,reset)"
    AUTHOR="%C(always,bold blue)%an%C(always,reset)"
    REFS="%C(always,red)%d%C(always,reset)"
    SUBJECT="%s"

    FORMAT="$HASH $RELATIVE_TIME{$AUTHOR{$REFS $SUBJECT"

    pretty_git_log() {
      ${pkgs.git}/bin/git log --graph --pretty="tformat:$FORMAT" $* |
      column -t -s '{' |
      less -XRS --quit-if-one-screen
    }

    remove_untracked_files() {
      ${pkgs.git}/bin/git ls-files --other --exclude-standard | xargs rm -rf
    }
  '';

  # Personal repositories and this one are signed with the machine's key.
  signedIncludes = signingkey:
    map (condition: {
      inherit condition;
      contents = {
        user = {
          email = "markus.korn@gmail.com";
          name = "Markus Korn";
          inherit signingkey;
        };
        commit = {gpgsign = true;};
      };
    }) ["gitdir:**/github.com/**" "gitdir:~/.config/nix"];

  workIncludes = map (condition: {
    inherit condition;
    contents = {
      user = {
        email = "markus.korn@burda.com";
        name = "Markus Korn";
      };
      core = {
        hooksPath = ".git/hooks";
      };
      # FIXME: default sign per 1password command not working
      commit = {gpgsign = false;};
      tag = {gpgsign = false;};
    };
  }) ["gitdir:**/bitbucket.org/burdastudios/**" "gitdir:**/gitlab.bfops.io/**"];
in {
  options.custom.git = {
    enable = lib.mkEnableOption "Git";
    commitMessageTool = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum [
        "codex"
        "cursor"
        "amp"
      ]);
      default = "codex";
      description = "Tool used by the prepare-commit-msg hook to generate commit messages.";
    };
    commitMessageModel = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "gpt-5.3-codex";
      description = "Codex model used to generate commit messages. Null uses the Codex CLI default.";
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    (lib.mkIf workstation {
      programs.git = {
        settings = {
          alias = {
            merges = "log --oneline --decorate --color=auto --merges --first-parent";

            # `git log` with patches shown
            dl = "log -p";
          };
          core = {
            pager = "less -R";
            autocrlf = "input";
          };
          pager = {
            diff = "hunk pager";
            show = "hunk pager";
          };
        };
        signing = {
          signer = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";
        };
        includes = signedIncludes "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQC5L9M3eLZlZNQKyxGFKBRHkklhu4vK8eR4gj9JBb08a1K9tJ5UnWaETGHWq+UM3C5RdYcc5ZGAyc30/9nzxLskb9zi7xo6/Exhn2myMs3Bcwq0d1l/OeBTtdwKdP9YGfnVgNk7ZoPZtNygQCUsd1XWGfqgpw0mQW7BNc+W3U7+i5MeAhoOBC9NVqx8/q/CWPo89S63UPolsiQfrv4paYDakx+yT0M1Wkh6jXvIGNsVRGL4BuqFhYhh5pckmAnPMuBTAQV9jrV4GnpZIF/Y4EGOCKFgeseCMWzX8bDaNeNwZHxKUjmNYLW9nN5ZcQ0UnAap+YlSPH2pGuLgUaN7SNB0nwL1nAEtJEh7cYRufQ2HVZBqUxR/8NoreXGelio0qHbEnF5OMC78KwGry2XmuMfB+Mtvmg2CmHJwqI8z5Vr9hh6vwr7EJV5luKgwOGjdbPKocHQSfwTNg4zdRtrEeumIBYVkFOdV4sAdiIlB+Jtn+o3ZKCpyIGQEoqfglG3FrX6bbWpdL5Ls0t5+JsNnny/Rz2o6PNax84Fgab98seRhdK5nG1q8O+Woz9OnstAFjU+A9Ex0XhLBazsrfpnR0ZY9gfqpUBb2EfwlRS00WmE02ay+4t7rZfkohGcC16ZmJIt8hd/K1wKDSs/CS9q81VGstlHQjRiIPs+LqPsqr6HUzQ==";
      };
    })

    (lib.mkIf (!workstation) {
      programs.git = {
        settings = {
          diff = {submodule = "log";};
        };
        includes = signedIncludes "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM2TeK+8hSMifAqXjBuWu0AyzqM+iMVEN7lk/+36cY9n thekorn-server";
      };
    })

    {
      home.packages = [gitHelpers];

      programs.git = {
        enable = true;
        ignores = [".codegraph/"];

        settings = {
          user = {
            name = "Markus Korn";
            email = "markus.korn@gmail.com";
          };
          credential = {
            "https://ampcode.com/" = {
              # The empty entry clears inherited helpers such as osxkeychain,
              # which would otherwise serve a cached, expired Amp token.
              helper = ["" "!amp git-credential-helper"];
            };
          };
          alias = {
            co = "checkout";
            cm = "commit";
            st = "status";
            br = "branch";
            pu = "push -u";
            put = "push -u --tags";
            type = "cat-file -t";
            dump = "cat-file -p";
            lg = "log --color --graph --pretty=format:'%Cred%h%Creset -%C(yellow)%d%Creset %s %Cgreen(%cr) %C(bold blue)<%an>%Creset' --abbrev-commit";
            diffc = "diff --cached";
            permission-reset = ''
              !git diff -p -R --no-color | grep -E "^(diff|(old|new) mode)" --color=never | git apply'';
            patch = "!git --no-pager diff --no-color";

            l = "!. ${gitHelpers}/bin/git-helpers && pretty_git_log";
            la = "!git l --all";
            lr = "!git l -30";
            lra = "!git lr --all";
            lgg = "!git l -G $1 -- $2";

            # list tags
            ltags = "!git for-each-ref --sort=creatordate --format '%(refname) %(creatordate)' refs/tags";
          };
          core = {
            editor = "nvim";
            whitespace = "trailing-space,space-before-tab";
          };
          push = {
            default = "current";
            followTags = true;
          };
          pull = {rebase = false;};
          init = {defaultBranch = "main";};
          commit = {
            # dont sign per default
            gpgsign = false;
          };
        };

        signing = {
          format = "ssh";
          signByDefault = true;
        };

        includes = lib.mkAfter (workIncludes
          ++ [
            {
              # pub clones git dependencies into ~/.pub-cache; fetch those via SSH.
              condition = "gitdir:~/.pub-cache/**";
              contents = {
                url = {
                  "git@gitlab.bfops.io:bf-flutter-packages/" = {
                    insteadOf = "https://gitlab.bfops.io/bf-flutter-packages/";
                  };
                };
              };
            }
          ]);
      };
    }
  ]);
}
