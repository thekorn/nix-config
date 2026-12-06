# Disk layout, formatted by nixos-anywhere (disko), which wipes all three
# drives. Same scheme as thekorn-server, minus its data drive (Attic,
# Prometheus and Grafana live there, not here): btrfs, no mirror, no
# encryption.
#
# - system: the Samsung 960 EVO 250 GB NVMe: ESP, swap, root, /nix, /home,
#   /var/log.
#   /var/lib stays on root; it only holds opnix secrets and Tailscale state.
# - ci: the two SATA SSDs, Samsung 840 EVO 250 GB (232.9 GiB) and 850 PRO
#   256 GB (238.5 GiB), as one btrfs
#   filesystem on /srv/ci for the runner microVM's disk images: data striped
#   (raid0, about 465 GiB, gone if either drive fails; it is all rebuildable),
#   metadata mirrored, no copy-on-write.
#
# The drives are named by /dev/disk/by-id (from the machine, 2026-12-06);
# sdX names can change between boots.
let
  btrfsOpts = ["compress=zstd" "noatime"];
in {
  disko.devices.disk = {
    system = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-Samsung_SSD_960_EVO_250GB_S3ESNX0K430357E";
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
            # 16 GB for 62 GiB RAM, as on thekorn-server.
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
      device = "/dev/disk/by-id/ata-Samsung_SSD_840_EVO_250GB_S1DBNWAG103124W";
      content = {
        type = "gpt";
        partitions.ci.size = "100%";
      };
    };
    ci-b = {
      type = "disk";
      device = "/dev/disk/by-id/ata-Samsung_SSD_850_PRO_256GB_S39KNX0J574134V";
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
