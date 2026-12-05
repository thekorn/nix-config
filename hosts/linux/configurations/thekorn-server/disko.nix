# Three NVMe drives, one role each. Formatted by nixos-anywhere (disko),
# which wipes all three. No mirror and no encryption: everything here is
# either in Git or rebuildable.
#
# Most btrfs mount options (compress, nodatacow) apply to the whole
# filesystem, which is why each role gets its own drive and options.
let
  btrfsOpts = ["compress=zstd" "noatime"];
in {
  disko.devices.disk = {
    # 500 GB: boot, root, /nix, /home, logs and swap.
    system = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-Samsung_SSD_970_EVO_Plus_500GB_S4EVNF0M501860W";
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

    # 2 TB: service state (Attic, Prometheus, Grafana, opnix secrets).
    # Attic's chunks are already zstd; btrfs's compression heuristic skips
    # data that doesn't compress.
    data = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-Samsung_SSD_990_PRO_2TB_S7HENU0Y553164B";
      content = {
        type = "gpt";
        partitions.data = {
          size = "100%";
          content = {
            type = "btrfs";
            extraArgs = ["-f" "-L" "data"];
            subvolumes."@var-lib" = {
              mountpoint = "/var/lib";
              mountOptions = btrfsOpts;
            };
          };
        };
      };
    };

    # 2 TB: the runner microVM's disk images. They are all VM images, so the
    # whole filesystem runs without copy-on-write (which also disables
    # compression).
    ci = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-Samsung_SSD_990_PRO_2TB_S7HENU0Y533954Y";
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
