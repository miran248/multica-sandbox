# syntax=docker/dockerfile:1.7
#
# The one harness image. `bin/sbx-run image build` supplies every version,
# image and checksum from image/manifest.json; nothing in this file floats.
# The only network access is at build time, and the image installs nothing at
# run time: a missing tool is an image change for every project.
#
# The image is loaded into the sandbox runtime with `sbx template load` and
# named by digest with `pullPolicy: never`. It is never pushed to a registry.

# Every image reference is a global ARG: an ARG declared before a FROM cannot
# be used by a later FROM, so all four live before the first stage.
ARG BASE_IMAGE
ARG NODE_IMAGE
ARG RUST_IMAGE
ARG GO_IMAGE

FROM ${NODE_IMAGE} AS node

FROM ${RUST_IMAGE} AS rust
# The upstream Rust image ships rustc and cargo; the workspace's checks need
# rustfmt and clippy, so add those components to the same pinned toolchain.
RUN rustup component add rustfmt clippy

FROM ${GO_IMAGE} AS go

FROM ${BASE_IMAGE}

ARG TARGETARCH
ARG BASE_IMAGE
ARG BASE_DEBIAN
ARG NODE_VERSION
ARG RUST_VERSION
ARG GO_VERSION
ARG PNPM_VERSION
ARG PYTHON_VERSION
ARG PACKAGE_CA_CERTIFICATES
ARG PACKAGE_GIT
ARG PACKAGE_GH
ARG PACKAGE_JQ
ARG PACKAGE_RIPGREP
ARG PACKAGE_PROCPS
ARG PACKAGE_SOCAT
ARG PACKAGE_BUILD_ESSENTIAL
ARG PACKAGE_PYTHON3
ARG PACKAGE_LIBSTDCXX6
ARG PACKAGE_CURL
ARG PACKAGE_SUDO
ARG PACKAGE_UNZIP
ARG PI_VERSION
ARG PI_URL_AMD64
ARG PI_SHA256_AMD64
ARG PI_URL_ARM64
ARG PI_SHA256_ARM64
ARG PI_SUBAGENTS_VERSION
ARG PI_SUBAGENTS_URL
ARG PI_SUBAGENTS_SHA256
ARG MULTICA_VERSION
ARG MULTICA_URL_AMD64
ARG MULTICA_SHA256_AMD64
ARG MULTICA_URL_ARM64
ARG MULTICA_SHA256_ARM64
ARG TERRAFORM_VERSION
ARG TERRAFORM_URL_AMD64
ARG TERRAFORM_SHA256_AMD64
ARG TERRAFORM_URL_ARM64
ARG TERRAFORM_SHA256_ARM64
ARG WRANGLER_VERSION
ARG HCLOUD_VERSION
ARG HCLOUD_URL_AMD64
ARG HCLOUD_SHA256_AMD64
ARG HCLOUD_URL_ARM64
ARG HCLOUD_SHA256_ARM64
ARG SCW_VERSION
ARG SCW_URL_AMD64
ARG SCW_SHA256_AMD64
ARG SCW_URL_ARM64
ARG SCW_SHA256_ARM64
ARG KUBECTL_VERSION
ARG KUBECTL_URL_AMD64
ARG KUBECTL_SHA256_AMD64
ARG KUBECTL_URL_ARM64
ARG KUBECTL_SHA256_ARM64
ARG DOCKER_VERSION
ARG DOCKER_URL_AMD64
ARG DOCKER_SHA256_AMD64
ARG DOCKER_URL_ARM64
ARG DOCKER_SHA256_ARM64
ARG COMPOSE_VERSION
ARG COMPOSE_URL_AMD64
ARG COMPOSE_SHA256_AMD64
ARG COMPOSE_URL_ARM64
ARG COMPOSE_SHA256_ARM64
ARG BUILT_AT

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    HOME=/home/agent \
    PATH=/usr/local/cargo/bin:/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    GOROOT=/usr/local/go \
    GOTOOLCHAIN=local \
    PI_PACKAGE_DIR=/opt/sbx/pi \
    PI_SKIP_VERSION_CHECK=1 \
    DOCKER_HOST=unix:///var/run/docker.sock

