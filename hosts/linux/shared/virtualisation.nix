# Docker for the primary user.
{users, ...}: {
  virtualisation.docker.enable = true;
  users.extraGroups.docker.members = [users.private];
}
