{
  description = "AFIO — custom Iosevka font patched with Nerd Font icons";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    {
      self,
      nixpkgs,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          f {
            inherit system;
            pkgs = nixpkgs.legacyPackages.${system};
          }
        );
    in
    {
      packages = forAllSystems (
        { pkgs, ... }:
        let
          afio = pkgs.callPackage ./package.nix { };
        in
        {
          inherit afio;
          default = afio;
        }
      );

      overlays.default = final: prev: {
        afio-font = final.callPackage ./package.nix { };
      };

      devShells = forAllSystems (
        { pkgs, ... }:
        {
          visual-check = pkgs.mkShellNoCC {
            packages = [
              pkgs.fontconfig
              pkgs.imagemagick
              pkgs.librsvg
              pkgs.python3
            ];
          };
        }
      );

      checks = forAllSystems (
        { pkgs, system }:
        {
          afio = self.packages.${system}.afio;
          overlay = (self.overlays.default pkgs pkgs).afio-font;
        }
      );
    };
}
