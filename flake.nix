{
  description = "NixOS module and CI-built package for Paseo (github.com/getpaseo/paseo), a daemon, web UI and CLI for coding agents";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { self, nixpkgs }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
    {
      # Only x86_64-linux: the tarball is built for linux-x64 glibc (pkgs/pins.json).
      packages.x86_64-linux = {
        paseo-bin = pkgs.callPackage ./pkgs/paseo-bin.nix { };
        default = self.packages.x86_64-linux.paseo-bin;
      };

      nixosModules = {
        paseo = ./module.nix;
        default = ./module.nix;
      };

      overlays.default = final: _prev: { paseo-bin = final.callPackage ./pkgs/paseo-bin.nix { }; };

      formatter.x86_64-linux = pkgs.nixfmt;

      # CI has no KVM, so there is no VM test; both checks run anywhere.
      checks.x86_64-linux = {
        module-eval = pkgs.callPackage ./checks/module-eval.nix {
          inherit nixpkgs;
          paseoModule = self.nixosModules.default;
          paseo-bin = self.packages.x86_64-linux.paseo-bin;
        };
        smoke = pkgs.callPackage ./checks/smoke.nix { paseo = self.packages.x86_64-linux.paseo-bin; };
      };
    };
}
