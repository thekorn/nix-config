{
  inputs,
  username,
  ...
}: {
  imports = [
    ./shared/homebrew.common.nix
    ./shared/homebrew.studio.nix
    ./shared/homebrew.private.nix
    ./shared/home.private.nix
    ./shared/fonts.nix
    ./shared/preferences.nix
    ./shared/networking.nix
    ../../home/shared/devel/ladybird.nix
  ];

  custom.preferences.blockAllIncoming = false;
  custom.preferences.dockTerminal = "/Applications/Rex.app";
  # Still on Determinate Nix; remove when migrating this host to Lix.
  nix.enable = false;

  home-manager.users.${username} = {pkgs, ...}: {
    imports = [
      inputs.agent-skills.homeManagerModules.default
      ../../home/shared/profiles/darwin.nix
      ../../home/shared/work.nix
      ../../home/shared/private.nix

      #./shared/programs/qmk.nix
      #./shared/programs/steam.nix
      # package not working, use homebrew
      #../../home/shared/devel/rpi.darwin.nix
    ];

    home.packages = with pkgs; [
      zulu17

      prismlauncher

      keymapp
      #llm-agents.gemini-cli
      llm-agents.cursor-agent
      #whatsapp-for-mac
      uv
    ];

    programs.agentSkills = {
      enable = true;
      targets.claude = true;
      skills = inputs.agent-skills.profiles.private;
    };

    custom = {
      #git.commitMessageTool = "amp";
      git.commitMessageModel = "gpt-5.6-luna";
      ghostty.fontSize = 21;
      rex.enable = true;
    };
  };
}
