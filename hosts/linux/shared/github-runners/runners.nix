# GitHub runner slots per host and repository. A runner on a personal account
# serves only its own repository, so each repository gets its own slots; a
# host's total is what its runner VM runs at once. `workflows` names the
# workflow files whose runs the CI dashboard lists, one table each.
#
# Every runner has the labels `nixos`, its host name and `homelab` (both
# hosts). A job that `runs-on: [self-hosted, homelab]` takes whichever host is
# free; `thekorn-server` or `thekorn-server-2` pins it to one.
#
# thekorn-mini is the exception: its runners run on the Mac itself (no VM),
# for iOS jobs only. They carry `xcode` and `thekorn-mini`, not `homelab`, so
# Linux jobs never land there (hosts/darwin/thekornMini.nix).
{
  thekorn-server = {
    bunte-app = {
      slots = 2;
      android = true;
      workflows = ["android.yml"];
    };
    mini-fever.slots = 1;
    the-news-portal = {
      slots = 2;
      android = true;
      docker = true;
      workflows = ["ci.yml"];
    };
    whatif = {
      slots = 3;
      docker = true;
      workflows = ["ci.yml" "release.yml" "sentry.yml" "ci-images.yml"];
    };
  };

  # Fewer slots than thekorn-server, for its 10-vCPU / 52 GiB VM (a default
  # until thekorn picks repos and slots); the `workflows` tables already exist
  # through thekorn-server's entries.
  thekorn-server-2 = {
    bunte-app = {
      slots = 1;
      android = true;
    };
    the-news-portal = {
      slots = 1;
      android = true;
      docker = true;
    };
    whatif = {
      slots = 2;
      docker = true;
    };
  };

  # Two iOS jobs at a time (24 GB RAM), both for the-news-portal for now.
  # bunte-app gets one of them back once its iOS app exists. mini-fever's slot
  # runs its macOS devenv test (Zig and Vulkan through MoltenVK, no Xcode).
  thekorn-mini = {
    the-news-portal.slots = 2;
    mini-fever = {
      slots = 1;
      workflows = ["devenv-test.yml"];
    };
  };
}
