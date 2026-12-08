# Updating AFIO and its upstream inputs

Last upstream refresh: **2026-10-08** — Nerd Fonts **3.5.1**, Iosevka **34.9.0**, Bun **1.4.2**.

1. Check releases of [Iosevka](https://github.com/be5invis/Iosevka/releases), [Nerd Fonts](https://github.com/ryanoasis/nerd-fonts/releases), and [Bun](https://github.com/oven-sh/bun/releases).
2. Update `IOSEVKA_VERSION`, `FONT_PATCHER_VERSION`, `FONT_PATCHER_SHA256`, and the `oven/bun` base image tag in the root `Dockerfile`; keep the custom design in `private-build-plans.toml` and project-specific patching logic in `src/nerd-patcher.py`. The Docker build downloads and checksum-verifies the official `FontPatcher.zip` release archive directly.
3. Update `iosevkaVersion`, `iosevkaHash`, and `iosevkaNpmDepsHash` in `package.nix` to the same Iosevka release (the Nix build pins Iosevka independently of nixpkgs; set a hash to `lib.fakeHash` and take the correct value from the build error). Refresh the Nix flake lockfile with `./tests/test-flake.sh --update-lock` and verify the flake build with `NIX_CACHE=.cache/nix ./tests/test-flake.sh`.
4. To check previews locally: with Nix installed, run `nix build .#default -o .cache/nix-result` and `nix develop .#visual-check --command python3 src/generate_showcase_matrix.py --renderer native --font-dir .cache/nix-result/share/fonts/truetype/afio` (or via Docker: `docker buildx build --load -t afio-builder:local .` and `IMAGE_REF=afio-builder:local VERDA_CACHE=.cache/verda ./build.sh`). Review visual changes before accepting new reference PNGs.
5. Update the date and versions above. See [release instructions](RELEASING.md) for publishing.
