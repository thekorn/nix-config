{...}: {
  nix.settings = {
    extra-substituters = ["https://thekorn-server.tail07da8f.ts.net/home"];
    extra-trusted-public-keys = ["home:IKz9GwPybysrqgbc+0B7Mz7d38TP45cKJirD5e38TPo="];

    # The cache is reachable only on the tailnet. Fall back to other
    # substituters or local builds when it is unreachable.
    connect-timeout = 5;
    fallback = true;
  };
}
