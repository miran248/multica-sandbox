#!/bin/sh
# shellcheck disable=SC2016  # the patterns below contain Dockerfile shell text
# tests/image.sh — the image source's checks.
#
# These run without Docker, without sbx and without a sandbox: they validate the
# manifest through the launcher, assert that the Dockerfile still declares every
# tool the ticket names and still asserts each version at build time, and drive
# the entrypoint's digest seed rule against a fixture agent dir. The real build,
# load and in-sandbox checks run on the delivery ticket and the release; see
# spec 0003.

set -u

HERE=$(cd "$(dirname "$0")" && pwd -P) || exit 1
REPO=$(cd "$HERE/.." && pwd -P) || exit 1
LAUNCHER=${MULTICA_PI_SBX_LAUNCHER:-$REPO/bin/multica-pi-sbx}
MANIFEST=$REPO/image/manifest.json
DOCKERFILE=$REPO/image/Dockerfile
ENTRYPOINT=$REPO/image/entrypoint.sh

WORK=$(mktemp -d "${TMPDIR:-/tmp}/sbx-image-tests.XXXXXX") || exit 1
trap 'rm -rf "$WORK"' 0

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

lacks() {
    ! grep -Fq -e "$1" "$2"
}

matches() {
    grep -Eq -e "$1" "$2"
}

parses_json() {
    jq -e . "$1" >/dev/null 2>&1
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

# The paths the image owns.
for tool in \
    '/usr/local/bin/multica' \
    '/usr/local/bin/pi' \
    '/usr/local/bin/codegraph' \
    '/opt/codegraph' \
    '/opt/sbx/pi-packages' \
    '/opt/sbx/agent/baseline'; do
    check "Dockerfile carries $tool" contains "$tool" "$DOCKERFILE"
done

# One named line per pin, and the set is the manifest's own rather than a list
# restated here: every key in `image/manifest.json` that is a pin must reach the
# build as an argument, so a key added without its Dockerfile line — or a line
# dropped from the Dockerfile — fails this check instead of sitting in the file
# as a claim. `image check` proves a key is complete for its class; this proves
# the build takes it. The file's own metadata and the probe's three values are
# not pins: the launcher reads the probe values and no build arg carries them.
# shellcheck disable=SC2013  # each key is one word, and a while-read pipe would put the counters in a subshell
for key in $(sed -n 's/^  "\([a-z0-9_]*\)":.*/\1/p' "$MANIFEST" \
    | grep -v -E '^(schema|description|platforms|probe_provider|probe_api_key_env|probe_api_key)$'); do
    case "$key" in
        base) arg=BASE_IMAGE ;;
        *) arg=$(printf '%s' "$key" | tr '[:lower:]' '[:upper:]') ;;
    esac
    check "the Dockerfile takes $key as $arg" contains "ARG $arg" "$DOCKERFILE"
done

# The value each pin declares is asserted against the installed tool at build
# time, so a version that moved without its assertion fails the build. Pi, the
# packages, terraform, Compose, the engine, asdf and just are asserted below;
# these are the rest, `base_os` and `wrangler` among them.
check "the build asserts the base's os-release" \
    contains 'test "$os" = "$BASE_OS"' "$DOCKERFILE"
check "the image labels the base it was built on" \
    contains 'com.sbx.base_os="$BASE_OS"' "$DOCKERFILE"
check "the build asserts node" contains 'test "$(node --version)" = "v$NODE_VERSION"' "$DOCKERFILE"
check "the build asserts go" contains 'go version | grep -F "go$GO_VERSION "' "$DOCKERFILE"
check "the build asserts python" contains 'python3 --version | grep -F "$PYTHON_VERSION"' "$DOCKERFILE"
check "the build asserts git" contains 'git --version | grep -F "$GIT_VERSION"' "$DOCKERFILE"
check "the build asserts gh" contains 'gh --version | head -n 1 | grep -F "$GH_VERSION"' "$DOCKERFILE"
check "the build asserts jq" contains 'jq --version | grep -F "$JQ_VERSION"' "$DOCKERFILE"
check "the build asserts ripgrep" contains 'rg --version | head -n 1 | grep -F "$RIPGREP_VERSION"' "$DOCKERFILE"
check "the build asserts sudo" contains 'sudo -V | grep -F "$SUDO_VERSION"' "$DOCKERFILE"
check "the build asserts the in-image CLI" contains 'multica --version | grep -F "$MULTICA_VERSION"' "$DOCKERFILE"
check "the build asserts wrangler" contains 'wrangler --version | grep -F "$WRANGLER_VERSION"' "$DOCKERFILE"
check "the build asserts hcloud" contains 'hcloud version | grep -F "$HCLOUD_VERSION"' "$DOCKERFILE"
check "the build asserts scw" contains 'scw version | grep -F "$SCW_VERSION"' "$DOCKERFILE"
check "the build asserts kubectl" contains 'kubectl version --client | grep -F "v$KUBECTL_VERSION"' "$DOCKERFILE"
# `wrangler` is a registry tarball, not a bare version: the build downloads it,
# verifies the manifest's checksum and installs the local file, the three lines
# the two Pi packages beside it already use.
check "the build downloads wrangler's tarball" contains 'curl -fsSL "$WRANGLER_URL" -o /tmp/wrangler.tgz' "$DOCKERFILE"
check "the build verifies wrangler's checksum" \
    contains 'echo "$WRANGLER_SHA256  /tmp/wrangler.tgz" | sha256sum -c -' "$DOCKERFILE"
