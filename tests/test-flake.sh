#!/usr/bin/env bash
# Build and validate flake.nix inside the official nixos/nix Docker container
# without installing Nix or NixOS on the host.
#
# Usage:
#   ./tests/test-flake.sh               # Validate and build flake.nix (read-only repo mount)
#   ./tests/test-flake.sh --update-lock # Refresh flake.lock via Docker
#
# Environment variables:
#   NIX_IMAGE       Docker image to run (default: nixos/nix:2.36.0)
#   NIX_CACHE       Optional host directory for a local Nix binary cache
#   NIX_OUTPUT_DIR  Optional host directory to copy built TTF files into

set -euo pipefail

MODE="check"
while [ "$#" -gt 0 ]; do
    case "$1" in
        --update-lock)
            MODE="update-lock"
            ;;
        -h|--help)
            sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 2
            ;;
    esac
    shift
done

SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=${REPO_ROOT:-$(cd -- "$SCRIPT_DIR/.." && pwd -P)}
REPO_ROOT=$(cd -- "$REPO_ROOT" && pwd -P)

NIX_IMAGE=${NIX_IMAGE:-nixos/nix:2.36.0}
NIX_CACHE=${NIX_CACHE:-}
NIX_OUTPUT_DIR=${NIX_OUTPUT_DIR:-}

NIX_CONFIG=$'experimental-features = nix-command flakes\nsandbox = false\nfilter-syscalls = false'

TTY_ARGS=()
if [ -t 1 ]; then
    TTY_ARGS=(-t)
fi

MOUNT_ARGS=()
if [ "$MODE" = "update-lock" ]; then
    MOUNT_ARGS+=(-v "${REPO_ROOT}:/work")
    CONTAINER_CMD=$(cat <<'EOF'
set -euo pipefail
git config --global --add safe.directory /work
nix flake update --flake /work
chown "$(stat -c '%u:%g' /work/flake.nix)" /work/flake.lock
EOF
)
else
    MOUNT_ARGS+=(-v "${REPO_ROOT}:/work:ro")

    if [ -n "$NIX_CACHE" ]; then
        mkdir -p -- "$NIX_CACHE"
        NIX_CACHE=$(cd -- "$NIX_CACHE" && pwd -P)
        MOUNT_ARGS+=(-v "${NIX_CACHE}:/nix-cache")
    fi

    if [ -n "$NIX_OUTPUT_DIR" ]; then
        mkdir -p -- "$NIX_OUTPUT_DIR"
        NIX_OUTPUT_DIR=$(cd -- "$NIX_OUTPUT_DIR" && pwd -P)
        MOUNT_ARGS+=(-v "${NIX_OUTPUT_DIR}:/out")
    fi

    CONTAINER_CMD=$(cat <<'EOF'
set -euo pipefail
git config --global --add safe.directory /work
if [ -f /nix-cache/nix-cache-info ]; then
    NIX_CONFIG="${NIX_CONFIG}"$'\n'"extra-substituters = file:///nix-cache?trusted=1"
    export NIX_CONFIG
fi
nix flake metadata --no-write-lock-file /work
nix flake check --no-write-lock-file --print-build-logs /work
nix build --no-write-lock-file --print-build-logs -o /tmp/afio-result /work#default
ls -la /tmp/afio-result/share/fonts/truetype/afio/
if [ -d /nix-cache ]; then
    nix build --no-write-lock-file -o /tmp/afio-scripts /work#afio.iosevkaScripts
    nix copy --to file:///nix-cache /tmp/afio-result /tmp/afio-scripts
fi
if [ -d /out ]; then
    cp -f /tmp/afio-result/share/fonts/truetype/afio/*.ttf /out/
fi
EOF
)
fi

docker run --rm "${TTY_ARGS[@]}" \
    -e "NIX_CONFIG=$NIX_CONFIG" \
    "${MOUNT_ARGS[@]}" \
    "$NIX_IMAGE" \
    bash -c "$CONTAINER_CMD"
