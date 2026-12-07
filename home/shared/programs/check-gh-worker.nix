# checkGHWorker: list the self-hosted GitHub runners of every repository the
# runner hosts serve (../../../hosts/linux/shared/github-runners/runners.nix),
# each repository once.
{
  lib,
  pkgs,
  ...
}: let
  repos = lib.unique (lib.concatMap builtins.attrNames (builtins.attrValues (import ../../../hosts/linux/shared/github-runners/runners.nix)));
in {
  home.packages = [
    (pkgs.writeShellApplication {
      name = "checkGHWorker";
      runtimeInputs = [pkgs.gh];
      text = ''
        for r in ${lib.escapeShellArgs repos}; do
          echo "== $r"
          gh api "repos/thekorn/$r/actions/runners" --jq '.runners[] | "\(.name)  \(.status)  busy=\(.busy)"'
        done
      '';
    })
  ];
}
