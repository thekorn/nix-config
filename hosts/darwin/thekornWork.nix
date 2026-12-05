{
  inputs,
  username,
  ...
}: {
  imports = [
    ./shared/homebrew.common.nix
    ./shared/homebrew.work.nix
    ./shared/home.work.nix
    ./shared/fonts.nix
    ./shared/preferences.nix
    ./shared/networking.nix
  ];
  # Still on Determinate Nix; remove when migrating this host to Lix.
  nix.enable = false;
  custom.preferences.dockTerminal = "/Applications/Rex.app";
  ids.gids.nixbld = 30000;

  home-manager.users.${username} = {pkgs, ...}: {
    imports = [
      inputs.agent-skills.homeManagerModules.default
      ../../home/shared/profiles/darwin.nix
      ../../home/shared/work.nix
    ];

    home.packages = with pkgs; [
      zulu17
    ];

    programs.agentSkills = {
      enable = true;
      targets.claude = false;

      skills = inputs.agent-skills.profiles.work;
    };

    custom = {
      git.commitMessageTool = "cursor";
      git.commitMessageModel = "gpt-5.6-luna";
      ghostty.fontSize = 19;
      workmux.defaultAgent = "cursor-agent";
      rex.enable = true;
    };
  };
}
