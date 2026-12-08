{
  description = "AFIO — custom Iosevka font patched with Nerd Font icons";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Bun for the Iosevka build. JavaScriptCore takes Math.* from glibc's libm,
    # and glibc 2.44 (nixos-unstable) rounds glyph geometry differently from the
    # Dockerfile's Debian trixie glibc 2.41. nixos-26.05 ships glibc 2.42, which
    # produces identical outlines, so Nix and Docker fonts render the same.
    nixpkgs-bun.url = "github:NixOS/nixpkgs/nixos-26.05";
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-bun,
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
          afio = pkgs.callPackage ./package.nix {
            inherit (nixpkgs-bun.legacyPackages.${pkgs.stdenv.hostPlatform.system}) bun;
          };
        in
        {
          inherit afio;
          default = afio;
        }
      );

      overlays.default = final: prev: {
        afio-font = final.callPackage ./package.nix {
          inherit (nixpkgs-bun.legacyPackages.${final.stdenv.hostPlatform.system}) bun;
        };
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
