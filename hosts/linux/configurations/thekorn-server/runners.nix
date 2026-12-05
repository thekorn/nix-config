# GitHub runner slots per repository on thekorn-server. A runner on a personal
# account serves only its own repository, so each repository gets its own
# slots; their total is what the runner VM runs at once.
{
  bunte-app = {
    slots = 2;
    android = true;
  };
  the-news-portal = {
    slots = 2;
    android = true;
    docker = true;
  };
  whatif = {
    slots = 3;
    docker = true;
  };
}
