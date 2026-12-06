# PLACEHOLDER disk layout: the machine hasn't arrived. Replace both `device`
# paths with the drives' /dev/disk/by-id names (`ls -l /dev/disk/by-id` in the
# installer) before running nixos-anywhere, which wipes them. Until then the
# install stops because the devices don't exist.
#
# Same scheme as thekorn-server, minus its data drive (Attic, Prometheus and
# Grafana live there, not here): btrfs, no mirror, no encryption.
#
# - system: ESP, swap, root, /nix, /home, /var/log (/var/lib stays on root;
#   it only holds opnix secrets and Tailscale state here).
# - ci: the runner microVM's disk images, without copy-on-write.
#
# With a single drive, drop `ci` and add a `@ci` subvolume on /srv/ci to the
# system drive; `nodatacow` is per filesystem, so run `chattr +C /srv/ci`
# once after the install instead.
let
  btrfsOpts = ["compress=zstd" "noatime"];
in {
  disko.devices.disk = {
    system = {
      type = "disk";
      device = "/dev/disk/by-id/PLACEHOLDER-system-drive";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = ["fmask=0077" "dmask=0077"];
            };
          };
          swap = {
            # PLACEHOLDER: 16 GB, as on thekorn-server.
            size = "16G";
            content.type = "swap";
          };
          root = {
            size = "100%";
            content = {
              type = "btrfs";
              extraArgs = ["-f" "-L" "system"];
              subvolumes = {
                "@root" = {
                  mountpoint = "/";
                  mountOptions = btrfsOpts;
                };
                "@nix" = {
                  mountpoint = "/nix";
                  mountOptions = btrfsOpts;
                };
                "@home" = {
                  mountpoint = "/home";
                  mountOptions = btrfsOpts;
                };
                "@log" = {
                  mountpoint = "/var/log";
                  mountOptions = btrfsOpts;
                };
              };
            };
          };
        };
      };
    };

    ci = {
      type = "disk";
      device = "/dev/disk/by-id/PLACEHOLDER-ci-drive";
      content = {
        type = "gpt";
        partitions.ci = {
          size = "100%";
          content = {
            type = "btrfs";
            extraArgs = ["-f" "-L" "ci"];
            subvolumes."@ci" = {
              mountpoint = "/srv/ci";
              mountOptions = ["nodatacow" "noatime"];
            };
          };
        };
      };
    };
  };
}