check "the build installs wrangler from the verified tarball" \
    contains 'npm install -g --ignore-scripts --no-audit --no-fund /tmp/wrangler.tgz' "$DOCKERFILE"

# Every artifact URL names the version its pin declares. A bump that moves a
# version without its URL (or the reverse) fails here before the build tries to
# fetch an artifact the manifest did not describe.
for tool in asdf just pi multica terraform hcloud scw kubectl codegraph; do
    version=$(sed -n "s/^  \"${tool}_version\": *\"\([^\"]*\)\".*/\1/p" "$MANIFEST")
    for arch in amd64 arm64; do
        url=$(sed -n "s/^  \"${tool}_url_${arch}\": *\"\([^\"]*\)\".*/\1/p" "$MANIFEST")
        printf '%s\n' "$url" > "$WORK/url"
        check "the manifest's ${tool}_url_${arch} names the declared $version" \
            contains "$version" "$WORK/url"
    done
done
for pkg in pi_subagents pi_web_access wrangler; do
    version=$(sed -n "s/^  \"${pkg}_version\": *\"\([^\"]*\)\".*/\1/p" "$MANIFEST")
    url=$(sed -n "s/^  \"${pkg}_url\": *\"\([^\"]*\)\".*/\1/p" "$MANIFEST")
    printf '%s\n' "$url" > "$WORK/url"
    check "the manifest's ${pkg}_url names the declared $version" \
        contains "$version" "$WORK/url"
done

# The CodeGraph CLI is a per-arch self-contained tarball, verified against the
# manifest checksum, unpacked under /opt/codegraph with a wrapper on PATH, and
# asserted as both root and the agent user.
check "the build downloads CodeGraph's tarball" \
    contains 'curl -fsSL "$url" -o /tmp/codegraph.tar.gz' "$DOCKERFILE"
check "the build verifies CodeGraph's checksum" \
    contains 'echo "$sha  /tmp/codegraph.tar.gz" | sha256sum -c -' "$DOCKERFILE"
check "the build extracts CodeGraph under /opt/codegraph" \
    contains 'tar -xzf /tmp/codegraph.tar.gz -C /opt/codegraph --strip-components=1' "$DOCKERFILE"
check "the build installs the CodeGraph wrapper on PATH" \
    contains 'exec /opt/codegraph/bin/codegraph "$@"' "$DOCKERFILE"
check "the build asserts CodeGraph's version" \
    contains 'codegraph --version | grep -F "$CODEGRAPH_VERSION"' "$DOCKERFILE"
check "the agent user asserts CodeGraph's version" \
    contains 'test "$(codegraph --version)" = "$CODEGRAPH_VERSION"' "$DOCKERFILE"
check "the agent user sees CodeGraph's tree as read-only" \
    contains 'test ! -w /opt/codegraph' "$DOCKERFILE"
check "the image labels CodeGraph's version" \
    contains 'com.sbx.codegraph.version="$CODEGRAPH_VERSION"' "$DOCKERFILE"
check "CodeGraph's install tree is read-only" \
    contains 'chmod -R a-w /opt/sbx/pi /opt/sbx/pi-packages /opt/codegraph' "$DOCKERFILE"

check "the build asserts Pi's version" contains 'test "$(pi --version)" = "$PI_VERSION"' "$DOCKERFILE"
check "the build asserts pi-subagents's version" contains 'pi-subagents/package.json' "$DOCKERFILE"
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

