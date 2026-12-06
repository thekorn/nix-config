# GitHub runner slots per repository on thekorn-server. A runner on a personal
# account serves only its own repository, so each repository gets its own
# slots; their total is what the runner VM runs at once. `workflows` names the
# workflow files whose runs the CI dashboard lists, one table each.
{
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
}
