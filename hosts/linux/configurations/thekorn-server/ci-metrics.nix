# CI metrics. Each runner's job hooks write a node_exporter textfile in the
# runner VM: whether the slot is busy, and how many jobs it ran for how long.
# Pass/fail per workflow comes from GitHub through Grafana's GitHub data
# source, because the job-completed hook doesn't learn the job's result.
{
  config,
  lib,
  pkgs,
  ...
}: let
  runners = import ./runners.nix;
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

  prometheus = {
    type = "prometheus";
    uid = "prometheus";
  };
  github = {
    type = "grafana-github-datasource";
    uid = "github";
  };
  timeseries = y: x: title: legend: expr: {
    type = "timeseries";
    inherit title;
    datasource = prometheus;
    gridPos = {
      inherit x y;
      w = 12;
      h = 8;
    };
    targets = [
      {
        refId = "A";
        inherit expr;
        legendFormat = "{{${legend}}}";
      }
    ];
  };
  # The GitHub data source needs a workflow to list runs, so each workflow a
  # repository names in runners.nix gets its own table.
  workflows = lib.concatLists (lib.mapAttrsToList (repo: cfg:
    map (workflow: {inherit repo workflow;}) (cfg.workflows or []))
  runners);
  workflowRuns = y: {
    repo,
    workflow,
  }: {
    type = "table";
    title = "${repo}: ${workflow} runs";
    datasource = github;
    gridPos = {
      x = 0;
      inherit y;
      w = 24;
      h = 10;
    };
    targets = [
      {
        refId = "A";
        datasource = github;
        queryType = "Workflow_Runs";
        owner = "thekorn";
        repository = repo;
        options.workflow = workflow;
      }
    ];
  };
  dashboard = {
    title = "CI";
    uid = "ci";
    tags = ["service"];
    schemaVersion = 39;
    time = {
      from = "now-3h";
      to = "now";
    };
    panels = lib.imap0 (i: p: p // {id = i + 1;}) ([
        (timeseries 0 0 "Busy runners" "repo" "sum by (repo) (ci_runner_busy)")
        (timeseries 0 12 "Jobs per hour" "repo" "sum by (repo) (increase(ci_jobs_total[1h]))")
        (timeseries 8 0 "Average job duration (1 d)" "repo" "sum by (repo) (increase(ci_job_seconds_total[1d])) / sum by (repo) (increase(ci_jobs_total[1d]))")
        (timeseries 8 12 "Runner services active" "name" ''sum by (name) (node_systemd_unit_state{job="github-runner-vm",name=~"github-runner-.*",state="active"})'')
      ]
      ++ lib.imap0 (i: workflowRuns (16 + i * 10)) workflows);
  };
  dashboards = pkgs.linkFarm "grafana-ci-dashboards" [
    {
      name = "ci.json";
      path = pkgs.writeText "ci.json" (builtins.toJSON dashboard);
    }
  ];

  # Warn when every slot of a repository has been busy for 30 minutes: the
  # hooks can't see queued jobs, so this stands in for a long queue.
  alerts = pkgs.writeText "ci-alerts.yml" (builtins.toJSON {
    groups = [
      {
        name = "ci";
        rules =
          lib.mapAttrsToList (repo: cfg: {
            alert = "CiSlotsBusy";
            expr = ''sum(ci_runner_busy{repo="${repo}"}) >= ${toString cfg.slots}'';
            for = "30m";
            labels = {
              severity = "warning";
              inherit repo;
            };
            annotations.summary = "All ${toString cfg.slots} ${repo} runners busy for 30 minutes";
          })
          runners;
      }
    ];
  });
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

  services.prometheus.ruleFiles = [alerts];

  # A read-only fine-grained token (Actions: read on the app repositories).
  services.onepassword-secrets.secrets.grafanaGithubToken = {
    reference = "op://thekorn-server/grafana-github-token/credential";
    owner = "grafana";
    group = "grafana";
    mode = "0400";
    services = ["grafana"];
  };

  services.grafana = {
    declarativePlugins = [pkgs.grafanaPlugins.grafana-github-datasource];
    provision = {
      datasources.settings.datasources = [
        {
          name = "GitHub";
          inherit (github) type uid;
          jsonData.selectedAuthType = "personal-access-token";
          secureJsonData.accessToken = "$__file{${config.services.onepassword-secrets.secretPaths.grafanaGithubToken}}";
        }
      ];
      dashboards.settings.providers = [
        {
          name = "ci";
          options.path = dashboards;
        }
      ];
    };
  };
}
