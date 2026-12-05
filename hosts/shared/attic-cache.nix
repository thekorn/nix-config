{...}: {
  nix.settings = {
    extra-substituters = ["https://thekorn-server.tail07da8f.ts.net/home"];
    extra-trusted-public-keys = ["home:+V4UmkDOcN3uktfI7DPSrdykyvxZDLnUJa2CJsJ3Otg="];

    # The cache is reachable only on the tailnet. Fall back to other
    # substituters or local builds when it is unreachable.
    connect-timeout = 5;
    fallback = true;
  };
}
