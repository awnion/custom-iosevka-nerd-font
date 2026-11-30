#!/bin/bash

set -e

export DOCKER_BUILDKIT=1

normalize_image_ref() {
    local ref="$1"
    local digest=""
    local without_digest="$ref"
    local last_component tag="" name
    local first rest first_lower

    if [[ "$ref" == *@* ]]; then
        digest="@${ref#*@}"
        without_digest="${ref%%@*}"
    fi

    last_component="${without_digest##*/}"
    if [[ "$last_component" == *:* ]]; then
        tag=":${last_component#*:}"
        name="${without_digest%"$tag"}"
    else
        name="$without_digest"
    fi

    # Match Docker's splitDockerDomain rule: preserve a registry domain component
    # (contains '.' or ':', equals 'localhost', or has uppercase letters) so a
    # private registry like Registry/font is not redirected to Docker Hub.
    if [[ "$name" == */* ]]; then
        first="${name%%/*}"
        rest="${name#*/}"
        first_lower=$(printf '%s' "$first" | LC_ALL=C tr '[:upper:]' '[:lower:]')
        if [[ "$first" == *.* || "$first" == *:* || "$first" == "localhost" || "$first" != "$first_lower" ]]; then
            rest=$(printf '%s' "$rest" | LC_ALL=C tr '[:upper:]' '[:lower:]')
            name="${first}/${rest}"
        else
            name=$(printf '%s' "$name" | LC_ALL=C tr '[:upper:]' '[:lower:]')
        fi
    else
        name=$(printf '%s' "$name" | LC_ALL=C tr '[:upper:]' '[:lower:]')
    fi

    printf '%s%s%s' "$name" "$tag" "$digest"
}

BUILD_DIR=/build
FONT_NAME=${FONT_NAME:-afio}
BUILD_PLAN=${BUILD_PLAN:-private-build-plans.toml}
OUTPUT_DIR=$(pwd)/_output
IMAGE=${IMAGE:-ghcr.io/awnion/custom-iosevka-nerd-font}
IMAGE_REF=${IMAGE_REF:-}
VERDA_CACHE=${VERDA_CACHE:-}

rm -rf "$OUTPUT_DIR"
mkdir -p "$OUTPUT_DIR"

if [ -z "$IMAGE_REF" ]; then
    VERSION=$(cat VERSION | tr -d '[:space:]')
    IMAGE_REF=$(normalize_image_ref "${IMAGE}:${VERSION}")

    if docker pull "$IMAGE_REF" 2>/dev/null; then
        echo "Using pre-built image: $IMAGE_REF"
    else
        echo "Image $IMAGE_REF not found, building locally..."
        docker buildx build \
            --load \
            --iidfile "$OUTPUT_DIR"/iddfile \
            .
        IMAGE_REF=$(cat "$OUTPUT_DIR"/iddfile)
    fi
else
    IMAGE_REF=$(normalize_image_ref "$IMAGE_REF")
    echo "Using provided image: $IMAGE_REF"
fi

echo "Building font '$FONT_NAME' using plan '$BUILD_PLAN' ..."

CACHE_MOUNT=()
if [ -n "$VERDA_CACHE" ]; then
    if command -v sha256sum >/dev/null 2>&1; then
        PLAN_HASH=$(sha256sum < "$BUILD_PLAN")
    else
        PLAN_HASH=$(shasum -a 256 < "$BUILD_PLAN")
    fi
    PLAN_HASH=${PLAN_HASH%% *}
    # Outputs from a different plan can contain weights or slants now removed.
    DIST_CACHE="$VERDA_CACHE/dist-$PLAN_HASH"
    mkdir -p "$VERDA_CACHE/build" "$DIST_CACHE"
    VERDA_CACHE=$(cd "$VERDA_CACHE" && pwd)
    DIST_CACHE=$(cd "$DIST_CACHE" && pwd)
    echo "Using verda cache: $VERDA_CACHE"
    CACHE_MOUNT=(
        -v "$VERDA_CACHE/build":${BUILD_DIR}/iosevka/.build
        -v "$DIST_CACHE":${BUILD_DIR}/iosevka/dist
    )
fi

TTY_ARGS=()
if [ -t 1 ]; then
    TTY_ARGS=(-t)
fi

docker run --rm "${TTY_ARGS[@]}" \
    -e FONT_NAME="$FONT_NAME" \
    -e PATCH_JOBS \
    -v "$OUTPUT_DIR":/output \
    -v "$(pwd)/$BUILD_PLAN":${BUILD_DIR}/iosevka/private-build-plans.toml:ro \
    "${CACHE_MOUNT[@]}" \
    "$IMAGE_REF" -c "\
        cd ${BUILD_DIR}/iosevka && \
        if [ ! -f .build/.verda-build-journal ] && [ -d .build-seed ]; then \
            mkdir -p .build && cp -a .build-seed/. .build/; \
        fi && \
        time bun run build -- ttf::${FONT_NAME} && \
        cd ${BUILD_DIR} && \
        time python3 nerd-patcher.py"
