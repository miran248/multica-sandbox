# syntax=docker/dockerfile:1.7
#
# The one harness image. `bin/multica-pi-sbx image build` supplies every
# pinned version, image and checksum from image/manifest.json; the CPython
# build prerequisites are the explicit exception, unversioned apt package names
# from the base's Ubuntu archive asserted by command, header and library probes.
# The only network access is at build time: the build pins the toolchain
# manager and `just`; a run installs the toolchains its repository declares into
# the cache, or fails before the agent, and the fallback `.tool-versions` is the
# launcher's, written per run (spec 0008, D4).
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

FROM ${BASE_IMAGE}

# The template's default user is `agent`; installs run as root and the final
# image switches back.
USER root

ARG TARGETARCH
ARG BASE_IMAGE
ARG BASE_OS
ARG ASDF_VERSION
ARG ASDF_URL_AMD64
ARG ASDF_SHA256_AMD64
ARG ASDF_URL_ARM64
ARG ASDF_SHA256_ARM64
ARG JUST_VERSION
ARG JUST_URL_AMD64
ARG JUST_SHA256_AMD64
ARG JUST_URL_ARM64
ARG JUST_SHA256_ARM64
ARG NODE_VERSION
ARG GO_VERSION
ARG PYTHON_VERSION
ARG GIT_VERSION
ARG GH_VERSION
ARG JQ_VERSION
ARG RIPGREP_VERSION
ARG SUDO_VERSION
ARG DOCKER_VERSION
ARG COMPOSE_VERSION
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
ARG WRANGLER_URL
ARG WRANGLER_SHA256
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
ARG CODEGRAPH_VERSION
ARG CODEGRAPH_URL_AMD64
ARG CODEGRAPH_SHA256_AMD64
ARG CODEGRAPH_URL_ARM64
ARG CODEGRAPH_SHA256_ARM64
ARG BUILT_AT

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    HOME=/home/agent \
    PATH=/var/lib/sbx/asdf/shims:/home/agent/.local/bin:/usr/local/share/npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    ASDF_DATA_DIR=/var/lib/sbx/asdf \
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

# The base the digest names is the base the manifest describes. `base_os` is
# not a label the build repeats unread: `/etc/os-release`'s `ID` and `VERSION_ID`
# joined by `-` is the value, and a template that reports another one fails here
# rather than passing as a claim. `LABEL com.sbx.base_os` stays the statement
# about the image; this is the statement about the base it was built on.
RUN set -eux; \
    os=$(. /etc/os-release; printf '%s-%s' "$ID" "$VERSION_ID"); \
    test "$os" = "$BASE_OS"