# Debian packages are pinned to the versions in image/manifest.json. apt fails
# the build when the mirror moves a pinned package; a new base means a new
# manifest, never a floating install.
RUN set -eux; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        "ca-certificates=${PACKAGE_CA_CERTIFICATES}" \
        "curl=${PACKAGE_CURL}" \
        "git=${PACKAGE_GIT}" \
        "gh=${PACKAGE_GH}" \
        "jq=${PACKAGE_JQ}" \
        "ripgrep=${PACKAGE_RIPGREP}" \
        "procps=${PACKAGE_PROCPS}" \
        "socat=${PACKAGE_SOCAT}" \
        "build-essential=${PACKAGE_BUILD_ESSENTIAL}" \
        "python3=${PACKAGE_PYTHON3}" \
        "libstdc++6=${PACKAGE_LIBSTDCXX6}" \
        "sudo=${PACKAGE_SUDO}" \
        "unzip=${PACKAGE_UNZIP}"; \
    rm -rf /var/lib/apt/lists/*

# The sandbox runs as a non-root `agent` user with passwordless sudo. The
# sandbox runtime names the account `agent`; creating it here means the image
# is self-contained when loaded with `sbx template load`.
RUN set -eux; \
    groupadd --gid 1000 agent; \
    useradd --uid 1000 --gid 1000 --create-home --home-dir /home/agent --shell /bin/bash agent; \
    printf '%s\n' 'agent ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/agent; \
    chmod 0440 /etc/sudoers.d/agent; \
    chmod 1777 /home/agent

# The workspace's language toolchains, each from its pinned upstream image.
COPY --from=node /usr/local/bin/ /usr/local/bin/
COPY --from=node /usr/local/lib/node_modules/ /usr/local/lib/node_modules/
COPY --from=node /usr/local/include/node/ /usr/local/include/node/
COPY --from=rust /usr/local/rustup/ /usr/local/rustup/
COPY --from=rust /usr/local/cargo/ /usr/local/cargo/
COPY --from=go /usr/local/go/ /usr/local/go/

# Pi standalone, verified against the manifest checksum for the target arch.
RUN set -eux; \
    case "$TARGETARCH" in \
        amd64) url="$PI_URL_AMD64"; sha="$PI_SHA256_AMD64" ;; \
        arm64) url="$PI_URL_ARM64"; sha="$PI_SHA256_ARM64" ;; \
        *) echo "sbx: unsupported architecture $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "$url" -o /tmp/pi.tar.gz; \
    echo "$sha  /tmp/pi.tar.gz" | sha256sum -c -; \
    mkdir -p /opt/sbx/pi; \
    tar -xzf /tmp/pi.tar.gz -C /opt/sbx/pi --strip-components=1; \
    test -x /opt/sbx/pi/pi; \
    rm /tmp/pi.tar.gz

# The pinned Pi package, installed once at build time into a read-only tree.
# The baseline settings load it by path; it is never installed at run time.
RUN set -eux; \
    curl -fsSL "$PI_SUBAGENTS_URL" -o /tmp/pi-subagents.tgz; \
    echo "$PI_SUBAGENTS_SHA256  /tmp/pi-subagents.tgz" | sha256sum -c -; \
    mkdir -p /opt/sbx/pi-packages; \
    npm install --prefix /opt/sbx/pi-packages --omit=dev --legacy-peer-deps \
        --ignore-scripts --no-audit --no-fund /tmp/pi-subagents.tgz; \
    node -e 'const p = require("/opt/sbx/pi-packages/node_modules/pi-subagents/package.json"); if (p.version !== process.argv[1]) process.exit(1)' \
        "$PI_SUBAGENTS_VERSION"; \
    rm /tmp/pi-subagents.tgz; \
    rm -rf /root/.npm

# pnpm for the workspace's Node projects.
RUN set -eux; \
    npm install -g --ignore-scripts --no-audit --no-fund "pnpm@${PNPM_VERSION}"; \
    test "$(pnpm --version)" = "$PNPM_VERSION"; \
    rm -rf /root/.npm

# The Linux Multica CLI at the workspace's version.
RUN set -eux; \
    case "$TARGETARCH" in \
        amd64) url="$MULTICA_URL_AMD64"; sha="$MULTICA_SHA256_AMD64" ;; \
        arm64) url="$MULTICA_URL_ARM64"; sha="$MULTICA_SHA256_ARM64" ;; \
        *) echo "sbx: unsupported architecture $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "$url" -o /tmp/multica.tar.gz; \
    echo "$sha  /tmp/multica.tar.gz" | sha256sum -c -; \
    mkdir -p /tmp/multica; \
    tar -xzf /tmp/multica.tar.gz -C /tmp/multica multica; \
    install -m 0755 /tmp/multica/multica /usr/local/bin/multica; \
    rm -rf /tmp/multica /tmp/multica.tar.gz; \
    multica --version | grep -F "$MULTICA_VERSION"

# The infrastructure CLIs, each a pinned release verified by checksum.
RUN set -eux; \
    case "$TARGETARCH" in \
        amd64) \
            tf_url="$TERRAFORM_URL_AMD64"; tf_sha="$TERRAFORM_SHA256_AMD64"; \
            hcloud_url="$HCLOUD_URL_AMD64"; hcloud_sha="$HCLOUD_SHA256_AMD64"; \
            scw_url="$SCW_URL_AMD64"; scw_sha="$SCW_SHA256_AMD64"; \
            kubectl_url="$KUBECTL_URL_AMD64"; kubectl_sha="$KUBECTL_SHA256_AMD64" ;; \
        arm64) \
            tf_url="$TERRAFORM_URL_ARM64"; tf_sha="$TERRAFORM_SHA256_ARM64"; \
            hcloud_url="$HCLOUD_URL_ARM64"; hcloud_sha="$HCLOUD_SHA256_ARM64"; \
            scw_url="$SCW_URL_ARM64"; scw_sha="$SCW_SHA256_ARM64"; \
            kubectl_url="$KUBECTL_URL_ARM64"; kubectl_sha="$KUBECTL_SHA256_ARM64" ;; \
        *) echo "sbx: unsupported architecture $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "$tf_url" -o /tmp/terraform.zip; \
    echo "$tf_sha  /tmp/terraform.zip" | sha256sum -c -; \
    unzip -q /tmp/terraform.zip -d /tmp/terraform; \
    install -m 0755 /tmp/terraform/terraform /usr/local/bin/terraform; \
    rm -rf /tmp/terraform /tmp/terraform.zip; \
    curl -fsSL "$hcloud_url" -o /tmp/hcloud.tar.gz; \
    echo "$hcloud_sha  /tmp/hcloud.tar.gz" | sha256sum -c -; \
    tar -xzf /tmp/hcloud.tar.gz -C /tmp hcloud; \
    install -m 0755 /tmp/hcloud /usr/local/bin/hcloud; \
    rm -f /tmp/hcloud /tmp/hcloud.tar.gz; \
    curl -fsSL "$scw_url" -o /tmp/scw; \
    echo "$scw_sha  /tmp/scw" | sha256sum -c -; \
    install -m 0755 /tmp/scw /usr/local/bin/scw; \
    rm -f /tmp/scw; \
    curl -fsSL "$kubectl_url" -o /tmp/kubectl; \
    echo "$kubectl_sha  /tmp/kubectl" | sha256sum -c -; \
    install -m 0755 /tmp/kubectl /usr/local/bin/kubectl; \
    rm -f /tmp/kubectl; \
    npm install -g --ignore-scripts --no-audit --no-fund "wrangler@${WRANGLER_VERSION}"; \
    rm -rf /root/.npm

# Docker CLI and Compose for the sandbox's own daemon. The static tarball and
# the Compose binary are pinned by checksum; the CLI is never the host's.
RUN set -eux; \
    case "$TARGETARCH" in \
        amd64) \
            docker_url="$DOCKER_URL_AMD64"; docker_sha="$DOCKER_SHA256_AMD64"; \
            compose_url="$COMPOSE_URL_AMD64"; compose_sha="$COMPOSE_SHA256_AMD64" ;; \
        arm64) \
            docker_url="$DOCKER_URL_ARM64"; docker_sha="$DOCKER_SHA256_ARM64"; \
            compose_url="$COMPOSE_URL_ARM64"; compose_sha="$COMPOSE_SHA256_ARM64" ;; \
        *) echo "sbx: unsupported architecture $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "$docker_url" -o /tmp/docker.tgz; \
    echo "$docker_sha  /tmp/docker.tgz" | sha256sum -c -; \
    tar -xzf /tmp/docker.tgz -C /tmp docker/docker; \
    install -m 0755 /tmp/docker/docker /usr/local/bin/docker; \
    rm -rf /tmp/docker /tmp/docker.tgz; \
    mkdir -p /usr/local/lib/docker/cli-plugins; \
    curl -fsSL "$compose_url" -o /tmp/docker-compose; \
    echo "$compose_sha  /tmp/docker-compose" | sha256sum -c -; \
    install -m 0755 /tmp/docker-compose /usr/local/lib/docker/cli-plugins/docker-compose; \
    ln -sf /usr/local/lib/docker/cli-plugins/docker-compose /usr/local/bin/docker-compose; \
    rm -f /tmp/docker-compose

# The baseline agent dir and the role overlays. The entrypoint seeds the
# per-agent dir once from `baseline/`, applies `roles/<role>/`, and points
# Pi's home (`~/.pi`) at the mounted agent dir.
COPY agent/ /opt/sbx/agent/
COPY entrypoint.sh /usr/local/bin/sbx-entrypoint
RUN set -eux; \
    chmod -R a+rX /opt/sbx/agent; \
    chmod 0755 /usr/local/bin/sbx-entrypoint; \
    ln -sf /usr/local/bin/sbx-entrypoint /usr/local/bin/pi

# Pi's assets and packages are read-only: a run cannot install or update.
RUN chmod -R a-w /opt/sbx/pi /opt/sbx/pi-packages

# Every version is asserted against the manifest, not assumed. A missing tool
# fails the build, so the image cannot silently lose a tool at run time.
RUN set -eux; \
    test "$(pi --version)" = "$PI_VERSION"; \
    test "$(node --version)" = "v$NODE_VERSION"; \
    rustc --version | grep -F "rustc $RUST_VERSION "; \
    cargo --version | grep -F "cargo $RUST_VERSION "; \
    rustfmt --version; \
    cargo clippy --version; \
    go version | grep -F "go$GO_VERSION "; \
    python3 --version | grep -F "$PYTHON_VERSION"; \
    git --version; \
    gh --version; \
    jq --version; \
    rg --version; \
    socat -V; \
    sudo -V | head -n 1; \
    terraform version | grep -F "Terraform v$TERRAFORM_VERSION"; \
    wrangler --version | grep -F "$WRANGLER_VERSION"; \
    hcloud version | grep -F "$HCLOUD_VERSION"; \
    scw version | grep -F "$SCW_VERSION"; \
    kubectl version --client | grep -F "v$KUBECTL_VERSION"; \
    docker --version | grep -F "$DOCKER_VERSION"; \
    docker compose version | grep -F "$COMPOSE_VERSION"; \
    test -x /opt/sbx/pi/pi; \
    test -d /opt/sbx/pi-packages/node_modules/pi-subagents; \
    test -f /opt/sbx/agent/baseline/agent/settings.json; \
    test -f /opt/sbx/agent/roles/general/agent/APPEND_SYSTEM.md

LABEL org.opencontainers.image.title="sbx-pi" \
      org.opencontainers.image.description="The Multica harness image: Pi, the in-image CLI, the tools and the workspace toolchains" \
      com.sbx.pi.version="$PI_VERSION" \
      com.sbx.pi.packages="$PI_SUBAGENTS_VERSION" \
      com.sbx.multica.version="$MULTICA_VERSION" \
      com.sbx.node.version="$NODE_VERSION" \
      com.sbx.pnpm.version="$PNPM_VERSION" \
      com.sbx.rust.version="$RUST_VERSION" \
      com.sbx.go.version="$GO_VERSION" \
      com.sbx.python.version="$PYTHON_VERSION" \
      com.sbx.terraform.version="$TERRAFORM_VERSION" \
      com.sbx.wrangler.version="$WRANGLER_VERSION" \
      com.sbx.hcloud.version="$HCLOUD_VERSION" \
      com.sbx.scw.version="$SCW_VERSION" \
      com.sbx.kubectl.version="$KUBECTL_VERSION" \
      com.sbx.docker.version="$DOCKER_VERSION" \
      com.sbx.compose.version="$COMPOSE_VERSION" \
      com.sbx.base="$BASE_IMAGE" \
      com.sbx.debian="$BASE_DEBIAN" \
      com.sbx.built_at="$BUILT_AT"

USER agent
WORKDIR /home/agent
# `sbx env exec -- pi` runs this script: it starts the daemon forwarder, seeds
# Pi's home from the mounted agent dir, then execs the real Pi binary.
ENTRYPOINT ["/usr/local/bin/sbx-entrypoint"]
