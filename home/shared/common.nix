{lib, ...}: {
  options.custom.profile = lib.mkOption {
    type = lib.types.enum ["workstation" "server"];
    default = "workstation";
    description = "Which variant of the shell, Git and tmux setup to use: the full desktop one, or the lighter one for headless Linux hosts.";
  };

  imports = [
    ./programs/1password.nix
    ./programs/bat.nix
    ./programs/eza.nix
    ./programs/fzf.nix
    ./programs/git.nix
    ./programs/git-codex-commit-message.nix
    ./programs/git-amp-commit-message.nix
    ./programs/git-cursor-commit-message.nix
    ./programs/hunk.nix
    ./programs/tmux.nix
    ./programs/zsh.nix
    ./programs/zsh-plugins.nix
    ./programs/ssh.nix
    ./programs/nvim.nix
    ./programs/bottom.nix
    ./programs/lazygit.nix
    ./programs/ripgrep.nix
    ./programs/atuin.nix
    ./programs/zed.nix
    ./programs/pnpm.nix
    ./programs/bun.nix
    ./programs/android-studio.nix
    ./programs/btop.nix
    ./programs/vscode.nix
    ./programs/ghostty.nix
    ./programs/mpv.nix
    ./programs/codebook.nix
    ./programs/workmux.nix
    ./programs/herdr.nix
    ./programs/rex.nix
    ./programs/muse-inference.nix
    ./programs/zig.nix
    ./programs/check-gh-worker.nix

    ./devenvs/ctf.nix
    ./devenvs/flutter.nix
  ];

  config.home.sessionVariables = {
    PAGER = "less";
    CLICOLOR = 1;
    EDITOR = "nvim";
    XDG_DATA_DIRS = "$XDG_DATA_DIRS:/usr/local/share";

    # superfile needs xdg config home
    XDG_CONFIG_HOME = "$HOME/.config";
  };

  config.home.sessionPath = [
    "$HOME/.local/bin"
  ];
}
