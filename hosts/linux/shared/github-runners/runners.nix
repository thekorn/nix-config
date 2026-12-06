# GitHub runner slots per host and repository. A runner on a personal account
# serves only its own repository, so each repository gets its own slots; a
# host's total is what its runner VM runs at once. `workflows` names the
# workflow files whose runs the CI dashboard lists, one table each.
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
}
