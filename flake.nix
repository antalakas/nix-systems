{
  description = "NixOS configuration with Home Manager";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declarative Flatpak management (services.flatpak.packages);
    # ?ref=latest tracks the latest stable tag per the nix-flatpak README.
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";

    # Declarative disk partitioning, used to install `forge` from
    # hosts/forge/disko.nix rather than by hand at the shell.
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Secrets committed to this repo encrypted, decrypted at activation with a
    # key derived from the host's SSH host key. See .sops.yaml.
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Pinned to the last rev whose ollama-cuda we already built locally —
    # ollama-cuda is unfree (never binary-cached), so tracking unstable means
    # a long local CUDA compile on every bump. See services.ollama in
    # configuration.nix; drop when nixpkgs#545542 lands and a rebuild is ok.
    nixpkgs-ollama.url = "github:NixOS/nixpkgs/549bd84d6279f9852cae6225e372cc67fb91a4c1";

    # llama.cpp for hosts/nixos/llama-cpp.nix, pinned separately for the same
    # reason: its CUDA build is a long local compile, so it only moves when
    # asked (`nix flake update nixpkgs-llama`), not on every nixpkgs bump. It
    # also has to be new enough for the models it serves (Qwen 4 needs
    # llama.cpp from Dec 3, 2026 or later, upstream PR #33626; nixpkgs'
    # llama-cpp 1.1.1, build 12977, has it).
    nixpkgs-llama.url = "github:NixOS/nixpkgs/f13cc2263db2091fb4650f8029eb334455cbde33";

    # HP 48-style RPN calculator for the terminal, installed by home/common.nix.
    # Public, so it needs no token; `nix flake update rpn48` takes its newest main.
    rpn48 = {
      url = "github:antalakas/rpn48";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Logitech MX Master 3/3S/4 support (gesture button, radial menu,
    # haptics) for the niri hosts; wired in by modules/juhradial.nix.
    # Upstream is beta: `nix flake update juhradial-mx` takes its newest master.
    juhradial-mx = {
      url = "github:JuhLabs/juhradial-mx";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, nixvim, nix-flatpak, ... }@inputs: {
    nixosConfigurations.nixos = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./hosts/nixos
        nix-flatpak.nixosModules.nix-flatpak

        # Home Manager as NixOS module
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "hm-backup";
          home-manager.extraSpecialArgs = { inherit inputs; };
          home-manager.users.andreas = {
            imports = [
              nixvim.homeModules.nixvim
              ./hosts/nixos/home.nix
            ];
            # Nixvim evaluates its own nixpkgs instance; we deliberately point
            # it at the system nixpkgs (matching the `follows` in inputs),
            # which also silences nixvim's pin-mismatch warning.
            programs.nixvim.nixpkgs.source = nixpkgs;
          };
        }
      ];
      specialArgs = { inherit inputs; };
    };

    # forge — headless dev box. Unlike `nixos` above, this one evaluates purely:
    # it has no out-of-tree imports, so it needs no `--impure`.
    nixosConfigurations.forge = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./hosts/forge
        inputs.disko.nixosModules.disko
        inputs.sops-nix.nixosModules.sops

        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "hm-backup";
          home-manager.extraSpecialArgs = { inherit inputs; };
          home-manager.users.andreas = {
            imports = [
              nixvim.homeModules.nixvim
              ./hosts/forge/home.nix
            ];
            programs.nixvim.nixpkgs.source = nixpkgs;
          };
        }
      ];
      specialArgs = { inherit inputs; };
    };

    # nuc — headless always-on box, same shape as forge and likewise pure.
    # disko and sops-nix are both wired in now that hosts/nuc/disko.nix and
    # hosts/nuc/secrets.nix exist. secrets/nuc.yaml does not yet: the sops
    # module below is inert until it does, because hosts/nuc/default.nix only
    # imports secrets.nix once that file is present.
    # hosts/nuc/hardware-configuration.nix is still a placeholder that throws,
    # so this output does not evaluate until it is replaced on the machine.
    nixosConfigurations.nuc = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./hosts/nuc
        inputs.disko.nixosModules.disko
        inputs.sops-nix.nixosModules.sops

        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "hm-backup";
          home-manager.extraSpecialArgs = { inherit inputs; };
          home-manager.users.andreas = {
            imports = [
              nixvim.homeModules.nixvim
              ./hosts/nuc/home.nix
            ];
            programs.nixvim.nixpkgs.source = nixpkgs;
          };
        }
      ];
      specialArgs = { inherit inputs; };
    };

    # scribe — Dell XPS 9310, the portable one. Pure like forge and nuc, and
    # wired the same way, but it is the first host to import
    # modules/desktop.nix rather than modules/server.nix: it has a screen, and
    # the work it does happens over the tailnet on forge.
    #
    # hosts/scribe/hardware-configuration.nix is still a placeholder that
    # throws, so this output does not evaluate until it is replaced on the
    # machine — which is also why the install runs the hardware scan before
    # disko. hosts/scribe/disko.nix likewise still has a REPLACE_ME device
    # path; unlike nuc's, no disk ID has been read off this laptop yet.
    nixosConfigurations.scribe = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./hosts/scribe
        inputs.disko.nixosModules.disko
        inputs.sops-nix.nixosModules.sops

        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.backupFileExtension = "hm-backup";
          home-manager.extraSpecialArgs = { inherit inputs; };
          home-manager.users.andreas = {
            imports = [
              nixvim.homeModules.nixvim
              ./hosts/scribe/home.nix
            ];
            programs.nixvim.nixpkgs.source = nixpkgs;
          };
        }
      ];
      specialArgs = { inherit inputs; };
    };
  };
}
