# Opening hours for the runners. The VM keeps running; inside it, two timers
# open and close the runner slots:
#
# - Close: a flag in /run stops runners from starting (ExecCondition), idle
#   runners stop at once, and a busy runner finishes its job, exits as
#   ephemeral runners do, and stays down. Jobs still running after
#   `drainMinutes` are stopped, which cancels them on GitHub.
# - Open: the flag goes and every runner starts.
# - Boot: the guest decides from the clock whether it is open, before any
#   runner starts, so a VM restarted at night stays closed.
#
# `ci_runners_open` in the CI metrics lets the alerts ignore closed runners.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.custom.githubRunners;
  runners = (import ./runners.nix).${config.networking.hostName};
  runnerUnits = lib.concatLists (lib.mapAttrsToList (repo: r:
      map (i: "github-runner-${repo}-${toString i}.service") (lib.range 1 r.slots))
    runners);
  closedFlag = "/run/github-runners-closed";
  metricsFile = "/var/lib/ci-metrics/hours.prom";
  days = ["Mon" "Tue" "Wed" "Thu" "Fri" "Sat" "Sun"];

  minutes = time: let
    parts = lib.splitString ":" time;
  in
    lib.toIntBase10 (lib.elemAt parts 0) * 60 + lib.toIntBase10 (lib.elemAt parts 1);
  calendar = time: w: "${lib.concatStringsSep "," w.days} *-*-* ${w.${time}}:00 ${cfg.timeZone}";

  setMetric = value: ''
    echo "ci_runners_open ${toString value}" > ${metricsFile}.tmp
    chmod 0644 ${metricsFile}.tmp
    mv ${metricsFile}.tmp ${metricsFile}
  '';
  closeRunners = ''
    touch ${closedFlag}
    ${setMetric 0}
  '';
  openRunners = ''
    rm -f ${closedFlag}
    ${setMetric 1}
  '';

  # Open when the current local time falls in one of the windows.
  isOpen = ''
    day=$(TZ=${cfg.timeZone} LC_ALL=C date +%a)
    now=$(TZ=${cfg.timeZone} date +%H:%M)
    now=$((10#''${now%:*} * 60 + 10#''${now#*:}))
    open=0
    ${lib.concatMapStrings (w: ''
        case $day in ${lib.concatStringsSep "|" w.days})
          if ((now >= ${toString (minutes w.open)} && now < ${toString (minutes w.close)})); then open=1; fi ;;
        esac
      '')
      cfg.hours}
  '';

  # A runner is busy while its Runner.Worker process runs a job.
  drain = pkgs.writeShellScript "github-runners-drain" ''
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.gnugrep pkgs.gnused pkgs.systemd]}
    busy() {
      local cgroup pid
      cgroup=$(systemctl show -P ControlGroup "$1")
      [ -n "$cgroup" ] || return 1
      for pid in $(cat "/sys/fs/cgroup$cgroup/cgroup.procs" 2>/dev/null); do
        tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q 'Runner\.Worker' && return 0
      done
      return 1
    }

    deadline=$(($(date +%s) + ${toString (cfg.drainMinutes * 60)}))
    while :; do
      left=0
      for unit in ${lib.escapeShellArgs runnerUnits}; do
        systemctl is-active -q "$unit" || continue
        left=$((left + 1))
        if [ "$(date +%s)" -ge "$deadline" ]; then
          echo "$unit: still busy after ${toString cfg.drainMinutes} minutes, stopping it"
          systemctl stop --no-block "$unit"
        elif ! busy "$unit"; then
          systemctl stop --no-block "$unit"
        fi
      done
      [ "$left" -eq 0 ] && break
      sleep 15
    done

    # A job stopped at the deadline never ran its completed hook.
    sed -i 's/^\(ci_runner_busy{.*}\) 1$/\1 0/' /var/lib/ci-metrics/*.prom 2>/dev/null || true
    echo "all runners stopped"
  '';
in {
  options.custom.githubRunners = {
    hours = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf (lib.types.submodule {
        options = {
          days = lib.mkOption {
            type = lib.types.listOf (lib.types.enum days);
            description = "Days the window applies to.";
          };
          open = lib.mkOption {
            type = lib.types.strMatching "[0-2][0-9]:[0-5][0-9]";
            description = "Local time the runners start (HH:MM).";
          };
          close = lib.mkOption {
            type = lib.types.strMatching "[0-2][0-9]:[0-5][0-9]";
            description = "Local time the runners stop taking jobs (HH:MM), later on the same day.";
          };
        };
      }));
      default = null;
      description = "Windows in which the runners take jobs; null runs them all the time.";
    };
    timeZone = lib.mkOption {
      type = lib.types.str;
      default = "Europe/Berlin";
      description = "Time zone of the opening hours.";
    };
    drainMinutes = lib.mkOption {
      type = lib.types.ints.positive;
      default = 60;
      description = "How long a job may keep running after closing time before it is cancelled.";
    };
  };

  config = lib.mkIf (cfg.hours != null) {
    assertions =
      map (w: {
        assertion = minutes w.open < minutes w.close;
        message = "custom.githubRunners.hours: ${w.open}-${w.close} must open before it closes on the same day.";
      })
      cfg.hours;

    microvm.vms.github-runner.config = {
      systemd.services =
        lib.genAttrs (map (lib.removeSuffix ".service") runnerUnits) (_: {
          after = ["github-runners-hours.service"];
          wants = ["github-runners-hours.service"];
          # Unlike Condition*=, ExecCondition also runs when systemd restarts
          # an ephemeral runner after its job; a failed check skips the start.
          # "+" runs it outside the runner's sandbox: that sandbox hides a
          # token file that doesn't exist before the first start, and failing
          # to set it up (exit 226) would also count as "skip".
          serviceConfig.ExecCondition = "+${pkgs.coreutils}/bin/test ! -e ${closedFlag}";
        })
        // {
          github-runners-hours = {
            description = "Open or close the GitHub runners for the current time";
            wantedBy = ["multi-user.target"];
            after = ["systemd-tmpfiles-setup.service" "time-sync.target"];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
            };
            script = ''
              ${isOpen}
              if [ "$open" -eq 1 ]; then
                ${openRunners}
              else
                ${closeRunners}
              fi
            '';
          };
          github-runners-open = {
            description = "Open the GitHub runners";
            conflicts = ["github-runners-close.service"];
            serviceConfig.Type = "oneshot";
            script = ''
              ${openRunners}
              systemctl start --no-block ${lib.escapeShellArgs runnerUnits}
            '';
            path = [pkgs.systemd];
          };
          github-runners-close = {
            description = "Close the GitHub runners after their running jobs";
            serviceConfig = {
              Type = "oneshot";
              TimeoutStartSec = (cfg.drainMinutes + 10) * 60;
            };
            script = ''
              ${closeRunners}
              exec ${drain}
            '';
          };
        };

      systemd.timers = {
        github-runners-open = {
          wantedBy = ["timers.target"];
          timerConfig.OnCalendar = map (calendar "open") cfg.hours;
        };
        github-runners-close = {
          wantedBy = ["timers.target"];
          timerConfig.OnCalendar = map (calendar "close") cfg.hours;
        };
      };
    };
  };
}
