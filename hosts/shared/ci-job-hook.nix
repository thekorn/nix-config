# Job hooks of a GitHub runner slot (ACTIONS_RUNNER_HOOK_JOB_STARTED /
# _COMPLETED): each writes the slot's node_exporter textfile with whether it is
# busy and how many jobs it ran for how long. Used by the runner VMs
# (../linux/shared/github-runners/job-metrics.nix) and thekorn-mini.
#
# Counters live in the slot's .prom file, so they survive the ephemeral
# runner's restart after every job. A hook that fails would fail the job,
# so the script doesn't stop on errors.
{
  lib,
  pkgs,
  metricsDir,
}: slot: phase:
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
''
