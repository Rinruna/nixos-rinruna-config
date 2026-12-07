{
  description = "Rinneko NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # CachyOS kernel; release = prebuilt and cached.
    # Do not override its nixpkgs input.
    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    jovian = {
      url = "github:Jovian-Experiments/Jovian-NixOS";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    lanzaboote = {
      url = "github:nix-community/lanzaboote";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    luciole = {
      url = "github:noctalia-dev/luciole";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nur = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nur-rinruna = {
      url = "github:Rinruna/nur-packages";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, ... }@inputs:
    let
      user = "rinneko";
      system = "x86_64-linux";
    in
    {
      nixosConfigurations.nixos-rinruna = nixpkgs.lib.nixosSystem {
        inherit system;

        specialArgs = { inherit inputs user; };

        modules = [
          ./configuration.nix
          ./specific/system-specific/nixos-rinruna
        ];
      };
    };
}
