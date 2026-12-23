# CI metrics from the runner VM. Each runner's job hooks write a node_exporter
# textfile in the guest: whether the slot is busy, and how many jobs it ran for
# how long. thekorn-server's Prometheus scrapes them with the guest's
# node_exporter; its CI dashboard and alerts live in
# ../../configurations/thekorn-server/ci-metrics.nix.
{
  config,
  lib,
  pkgs,
  ...
}: let
  runners = (import ./runners.nix).${config.networking.hostName};
  metricsDir = "/var/lib/ci-metrics";
  slots = lib.concatLists (lib.mapAttrsToList (repo: cfg:
      map (i: {
        inherit repo;
        name = "${repo}-${toString i}";
      }) (lib.range 1 cfg.slots))
    runners);

  mkHook = import ../../../shared/ci-job-hook.nix {inherit lib pkgs metricsDir;};
in {
  microvm.vms.github-runner.config = {
    users.groups.ci-metrics = {};
    systemd.tmpfiles.rules = ["d ${metricsDir} 0775 root ci-metrics -"];
    services.prometheus.exporters.node.extraFlags = ["--collector.textfile.directory=${metricsDir}"];
    systemd.services = lib.listToAttrs (map (slot:
        lib.nameValuePair "github-runner-${slot.name}" {
          environment = {
            ACTIONS_RUNNER_HOOK_JOB_STARTED = "${mkHook slot "started"}";
            ACTIONS_RUNNER_HOOK_JOB_COMPLETED = "${mkHook slot "completed"}";
          };
          serviceConfig = {
            SupplementaryGroups = ["ci-metrics"];
            ReadWritePaths = [metricsDir];
          };
        })
      slots);
  };
}