# The manager and `just` are pinned artifacts asserted at build time.
check "the build asserts asdf's version" \
    contains 'asdf --version | grep -F "$ASDF_VERSION"' "$DOCKERFILE"
check "the build asserts just's version" \
    contains 'just --version | grep -F "$JUST_VERSION"' "$DOCKERFILE"
# The manager lives outside the cache, so `command -v asdf` never resolves to a
# shim: only the tools a run installs get a shim, and those lead PATH.
check "asdf installs outside the shims directory" \
    contains 'install -m 0755 /tmp/asdf /usr/local/bin/asdf' "$DOCKERFILE"
check "just installs outside the shims directory" \
    contains 'install -m 0755 /tmp/just /usr/local/bin/just' "$DOCKERFILE"
for key in asdf_version asdf_url_amd64 asdf_sha256_amd64 asdf_url_arm64 \
    asdf_sha256_arm64 just_version just_url_amd64 just_sha256_amd64 \
    just_url_arm64 just_sha256_arm64; do
    check "the manifest pins $key" contains "\"$key\":" "$MANIFEST"
done
# Both architecture pins are declared and asserted here even on an arm64 host;
# the amd64 build is not verified on this host (AGENTS.md).
for key in codegraph_version codegraph_url_amd64 codegraph_sha256_amd64 \
    codegraph_url_arm64 codegraph_sha256_arm64; do
    check "the manifest pins $key" contains "\"$key\":" "$MANIFEST"
done

# The cache's shims directory leads PATH and the manager's data dir is the
# fixed guest path the launcher mounts the cache at, so the launcher exports
# neither. Empty, they contribute nothing and the image behaves as before.
check "the shims directory leads PATH" \
    contains 'PATH=/var/lib/sbx/asdf/shims:' "$DOCKERFILE"
check "the manager's data dir is the cache path" \
    contains 'ASDF_DATA_DIR=/var/lib/sbx/asdf' "$DOCKERFILE"
check "the image creates the shims directory" \
    contains 'mkdir -p /var/lib/sbx/asdf/shims' "$DOCKERFILE"

# CPython's build prerequisites belong to the image because the python plugin's
# python-build compiles a declared CPython from source; they are not an owned
# toolchain version. The build installs the core list with no recommends, cleans
# the apt lists and asserts every header and library the plugin needs, while the
# GUI/XML/JIT extras stay out.
check "the build updates apt before installing CPython prerequisites" \
    contains 'apt-get update' "$DOCKERFILE"
check "the build installs CPython prerequisites without recommends" \
    contains 'apt-get install -y --no-install-recommends' "$DOCKERFILE"
for pkg in build-essential zlib1g-dev libssl-dev libbz2-dev libreadline-dev \
    libsqlite3-dev libffi-dev liblzma-dev libncurses-dev xz-utils; do
    check "the build installs the $pkg CPython prerequisite" \
        contains "$pkg" "$DOCKERFILE"
done
check "the build cleans the apt lists after installing CPython prerequisites" \
    contains 'rm -rf /var/lib/apt/lists/*' "$DOCKERFILE"
for command in cc make xz; do
    check "the build asserts the $command CPython prerequisite" \
        contains "command -v $command >/dev/null" "$DOCKERFILE"
done
for header in zlib.h openssl/ssl.h bzlib.h readline/readline.h sqlite3.h \
    ffi.h lzma.h ncurses.h; do
    check "the build probe includes $header" \
        contains "$header" "$DOCKERFILE"
done
check "the build probe compiles the CPython headers" \
    contains 'cc -fsyntax-only -x c -' "$DOCKERFILE"
check "the build probe links every CPython library" \
    contains '-Wl,--no-as-needed' "$DOCKERFILE"
for lib in z ssl bz2 readline sqlite3 ffi lzma ncurses; do
    check "the build probe links lib$lib for CPython" \
        contains "-l$lib" "$DOCKERFILE"
done
for extra in tk-dev libxml2-dev libxmlsec1-dev libgdbm-dev llvm; do
    check "the Dockerfile excludes the $extra CPython extra" \
        lacks "$extra" "$DOCKERFILE"
done

# The fallback for a repository that declares nothing is the launcher's now,
# written per run and only for a run whose declaration set is empty (spec 0008,
# D4), so the image ships no such file. The build's own assertion is the only
# place the absence is proven — an image that still carried the file would pass
# every run test — so it must be the negated form, and no layer may write the
# path back.
check "the build asserts the fallback file is absent" \
    contains 'test ! -e /home/agent/.tool-versions' "$DOCKERFILE"
