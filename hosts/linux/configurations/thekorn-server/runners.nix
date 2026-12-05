# GitHub runner slots per repository on thekorn-server. A runner on a personal
# account serves only its own repository, so each repository gets its own
# slots; their total is what the runner VM runs at once. `workflow` names the
# workflow file whose runs the CI dashboard lists for the repository.
{
  bunte-app = {
    slots = 2;
    android = true;
    workflow = "android.yml";
  };
  the-news-portal = {
    slots = 2;
    android = true;
    docker = true;
    workflow = "ci.yml";
  };
  whatif = {
    slots = 3;
    docker = true;
  };
}
