{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.custom.git;
  cursorPrepareCommitMessage = pkgs.writeShellApplication {
    name = "cursor-prepare-commit-msg";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.git
      pkgs.llm-agents.grok
    ];
    text = builtins.readFile ./bin/git-prepare-commit-msg-cursor;
  };
in {
  config = lib.mkIf (cfg.enable && config.custom.profile == "workstation" && cfg.commitMessageTool == "cursor") {
    home.packages = [pkgs.llm-agents.grok];
    programs.git.hooks.prepare-commit-msg = "${cursorPrepareCommitMessage}/bin/cursor-prepare-commit-msg";
  };
}