check "the Dockerfile writes no fallback file" \
    lacks '> /home/agent/.tool-versions' "$DOCKERFILE"

# What the image no longer owns: a toolchain is the repository's declaration,
# installed into the cache by the run, so no Rust, pnpm or version of either
# survives in the build or the manifest.
for gone in cargo rustc rustup RUST_IMAGE RUST_VERSION; do
    if contains "$gone" "$DOCKERFILE"; then
        not_ok "the Dockerfile names no $gone"
    else
        ok "the Dockerfile names no $gone"
    fi
done
for gone in pnpm PNPM_VERSION; do
    if grep -Fq -- "$gone" "$DOCKERFILE"; then
        not_ok "the Dockerfile names no $gone"
    else
        ok "the Dockerfile names no $gone"
    fi
done
for gone in rust_image rust_version pnpm_version; do
    if contains "\"$gone\"" "$MANIFEST"; then
        not_ok "the manifest carries no $gone"
    else
        ok "the manifest carries no $gone"
    fi
done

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

# The image tag is the repository's version: release-please maintains one file,
# seeded at 0.0.0 (no release yet) and bumped by every release pull request, and
# the build reads it instead of counting local tags. The check is that the file
# carries a semver version for the root package, not that it still holds the
# seed: a released manifest has moved on, and pinning the literal made this
# check fail the moment the first release bumped it.
VERSION_FILE=$REPO/.release-please-manifest.json
check "the repository carries the release-please manifest" test -f "$VERSION_FILE"
check "the release-please manifest carries a semver version" matches '^  "\.": "[0-9]+\.[0-9]+\.[0-9]+"$' "$VERSION_FILE"
check "the release-please config is committed" test -f "$REPO/release-please-config.json"
check "the release-please workflow is committed" test -f "$REPO/.github/workflows/release-please.yml"
check "the release workflow runs on main" contains 'branches: [main]' "$REPO/.github/workflows/release-please.yml"
# The release pull request is labelled through the issues API, and the repository
# does not carry that label yet, so the token has to create it; without the
# permission the release pull request never gets the label the manifest releaser
# finds it by, and no v<version> tag is ever written.
check "the release workflow can label its release pull request" contains 'issues: write' "$REPO/.github/workflows/release-please.yml"
check "the changelog is committed" test -f "$REPO/CHANGELOG.md"
check "the build reads the release-please manifest" contains '.release-please-manifest.json' "$LAUNCHER"
check "the build has no tag counter" lacks 'next_image_tag' "$LAUNCHER"
check "the build reads no local image listing" lacks 'image ls' "$LAUNCHER"

check "the baseline settings load the pinned packages" contains '/opt/sbx/pi-packages/node_modules/pi-subagents' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings load pi-web-access" contains '/opt/sbx/pi-packages/node_modules/pi-web-access' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings tune deepseek-flash compaction" contains 'deepseek/deepseek-flash' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings reserve 200k for the 1M models" contains '"reserveTokens": 200000' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings tune deepseek-v4-pro compaction" contains 'deepseek/deepseek-v4-pro' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings keep 100k of recent context" contains '"keepRecentTokens": 100000' "$REPO/image/agent/baseline/agent/settings.json"

# The subagent menu is what the image can run, not what the model remembers
# from elsewhere (MIR-454, MIR-456) and what pi-subagents 0.91.0 lists in
# `subagent_agents`. The six external-CLI adapters are disabled because the
# pinned base image installs none of their commands; the seven enabled native
# types need no override, so they stay enabled and carry no removed `advertise`
# field (0.91.0 refuses settings that still carry it). The settings are read
# without layout: a name and its value sit in one string, so a renamed entry, a
# flipped value or a revert fails here rather than in a run that cannot start a
# child.
SETTINGS=$REPO/image/agent/baseline/agent/settings.json
FLAT=$WORK/settings.json
# The flattened byte checks below can pass over malformed JSON; parsing the
# file keeps a broken settings edit from reaching a run.
check "the baseline settings parse as JSON" parses_json "$SETTINGS"
# The file carries no significant spaces, and one name per entry, so removing
# the layout joins each entry's name to its value.
if tr -d ' \n' < "$SETTINGS" > "$FLAT"; then
    ok "the baseline settings flatten for the subagent menu checks"
