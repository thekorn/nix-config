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

  # Counters live in the slot's .prom file, so they survive the ephemeral
  # runner's restart after every job. A hook that fails would fail the job,
  # so the script doesn't stop on errors.
  mkHook = slot: phase:
    pkgs.writeShellScript "ci-job-${phase}-${slot.name}.sh" ''
      export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.gawk]}
      file=${metricsDir}/${slot.name}.prom
      prev() { awk -v m="$1{" 'index($0, m) == 1 { v = $NF } END { print v + 0 }' "$file" 2>/dev/null || echo 0; }

      now=$(date +%s)
      started=$(prev ci_job_started_timestamp_seconds)
      last=$(prev ci_job_last_duration_seconds)
      jobs=$(prev ci_jobs_total)
      secs=$(prev ci_job_seconds_total)
      ${
        if phase == "started"
        then ''
          busy=1
          started=$now
        ''
        else ''
          busy=0
          if [ "$started" -gt 0 ]; then
            last=$((now - started))
            jobs=$((jobs + 1))
            secs=$((secs + last))
          fi
        ''
      }
      l='repo="${slot.repo}",runner="${slot.name}"'
      tmp=$(mktemp "$file.XXXXXX")
      cat > "$tmp" <<EOF
      # TYPE ci_jobs_total counter
      # TYPE ci_job_seconds_total counter
      ci_runner_busy{$l} $busy
      ci_job_started_timestamp_seconds{$l} $started
      ci_job_last_duration_seconds{$l} $last
      ci_jobs_total{$l} $jobs
      ci_job_seconds_total{$l} $secs
      EOF
      chmod 0644 "$tmp"
      mv "$tmp" "$file"
    '';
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
