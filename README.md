# AFIO - Custom Iosevka Nerd Font

![Dark theme showcase](docs/imgs/generated/afio-showcase-dark-400.png)

<p align="right">More weight examples at the <a href="#examples">bottom of this page</a></p>

## Why AFIO?

[Iosevka](https://typeof.net/Iosevka/) is one of the most customizable coding fonts out there: hundreds of glyph variants, adjustable spacing, weight, and width. **BUT** if you want Nerd Font icons (powerline symbols, devicons, file icons), you're stuck with the [prebuilt versions](https://github.com/ryanoasis/nerd-fonts) that ship a few default configurations. No custom glyphs, no weight tuning, no width control. Take it or leave it.

This repo is two things in one:

1. **AFIO: a ready-to-use font.** Just grab it from [releases](https://github.com/awnion/custom-iosevka-nerd-font/releases) and install. Hand-picked glyph variants, carefully tuned weights, 9000+ Nerd Font icons, all done for you. Details: [Use AFIO as-is](#use-afio)

2. **A template for building your own custom Iosevka + Nerd Font.** Fork this repo, edit `private-build-plans.toml` to your taste, push 🚀 and GitHub Actions will build and release your font automatically. No local setup needed 🤷 Details: [Build your own](#build-your-own)

---

<a id="use-afio"></a>

## Use AFIO as-is

### Install (macOS)

```bash
brew install --cask awnion/tap/font-afio
```

### Install (Nix / NixOS)

Build directly with Nix flakes:

```bash
nix build github:awnion/custom-iosevka-nerd-font
```

Or add the flake input to your NixOS / Home Manager configuration:

```nix
# flake.nix
inputs.afio.url = "github:awnion/custom-iosevka-nerd-font";

# configuration.nix
fonts.packages = [ inputs.afio.packages.${pkgs.stdenv.hostPlatform.system}.default ];
```

To customize the build plan in Nix, override `privateBuildPlan` (path, TOML string, or Nix attrset) and `fontName`:

```nix
inputs.afio.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
  privateBuildPlan = ./private-build-plans.toml;
  fontName = "afio";
}
```

### Install (manual)

Grab the latest build from [releases](https://github.com/awnion/custom-iosevka-nerd-font/releases).

### What's inside (very opinionated)

- Custom glyph variants: `f` (flat-hook-serifless), `i` (serifed-asymmetric), `l` (serifed-semi-tailed), `m` (short-leg), `0` (dotted), `9` (open-contour), `*` (hex-low), `%` (dots), `@` (fourfold-solid-inner-tall), tittle (square)
- Font weights: 300 (light), 400 (regular), 500 (medium), 700 (bold)
- Bold shape weight is 500 (lighter than default bold)
- No italic and oblique versions
- Term spacing, sans serifs
- Glyph shape width: 540
- Roughly 3× smaller TTF files by omitting optional character variants and stylistic sets (`noCvSs = true`)

### vscode settings.json

```jsonc
...
"editor.fontFamily": "afio",
"editor.fontLigatures": false,
"editor.fontWeight": "500",
"editor.fontSize": 16,
"editor.lineHeight": 21,
...
```

With a custom build using `noCvSs = false` (see below), select Iosevka OpenType variants in VS Code through `editor.fontLigatures`:

```jsonc
"editor.fontLigatures": "'ss05', 'cv42'",
```

These character variants and stylistic sets are separate from ligatures. If your build plan bakes a style set in with `variants.inherits`, enabling that same `ssNN` later will not visibly change the glyphs because it is already the default design.

---

<a id="build-your-own"></a>

## Build your own

### Option A: Fork + GitHub Actions (easiest)

1. Click **Fork** on GitHub.
2. Open the **Actions** tab in your fork and enable workflows if GitHub asks.
3. Open `private-build-plans.toml`, click the pencil icon, change the settings, and choose **Commit directly to the main branch**. You can also replace the file with a build plan from the [Iosevka customizer](https://typeof.net/Iosevka/customizer); keep the plan key `afio`.
4. Wait for **Fork release** to finish, then open **Releases → Latest** in your fork and download `afio-latest.zip`.

**Example:** To enable optional character variants and stylistic sets, change this one line in `private-build-plans.toml` (roughly 3× larger total TTF size):

```diff
-noCvSs = true
+noCvSs = false
```

Every successful build from a push to `main` in a fork creates a numbered release (e.g. `build-42.1`) marked **Latest**. This does not run in the original repository. You can also run or disable **Fork release** from the Actions tab.

### Option B: Local Docker build

```bash
VERDA_CACHE=.cache/verda ./build.sh
```

Fonts will be in `_output` dir.

To test the Nix flake locally inside Docker (without installing Nix or NixOS):

```bash
NIX_CACHE=.cache/nix ./tests/test-flake.sh
```

---

## Links

- Iosevka webpage <https://typeof.net/Iosevka/>
- Build Iosevka font using docker <https://github.com/ejuarezg/containers/tree/master/iosevka_font#container-method>
- Nerd Font patcher <https://github.com/ryanoasis/nerd-fonts>

## License

This project is dual-licensed under either:

- MIT License ([LICENSE-MIT](LICENSE-MIT) or <http://opensource.org/licenses/MIT>)
- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE) or <http://www.apache.org/licenses/LICENSE-2.0>)

at your option.

### Contribution

Unless you explicitly state otherwise, any contribution intentionally submitted for inclusion in this project by you, as defined in the Apache-2.0 license, shall be dual licensed as above, without any additional terms or conditions.

## TODO

- [ ] Windows friendly fontfamily name (might be already good, just need to test it)

## Examples

### Dark theme showcase

#### 300

![Dark theme showcase](docs/imgs/generated/afio-showcase-dark-300.png)

#### 400

![Dark theme showcase](docs/imgs/generated/afio-showcase-dark-400.png)

#### 500

![Dark theme showcase](docs/imgs/generated/afio-showcase-dark-500.png)

#### 700

![Dark theme showcase](docs/imgs/generated/afio-showcase-dark-700.png)

### Light theme showcase

#### 300

![Light theme showcase](docs/imgs/generated/afio-showcase-light-300.png)

#### 400

![Light theme showcase](docs/imgs/generated/afio-showcase-light-400.png)

#### 500

![Light theme showcase](docs/imgs/generated/afio-showcase-light-500.png)

#### 700

![Light theme showcase](docs/imgs/generated/afio-showcase-light-700.png)
