# Hotfixes

These are workarounds for broken or failing builds: packages that moved to Homebrew, overrides, patches, vendored or pinned packages, and packages turned off. Remove an entry once its fix is no longer needed.

## Moved to Homebrew

| Package | Since | Where | Reason |
| --- | --- | --- | --- |
| container | – | `hosts/darwin/shared/homebrew.common.nix` | As of 2026-12-07 the nixpkgs build works (1.5.0, with the virtualization entitlements), but Homebrew has 1.7.1 and nixpkgs lacks the `container-core-clusters` plugin. The formula stays until nixpkgs catches up. |
| 1password | – | `hosts/darwin/shared/homebrew.common.nix`, `home/shared/programs/1password.nix` | The Nix version used to be marked as broken. As of 2026-11-20, `_1password-gui` 8.12.46 builds. The cask stays until switching is decided, because 1Password expects to run from `/Applications`, so the swap would need nix-darwin's `programs._1password-gui`. |

## Overrides and patches

None at the moment. Use the columns Package, Since, Where, and Reason.

## Disabled

None at the moment. Use the columns Package, Where, and Reason.

## Upstream changes

| Package | Since | Where | Change |
| --- | --- | --- | --- |
| codexbar, tinycast casks | 2026-11-09 | `hosts/darwin/shared/homebrew.common.nix` | Switched to the official cask names and removed the `steipete/tap` and `abue-ammar/tinycast` taps. |
