# syntax=docker/dockerfile:1.7
#
# The one harness image. `bin/multica-pi-sbx image build` supplies every
# version, image and checksum from image/manifest.json; nothing in this file
# floats. The only network access is at build time, and the image installs
# nothing at run time: a missing tool is an image change for every project.
#
# The base is the engine-enabled Docker Sandbox template
# (`docker/sandbox-templates:shell-docker`): it carries the non-root `agent`
# user with sudo, the Docker Engine (`dockerd`, containerd, runc), the Docker
# CLI and Compose, and the common toolchains. The sandbox runtime starts the
# in-sandbox daemon; a Debian base has no engine and cannot run the project's
# Compose services.
#
# The image is loaded into the sandbox runtime with `sbx template load` and
# named by digest with `pullPolicy: never`. It is never pushed to a registry.

ARG BASE_IMAGE
ARG RUST_IMAGE

FROM ${RUST_IMAGE} AS rust
# The upstream Rust image ships rustc and cargo; the workspace's checks need
# rustfmt and clippy, so add those components to the same pinned toolchain.
RUN rustup component add rustfmt clippy

FROM ${BASE_IMAGE}

# The template's default user is `agent`; installs run as root and the final
# image switches back.
USER root

ARG TARGETARCH
ARG BASE_IMAGE
ARG BASE_OS
ARG NODE_VERSION
ARG GO_VERSION
ARG PYTHON_VERSION
ARG PNPM_VERSION
ARG GIT_VERSION
ARG GH_VERSION
ARG JQ_VERSION
ARG RIPGREP_VERSION
ARG SUDO_VERSION
ARG DOCKER_VERSION
ARG COMPOSE_VERSION
ARG RUST_VERSION
ARG PI_VERSION
ARG PI_URL_AMD64
ARG PI_SHA256_AMD64
ARG PI_URL_ARM64
ARG PI_SHA256_ARM64
ARG PI_SUBAGENTS_VERSION
ARG PI_SUBAGENTS_URL
ARG PI_SUBAGENTS_SHA256
ARG PI_WEB_ACCESS_VERSION
ARG PI_WEB_ACCESS_URL
ARG PI_WEB_ACCESS_SHA256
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
ARG BUILT_AT

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    HOME=/home/agent \
    PATH=/usr/local/cargo/bin:/home/agent/.local/bin:/usr/local/share/npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    GOROOT=/usr/local/go \
    GOTOOLCHAIN=local \
    PI_PACKAGE_DIR=/opt/sbx/pi \
    PI_SKIP_VERSION_CHECK=1 \
    DOCKER_HOST=unix:///var/run/docker.sock

# The engine and the base toolchains come from the pinned template, never from
# a runtime install. Their exact versions are asserted at the end of the build.
RUN set -eux; \
    test "$(id -u)" = "0"; \
    test -x /usr/bin/dockerd; \
    test -x /usr/bin/docker; \
    test -x /usr/bin/sudo; \
    test -x /usr/bin/tini; \
    command -v socat >/dev/null; \
    test -x /usr/local/go/bin/go

# Rust from the pinned upstream image; the template has no Rust toolchain.
COPY --from=rust /usr/local/rustup/ /usr/local/rustup/
COPY --from=rust /usr/local/cargo/ /usr/local/cargo/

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

# The pinned Pi packages, installed once at build time into a read-only tree.
# The baseline settings load them by path; they are never installed at run time.
RUN set -eux; \
    curl -fsSL "$PI_SUBAGENTS_URL" -o /tmp/pi-subagents.tgz; \
    curl -fsSL "$PI_WEB_ACCESS_URL" -o /tmp/pi-web-access.tgz; \
    echo "$PI_SUBAGENTS_SHA256  /tmp/pi-subagents.tgz" | sha256sum -c -; \
    echo "$PI_WEB_ACCESS_SHA256  /tmp/pi-web-access.tgz" | sha256sum -c -; \
    mkdir -p /opt/sbx/pi-packages; \
    npm install --prefix /opt/sbx/pi-packages --omit=dev --legacy-peer-deps \
        --ignore-scripts --no-audit --no-fund /tmp/pi-subagents.tgz /tmp/pi-web-access.tgz; \
    node -e 'const p = require("/opt/sbx/pi-packages/node_modules/pi-subagents/package.json"); if (p.version !== process.argv[1]) process.exit(1)' \
        "$PI_SUBAGENTS_VERSION"; \
    node -e 'const p = require("/opt/sbx/pi-packages/node_modules/pi-web-access/package.json"); if (p.version !== process.argv[1]) process.exit(1)' \
        "$PI_WEB_ACCESS_VERSION"; \
    rm /tmp/pi-subagents.tgz /tmp/pi-web-access.tgz; \
    rm -rf /root/.npm

# pnpm for the workspace's Node projects. The template's npm prefix is on PATH.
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

# The baseline agent dir, its extensions and the role overlays. The entrypoint
# seeds the per-agent dir from `baseline/` whenever the image digest changes,
# applies `roles/<role>/`, and points Pi's home (`~/.pi`) at the mounted agent
# dir; the build asserts the baseline the seed depends on is present.
COPY agent/ /opt/sbx/agent/
COPY entrypoint.sh /usr/local/bin/sbx-entrypoint
RUN set -eux; \
    chmod -R a+rX /opt/sbx/agent; \
    chmod 0755 /usr/local/bin/sbx-entrypoint; \
    ln -sf /usr/local/bin/sbx-entrypoint /usr/local/bin/pi

