{pkgs, ...}: {
  home.packages = with pkgs; [
    llm-agents.amp
    # llm-agents.amp-desktop  #<-- nix version is linux only
    llm-agents.claude-code
    llm-agents.claude-desktop
    llm-agents.pi
    uv
  ];
  programs.discord.enable = true;
}
