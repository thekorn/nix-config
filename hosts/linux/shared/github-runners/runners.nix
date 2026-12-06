# GitHub runner slots per host and repository. A runner on a personal account
# serves only its own repository, so each repository gets its own slots; a
# host's total is what its runner VM runs at once. `workflows` names the
# workflow files whose runs the CI dashboard lists, one table each.
#
# Every runner has the labels `nixos`, its host name and `homelab` (both
# hosts). A job that `runs-on: [self-hosted, homelab]` takes whichever host is
# free; `thekorn-server` or `thekorn-server-2` pins it to one.
{
  thekorn-server = {
    bunte-app = {
      slots = 2;
      android = true;
      workflows = ["android.yml"];
    };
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

  # PLACEHOLDER: the machine hasn't arrived. Fewer slots than thekorn-server,
  # sized for the placeholder 12-vCPU VM; the `workflows` tables already exist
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
}
