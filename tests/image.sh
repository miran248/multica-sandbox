#!/bin/sh
# shellcheck disable=SC2016  # the patterns below contain Dockerfile shell text
# tests/image.sh — the image source's static checks.
#
# These run without Docker, without sbx and without a sandbox: they validate the
# manifest through the launcher, and assert that the Dockerfile still declares
# every tool the ticket names and still asserts each version at build time. The
# real build, load and in-sandbox checks run on the delivery ticket and the
# release; see spec 0003.

set -u

HERE=$(cd "$(dirname "$0")" && pwd -P) || exit 1
REPO=$(cd "$HERE/.." && pwd -P) || exit 1
LAUNCHER=${MULTICA_PI_SBX_LAUNCHER:-$REPO/bin/multica-pi-sbx}
MANIFEST=$REPO/image/manifest.json
DOCKERFILE=$REPO/image/Dockerfile
ENTRYPOINT=$REPO/image/entrypoint.sh

PASS=0
FAIL=0

ok() {
    PASS=$((PASS + 1))
    printf 'ok - %s\n' "$1"
}

not_ok() {
    FAIL=$((FAIL + 1))
    printf 'not ok - %s\n' "$1"
}

check() {
    label=$1
    shift
    if "$@"; then
        ok "$label"
    else
        not_ok "$label"
    fi
}

contains() {
    grep -Fq -e "$1" "$2"
}

# The manifest refuses an unpinned reference before the build starts.
if "$LAUNCHER" image check > /dev/null 2>&1; then
    ok "image check accepts the manifest"
else
    not_ok "image check rejects the manifest"
fi

check "the manifest is JSON with a schema" contains '"schema": 1' "$MANIFEST"
check "the base is the engine-enabled pinned template" contains '"base": "docker/sandbox-templates:shell-docker@sha256:' "$MANIFEST"
check "Pi is pinned by version" contains '"pi_version":' "$MANIFEST"
check "the in-image CLI is pinned by version" contains '"multica_version":' "$MANIFEST"
check "the probe records a provider key" contains '"probe_api_key_env":' "$MANIFEST"
check "the probe key is a placeholder" contains '"probe_api_key": "image-probe"' "$MANIFEST"

# Every version the ticket names has a build arg in the Dockerfile, and every
# tool is installed by the build rather than at run time.
for tool in \
    'ARG PI_VERSION' \
    'ARG PI_SUBAGENTS_VERSION' \
    'ARG PI_WEB_ACCESS_VERSION' \
    'ARG MULTICA_VERSION' \
    'ARG TERRAFORM_VERSION' \
    'ARG WRANGLER_VERSION' \
    'ARG HCLOUD_VERSION' \
    'ARG SCW_VERSION' \
    'ARG KUBECTL_VERSION' \
    'ARG DOCKER_VERSION' \
    'ARG COMPOSE_VERSION' \
    'ARG SUDO_VERSION' \
    'ARG GIT_VERSION' \
    'ARG GH_VERSION' \
    'ARG JQ_VERSION' \
    'ARG RIPGREP_VERSION' \
    'ARG PNPM_VERSION' \
    'ARG NODE_VERSION' \
    'ARG RUST_VERSION' \
    'ARG GO_VERSION' \
    'ARG PYTHON_VERSION' \
    '/usr/local/bin/multica' \
    '/usr/local/bin/pi' \
    '/opt/sbx/pi-packages' \
    '/opt/sbx/agent/baseline'; do
    check "Dockerfile carries $tool" contains "$tool" "$DOCKERFILE"
done

check "the build asserts Pi's version" contains 'test "$(pi --version)" = "$PI_VERSION"' "$DOCKERFILE"
check "the build asserts pi-web-access's version" contains 'pi-web-access/package.json' "$DOCKERFILE"
check "the image label names both pinned packages" contains 'com.sbx.pi.packages="$PI_SUBAGENTS_VERSION $PI_WEB_ACCESS_VERSION"' "$DOCKERFILE"
check "the build asserts terraform" contains 'terraform version | grep -F "Terraform v$TERRAFORM_VERSION"' "$DOCKERFILE"
check "the build asserts Docker Compose" contains 'docker compose version | grep -F "$COMPOSE_VERSION"' "$DOCKERFILE"
check "the build asserts the in-sandbox engine" contains 'dockerd --version | grep -F "$DOCKER_VERSION"' "$DOCKERFILE"
check "the build asserts tini" contains 'test -x /usr/bin/tini' "$DOCKERFILE"
check "the build asserts socat" contains 'command -v socat >/dev/null' "$DOCKERFILE"
check "the build asserts the agent user and sudo" contains 'sudo -n true' "$DOCKERFILE"
check "the image keeps the agent user" contains 'USER agent' "$DOCKERFILE"
check "the agent home is writable by the agent" contains 'chown -R agent:agent /home/agent' "$DOCKERFILE"
check "the build runs the tools as the agent" contains 'wrangler --version >/dev/null' "$DOCKERFILE"
check "the image wraps the entrypoint in tini" contains '/usr/bin/tini' "$DOCKERFILE"
check "Pi's assets are read-only" contains 'chmod -R a-w /opt/sbx/pi /opt/sbx/pi-packages' "$DOCKERFILE"

# The entrypoint is what `sbx env exec -- pi` runs: it must seed the mounted
# agent dir and start the daemon forwarder before exec'ing the real Pi.
check "the entrypoint seeds the agent dir" contains 'SBX_AGENT_DIR' "$ENTRYPOINT"
check "the entrypoint points ~/.pi at the agent dir" contains 'ln -sfn "$SBX_AGENT_DIR"' "$ENTRYPOINT"
check "the entrypoint forwards the daemon port" contains 'socat' "$ENTRYPOINT"
check "the daemon forwarder does not inherit the run's stdio" contains '</dev/null >/dev/null 2>&1 &' "$ENTRYPOINT"
check "the entrypoint execs the real Pi" contains 'exec "$PI_BIN" "$@"' "$ENTRYPOINT"

# The run names the digest alone, and a load of the pinned tag is refused
# before it can retag the runtime.
check "the run overlay names the digest alone" contains 'TEMPLATE=$PIN_DIGEST' "$LAUNCHER"
check "the digest lookup reads repository and tag" contains 'template_lookup' "$LAUNCHER"
check "the image load refuses the pinned tag before loading" contains 'it retags' "$LAUNCHER"

check "the baseline settings load the pinned packages" contains '/opt/sbx/pi-packages/node_modules/pi-subagents' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings load pi-web-access" contains '/opt/sbx/pi-packages/node_modules/pi-web-access' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings tune deepseek-flash compaction" contains 'deepseek/deepseek-flash' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings reserve 200k for the 1M models" contains '"reserveTokens": 200000' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings tune deepseek-v4-pro compaction" contains 'deepseek/deepseek-v4-pro' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings keep 100k of recent context" contains '"keepRecentTokens": 100000' "$REPO/image/agent/baseline/agent/settings.json"
for role in general planner implementer reviewer release; do
    check "the $role role overlay exists" test -f "$REPO/image/agent/roles/$role/agent/APPEND_SYSTEM.md"
done

printf '# %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
