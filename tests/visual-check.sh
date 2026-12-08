#!/usr/bin/env bash
# Check OpenType features of built fonts, render showcase PNGs, and require a
# pixel-exact match with docs/imgs/generated. Run inside `nix develop .#visual-check`.
#
# Usage: tests/visual-check.sh FONT_DIR WORK_DIR
#   FONT_DIR  Directory with the built .ttf files
#   WORK_DIR  Output directory; receives generated/ and diffs/

set -euo pipefail

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 FONT_DIR WORK_DIR" >&2
    exit 2
fi

FONT_DIR=$1
WORK_DIR=$2
FONT_NAME=${FONT_NAME:-afio}
BUILD_PLAN=${BUILD_PLAN:-private-build-plans.toml}

shopt -s failglob
python3 src/check_opentype_features.py --build-plan "$BUILD_PLAN" --plan "$FONT_NAME" \
    --require-codepoint E0A0 --require-codepoint E700 --require-codepoint F001 \
    -- "$FONT_DIR"/*.ttf
python3 src/generate_showcase_matrix.py --renderer native --plan "$BUILD_PLAN" --font-dir "$FONT_DIR" --output-dir "$WORK_DIR/generated"

diff_found=0
mkdir -p -- "$WORK_DIR/diffs"
for ref in docs/imgs/generated/*.png; do
    name=$(basename -- "$ref")
    gen="$WORK_DIR/generated/$name"
    if [ ! -f "$gen" ]; then
        echo "::error::Missing generated file: $name"
        diff_found=1
        continue
    fi
    status=0
    output=$(magick compare -metric AE "$ref" "$gen" "$WORK_DIR/diffs/$name" 2>&1) || status=$?
    if [ "$status" -eq 0 ] && [ "$output" = "0 (0)" ]; then
        rm -f -- "$WORK_DIR/diffs/$name"
    elif [ "$status" -le 1 ] && [[ "$output" == [0-9]*\ \(*\) ]] && [ "${output%% *}" != "0" ]; then
        echo "::warning::$name: $output pixels differ"
        diff_found=1
    else
        echo "::warning::$name: compare failed (exit $status): ${output:-no output}"
        diff_found=1
    fi
done

if [ "$diff_found" -eq 1 ]; then
    echo "::error::Visual regression detected"
    exit 1
fi
echo "All showcase images match the references"
