# CI dashboard and alerts. The runner hosts' job hooks
# (../../shared/github-runners/job-metrics.nix) report whether each slot is
# busy and how many jobs it ran for how long. Pass/fail per workflow comes from
# GitHub through Grafana's GitHub data source, because the job-completed hook
# doesn't learn the job's result.
{
  config,
  lib,
  pkgs,
  ...
}: let
  runnerHosts = import ./runner-hosts.nix;
  vmJobs = lib.concatStringsSep "|" (lib.mapAttrsToList (_: h: h.vmJob) (lib.filterAttrs (_: h: h.vm) runnerHosts));
  prometheus = {
    type = "prometheus";
    uid = "prometheus";
  };
  github = {
    type = "grafana-github-datasource";
    uid = "github";
  };
  timeseries = y: x: title: legendFormat: expr: {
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
        inherit expr legendFormat;
      }
    ];
  };
  # The GitHub data source needs a workflow to list runs, so each workflow a
  # repository names in runners.nix gets its own table, once for all hosts.
  workflows = lib.unique (lib.concatLists (lib.mapAttrsToList (_: h:
      lib.concatLists (lib.mapAttrsToList (repo: cfg:
          map (workflow: {inherit repo workflow;}) (cfg.workflows or []))
        h.repos))
    runnerHosts));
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
        (timeseries 0 0 "Busy runners" "{{repo}}" "sum by (repo) (ci_runner_busy)")
        (timeseries 0 12 "Jobs per hour" "{{repo}}" "sum by (repo) (increase(ci_jobs_total[1h]))")
        (timeseries 8 0 "Average job duration (1 d)" "{{repo}}" "sum by (repo) (increase(ci_job_seconds_total[1d])) / sum by (repo) (increase(ci_jobs_total[1d]))")
        # systemd units in the VMs, launchd daemons on thekorn-mini.
        (timeseries 8 12 "Runner services active" "{{job}} {{name}}" ''sum by (job, name) (node_systemd_unit_state{job=~"${vmJobs}",name=~"github-runner-.*",state="active"} or ci_runner_up)'')
        # Hosts with opening hours (custom.githubRunners.hours): 1 = open.
        ((timeseries 16 0 "Runner opening hours" "{{job}}" "ci_runners_open")
          // {
            gridPos = {
              x = 0;
              y = 16;
              w = 24;
              h = 5;
            };
            fieldConfig.defaults = {
              min = 0;
              max = 1;
              custom.lineInterpolation = "stepAfter";
            };
          })
      ]
      ++ lib.imap0 (i: workflowRuns (21 + i * 10)) workflows);
  };
  dashboards = pkgs.linkFarm "grafana-ci-dashboards" [
    {
      name = "ci.json";
      path = pkgs.writeText "ci.json" (builtins.toJSON dashboard);
    }
  ];

  # Warn when every slot of a repository on a host has been busy for 30
  # minutes: the hooks can't see queued jobs, so this stands in for a long
  # queue.
  alerts = pkgs.writeText "ci-alerts.yml" (builtins.toJSON {
    groups = [
      {
        name = "ci";
        rules = lib.concatLists (lib.mapAttrsToList (host: h:
            lib.mapAttrsToList (repo: cfg: {
              alert = "CiSlotsBusy";
              expr = ''sum(ci_runner_busy{job="${h.vmJob}",repo="${repo}"}) >= ${toString cfg.slots}'';
              for = "30m";
              labels = {
                severity = "warning";
                inherit host repo;
              };
              annotations.summary = "All ${toString cfg.slots} ${repo} runners on ${host} busy for 30 minutes";
            })
            h.repos)
          runnerHosts);
      }
    ];
  });
in {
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
