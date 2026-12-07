{
  # Activate the agent skill that the terminal-browser cask ships.
  home-manager.sharedModules = [
    {
      programs.agentSkills.externalSkills.terminal-browser = "/opt/homebrew/Caskroom/terminal-browser/*/terminal-browser/skills/default/terminal-browser";
    }
  ];

  homebrew = {
    enable = true;
    onActivation = {
      cleanup = "zap";
      extraFlags = [
        "--force-cleanup"
      ];
    };
    global.brewfile = true;
    masApps = {};
    casks = [
      "1password" # <- nix version is marked as broken
      "android-studio"
      "docker-desktop"
      "helium-browser"
      "google-chrome"
      "grok-build-app"
      "finetune"
      "codexbar"
      "tinycast"
      "ShayanAbbas1/dbdelve/dbdelve"
      "terminal-browser"
    ];
    taps = [
      "ShayanAbbas1/dbdelve"
    ];
    brews = [
      "kcov"
      "container" #<-- nix version fails to build on darwin (see HOTFIXES.md)
      "swiftformat" #<-- nix version needs swift, which fails to build on darwin
      "mpv" #<-- same swift build failure
    ];
  };
}
