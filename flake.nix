{
  description = "AFIO — custom Iosevka font patched with Nerd Font icons";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # glibc for Bun in the Iosevka build. JavaScriptCore takes Math.* from glibc's
    # libm, and glibc 2.44 (nixos-unstable) rounds glyph geometry differently from
    # the Dockerfile's Debian trixie glibc 2.41. nixos-26.05 ships glibc 2.42, which
    # produces identical outlines, so Nix and Docker fonts render the same.
    # The Bun binary itself is pinned below (bunVersion), not taken from nixpkgs.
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

      # Keep in sync with the oven/bun image tag in the Dockerfile. Only the
      # release binary is replaced; nixpkgs-bun still patches it to its glibc.
      bunVersion = "1.5.0";
      bunReleases = {
        aarch64-darwin = {
          asset = "darwin-aarch64";
          hash = "sha256-8ZTCyXwYzzseVbW+hrzG8x2PthThltomaYbfRAJ+bmc=";
        };
        aarch64-linux = {
          asset = "linux-aarch64";
          hash = "sha256-JPAjC8twdHz0iSAZeiK6TgV9Z2NjgaOnZLanf3Bi8Vk=";
        };
        x86_64-darwin = {
          asset = "darwin-x64-baseline";
          hash = "sha256-SmgMZ8JTTq1GRUbvMvVBp03mVZeQ/5h24CnpN9DfxOw=";
        };
        x86_64-linux = {
          asset = "linux-x64";
          hash = "sha256-qIJw1DASw90L9B8Zd691OFHDg7F5yImuHbqCLENTO44=";
        };
      };
      bunFor =
        system:
        let
          pkgsBun = nixpkgs-bun.legacyPackages.${system};
        in
        pkgsBun.bun.overrideAttrs (
          finalAttrs: prev: {
            version = bunVersion;
            src = finalAttrs.passthru.sources.${system};
            passthru = prev.passthru // {
              sources = builtins.mapAttrs (
                _: release:
                pkgsBun.fetchurl {
                  url = "https://github.com/oven-sh/bun/releases/download/bun-v${bunVersion}/bun-${release.asset}.zip";
                  inherit (release) hash;
                }
              ) bunReleases;
            };
          }
        );
    in
    {
      packages = forAllSystems (
        { pkgs, ... }:
        let
          afio = pkgs.callPackage ./package.nix {
            bun = bunFor pkgs.stdenv.hostPlatform.system;
          };
        in
        {
          inherit afio;
          default = afio;
        }
      );

      overlays.default = final: prev: {
        afio-font = final.callPackage ./package.nix {
          bun = bunFor final.stdenv.hostPlatform.system;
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