else
    not_ok "the baseline settings cannot be read"
fi
for adapter in claude-code claude-code-writer codex-exec codex-exec-writer \
    cursor-agent cursor-agent-writer; do
    check "the baseline hides the $adapter external-CLI adapter" \
        contains "\"$adapter\":{\"disabled\":true" "$FLAT"
done
# Each enabled native is asserted by name and by value, so no native is
# disabled and none carries the removed `advertise` field; the list itself is
# asserted free of `advertise` because 0.91.0 rejects a settings file that has
# one rather than ignoring it.
for native in reviewer scout delegate worker researcher evidence-auditor \
    oracle; do
    check "the baseline leaves $native enabled" \
        lacks "\"$native\":{\"disabled\":true" "$FLAT"
    check "the baseline carries no advertise field for $native" \
        lacks "\"$native\":{\"advertise\":" "$FLAT"
done
check "the baseline carries no advertise field" lacks '"advertise"' "$FLAT"
# The adapters are hidden one by one: disabling every builtin would hide the
# seven enabled natives along with them.
check "the baseline disables no builtin wholesale" lacks '"disableBuiltins"' "$FLAT"

for role in general planner implementer reviewer release; do
    check "the $role role overlay exists" test -f "$REPO/image/agent/roles/$role/agent/APPEND_SYSTEM.md"
done

# The baseline is what every seat is seeded with: the settings, the handoff
# prompt and the one extension the image ships, which gives the built-in `bash`
# tool a `workdir`. The memory slice that used to ride in it is retired (ADR
# 0005). The check names what the tree carries rather than what it lost: a check
# that repeated the retired paths would keep their names in force, and the tree
# is small enough to name whole.
BASELINE=$REPO/image/agent/baseline/agent
EXTENSION=$BASELINE/extensions/bash-workdir/index.ts
check "the baseline is the settings, the prompt and the bash tool a seat runs with" \
    test "$(cd "$BASELINE" && find . -type f | LC_ALL=C sort | tr '\n' ' ')" \
    = "./extensions/bash-workdir/index.ts ./prompts/handoff.md ./settings.json "
check "the build asserts the seeded settings.json" \
    contains 'test -f /opt/sbx/agent/baseline/agent/settings.json' "$DOCKERFILE"
check "the build asserts the bash-workdir extension the image ships" \
    contains 'test -f /opt/sbx/agent/baseline/agent/extensions/bash-workdir/index.ts' "$DOCKERFILE"
check "the build refuses the retired memory tree" \
    contains 'test ! -e /opt/sbx/agent/baseline/agent/extensions/project-memory' "$DOCKERFILE"
check "the build refuses a writer under the baseline" \
    contains 'test ! -e /opt/sbx/agent/baseline/agent/bin' "$DOCKERFILE"

# What the extension exists to change: the tool keeps the built-in name and
# delegates, so the result shape, renderers and PI_* environment are the
# built-in's, and `workdir` is resolved against the session cwd while one
# guideline would tell the model to use it, but this extension adds no prompt
# text at all: a plain leading `cd DIR && CMD` is applied as the spawn directory
# and the first such call, once per process, says where it ran.
# Pi 1.10.0's breaking change is codemode's reachesTools; 1.11.0 and 1.12.0
# add no breaking change, and the extension uses none of it, so it and the
# pinned packages keep loading under the 1.12.0 pin.
check "the extension uses no API the Pi 1.10.0-1.12.0 pins broke" \
    lacks 'reachesTools' "$EXTENSION"
check "the extension delegates to the built-in bash factory" \
    contains 'createBashTool(ctx.cwd' "$EXTENSION"
check "the extension takes a workdir" \
    contains 'workdir: Type.Optional(' "$EXTENSION"
check "the extension resolves the workdir against the session cwd" \
    contains 'resolve(ctx.cwd, workdir)' "$EXTENSION"
check "the extension passes Pi's context through to the built-in execute" \
    contains 'signal, onUpdate, ctx)' "$EXTENSION"
check "the extension adds no prompt text to a run" \
    lacks 'promptGuidelines' "$EXTENSION"
check "the extension nudges once per process" \
    contains 'let noted = false' "$EXTENSION"
check "the extension keeps the built-in description and schema" \
    contains 'createBashToolDefinition(process.cwd())' "$EXTENSION"
