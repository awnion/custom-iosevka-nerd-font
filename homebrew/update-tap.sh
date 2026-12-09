#!/usr/bin/env bash
# Write Casks/font-afio.rb for a published release and push it to the tap.
#
# Environment (all optional):
#   VERSION   release version. Default: the VERSION file.
#   TAP_DIR   existing checkout of the tap (CI). Default: a fresh `gh repo clone`.
# The script does nothing if the cask already has this version and SHA-256.
set -euo pipefail

REPO="awnion/custom-iosevka-nerd-font"
TAP_REPO="awnion/homebrew-tap"
FONT_NAME="afio"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VERSION="${VERSION:-$(tr -d '[:space:]' < "$SCRIPT_DIR/../VERSION")}"
TAG="v${VERSION}"

echo "Updating tap for ${FONT_NAME} ${VERSION}..."

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

# download release asset and compute sha256
gh release download "$TAG" \
  -R "$REPO" \
  --pattern "${FONT_NAME}-${VERSION}.zip" \
  --dir "$WORK_DIR"

if command -v sha256sum &>/dev/null; then
  SHA256=$(sha256sum "$WORK_DIR/${FONT_NAME}-${VERSION}.zip" | cut -d' ' -f1)
else
  SHA256=$(shasum -a 256 "$WORK_DIR/${FONT_NAME}-${VERSION}.zip" | cut -d' ' -f1)
fi

echo "SHA256: ${SHA256}"

if [ -z "${TAP_DIR:-}" ]; then
  TAP_DIR="$WORK_DIR/homebrew-tap"
  gh repo clone "$TAP_REPO" "$TAP_DIR"
fi

# do not roll the tap back, e.g. when someone retries an older RC PR
CASK="$TAP_DIR/Casks/font-afio.rb"
CURRENT=$(sed -n 's/^ *version "\(.*\)"$/\1/p' "$CASK" 2>/dev/null || true)
if [ -n "$CURRENT" ] && [ "$CURRENT" != "$VERSION" ] &&
  [ "$(printf '%s\n%s\n' "$CURRENT" "$VERSION" | sort -V | tail -n 1)" = "$CURRENT" ]; then
  echo "Error: ${TAP_REPO} has ${FONT_NAME} ${CURRENT}, newer than ${VERSION}" >&2
  exit 1
fi

# generate cask from template
mkdir -p "$TAP_DIR/Casks"
sed \
  -e "s/@@VERSION@@/${VERSION}/" \
  -e "s/@@SHA256@@/${SHA256}/" \
  "$SCRIPT_DIR/font-afio.template.rb" > "$TAP_DIR/Casks/font-afio.rb"

cd "$TAP_DIR"
if git diff --quiet -- Casks/font-afio.rb && git ls-files --error-unmatch Casks/font-afio.rb &>/dev/null; then
  echo "Done: ${TAP_REPO} already has ${FONT_NAME} ${VERSION}"
  exit 0
fi

git add Casks/font-afio.rb
git commit -m "${FONT_NAME} ${VERSION}"
git push origin HEAD:main

echo "Done: ${FONT_NAME} ${VERSION} pushed to ${TAP_REPO}"
