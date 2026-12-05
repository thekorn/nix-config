{...}: {
  nix.settings = {
    extra-substituters = ["http://thekorn-server.home:8080/home"];
    extra-trusted-public-keys = ["home:+V4UmkDOcN3uktfI7DPSrdykyvxZDLnUJa2CJsJ3Otg="];

    # The cache is available only on the home network. Fall back to
    # other substituters or local builds quickly when it is unreachable.
    connect-timeout = 2;
    fallback = true;
  };
}