# The rewrite is what makes the input stick even when the model ignores the
# rule: the leading cd becomes the spawn directory, a token that does not
# resolve is left to the shell, and the result says where it ran.
check "the extension matches only a plain leading cd" \
    contains 'const LEADING_CD = ' "$EXTENSION"
check "the extension resolves the leading cd against the requested base" \
    contains 'applyLeadingCd(command, base)' "$EXTENSION"
check "the extension runs only the command after the leading cd" \
    contains 'applied?.rest ?? command' "$EXTENSION"
check "the extension tells the model where the rewritten call ran" \
    contains 'appliedNote(applied.cwd)' "$EXTENSION"
check "the note is gated so it is written once" \
    contains 'applied && !noted' "$EXTENSION"
check "the extension does not restate the built-in description" \
    lacks '${definition.description}' "$EXTENSION"
check "the entrypoint gates the seed on the image digest" \
    contains '[ "$seeded" != "$digest" ]' "$ENTRYPOINT"
check "the entrypoint writes the run's git identity" \
    contains 'git config --global user.name "$SBX_GIT_NAME"' "$ENTRYPOINT"
check "the launcher resolves the run's git identity" \
    contains 'resolve_git_identity' "$LAUNCHER"
check "the launcher emits the resolved git identity into the run" \
    contains 'emit_env SBX_GIT_NAME' "$LAUNCHER"

# ---------------------------------------------------------------------------
# The seed rule: an image change reaches an agent dir that already exists.
#
# The real entrypoint, the real baseline and role trees, a stub Pi: the checks
# read what was seeded, what survived and which digest was recorded.
# ---------------------------------------------------------------------------

mkdir -p "$WORK/pi"
printf '#!/bin/sh\nexit 0\n' > "$WORK/pi/pi"
chmod 0755 "$WORK/pi/pi"

# seed <agent dir> <digest> — run the entrypoint against that agent dir.
seed() {
    HOME=$WORK/home SBX_PI_BIN=$WORK/pi/pi \
        SBX_BASELINE_DIR=$REPO/image/agent/baseline \
        SBX_ROLES_DIR=$REPO/image/agent/roles \
        SBX_AGENT_DIR=$1 SBX_IMAGE_DIGEST=$2 \
        "$ENTRYPOINT" --version > "$WORK/out" 2> "$WORK/err"
}

mkdir -p "$WORK/home"
AGENT=$WORK/agents/fresh
seed "$AGENT" sha256:fresh
check "a fresh agent dir is seeded with the baseline" \
    test -f "$AGENT/agent/settings.json"
check "a fresh agent dir records the image digest" \
    grep -Fxq 'sha256:fresh' "$AGENT/.sbx-seed"
check "a fresh agent dir is seeded with the extension the image ships" \
    test -f "$AGENT/agent/extensions/bash-workdir/index.ts"
check "a fresh agent dir gets ~/.pi" test -L "$WORK/home/.pi"

AGENT=$WORK/agents/stale
mkdir -p "$AGENT/sessions" "$AGENT/agent"
printf 'sha256:older\n' > "$AGENT/.sbx-seed"
printf 'a session that must survive\n' > "$AGENT/sessions/one.jsonl"
printf 'stale settings\n' > "$AGENT/agent/settings.json"
seed "$AGENT" sha256:current
check "an older digest gains the baseline file it lacked" \
    test -f "$AGENT/agent/prompts/handoff.md"
check "an older digest gains the extension it lacked" \
    test -f "$AGENT/agent/extensions/bash-workdir/index.ts"
check "an older digest keeps the files the image does not own" \
    grep -Fq 'a session that must survive' "$AGENT/sessions/one.jsonl"
check "an older digest is re-seeded over a stale baseline file" \
    test "$(cat "$AGENT/agent/settings.json")" = "$(cat "$REPO/image/agent/baseline/agent/settings.json")"
check "an older digest records the new one" \
    grep -Fxq 'sha256:current' "$AGENT/.sbx-seed"

AGENT=$WORK/agents/retired
mkdir -p "$AGENT/agent/extensions/retired-fixture" "$AGENT/agent/bin" "$AGENT/sessions"
printf 'sha256:older\n' > "$AGENT/.sbx-seed"
printf 'a slice the image no longer ships\n' > "$AGENT/agent/extensions/retired-fixture/index.ts"
printf 'a tool the image no longer ships\n' > "$AGENT/agent/bin/retired-tool"
printf 'a session that must survive\n' > "$AGENT/sessions/one.jsonl"
seed "$AGENT" sha256:current
# Copying over a tree only adds, so a slice the image stops shipping would stay
# in the dir and keep loading: `~/.pi` is this dir, and Pi reads
# `agent/extensions/*`. The re-seed replaces the two trees the image owns, and
# nothing else in the dir is touched.
check "an older digest loses a slice the image no longer ships" \
    test ! -e "$AGENT/agent/extensions/retired-fixture"
