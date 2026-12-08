{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  fetchNpmDeps,
  formats,
  bun,
  iosevka,
  nerd-font-patcher,
  python3,
  privateBuildPlan ? ./private-build-plans.toml,
  fontName ? "afio",
  version ? lib.strings.trim (builtins.readFile ./VERSION),
  # Iosevka release to build, independent of the nixpkgs Iosevka version.
  # Keep in sync with IOSEVKA_VERSION in the Dockerfile; showcase references
  # in docs/imgs/generated depend on it. Bump all three values together.
  iosevkaVersion ? "34.9.0",
  iosevkaHash ? "sha256-JJBsmUtWv8n4IO2AleO/Z1CI2Vbpc1JcwfwJMEUzkLU=",
  iosevkaNpmDepsHash ? "sha256-KtmL12yQUwCUCjNL6MhClbjuB4oXvYSCqBqau1CO+ss=",
}:
let
  iosevkaSrc = fetchFromGitHub {
    owner = "be5invis";
    repo = "iosevka";
    tag = "v${iosevkaVersion}";
    hash = iosevkaHash;
  };

  # npmConfigHook requires an exact package-lock.json match, and Iosevka's
  # lockfile embeds its own version, so nixpkgs' npmDeps cannot be reused.
  iosevkaNpmDeps = fetchNpmDeps {
    name = "iosevka-${iosevkaVersion}-npm-deps";
    src = iosevkaSrc;
    hash = iosevkaNpmDepsHash;
  };

  # Run Iosevka's build on Bun instead of Node, like the Dockerfile does.
  # Bun (JavaScriptCore) and Node (V8) round glyph geometry differently, so
  # both build paths must use the same engine to produce identical outlines
  # (and the showcase references). patchShebangs pins node_modules scripts to
  # Node, so start verda with Bun directly (its workers use process.execPath)
  # and shadow `node` with Bun for tools Iosevka spawns by name (patel-c).
  iosevkaBuild = target: ''
    export HOME=$TMPDIR
    runHook preBuild

    mkdir -p "$TMPDIR/bun-as-node"
    ln -sf "${lib.getExe bun}" "$TMPDIR/bun-as-node/node"
    PATH="$TMPDIR/bun-as-node:$PATH" \
      bun node_modules/verda/bin/verda -f verdafile.mjs ${target} --jCmd=$NIX_BUILD_CORES --verbosity=9 | cat

    runHook postBuild
  '';

  # nixpkgs Iosevka build recipe with source and npm cache pinned to
  # iosevkaVersion. npmConfigHook still installs node_modules offline.
  pinnedIosevka =
    drv:
    drv.overrideAttrs (old: {
      version = iosevkaVersion;
      src = iosevkaSrc;
      npmDeps = iosevkaNpmDeps;
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ bun ];
    });

  # Normalize privateBuildPlan to a store file path so both iosevka and
  # check_opentype_features.py always receive a concrete TOML file.
  buildPlanFile =
    if builtins.isAttrs privateBuildPlan then
      "${(formats.toml { }).generate "private-build-plans.toml" { buildPlans.${fontName} = privateBuildPlan; }}"
    else if builtins.isPath privateBuildPlan || lib.hasPrefix builtins.storeDir privateBuildPlan then
      "${privateBuildPlan}"
    else
      "${builtins.toFile "private-build-plans.toml" privateBuildPlan}";

  # Pre-build Iosevka's plan-independent scripts (packages/*/lib and
  # .build/.verda-build-journal) once per Iosevka version, so changing
  # private-build-plans.toml skips the ~1 min `scripts` build when cached.
  iosevkaScripts =
    (pinnedIosevka (
      iosevka.override {
        privateBuildPlan = null;
        set = null;
      }
    )).overrideAttrs
      {
        pname = "iosevka-scripts";
        dontFixup = true;
        buildPhase = iosevkaBuild "scripts";
        installPhase = ''
          runHook preInstall

          mkdir -p "$out/.build"
          cp -a .build/. "$out/.build/"
          for libdir in packages/*/lib; do
            if [ -d "$libdir" ]; then
              mkdir -p "$out/$libdir"
              cp -a "$libdir/." "$out/$libdir/"
            fi
          done

          # Make the Verda journal relocatable across sandbox, Docker, and macOS build dirs.
          node -e '
            const fs = require("node:fs");
            const p = process.argv[1];
            fs.writeFileSync(p, fs.readFileSync(p, "utf8").replaceAll(process.cwd(), "@IOSEVKA_BUILD_PWD@"));
          ' "$out/.build/.verda-build-journal"

          runHook postInstall
        '';
      };

  unpatched =
    (pinnedIosevka (
      iosevka.override {
        privateBuildPlan = buildPlanFile;
        set = fontName;
      }
    )).overrideAttrs
      (old: {
        pname = fontName;
        buildPhase = iosevkaBuild "ttf::${fontName}";
        postConfigure = (old.postConfigure or "") + ''
          mkdir -p .build
          cp -a "${iosevkaScripts}/.build/." .build/
          for libdir in "${iosevkaScripts}"/packages/*/lib; do
            if [ -d "$libdir" ]; then
              rel="''${libdir#"${iosevkaScripts}/"}"
              mkdir -p "$rel"
              cp -a "$libdir/." "$rel/"
            fi
          done
          chmod -R u+w .build packages

          node -e '
            const fs = require("node:fs");
            const p = ".build/.verda-build-journal";
            fs.writeFileSync(p, fs.readFileSync(p, "utf8").replaceAll("@IOSEVKA_BUILD_PWD@", process.cwd()));
          '
        '';
      });
in
stdenvNoCC.mkDerivation {
  pname = "${fontName}-font";
  inherit version;

  dontUnpack = true;
  dontConfigure = true;
  enableParallelBuilding = true;

  nativeBuildInputs = [
    nerd-font-patcher
  ];

  buildPhase = ''
    runHook preBuild

    export HOME="$TMPDIR"
    mkdir -p patched

    # Same flags as src/nerd-patcher.py. install/installCheck fail if nothing is produced.
    find "${unpatched}/share/fonts/truetype" -maxdepth 1 -type f -name '*.ttf' -print0 \
      | xargs -0 -r -P "$NIX_BUILD_CORES" -I {} \
          nerd-font-patcher -q -s -l -c --careful --makegroups -1 -out patched {}

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    install -Dm644 patched/*.ttf -t "$out/share/fonts/truetype/${fontName}"

    runHook postInstall
  '';

  doInstallCheck = true;

  nativeInstallCheckInputs = [
    python3
  ];

  installCheckPhase = ''
    runHook preInstallCheck

    # Nerd Font codepoints: Powerline branch, Devicons, Font Awesome.
    python3 "${./src/check_opentype_features.py}" \
      --build-plan "${buildPlanFile}" \
      --plan "${fontName}" \
      --require-codepoint E0A0 --require-codepoint E700 --require-codepoint F001 \
      "$out/share/fonts/truetype/${fontName}"/*.ttf

    runHook postInstallCheck
  '';

  passthru = {
    inherit unpatched iosevkaScripts;
  };

  meta = {
    description = "Custom Iosevka font (${fontName}) patched with Nerd Font icons";
    homepage = "https://github.com/awnion/custom-iosevka-nerd-font";
    license = with lib.licenses; [
      ofl
      mit
      asl20
    ];
    platforms = lib.platforms.all;
  };
}
