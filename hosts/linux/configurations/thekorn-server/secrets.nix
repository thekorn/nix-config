# Secrets come from the 1Password vault `thekorn-server`, read by a read-only
# service account that sees only that vault. Its token is installed once at
# /etc/opnix-token (root-only) by nixos-anywhere --extra-files. The modules
# that use a secret declare it under services.onepassword-secrets.secrets.
{inputs, ...}: {
  imports = [inputs.opnix.nixosModules.default];

  services.onepassword-secrets = {
    enable = true;
    tokenFile = "/etc/opnix-token";
  };
}
