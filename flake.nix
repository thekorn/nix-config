{
  description = "My NixOS config";

  inputs = {
    # Where we get most of our software. Giant mono repo with recipes
    # called derivations that say how to build software.
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";

    # Node.js 26 only, from a master commit with 26.15.1 (CVE-2026-143945);
    # nixpkgs-unstable still has 26.15.0. Pinned by rev, so `nix flake update`
    # keeps it. Drop it once unstable has 26.15.1 (HOTFIXES.md).
    nixpkgs-node.url = "github:nixos/nixpkgs/bfadd2e41f9548b1dbd85da0cbbef2d58b472082";

    # Manages configs links things into your home directory
    home-manager.url = "github:nix-community/home-manager/master";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    microvm.url = "github:microvm-nix/microvm.nix";
    microvm.inputs.nixpkgs.follows = "nixpkgs";

    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    opnix.url = "github:brizzbuzz/opnix";
    opnix.inputs.nixpkgs.follows = "nixpkgs";

    # Controls system level software and settings including fonts
    darwin.url = "github:lnl7/nix-darwin";
    darwin.inputs.nixpkgs.follows = "nixpkgs";

    llm-agents.url = "github:numtide/llm-agents.nix";
    agent-skills.url = "github:thekorn/agent-skills";

    tuicr.url = "github:agavra/tuicr";
    tuicr.inputs.nixpkgs.follows = "nixpkgs";

    config-nvim = {
      url = "github:thekorn/config.nvim";
      flake = false;
    };

    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/snapshot.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
    darwin,
    llm-agents,
    ...
  } @ inputs: let
    eachSupportedSystem = nixpkgs.lib.genAttrs [
      "x86_64-linux"
      "aarch64-darwin"
      "aarch64-linux"
    ];

    legacyPackages = eachSupportedSystem (
      system:
        import nixpkgs {
          inherit system;
          config = {
            allowUnfree = true;
          };
        }
    );

    llmAgentsOverlay = final: prev: {
      llm-agents = llm-agents.packages.${prev.stdenv.hostPlatform.system};
    };

    nodejsOverlay = final: prev: {
      inherit (inputs.nixpkgs-node.legacyPackages.${prev.stdenv.hostPlatform.system}) nodejs_26 nodejs-slim_26;
    };

    # devenv builds its pinned Nix 2.35 fork from nixComponents_git, which
    # nixpkgs now links against libgit2 2.0; the fork only compiles against
    # the libgit2 1.x API, so hand it the default libgit2 again.
    devenvOverlay = final: prev: {
      devenv = prev.devenv.override {
        nixVersions =
          prev.nixVersions
          // {
            nixComponents_git = prev.nixVersions.nixComponents_git.overrideScope (_: _: {
              inherit (final) libgit2;
            });
          };
      };
    };

    # On Darwin, clang writes the Apple SDK's SDKSettings.json into .d files,
    # which ccache's base, direct, and hardlink tests compare literally.
    ccacheOverlay = final: prev: {
      ccache = prev.ccache.overrideAttrs {
        doCheck = !prev.stdenv.hostPlatform.isDarwin;
      };
    };

    # clang 23 rejects zig 0.16's generated bootstrap C on Darwin, where
    # uintptr_t and uint64_t are distinct types. devenv needs zig_0_16 for
    # libghostty-vt.
    zigOverlay = final: prev: {
      zig_0_16 = prev.zig_0_16.overrideAttrs (old: {
        env =
          (old.env or {})
          // prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
            NIX_CFLAGS_COMPILE = "-Wno-error=incompatible-pointer-types";
          };
      });
    };

    # Every host installs nodejs_26 (thekorn-mini's CI runners too). Fails
    # evaluation instead of deploying a Node 26 with CVE-2026-143945.
    nodejsGuardModule = {pkgs, ...}: {
      assertions = [
        {
          assertion = nixpkgs.lib.versionAtLeast pkgs.nodejs_26.version "26.15.1";
          message = "nodejs_26 is ${pkgs.nodejs_26.version}; 26.15.1 or later fixes CVE-2026-143945.";
        }
      ];
    };

    users = {
      private = "thekorn";
      work = "d438477";
    };

    specialArgs = {
      inherit self inputs users;
    };

    # Each host's module is ./hosts/linux/<name>.nix; deploy-<name> reaches it
    # as user@targetHost.
    nixosHostMeta = {
      thekorn-server = {
        targetHost = "thekorn-server.tail07da8f.ts.net";
        user = users.private;
      };
      thekorn-server-2 = {
        targetHost = "thekorn-server-2.tail07da8f.ts.net";
        user = users.private;
      };
      thekorn-vm = {
        targetHost = "thekorn-vm";
        user = users.private;
      };
      thekorn-vm-desktop = {
        targetHost = "thekorn-vm-desktop";
        user = users.private;
      };
    };

    darwinHostMeta = {
      thekorn-macbook = {
        hostModule = ./hosts/darwin/thekornMacbook.nix;
        username = users.private;
      };
      thekorn-studio = {
        hostModule = ./hosts/darwin/thekornStudio.nix;
        username = users.private;
      };
      # iOS build host of the homelab. With `targetHost`, deploy-<name>
      # switches it from another machine.
      thekorn-mini = {
        hostModule = ./hosts/darwin/thekornMini.nix;
        username = users.private;
        targetHost = "thekorn-mini.tail07da8f.ts.net";
      };
      M-G19X71XW4W = {
        hostModule = ./hosts/darwin/thekornWork.nix;
        username = users.work;
      };
    };

    homeManagerModule = {
      home-manager.extraSpecialArgs = specialArgs;
      home-manager.useGlobalPkgs = true;
      home-manager.useUserPackages = true;
      home-manager.backupFileExtension = "bck";
      home-manager.sharedModules = [
        ./home/shared/programs/attic.nix
        {
          manual.manpages.enable = false;
        }
      ];
    };

    darwinBaseModule = {pkgs, ...}: {
      system.stateVersion = 5;

      programs.zsh.enable = true;

      environment = {
        shells = with pkgs; [bash zsh];
        systemPackages = [pkgs.coreutils];
        systemPath = ["/opt/homebrew/bin"];
        pathsToLink = ["/Applications"];
      };

      nix.settings.experimental-features = ["nix-command" "flakes"];

      # Darwin hosts run Lix, managed by nix-darwin.
      nix.package = pkgs.lix;
      nix.gc = {
        automatic = true;
        options = "--delete-older-than 30d";
      };
    };

    mkDarwinHost = hostName: {
      hostModule,
      username,
      ...
    }:
      darwin.lib.darwinSystem {
        pkgs = import nixpkgs {
          system = "aarch64-darwin";
          config.allowUnfree = true;
          overlays = [
            llmAgentsOverlay
            nodejsOverlay
            devenvOverlay
            ccacheOverlay
            zigOverlay
          ];
        };
        modules = [
          darwinBaseModule
          nodejsGuardModule
          ./hosts/shared/attic-cache.nix
          {
            networking.hostName = hostName;
            custom.preferences.username = username;
          }
          hostModule
          home-manager.darwinModules.home-manager
          homeManagerModule
        ];
        specialArgs = specialArgs // {inherit username;};
      };

    mkNixosHost = hostName: _:
      nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          ./hosts/linux/shared/base.nix
          ./hosts/shared/attic-cache.nix
          nodejsGuardModule
          {
            networking.hostName = hostName;

            nixpkgs.overlays = [
              llmAgentsOverlay
              nodejsOverlay
              devenvOverlay
              ccacheOverlay
              zigOverlay
            ];

            # Keep Home Manager user services such as the Attic store watcher
            # running on headless hosts before and after interactive logins.
            users.users.${users.private}.linger = true;
          }
          ./hosts/linux/${hostName}.nix
          home-manager.nixosModules.home-manager
          homeManagerModule
        ];
        inherit specialArgs;
      };
  in {
    formatter = eachSupportedSystem (system: legacyPackages.${system}.alejandra);

    packages = eachSupportedSystem (system: let
      pkgs = legacyPackages.${system};
      deployNixConf = pkgs.writeTextDir "nix.conf" ''
        extra-experimental-features = nix-command flakes
      '';
    in
      nixpkgs.lib.mapAttrs' (name: host:
        nixpkgs.lib.nameValuePair "deploy-${name}" (pkgs.writeShellApplication {
          name = "deploy-${name}";
          runtimeInputs = with pkgs; [nixos-rebuild openssh];
          text = ''
            export NIX_CONF_DIR="${deployNixConf}"
            flake_ref="''${NIX_CONFIG_FLAKE:-${self}}"

            exec nixos-rebuild switch \
              --flake "$flake_ref#${name}" \
              --target-host "${host.user}@${host.targetHost}" \
              --build-host "${host.user}@${host.targetHost}" \
              --elevate=sudo \
              --ask-elevate-password \
              --no-reexec \
              "$@"
          '';
        }))
      nixosHostMeta
      # darwin-rebuild has no --target-host, and copying store paths to the
      # Mac would need a trusted user there. So this copies the flake source
      # (the checkout it runs from, like the NixOS deploys) and switches on
      # the Mac, which builds and substitutes itself.
      // nixpkgs.lib.mapAttrs' (name: host: let
        dir = ".cache/nix-config-deploy";
      in
        nixpkgs.lib.nameValuePair "deploy-${name}" (pkgs.writeShellApplication {
          name = "deploy-${name}";
          runtimeInputs = with pkgs; [gnutar openssh];
          text = ''
            target="${host.username}@${host.targetHost}"
            # Store paths are read-only; u+w lets the next deploy replace them.
            tar -C "${self}" --mode=u+w -cf - . |
              ssh "$target" "rm -rf ${dir} && mkdir -p ${dir} && tar -C ${dir} -xf -"
            exec ssh -t "$target" sudo -H /run/current-system/sw/bin/darwin-rebuild switch --flake "\$HOME/${dir}#${name}" "$@"
          '';
        }))
      (nixpkgs.lib.filterAttrs (_: host: host ? targetHost) darwinHostMeta));

    apps = eachSupportedSystem (system:
      nixpkgs.lib.mapAttrs (name: pkg: {
        type = "app";
        program = nixpkgs.lib.getExe pkg;
      })
      self.packages.${system});

    # Every host's system, under the platform that builds it. On a Mac,
    # `nix flake check` builds the three Darwin hosts and evaluates the NixOS
    # hosts; `--no-build` only evaluates them all.
    checks = eachSupportedSystem (system:
      nixpkgs.lib.filterAttrs (_: drv: drv.system == system) (
        nixpkgs.lib.mapAttrs (_: c: c.system) self.darwinConfigurations
        // nixpkgs.lib.mapAttrs (_: c: c.config.system.build.toplevel) self.nixosConfigurations
      ));

    darwinConfigurations = nixpkgs.lib.mapAttrs mkDarwinHost darwinHostMeta;

    nixosConfigurations = nixpkgs.lib.mapAttrs mkNixosHost nixosHostMeta;
  };
}
