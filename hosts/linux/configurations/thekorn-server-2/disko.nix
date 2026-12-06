# Disk layout, formatted by nixos-anywhere (disko), which wipes all three
# drives. Same scheme as thekorn-server, minus its data drive (Attic,
# Prometheus and Grafana live there, not here): btrfs, no mirror, no
# encryption.
#
# - system: the 250 GB NVMe (nvme0n1): ESP, swap, root, /nix, /home, /var/log.
#   /var/lib stays on root; it only holds opnix secrets and Tailscale state.
# - ci: the two 250 GB SATA SSDs (sda 232.9 GiB, sdb 238.5 GiB) as one btrfs
#   filesystem on /srv/ci for the runner microVM's disk images: data striped
#   (raid0, about 465 GiB, gone if either drive fails; it is all rebuildable),
#   metadata mirrored, no copy-on-write.
#
# The installer USB stick (sdc) is not part of it.
#
# PLACEHOLDER: replace the three `device` paths with the drives'
# /dev/disk/by-id names (`ls -l /dev/disk/by-id` on the machine) before
# running nixos-anywhere. sdX names can change between boots (the USB stick
# among them), so don't use them. Until then the install stops because the
# devices don't exist.
let
  btrfsOpts = ["compress=zstd" "noatime"];
in {
  disko.devices.disk = {
    system = {
      type = "disk";
      device = "/dev/disk/by-id/PLACEHOLDER-nvme0n1";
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

    # disko formats the disks in alphabetical order, and the btrfs on ci-b
    # needs ci-a's partition to exist: ci-a only gets an empty partition.
    ci-a = {
      type = "disk";
      device = "/dev/disk/by-id/PLACEHOLDER-sda";
      content = {
        type = "gpt";
        partitions.ci.size = "100%";
      };
    };
    ci-b = {
      type = "disk";
      device = "/dev/disk/by-id/PLACEHOLDER-sdb";
      content = {
        type = "gpt";
        partitions.ci = {
          size = "100%";
          content = {
            type = "btrfs";
            extraArgs = ["-f" "-L" "ci" "-d" "raid0" "-m" "raid1" "/dev/disk/by-partlabel/disk-ci-a-ci"];
            subvolumes."@ci" = {
              mountpoint = "/srv/ci";
              # VM images only: no copy-on-write, which also disables compression.
              mountOptions = ["nodatacow" "noatime"];
            };
          };
        };
      };
    };
  };
}
