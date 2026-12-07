# The runner hosts from ../../shared/github-runners/runners.nix, with the
# Prometheus job that carries each host's runner metrics. On the hosts with a
# runner VM (`vm`) that is the VM's job; thekorn-server's keeps its original
# name, so its history continues. thekorn-mini runs its runners on the host,
# so its own node_exporter job carries them.
builtins.mapAttrs (host: repos: rec {
  inherit repos;
  vm = host != "thekorn-mini";
  vmJob =
    if host == "thekorn-server"
    then "github-runner-vm"
    else if vm
    then "${host}-runner-vm"
    else host;
}) (import ../../shared/github-runners/runners.nix)
