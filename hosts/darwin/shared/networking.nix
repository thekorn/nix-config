{
  # The Rex app reaches other servers' tailnet addresses through the system
  # network, so the Mac itself must be on the tailnet.
  services.tailscale.enable = true;
}