check "an older digest loses a tool the image no longer ships" \
    test ! -e "$AGENT/agent/bin/retired-tool"
check "an older digest is seeded with the baseline it now carries" \
    test -f "$AGENT/agent/settings.json"
check "an older digest keeps the dir's own state" \
    grep -Fq 'a session that must survive' "$AGENT/sessions/one.jsonl"

AGENT=$WORK/agents/grown
mkdir -p "$AGENT/agent/extensions/grown-fixture" "$AGENT/sessions"
printf 'sha256:older\n' > "$AGENT/.sbx-seed"
printf 'an extension the dir grew itself\n' > "$AGENT/agent/extensions/grown-fixture/index.ts"
printf 'a session that must survive\n' > "$AGENT/sessions/one.jsonl"
seed "$AGENT" sha256:current
# `agent/extensions` belongs to the image, so the replacement takes an
# extension the dir grew itself with everything else in that tree. Only the
# state outside the image's trees survives a digest change; the contract is
# stated in the entrypoint's comment and `AGENTS.md`.
check "an older digest loses an extension the dir grew itself" \
    test ! -e "$AGENT/agent/extensions/grown-fixture"
check "an older digest keeps the state outside the image's trees" \
    grep -Fq 'a session that must survive' "$AGENT/sessions/one.jsonl"

AGENT=$WORK/agents/current
mkdir -p "$AGENT/agent/extensions/kept-fixture"
printf 'sha256:current\n' > "$AGENT/.sbx-seed"
printf 'kept settings\n' > "$AGENT/agent/settings.json"
printf 'an extension the dir grew itself\n' > "$AGENT/agent/extensions/kept-fixture/index.ts"
seed "$AGENT" sha256:current
check "the current digest is not re-seeded" \
    test "$(cat "$AGENT/agent/settings.json")" = "kept settings"
check "the current digest seeds no baseline file it lacks" \
    test ! -e "$AGENT/agent/prompts"
check "the current digest keeps an extension the dir grew itself" \
    test -f "$AGENT/agent/extensions/kept-fixture/index.ts"

# ---------------------------------------------------------------------------
# The git identity: the launcher resolves it, the entrypoint writes it where git
# reads it and exports the four standard variables before Pi starts, and no run
# has to invent one.
# ---------------------------------------------------------------------------

# The fixture Pi records the four identity variables as it sees them; `unset`
# means the variable was absent, so an exported empty value cannot pass as an
# absent identity. With FIXTURE_COMMIT_REPO set it also makes the override
# commit the regression asserts.
GIT_PI=$WORK/pi-git/pi
mkdir -p "$WORK/pi-git"
cat > "$GIT_PI" <<'EOF'
#!/bin/sh
{
    if [ "${GIT_AUTHOR_NAME+x}" = x ]; then
        printf 'GIT_AUTHOR_NAME=set:%s\n' "$GIT_AUTHOR_NAME"
    else
        printf 'GIT_AUTHOR_NAME=unset\n'
    fi
    if [ "${GIT_AUTHOR_EMAIL+x}" = x ]; then
        printf 'GIT_AUTHOR_EMAIL=set:%s\n' "$GIT_AUTHOR_EMAIL"
    else
        printf 'GIT_AUTHOR_EMAIL=unset\n'
    fi
    if [ "${GIT_COMMITTER_NAME+x}" = x ]; then
        printf 'GIT_COMMITTER_NAME=set:%s\n' "$GIT_COMMITTER_NAME"
    else
        printf 'GIT_COMMITTER_NAME=unset\n'
    fi
    if [ "${GIT_COMMITTER_EMAIL+x}" = x ]; then
        printf 'GIT_COMMITTER_EMAIL=set:%s\n' "$GIT_COMMITTER_EMAIL"
    else
        printf 'GIT_COMMITTER_EMAIL=unset\n'
    fi
} > "$FIXTURE_ENV_FILE"
if [ -n "${FIXTURE_COMMIT_REPO:-}" ]; then
    cd "$FIXTURE_COMMIT_REPO" || exit 1
    printf 'fixture\n' > fixture.txt
    git add fixture.txt
    git -c user.name=planner -c user.email=planner@multica.local commit -m fixture >/dev/null