# Pi's assets and packages are read-only: a run cannot install or update.
RUN chmod -R a-w /opt/sbx/pi /opt/sbx/pi-packages

# Every version is asserted against the manifest, not assumed. A missing or
# moved tool fails the build, so the image cannot silently lose a tool.
RUN set -eux; \
    test "$(pi --version)" = "$PI_VERSION"; \
    test "$(node --version)" = "v$NODE_VERSION"; \
    go version | grep -F "go$GO_VERSION "; \
    python3 --version | grep -F "$PYTHON_VERSION"; \
    git --version | grep -F "$GIT_VERSION"; \
    gh --version | head -n 1 | grep -F "$GH_VERSION"; \
    jq --version | grep -F "$JQ_VERSION"; \
    rg --version | head -n 1 | grep -F "$RIPGREP_VERSION"; \
    sudo -V | grep -F "$SUDO_VERSION"; \
    rustc --version | grep -F "rustc $RUST_VERSION "; \
    cargo --version | grep -F "cargo $RUST_VERSION "; \
    rustfmt --version; \
    cargo clippy --version; \
    docker --version | grep -F "$DOCKER_VERSION"; \
    docker compose version | grep -F "$COMPOSE_VERSION"; \
    dockerd --version | grep -F "$DOCKER_VERSION"; \
    terraform version | grep -F "Terraform v$TERRAFORM_VERSION"; \
    wrangler --version | grep -F "$WRANGLER_VERSION"; \
    hcloud version | grep -F "$HCLOUD_VERSION"; \
    scw version | grep -F "$SCW_VERSION"; \
    kubectl version --client | grep -F "v$KUBECTL_VERSION"; \
    test -x /opt/sbx/pi/pi; \
    test -d /opt/sbx/pi-packages/node_modules/pi-subagents; \
    test -d /opt/sbx/pi-packages/node_modules/pi-web-access; \
    test -f /opt/sbx/agent/baseline/agent/settings.json; \
    test -f /opt/sbx/agent/baseline/agent/extensions/project-memory/index.ts; \
    test -f /opt/sbx/agent/baseline/agent/extensions/project-memory/inject.sh; \
    test -x /opt/sbx/agent/baseline/agent/bin/memory; \
    test -f /opt/sbx/agent/roles/general/agent/APPEND_SYSTEM.md; \
    test -x /usr/bin/dockerd; \
    test -x /usr/bin/tini; \
    command -v socat >/dev/null

LABEL org.opencontainers.image.title="sbx-pi" \
      org.opencontainers.image.description="The Multica harness image: Pi, the in-image CLI, the sandbox engine and the workspace toolchains" \
      com.sbx.base="$BASE_IMAGE" \
      com.sbx.base_os="$BASE_OS" \
      com.sbx.pi.version="$PI_VERSION" \
      com.sbx.pi.packages="$PI_SUBAGENTS_VERSION $PI_WEB_ACCESS_VERSION" \
      com.sbx.multica.version="$MULTICA_VERSION" \
      com.sbx.node.version="$NODE_VERSION" \
      com.sbx.pnpm.version="$PNPM_VERSION" \
      com.sbx.rust.version="$RUST_VERSION" \
      com.sbx.go.version="$GO_VERSION" \
      com.sbx.python.version="$PYTHON_VERSION" \
      com.sbx.git.version="$GIT_VERSION" \
      com.sbx.gh.version="$GH_VERSION" \
      com.sbx.jq.version="$JQ_VERSION" \
      com.sbx.ripgrep.version="$RIPGREP_VERSION" \
      com.sbx.sudo.version="$SUDO_VERSION" \
      com.sbx.docker.version="$DOCKER_VERSION" \
      com.sbx.compose.version="$COMPOSE_VERSION" \
      com.sbx.terraform.version="$TERRAFORM_VERSION" \
      com.sbx.wrangler.version="$WRANGLER_VERSION" \
      com.sbx.hcloud.version="$HCLOUD_VERSION" \
      com.sbx.scw.version="$SCW_VERSION" \
      com.sbx.kubectl.version="$KUBECTL_VERSION" \
      com.sbx.built_at="$BUILT_AT"

# Root-run assertions can leave config files under the agent home; the tools
# run as `agent`, so it must own that home.
RUN chown -R agent:agent /home/agent

USER agent
# The agent user the sandbox runs as, with passwordless sudo, is part of the
# contract; so is running each tool as that user, with a writable home.
RUN set -eux; \
    test "$(id -un)" = "agent"; \
    test "$(id -u)" = "1000"; \
    sudo -n true; \
    pi --version >/dev/null; \
    pnpm --version >/dev/null; \
    terraform version >/dev/null; \
    wrangler --version >/dev/null; \
    kubectl version --client >/dev/null; \
    docker compose version >/dev/null

WORKDIR /home/agent
CMD ["bash"]
# `sbx env exec -- pi` runs this script: it starts the daemon forwarder, seeds
# Pi's home from the mounted agent dir, then execs the real Pi binary.
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/sbx-entrypoint"]
