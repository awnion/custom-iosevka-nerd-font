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
   - Job `homebrew`: runs `homebrew/update-tap.sh`, which writes `Casks/font-afio.rb` for the new version and SHA-256 and pushes it to `awnion/homebrew-tap`

5. **Check the Homebrew tap** - `brew update && brew info --cask awnion/tap/font-afio` shows the new version.

No rebuild happens on merge. All artifacts are reused from the pre-release.

## Homebrew tap

The `homebrew` job pushes to `awnion/homebrew-tap` with a deploy key: secret `HOMEBREW_TAP_DEPLOY_KEY` here, write access to the tap only. `GITHUB_TOKEN` cannot write to another repository. If the font file names in the ZIP change, update `homebrew/font-afio.template.rb` in the RC PR.

If the job fails, run `VERSION=<version> ./homebrew/update-tap.sh` (it uses your `gh` login). Set `VERSION`: after the next RC PR merges, the `VERSION` file on `main` has a different version. The script stops if the tap already has a newer version. Or re-run `release.yaml` with `workflow_dispatch` and the RC PR number. The release steps skip the tag and the release that already exist. The script does nothing if the tap already has the version.

`nix-cache.yaml` builds the Nix package on every push to `main` only to save the Nix store cache, so new PRs start with a warm `build-font`.

## Release notes

The PR body is used as release notes throughout the pipeline:

1. The `prerelease` job takes the PR body and passes it as `--notes` to `gh release create`
2. When the PR is merged, the `release` job reads the body from the pre-release via `gh release view` and copies it into the final release via `--notes-file`

**PR body -> pre-release notes -> release notes.** Write the changelog in the PR description.

## Fork builds

Every push to `main` in a fork runs `fork-release.yaml` and publishes a numbered build (e.g. `build-42.1`) marked **Latest**, with `afio-latest.zip` attached. Edit the config in GitHub and commit to `main`; no PR or registry setup is needed. Enable Actions in the fork if prompted. The original repository skips this workflow.
