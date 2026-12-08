# syntax=docker/dockerfile:1.21

ARG BUILD_DIR=/build

# Check https://nodejs.org/en/about/previous-releases for Node.js version.
# Use the same Node.js version as nodejs_26 in the flake's nixpkgs. V8 shapes the glyph outlines.
ARG NODE_VERSION=26.14.0

# Check https://github.com/be5invis/Iosevka/releases for font version
ARG IOSEVKA_VERSION=34.9.0
# Check https://github.com/ryanoasis/nerd-fonts/releases for font patcher version and FontPatcher.zip SHA-256
ARG FONT_PATCHER_VERSION=3.5.1
ARG FONT_PATCHER_SHA256=42bcb32145499a35732274c7fc48deb434ad0d2e0e118f98527c1479c6fa251a

################################################################

# Fat builder: all deps, download source, npm ci
FROM node:${NODE_VERSION}-trixie AS builder

ARG BUILD_DIR
ARG IOSEVKA_VERSION

ENV DEBIAN_FRONTEND=noninteractive

RUN <<-EOF
    set -e
    apt-get update -yqq
    apt-get install --no-install-recommends -yqq \
        build-essential \
        ca-certificates \
        curl \
        fontforge \
        python3-fontforge \
        ttfautohint \
        unzip
EOF

RUN <<-EOF
    set -ex
    curl -fSL --retry 3 https://github.com/be5invis/Iosevka/archive/v${IOSEVKA_VERSION}.tar.gz | tar xz -C /
    mkdir -p ${BUILD_DIR}
    mv /Iosevka-${IOSEVKA_VERSION} ${BUILD_DIR}/iosevka
EOF

WORKDIR ${BUILD_DIR}/iosevka
RUN <<-EOF
    set -e
    npm ci --no-audit --no-fund
    rm -rf images doc changes sample-text docker .github .eslint* .prettier* .editorconfig
    find node_modules/prettier -type f ! -name 'package.json' -delete
    rm -rf node_modules/eslint* \
           node_modules/cldr/3rdparty/cldr/common/annotationsDerived \
           node_modules/cldr/3rdparty/cldr/common/annotations \
           node_modules/cldr/3rdparty/cldr/common/testData \
           node_modules/cldr/3rdparty/cldr/common/uca \
           node_modules/cldr/3rdparty/cldr/common/subdivisions \
           node_modules/cldr/test \
           node_modules/es-abstract
EOF

# These scripts depend only on the pinned Iosevka source, not on the font plan.
RUN npm run build -- scripts && cp -a .build .build-seed

ARG FONT_PATCHER_VERSION
ARG FONT_PATCHER_SHA256
WORKDIR ${BUILD_DIR}
RUN <<-EOF
    set -ex
    curl -fSL --retry 3 https://github.com/ryanoasis/nerd-fonts/releases/download/v${FONT_PATCHER_VERSION}/FontPatcher.zip -o FontPatcher.zip
    echo "${FONT_PATCHER_SHA256}  FontPatcher.zip" | sha256sum -c -
    unzip -q FontPatcher.zip -d nerd
    rm -f FontPatcher.zip
EOF

################################################################

# Slim runtime image
FROM node:${NODE_VERSION}-trixie-slim

ARG BUILD_DIR

ENV DEBIAN_FRONTEND=noninteractive

RUN <<-EOF
    set -e
    apt-get update -yqq
    apt-get install --no-install-recommends -yqq \
        python3-fontforge
    rm -rf /var/lib/apt/lists/*
EOF

# Copy ttfautohint binary + only its runtime shared libs (avoids pulling Qt/LLVM)
COPY --from=builder /usr/bin/ttfautohint /usr/bin/ttfautohint
COPY --from=builder \
    /usr/lib/*/libttfautohint*.so* \
    /usr/lib/*/libharfbuzz.so* \
    /usr/lib/*/libgraphite2.so* \
    /usr/lib/
COPY --from=builder ${BUILD_DIR}/iosevka ${BUILD_DIR}/iosevka
COPY --from=builder ${BUILD_DIR}/nerd ${BUILD_DIR}/nerd

WORKDIR ${BUILD_DIR}
COPY --link ./src/nerd-patcher.py .
RUN chmod +x nerd-patcher.py

ENTRYPOINT ["/bin/bash"]
