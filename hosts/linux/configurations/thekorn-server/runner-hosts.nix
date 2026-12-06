# The runner hosts from ../../shared/github-runners/runners.nix, with the
# Prometheus job of each host's runner VM. thekorn-server's VM keeps its
# original job name, so its history continues.
builtins.mapAttrs (host: repos: {
  inherit repos;
  vmJob =
    if host == "thekorn-server"
    then "github-runner-vm"
    else "${host}-runner-vm";
}) (import ../../shared/github-runners/runners.nix)