# CPython build prerequisites for the `python` plugin: its `python-build`
# compiles a declared CPython from source, so the image carries the headers and
# libraries it needs. These are distro build prerequisites, not an owned
# toolchain version: package names come from the base's Ubuntu archive with no
# version pin, and the build asserts each header, library and command below.
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        build-essential zlib1g-dev libssl-dev libbz2-dev libreadline-dev \
        libsqlite3-dev libffi-dev liblzma-dev libncurses-dev xz-utils; \
    rm -rf /var/lib/apt/lists/*; \
    command -v cc >/dev/null; \
    command -v make >/dev/null; \
    command -v xz >/dev/null; \
    for header in zlib.h openssl/ssl.h bzlib.h readline/readline.h \
        sqlite3.h ffi.h lzma.h ncurses.h; do \
        printf '#include <%s>\n' "$header" | cc -fsyntax-only -x c -; \
    done; \
    printf 'int main(void) { return 0; }\n' | cc -x c - \
        -Wl,--no-as-needed \
        -lz -lssl -lbz2 -lreadline -lsqlite3 -lffi -llzma -lncurses \
        -o /tmp/cpython-prereq-probe; \
    rm -f /tmp/cpython-prereq-probe

# asdf, the toolchain manager a run installs through, and `just`, a task
# runner no repository pins. Each is the project's published release artifact,
# verified against the manifest checksum for the target arch. No plugin code is
# vendored: the launcher adds a plugin into the cache on first use.
RUN set -eux; \
    case "$TARGETARCH" in \
        amd64) url="$ASDF_URL_AMD64"; sha="$ASDF_SHA256_AMD64" ;; \
        arm64) url="$ASDF_URL_ARM64"; sha="$ASDF_SHA256_ARM64" ;; \
        *) echo "sbx: unsupported architecture $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "$url" -o /tmp/asdf.tar.gz; \
    echo "$sha  /tmp/asdf.tar.gz" | sha256sum -c -; \
    tar -xzf /tmp/asdf.tar.gz -C /tmp asdf; \
    install -m 0755 /tmp/asdf /usr/local/bin/asdf; \
    rm -f /tmp/asdf /tmp/asdf.tar.gz

RUN set -eux; \
    case "$TARGETARCH" in \
        amd64) url="$JUST_URL_AMD64"; sha="$JUST_SHA256_AMD64" ;; \
        arm64) url="$JUST_URL_ARM64"; sha="$JUST_SHA256_ARM64" ;; \
        *) echo "sbx: unsupported architecture $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "$url" -o /tmp/just.tar.gz; \
    echo "$sha  /tmp/just.tar.gz" | sha256sum -c -; \
    tar -xzf /tmp/just.tar.gz -C /tmp just; \
    install -m 0755 /tmp/just /usr/local/bin/just; \
    rm -f /tmp/just /tmp/just.tar.gz

# The cache the launcher mounts, and the shims directory that leads PATH. The
# image creates both so PATH's first entry exists before a run mounts anything;
# empty, they contribute nothing and the base template's tools run as today.
RUN set -eux; \
    mkdir -p /var/lib/sbx/asdf/shims; \
    chown -R agent:agent /var/lib/sbx

# The image ships no fallback `.tool-versions` (spec 0008, D4): the file is the
# launcher's, written after create and only for a run whose declaration set is
# empty, so `system` still answers a repository that declares nothing and is
# unreachable from a run that has a declaration to be mistaken for. Its absence
# is asserted at the end of the build, after every layer, because an image that
# still carried the file would pass every run test.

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
# `wrangler` is the registry tarball, downloaded and verified before the install:
# a version a package manager resolves is a claim, a tarball the build hashes is
# a pin.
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
    curl -fsSL "$WRANGLER_URL" -o /tmp/wrangler.tgz; \
    echo "$WRANGLER_SHA256  /tmp/wrangler.tgz" | sha256sum -c -; \
    npm install -g --ignore-scripts --no-audit --no-fund /tmp/wrangler.tgz; \
    rm -f /tmp/wrangler.tgz; \
    rm -rf /root/.npm

# The CodeGraph CLI, a self-contained bundle verified against the manifest
# checksum for the target arch and unpacked under /opt/codegraph. The wrapper is
# the only entry on PATH; the install tree is read-only, so a run's index lives
# in the checkout's .codegraph/ and its other state under the run's $HOME.
RUN set -eux; \
    case "$TARGETARCH" in \
        amd64) url="$CODEGRAPH_URL_AMD64"; sha="$CODEGRAPH_SHA256_AMD64" ;; \
        arm64) url="$CODEGRAPH_URL_ARM64"; sha="$CODEGRAPH_SHA256_ARM64" ;; \
        *) echo "sbx: unsupported architecture $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "$url" -o /tmp/codegraph.tar.gz; \
    echo "$sha  /tmp/codegraph.tar.gz" | sha256sum -c -; \
    mkdir -p /opt/codegraph; \
    tar -xzf /tmp/codegraph.tar.gz -C /opt/codegraph --strip-components=1; \
    test -x /opt/codegraph/bin/codegraph; \
    test -x /opt/codegraph/node; \
    printf '%s\n' '#!/bin/sh' 'exec /opt/codegraph/bin/codegraph "$@"' > /usr/local/bin/codegraph; \
    chmod 0755 /usr/local/bin/codegraph; \
    rm /tmp/codegraph.tar.gz; \
    codegraph --version | grep -F "$CODEGRAPH_VERSION"

# The baseline agent dir and the role overlays. The entrypoint seeds the
# per-agent dir from `baseline/` whenever the image digest changes, applies
# `roles/<role>/`, and points Pi's home (`~/.pi`) at the mounted agent dir; the
# build asserts the baseline the seed depends on is present — the settings, the
# handoff prompt and the one extension the image ships — and that the retired
# memory tree is not carried back in by a later change.
COPY agent/ /opt/sbx/agent/
COPY entrypoint.sh /usr/local/bin/sbx-entrypoint
RUN set -eux; \
    chmod -R a+rX /opt/sbx/agent; \
    chmod 0755 /usr/local/bin/sbx-entrypoint; \
    ln -sf /usr/local/bin/sbx-entrypoint /usr/local/bin/pi

# Pi's assets and packages and the CodeGraph bundle are read-only: a run cannot
# install or update.
RUN chmod -R a-w /opt/sbx/pi /opt/sbx/pi-packages /opt/codegraph

# Every pinned version is asserted against the manifest, not assumed; the
# unversioned CPython build prerequisites are asserted by the probes in their
# layer. A missing or moved tool fails the build, so the image cannot silently
# lose a tool.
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
    asdf --version | grep -F "$ASDF_VERSION"; \
    just --version | grep -F "$JUST_VERSION"; \
    docker --version | grep -F "$DOCKER_VERSION"; \
    docker compose version | grep -F "$COMPOSE_VERSION"; \
    dockerd --version | grep -F "$DOCKER_VERSION"; \
    terraform version | grep -F "Terraform v$TERRAFORM_VERSION"; \
    wrangler --version | grep -F "$WRANGLER_VERSION"; \
    hcloud version | grep -F "$HCLOUD_VERSION"; \
    scw version | grep -F "$SCW_VERSION"; \
    kubectl version --client | grep -F "v$KUBECTL_VERSION"; \
    codegraph --version | grep -F "$CODEGRAPH_VERSION"; \
    test -x /usr/local/bin/codegraph; \
    test -x /opt/codegraph/bin/codegraph; \
    test -d /opt/codegraph/lib; \
    test -x /opt/sbx/pi/pi; \
    test -d /opt/sbx/pi-packages/node_modules/pi-subagents; \
    test -d /opt/sbx/pi-packages/node_modules/pi-web-access; \
    test -f /opt/sbx/agent/baseline/agent/settings.json; \
    test -f /opt/sbx/agent/baseline/agent/extensions/bash-workdir/index.ts; \
    test ! -e /opt/sbx/agent/baseline/agent/extensions/project-memory; \
    test ! -e /opt/sbx/agent/baseline/agent/bin; \
    test -f /opt/sbx/agent/roles/general/agent/APPEND_SYSTEM.md; \
    test ! -e /home/agent/.tool-versions; \
    test -d /var/lib/sbx/asdf/shims; \
    test -x /usr/bin/dockerd; \
    test -x /usr/bin/tini; \
    command -v socat >/dev/null

LABEL org.opencontainers.image.title="sbx-pi" \
      org.opencontainers.image.description="The Multica harness image: Pi, the in-image CLI, the sandbox engine, the toolchain manager and the base template's tools" \
      com.sbx.base="$BASE_IMAGE" \
      com.sbx.base_os="$BASE_OS" \
      com.sbx.pi.version="$PI_VERSION" \
      com.sbx.pi.packages="$PI_SUBAGENTS_VERSION $PI_WEB_ACCESS_VERSION" \
      com.sbx.multica.version="$MULTICA_VERSION" \
      com.sbx.node.version="$NODE_VERSION" \
      com.sbx.asdf.version="$ASDF_VERSION" \
      com.sbx.just.version="$JUST_VERSION" \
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
      com.sbx.codegraph.version="$CODEGRAPH_VERSION" \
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
    asdf --version >/dev/null; \
    just --version >/dev/null; \
    node --version >/dev/null; \
    terraform version >/dev/null; \
    wrangler --version >/dev/null; \
    kubectl version --client >/dev/null; \
    test "$(codegraph --version)" = "$CODEGRAPH_VERSION"; \
    test ! -w /opt/codegraph; \
    docker compose version >/dev/null

WORKDIR /home/agent
CMD ["bash"]
# `sbx env exec -- pi` runs this script: it starts the daemon forwarder, seeds
# Pi's home from the mounted agent dir, then execs the real Pi binary.
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/sbx-entrypoint"]
