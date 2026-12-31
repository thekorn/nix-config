{
  inputs,
  pkgs,
  ...
}: {
  home.packages = [
    # inputs.tuicr.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