fi
exit 0
EOF
chmod 0755 "$GIT_PI"

GIT_HOME=$WORK/home-git
mkdir -p "$GIT_HOME"
GIT_ENV=$WORK/git-env.out
env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL \
    -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL \
    HOME="$GIT_HOME" SBX_PI_BIN="$GIT_PI" \
    SBX_GIT_NAME="Miran" SBX_GIT_EMAIL="miran@248.sh" \
    FIXTURE_ENV_FILE="$GIT_ENV" \
    "$ENTRYPOINT" --version > /dev/null 2>&1
check "the entrypoint writes the run's git name" \
    test "$(git config --file "$GIT_HOME/.gitconfig" user.name)" = "Miran"
check "the entrypoint writes the run's git email" \
    test "$(git config --file "$GIT_HOME/.gitconfig" user.email)" = "miran@248.sh"
check "the entrypoint exports the author name" \
    grep -Fxq 'GIT_AUTHOR_NAME=set:Miran' "$GIT_ENV"
check "the entrypoint exports the author email" \
    grep -Fxq 'GIT_AUTHOR_EMAIL=set:miran@248.sh' "$GIT_ENV"
check "the entrypoint exports the committer name" \
    grep -Fxq 'GIT_COMMITTER_NAME=set:Miran' "$GIT_ENV"
check "the entrypoint exports the committer email" \
    grep -Fxq 'GIT_COMMITTER_EMAIL=set:miran@248.sh' "$GIT_ENV"

COMMIT_HOME=$WORK/home-commit
COMMIT_REPO=$WORK/commit-repo
mkdir -p "$COMMIT_HOME" "$COMMIT_REPO"
git init -q "$COMMIT_REPO"
env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL \
    -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL \
    HOME="$COMMIT_HOME" SBX_PI_BIN="$GIT_PI" \
    SBX_GIT_NAME="Miran" SBX_GIT_EMAIL="miran@248.sh" \
    FIXTURE_ENV_FILE="$WORK/commit-env.out" \
    FIXTURE_COMMIT_REPO="$COMMIT_REPO" \
    "$ENTRYPOINT" --version > /dev/null 2>&1
check "a git -c override commit keeps the resolved author" \
    test "$(git -C "$COMMIT_REPO" log -1 --format='%an <%ae>')" = "Miran <miran@248.sh>"
check "a git -c override commit keeps the resolved committer" \
    test "$(git -C "$COMMIT_REPO" log -1 --format='%cn <%ce>')" = "Miran <miran@248.sh>"

BARE_HOME=$WORK/home-no-git
mkdir -p "$BARE_HOME"
ABSENT_ENV=$WORK/no-git.env
env -u SBX_GIT_NAME -u SBX_GIT_EMAIL \
    -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL \
    -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL \
    HOME="$BARE_HOME" SBX_PI_BIN="$GIT_PI" \
    FIXTURE_ENV_FILE="$ABSENT_ENV" \
    "$ENTRYPOINT" --version > /dev/null 2> "$WORK/no-git.err"
check "an absent identity writes no git name" \
    test -z "$(git config --file "$BARE_HOME/.gitconfig" user.name 2>/dev/null)"
check "an absent identity writes no git email" \
    test -z "$(git config --file "$BARE_HOME/.gitconfig" user.email 2>/dev/null)"
check "an absent identity is reported rather than invented" \
    grep -Fq 'no git identity' "$WORK/no-git.err"
check "an absent identity exports no author name" \
    grep -Fxq 'GIT_AUTHOR_NAME=unset' "$ABSENT_ENV"
check "an absent identity exports no author email" \
    grep -Fxq 'GIT_AUTHOR_EMAIL=unset' "$ABSENT_ENV"
check "an absent identity exports no committer name" \
    grep -Fxq 'GIT_COMMITTER_NAME=unset' "$ABSENT_ENV"
check "an absent identity exports no committer email" \
    grep -Fxq 'GIT_COMMITTER_EMAIL=unset' "$ABSENT_ENV"
printf '%s\n' 'sbx-entrypoint: the launcher resolved no git identity; a run must not set its own' > "$WORK/want-no-git.err"
check "an absent identity keeps the warning byte-identical" \
    cmp -s "$WORK/no-git.err" "$WORK/want-no-git.err"

printf '# %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
