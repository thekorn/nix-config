{pkgs, ...}: {
  home.packages = with pkgs; [
    llm-agents.amp
    # llm-agents.amp-desktop  #<-- nix version is linux only
    llm-agents.claude-code
    llm-agents.claude-desktop
    llm-agents.pi
    llm-agents.antigravity-cli
    uv
  ];
  programs.discord.enable = true;
}
