# Hotfixes

These are workarounds for broken or failing builds: packages that moved to Homebrew, overrides, patches, vendored or pinned packages, and packages turned off. Remove an entry once its fix is no longer needed.

## Moved to Homebrew

| Package | Since | Where | Reason |
| --- | --- | --- | --- |
| container | – | `hosts/darwin/shared/homebrew.common.nix` | As of 2026-12-07 the nixpkgs build works (1.5.0, with the virtualization entitlements), but Homebrew has 1.8.0 and nixpkgs lacks the `container-core-clusters` plugin. The formula stays until nixpkgs catches up. |
| 1password | – | `hosts/darwin/shared/homebrew.common.nix`, `home/shared/programs/1password.nix` | The Nix version used to be marked as broken. As of 2026-12-19, `_1password-gui` 8.12.48 builds (not marked broken). The cask stays until switching is decided, because 1Password expects to run from `/Applications`, so the swap would need nix-darwin's `programs._1password-gui`. |

## Overrides and patches

| Package | Since | Where | Reason |
| --- | --- | --- | --- |
| nodejs_26, nodejs-slim_26 | 2026-12-18 | `flake.nix` (`nixpkgs-node` input, `nodejsOverlay`, `nodejsGuardModule`) | Pinned to nixpkgs master bfadd2e for 26.15.1, which fixes the critical `JSON.parse` flaw CVE-2026-143945; the locked nixpkgs-unstable has 26.14.0, which is affected. Remove the input and overlay once the locked nixpkgs has 26.15.1 or later; the guard then fails evaluation if it doesn't. |
| devenv | 2026-12-27 | `flake.nix` (`devenvOverlay`) | nixpkgs builds `nixComponents_git` against libgit2 2.0.0, but devenv 2.4.0 reuses that scope for its Nix 2.35 fork, whose `libnixfetchers` only compiles against libgit2 1.x (`GIT_STATUS_OPT_EXCLUDE_SUBMODULES`, `git_status_foreach_ext` are gone). The overlay gives devenv's Nix the default libgit2 (1.9.7). Remove it once nixpkgs' devenv builds without it. |
| muse-inference (safetensors, transformers) | 2026-12-27 | `home/shared/programs/muse-inference.nix` | The package's private Python set skips `safetensors` tests, because they need torch, which the binary cache lacks for Python 3.14 on aarch64-darwin, so building transformers compiled torch from source. `pythonRelaxDeps` lifts the wheel's `transformers<5.19` pin; the bundled Glimmer tokenizers load with 5.22.1. Remove the override once `python3Packages.transformers` comes from the cache, and the relax once a release accepts the nixpkgs version. |
| ccache | 2026-12-27 | `flake.nix` (`ccacheOverlay`) | Tests skipped on Darwin: ccache 4.14.4's base, direct, and hardlink suites fail because clang adds the Apple SDK's `SDKSettings.json` to `.d` files. Remove it once `ccache` builds on aarch64-darwin with tests on. |

## Disabled

None at the moment. Use the columns Package, Where, and Reason.

## Upstream changes

| Package | Since | Where | Change |
| --- | --- | --- | --- |
| codexbar, tinycast casks | 2026-11-09 | `hosts/darwin/shared/homebrew.common.nix` | Switched to the official cask names and removed the `steipete/tap` and `abue-ammar/tinycast` taps. |
