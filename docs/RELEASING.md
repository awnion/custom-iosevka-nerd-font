# Release process

## Steps

1. **Bump version** - update the `VERSION` file (e.g. `0.0.17` to `0.0.18`)

2. **Create an RC branch** - branch name must match the version: `v0.0.18-rc`

3. **Open a PR** - the `pr.yaml` workflow runs automatically:
   - `rc-checks` validates that `VERSION` matches the branch name
   - `build-font` validates the Nix flake and compiles + patches the font with Nix (using the GitHub Actions Nix store cache); these fonts are the release artifacts
   - `build-image` keeps the alternative Docker path working: builds the image (pushed as `sha-<commit>`) and runs `build.sh`; its fonts are verified but not released
   - `visual-check-nix` and `visual-check-docker` run in parallel: each renders showcase PNGs from its build's fonts (`tests/visual-check.sh`) and requires a pixel-exact match with the reference images; `visual-check` passes only if both pass
   - `prerelease` creates a pre-release tag `v0.0.18-rc.{run_number}` and publishes artifacts to GitHub Releases

4. **Merge the PR into main** - the `release.yaml` workflow runs automatically:
   - Finds the RC pre-release matching the PR head commit SHA
   - Downloads artifacts from the pre-release
   - Creates a final tag `v0.0.18` on the merge commit
   - Renames the ZIP to `afio-0.0.18.zip` and publishes a GitHub Release
   - Re-tags the Docker image with the version and `latest`

5. **Update the Homebrew tap** - do this manually for each release. No workflow does it.
   ```sh
   git switch main && git pull
   ./homebrew/update-tap.sh
   ```
   The script reads `VERSION`, downloads `afio-<version>.zip` from the GitHub Release, and calculates its SHA-256. Then it writes `Casks/font-afio.rb` from `homebrew/font-afio.template.rb` and pushes it to `main` of `awnion/homebrew-tap`. Run it after `release.yaml` succeeds. If the font file names in the ZIP change, update the template first.
   Check: `brew update && brew info --cask awnion/tap/font-afio` shows the new version.

No rebuild happens on merge. All artifacts are reused from the pre-release.

`nix-cache.yaml` builds the Nix package on every push to `main` only to save the Nix store cache, so new PRs start with a warm `build-font`.

## Release notes

The PR body is used as release notes throughout the pipeline:

1. The `prerelease` job takes the PR body and passes it as `--notes` to `gh release create`
2. When the PR is merged, the `release` job reads the body from the pre-release via `gh release view` and copies it into the final release via `--notes-file`

**PR body -> pre-release notes -> release notes.** Write the changelog in the PR description.

## Fork builds

Every push to `main` in a fork runs `fork-release.yaml` and publishes a numbered build (e.g. `build-42.1`) marked **Latest**, with `afio-latest.zip` attached. Edit the config in GitHub and commit to `main`; no PR or registry setup is needed. Enable Actions in the fork if prompted. The original repository skips this workflow.
