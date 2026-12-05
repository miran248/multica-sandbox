#!/bin/sh
# shellcheck disable=SC2016  # the patterns below contain Dockerfile shell text
# tests/image.sh — the image source's checks.
#
# These run without Docker, without sbx and without a sandbox: they validate the
# manifest through the launcher, assert that the Dockerfile still declares every
# tool the ticket names and still asserts each version at build time, drive the
# project-memory injection against a fake `multica` CLI and the entrypoint's
# digest seed rule against a fixture agent dir. The real build, load and
# in-sandbox checks run on the delivery ticket and the release; see spec 0003.

set -u

HERE=$(cd "$(dirname "$0")" && pwd -P) || exit 1
REPO=$(cd "$HERE/.." && pwd -P) || exit 1
LAUNCHER=${MULTICA_PI_SBX_LAUNCHER:-$REPO/bin/multica-pi-sbx}
MANIFEST=$REPO/image/manifest.json
DOCKERFILE=$REPO/image/Dockerfile
ENTRYPOINT=$REPO/image/entrypoint.sh
EXTENSION_DIR=$REPO/image/agent/baseline/agent/extensions/project-memory
INJECT=$EXTENSION_DIR/inject.sh
MEMORY=$REPO/image/agent/baseline/agent/bin/memory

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

# Every version the image owns has a build arg in the Dockerfile. The build
# pins the toolchain manager, `just` and the fallback `.tool-versions`; the run
# installs exactly what the repository declares, or fails.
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
    'ARG ASDF_VERSION' \
    'ARG JUST_VERSION' \
    'ARG NODE_VERSION' \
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

# The cache's shims directory leads PATH and the manager's data dir is the
# fixed guest path the launcher mounts the cache at, so the launcher exports
# neither. Empty, they contribute nothing and the image behaves as before.
check "the shims directory leads PATH" \
    contains 'PATH=/var/lib/sbx/asdf/shims:' "$DOCKERFILE"
check "the manager's data dir is the cache path" \
    contains 'ASDF_DATA_DIR=/var/lib/sbx/asdf' "$DOCKERFILE"
check "the image creates the shims directory" \
    contains 'mkdir -p /var/lib/sbx/asdf/shims' "$DOCKERFILE"

# The fallback for a repository that declares nothing is the versionless file
# naming the base template's tools as `system`; no version number goes in it.
FALLBACK=$(grep -F 'nodejs system' "$DOCKERFILE")
case $FALLBACK in
    '') not_ok "the fallback names the base tools as system" ;;
    *'nodejs system'*'golang system'*'python system'*) ok "the fallback names the base tools as system" ;;
    *) not_ok "the fallback names the base tools as system" ;;
esac
case $FALLBACK in
    '') not_ok "the fallback carries no version number" ;;
    *[0-9]*) not_ok "the fallback carries no version number" ;;
    *) ok "the fallback carries no version number" ;;
esac
check "the build asserts the fallback file" \
    contains 'test -f /home/agent/.tool-versions' "$DOCKERFILE"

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

check "the baseline settings load the pinned packages" contains '/opt/sbx/pi-packages/node_modules/pi-subagents' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings load pi-web-access" contains '/opt/sbx/pi-packages/node_modules/pi-web-access' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings tune deepseek-flash compaction" contains 'deepseek/deepseek-flash' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings reserve 200k for the 1M models" contains '"reserveTokens": 200000' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings tune deepseek-v4-pro compaction" contains 'deepseek/deepseek-v4-pro' "$REPO/image/agent/baseline/agent/settings.json"
check "the baseline settings keep 100k of recent context" contains '"keepRecentTokens": 100000' "$REPO/image/agent/baseline/agent/settings.json"
for role in general planner implementer reviewer release; do
    check "the $role role overlay exists" test -f "$REPO/image/agent/roles/$role/agent/APPEND_SYSTEM.md"
done

# The project-memory extension is baseline code: every seat gets it, so the
# build asserts both of its files and the baseline settings the seed applies.
check "the extension's entry point is in the baseline" test -f "$EXTENSION_DIR/index.ts"
check "the extension's section builder is in the baseline" test -f "$INJECT"
check "the build asserts the extension's entry point" \
    contains 'test -f /opt/sbx/agent/baseline/agent/extensions/project-memory/index.ts' "$DOCKERFILE"
check "the build asserts the extension's section builder" \
    contains 'test -f /opt/sbx/agent/baseline/agent/extensions/project-memory/inject.sh' "$DOCKERFILE"
check "the build asserts the seeded settings.json" \
    contains 'test -f /opt/sbx/agent/baseline/agent/settings.json' "$DOCKERFILE"
check "the entrypoint gates the seed on the image digest" \
    contains '[ "$seeded" != "$digest" ]' "$ENTRYPOINT"
check "the memory writer is in the baseline" test -x "$MEMORY"

# The extension drives the writer through one call site, and the command's own
# subcommand is named there exactly once: a rework once shipped `["begin", …]`,
# so every graph call exited 2 on `unknown command: begin`. CI executes no
# TypeScript, so the prefix is asserted as text — and then the verbs the
# extension names are run for real against the writer, which is the half a text
# assertion cannot prove.
check "the writer is called with its subcommand, from one place" \
    test "$(grep -c '\[binary, "roots", verb, ...args\]' "$EXTENSION_DIR/index.ts")" -eq 1
check "only the start hook reads tool arguments" \
    test "$(grep -c 'event.args' "$EXTENSION_DIR/index.ts")" -eq 1
check "the start hook keeps what it read for the end hook" \
    grep -Fq 'artifactsByCall.set(event.toolCallId, artifacts)' "$EXTENSION_DIR/index.ts"
check "a run claims a status only when the session quit" \
    grep -Fq 'event.reason === "quit"' "$EXTENSION_DIR/index.ts"
check "an aborted run claims no status" \
    grep -Fq 'aborted = event.aborted' "$EXTENSION_DIR/index.ts"
LC_ALL=C awk '
    /await roots\(/ { pending = 1 }
    pending && match($0, /"[a-z]+"/) {
        print substr($0, RSTART + 1, RLENGTH - 2)
        pending = 0
    }' "$EXTENSION_DIR/index.ts" | sort -u > "$WORK/extension-verbs.txt"
check "the extension drives every verb the graph has" \
    test "$(grep -c . "$WORK/extension-verbs.txt")" -eq 4
while IFS= read -r verb; do
    [ -n "$verb" ] || continue
    said=$(SBX_AGENT_DIR=$WORK/agent sh "$MEMORY" roots "$verb" 2>&1)
    case $said in
        *'unknown roots subcommand'*)
            not_ok "the extension calls a subcommand the writer has: $verb"
            ;;
        *)
            ok "the extension calls a subcommand the writer has: $verb"
            ;;
    esac
done < "$WORK/extension-verbs.txt"
check "the memory writer is a shell script" \
    contains '#!/bin/sh' "$REPO/image/agent/baseline/agent/bin/memory"
check "the memory writer is documented" \
    contains 'bin/memory' "$REPO/docs/README.md"
check "the extension is documented" \
    contains "project-memory" "$REPO/docs/README.md"
check "the kill switch is documented" \
    contains 'MULTICA_MEMORY_DISABLE=1' "$REPO/docs/README.md"

# ---------------------------------------------------------------------------
# The injection: what the section carries, and what a failure looks like.
#
# A real checkout fixture and a fake `multica` CLI: the store is a pair of
# documents, and the fake serves them from fixture JSON in the shapes the CLI
# prints (`doc list` with a `docs` array, `doc get` with content and revision).
# ---------------------------------------------------------------------------

mkdir -p "$WORK/bin" "$WORK/plain"
# The injection reads the store through the CLI, which parses its JSON with jq,
# and resolves a repository through git. Both are in the image by pin; a host
# without them is reported here rather than as a quietly empty section.
check "the checks have jq" command -v jq
check "the checks have git" command -v git
check "the checks have sha256sum" command -v sha256sum
cat > "$WORK/bin/multica" <<'FAKE'
#!/bin/sh
[ "${FAKE_MULTICA_FAIL:-0}" = "1" ] && exit 1
[ "${FAKE_MULTICA_GARBAGE:-0}" = "1" ] && { printf 'not json\n'; exit 0; }
case "$1 $2" in
    "doc list") cat "$FAKE_DOC_LIST" ;;
    "doc get")
        [ "${FAKE_DOC_GARBAGE:-0}" = "1" ] && { printf 'not json\n'; exit 0; }
        cat "$FAKE_DOC_DIR/$3.json" ;;
    "issue get")
        # The issue a run's daemon marker names: the marker carries an id, the
        # issue carries the key and the project, the project carries the
        # repository (MIR-396).
        [ "${FAKE_ISSUE_FAIL:-0}" = "1" ] && exit 1
        [ -f "${FAKE_ISSUE_DIR:?}/$3.json" ] || exit 1
        cat "$FAKE_ISSUE_DIR/$3.json" ;;
    "project resource")
        case ${3:-} in
            list) : ;;
            *) exit 2 ;;
        esac
        [ "${FAKE_RESOURCE_FAIL:-0}" = "1" ] && exit 1
        cat "${FAKE_PROJECT_RESOURCES:?}" ;;
    "issue metadata")
        # `issue metadata set <ticket> --key <key> --value <value> ...`: the
        # stamp the injection writes. The log is the assertion surface.
        [ "${FAKE_METADATA_FAIL:-0}" = "1" ] && exit 1
        ticket=$4
        shift 4
        key= value=
        while [ $# -gt 0 ]; do
            case $1 in
                --key) key=$2; shift 2 ;;
                --value) value=$2; shift 2 ;;
                *) shift ;;
            esac
        done
        printf '%s %s %s\n' "$ticket" "$key" "$value" >> "${FAKE_METADATA_LOG:?}"
        printf '{"key":"%s","value":"%s"}\n' "$key" "$value" ;;
    *) exit 2 ;;

esac
FAKE
chmod 0755 "$WORK/bin/multica"

REPO_KEY=miran248/multica-sandbox

# checkout <dir> <remote> — a checkout the injection can resolve a repository
# from; no commit and no network.
checkout() {
    mkdir -p "$1"
    git -C "$1" init -q
    git -C "$1" remote add origin "$2"
}

# store <dir> — a store fixture with one facts and one lessons document; both
# documents' text must already be in <dir>/content/.
store() {
    dir=$1
    mkdir -p "$dir/docs" "$dir/content"
    jq -n --rawfile c "$dir/content/facts.md" \
        '{id:"facts-id",title:"memory — miran248/multica-sandbox (facts)",revision:4,content:$c}' \
        > "$dir/docs/facts-id.json"
    jq -n --rawfile c "$dir/content/lessons.md" \
        '{id:"lessons-id",title:"memory — miran248/multica-sandbox (lessons)",revision:2,content:$c}' \
        > "$dir/docs/lessons-id.json"
    jq -n '{folders:[],docs:[{id:"facts-id",title:"memory — miran248/multica-sandbox (facts)",revision:4},{id:"lessons-id",title:"memory — miran248/multica-sandbox (lessons)",revision:2}]}' \
        > "$dir/list.json"
}

# content <dir> — the pair's text, in the shape the store documents use.
content() {
    mkdir -p "$1/content"
    printf '# Facts\n\nclaim: the check is shellcheck plus tests/run.sh\nsource: MIR-372\nstatus: verified by execution\n' \
        > "$1/content/facts.md"
    printf '# Lessons\n\nrule: gate the seed on the digest\nsource: MIR-372\nstatus: observed in review\n' \
        > "$1/content/lessons.md"
}

STORE=$WORK/store
content "$STORE"
store "$STORE"

EMPTY_STORE=$WORK/empty-store
mkdir -p "$EMPTY_STORE/docs"
printf '{"folders":[],"docs":[]}\n' > "$EMPTY_STORE/list.json"

CHECKS=$WORK/checks
mkdir -p "$CHECKS"
checkout "$CHECKS" https://github.com/$REPO_KEY.git
checkout "$WORK/plain" https://github.com/$REPO_KEY.git
rm -rf "$WORK/plain/.git"

# inject <workdir> — run the section builder the extension runs, with the fake
# CLI; sets OUT, ERR and STATUS.
inject() {
    "$INJECT" "$1" > "$WORK/out" 2> "$WORK/err"
    STATUS=$?
    OUT=$(cat "$WORK/out")
    ERR=$(cat "$WORK/err")
}

# bytes_between <file> <start marker> <end marker>
bytes_between() {
    awk -v a="$2" -v b="$3" 'index($0, a) == 1 { inside = 1; next }
        index($0, b) == 1 { inside = 0 }
        inside { print }' "$1" | wc -c | tr -cd '0-9'
}

MULTICA_CLI_PATH=$WORK/bin/multica
export MULTICA_CLI_PATH
FAKE_DOC_LIST=$STORE/list.json
FAKE_DOC_DIR=$STORE/docs
export FAKE_DOC_LIST FAKE_DOC_DIR

# ---------------------------------------------------------------------------
# The stamp: both revisions and a short hash of the text that was injected,
# written onto the ticket the launcher resolved (spec 0004, D8). The fake
# records every metadata write, so the assertions read what a later audit would
# read off the ticket.
# ---------------------------------------------------------------------------

METADATA_LOG=$WORK/metadata.log
FAKE_METADATA_LOG=$METADATA_LOG
export FAKE_METADATA_LOG

# stamped — the last stamp the fake recorded, as `<ticket> <key> <value>`.
stamped() {
    tail -n 1 "$METADATA_LOG" 2>/dev/null
}

# section_hash — the short hash of the section that was just injected, taken
# from the section itself, which is what "the text actually injected" means.
section_hash() {
    printf '%s' "$OUT" | sha256sum | cut -c1-12
}

: > "$METADATA_LOG"
unset FAKE_METADATA_FAIL
MULTICA_TICKET=mir-374
export MULTICA_TICKET
inject "$CHECKS"
check "a run on a ticket stamps its revision" \
    grep -Eq '^mir-374 memory-revision 4/2/[0-9a-f]{12}$' "$METADATA_LOG"
check "the stamp carries the hash of the injected text" \
    grep -Fq "4/2/$(section_hash)" "$METADATA_LOG"
check "the stamp is written before the section is read as missing nothing" \
    test -n "$OUT"
check "a stamped run injects the section as it would without a ticket" \
    grep -Fq 'Facts: revision 4' "$WORK/out"

# The same ticket, delivered again under a different pair of revisions: the
# stamp names what that run read, so the two are different.
first_stamp=$(stamped)
NEWER=$WORK/newer-store
content "$NEWER"
store "$NEWER"
for doc in facts lessons; do
    case $doc in
        facts) revision=5 ;;
        *) revision=3 ;;
    esac
    jq --argjson r "$revision" '.revision = $r' "$NEWER/docs/$doc-id.json" \
        > "$WORK/doc.json"
    mv "$WORK/doc.json" "$NEWER/docs/$doc-id.json"
done
FAKE_DOC_LIST=$NEWER/list.json
FAKE_DOC_DIR=$NEWER/docs
export FAKE_DOC_LIST FAKE_DOC_DIR
inject "$CHECKS"
if [ "$(stamped)" = "$first_stamp" ]; then
    not_ok "a second delivery under other revisions carries a different stamp"
else
    ok "a second delivery under other revisions carries a different stamp"
fi
check "the second stamp names the revisions it read" \
    grep -Fq "mir-374 memory-revision 5/3/$(section_hash)" "$METADATA_LOG"
FAKE_DOC_LIST=$STORE/list.json
FAKE_DOC_DIR=$STORE/docs
export FAKE_DOC_LIST FAKE_DOC_DIR

# A chat run has no ticket: nothing is stamped and the section is unchanged.
: > "$METADATA_LOG"
unset MULTICA_TICKET
inject "$CHECKS"
check "a run with no ticket stamps nothing" test ! -s "$METADATA_LOG"
check "a run with no ticket still injects" grep -Fq 'Facts: revision 4' "$WORK/out"

# The stamp cannot fail a run: a refused write is one line and the section
# still reaches the prompt.
MULTICA_TICKET=mir-374
FAKE_METADATA_FAIL=1
export MULTICA_TICKET FAKE_METADATA_FAIL
inject "$CHECKS"
check "a refused stamp keeps the section" grep -Fq 'Facts: revision 4' "$WORK/out"
check "a refused stamp exits 0" test "$STATUS" -eq 0
check "a refused stamp is logged once, naming the ticket" \
    test "$(printf '%s\n' "$ERR" | grep -c -- 'memory-revision on mir-374')" -eq 1
unset FAKE_METADATA_FAIL

# The kill switch suppresses the stamp too: the off arm differs in one
# observable, the section, and the ticket is left as it was.
: > "$METADATA_LOG"
MULTICA_MEMORY_DISABLE=1
export MULTICA_MEMORY_DISABLE
inject "$CHECKS"
check "the kill switch stamps nothing" test ! -s "$METADATA_LOG"
check "the kill switch reports no revision, so the graph records unstamped" \
    test -z "$ERR"
unset MULTICA_MEMORY_DISABLE
unset MULTICA_TICKET

inject "$CHECKS"
if [ "$STATUS" -eq 0 ]; then
    ok "the section is built"
else
    not_ok "the section is built: $ERR"
fi
check "a clean injection's only diagnostic is the revision it read" \
    test "$(printf '%s\n' "$ERR" | grep -c .)" -eq 1
check "that line is the revision the root graph puts on the run's row" \
    grep -Eq '^project-memory: read revision 4/2/[0-9a-f]{12}$' "$WORK/err"
check "the revision is a diagnostic, never part of the section" \
    test "$(printf '%s' "$OUT" | grep -c 'read revision')" -eq 0
check "the section names the facts revision" \
    grep -Fq 'Facts: revision 4' "$WORK/out"
check "the section names the lessons revision" \
    grep -Fq 'Lessons: revision 2' "$WORK/out"
check "the section carries the facts document" \
    grep -Fq 'the check is shellcheck plus tests/run.sh' "$WORK/out"
check "the section carries the lessons document" \
    grep -Fq 'gate the seed on the digest' "$WORK/out"
check "the section names the repository" \
    grep -Fq "$REPO_KEY" "$WORK/out"
# The store has no byte cap (spec 0004, D7, amended by MIR-407): the section
# carries each document whole, states its size, and clips nothing.
check "the section carries the facts document whole" \
    grep -Fq 'status: verified by execution' "$WORK/out"
check "the section carries the lessons document whole" \
    grep -Fq 'status: observed in review' "$WORK/out"
check "the section states the size of each document" \
    grep -Eq 'Facts: revision 4 \([0-9]+ bytes\)\. Lessons: revision 2 \([0-9]+ bytes\)' "$WORK/out"
check "the section names no budget and no fold" \
    test "$(printf '%s%s' "$OUT" "$ERR" | grep -ci 'budget\|folded')" -eq 0
check "the section is a section, not a forced prompt" \
    grep -Fq 'sections[SECTION]' "$EXTENSION_DIR/index.ts"

# The off switch: no section and nothing else, which is what makes the control
# arm a comparison of memory rather than of plumbing.
MULTICA_MEMORY_DISABLE=1
export MULTICA_MEMORY_DISABLE
inject "$CHECKS"
check "the kill switch leaves the section empty" test -z "$OUT"
check "the kill switch logs nothing" test -z "$ERR"
check "the kill switch exits 0" test "$STATUS" -eq 0
unset MULTICA_MEMORY_DISABLE

# silent_case <label> <needle> — no section, exit 0, exactly one line naming the
# cause.
silent_case() {
    label=$1
    needle=$2
    if [ -n "$OUT" ]; then
        not_ok "$label: injected a section"
    elif [ "$STATUS" -ne 0 ]; then
        not_ok "$label: exited $STATUS"
    elif [ "$(printf '%s\n' "$ERR" | grep -c '')" -ne 1 ]; then
        not_ok "$label: logged more than one line: $ERR"
    elif ! printf '%s' "$ERR" | grep -Fq "$needle"; then
        not_ok "$label: the line does not name the cause: $ERR"
    else
        ok "$label"
    fi
}

inject "$WORK/plain"
silent_case "a working directory with no checkout injects nothing" 'no git checkout'

FAKE_DOC_LIST=$EMPTY_STORE/list.json
export FAKE_DOC_LIST
inject "$CHECKS"
silent_case "a repository with no memory documents injects nothing" 'no facts document'
FAKE_DOC_LIST=$STORE/list.json
export FAKE_DOC_LIST

MULTICA_CLI_PATH=$WORK/bin/missing-multica
export MULTICA_CLI_PATH
inject "$CHECKS"
silent_case "a missing CLI injects nothing" 'not available'
MULTICA_CLI_PATH=$WORK/bin/multica
export MULTICA_CLI_PATH

FAKE_MULTICA_FAIL=1
export FAKE_MULTICA_FAIL
inject "$CHECKS"
silent_case "a refused store injects nothing" 'cannot read the document list'
unset FAKE_MULTICA_FAIL

FAKE_MULTICA_GARBAGE=1
export FAKE_MULTICA_GARBAGE
inject "$CHECKS"
silent_case "an unreadable document list injects nothing" 'cannot parse the document list'
unset FAKE_MULTICA_GARBAGE

FAKE_DOC_GARBAGE=1
export FAKE_DOC_GARBAGE
inject "$CHECKS"
silent_case "a malformed document injects nothing" 'unreadable or malformed'
unset FAKE_DOC_GARBAGE

# A store far larger than the sizes the section used to be clipped to is
# injected whole: no clip, no overrun note (spec 0004, D7, amended by MIR-407).
FAT_STORE=$WORK/fat-store
content "$FAT_STORE"
awk 'BEGIN { for (i = 0; i < 400; i++) printf "fact %d: a line of the document that would once have been clipped\n", i }' \
    > "$FAT_STORE/content/facts.md"
store "$FAT_STORE"
FAKE_DOC_LIST=$FAT_STORE/list.json
FAKE_DOC_DIR=$FAT_STORE/docs
export FAKE_DOC_LIST FAKE_DOC_DIR
inject "$CHECKS"
check "a store past the old cap still injects" test -n "$OUT"
check "the section carries the document's last line" \
    grep -Fq 'fact 399: a line of the document that would once have been clipped' "$WORK/out"
check "the facts are carried past the old 2,560-byte cap" \
    test "$(bytes_between "$WORK/out" '## Facts' '## Lessons')" -gt 2560
check "nothing is clipped or noted as over budget" \
    test "$(printf '%s' "$OUT" | grep -ci 'over budget\|folded')" -eq 0
FAKE_DOC_LIST=$STORE/list.json
FAKE_DOC_DIR=$STORE/docs
export FAKE_DOC_LIST FAKE_DOC_DIR

# ---------------------------------------------------------------------------
# The shape a workspace run has: the extension runs before the agent has made
# its checkout (MIR-396). The working directory holds only the Multica daemon's
# marker, which names the issue; the issue names its project, and the project
# names the one repository whose pair this run should read. The same evidence
# the launcher uses for the ticket (spec 0003, "the Ticket key"), reached from
# the image because the daemon's local runtime exports no `MULTICA_TICKET`.
# ---------------------------------------------------------------------------

WORKSPACE_ISSUE=01a24089-5910-7d0f-943f-e994e9685621
ISSUES=$WORK/issues
mkdir -p "$ISSUES"
jq -n '{identifier:"MIR-396",project_id:"project-1"}' > "$ISSUES/$WORKSPACE_ISSUE.json"
RESOURCES=$WORK/resources.json
jq -n --arg url "https://github.com/$REPO_KEY.git" \
    '[{resource_type:"github_repo",resource_ref:{url:$url}}]' > "$RESOURCES"
MANY=$WORK/resources-many.json
jq -n --arg url "https://github.com/$REPO_KEY.git" \
    '[{resource_type:"github_repo",resource_ref:{url:$url}},
      {resource_type:"github_repo",resource_ref:{url:"https://github.com/miran248/other.git"}}]' \
    > "$MANY"
OTHER=$WORK/resources-other.json
jq -n \
    '[{resource_type:"github_repo",resource_ref:{url:"https://github.com/miran248/other.git"}}]' \
    > "$OTHER"

# workspace_run <dir> — an empty working directory carrying only the daemon's
# marker, which is what an agent workspace run starts in.
workspace_run() {
    mkdir -p "$1/.multica"
    printf '{"managed_by":"multica-daemon-task","issue_id":"%s"}\n' "$WORKSPACE_ISSUE" \
        > "$1/.multica/daemon_task_context.json"
}

WORKSPACE=$WORK/workspace-run
workspace_run "$WORKSPACE"

FAKE_ISSUE_DIR=$ISSUES
FAKE_PROJECT_RESOURCES=$RESOURCES
export FAKE_ISSUE_DIR FAKE_PROJECT_RESOURCES

: > "$METADATA_LOG"
unset MULTICA_TICKET
inject "$WORKSPACE"
check "a run with no checkout injects the memory its project names" \
    grep -Fq 'Facts: revision 4' "$WORK/out"
check "that section names the repository the project names" \
    grep -Fq "$REPO_KEY" "$WORK/out"
check "that section names the revision it read" \
    grep -Eq 'Facts: revision 4 \([0-9]+ bytes\)' "$WORK/out"
check "a run with no checkout stamps the ticket the marker names" \
    grep -Eq '^mir-396 memory-revision 4/2/[0-9a-f]{12}$' "$METADATA_LOG"
check "the stamp of a run with no checkout hashes the text it injected" \
    grep -Fq "4/2/$(section_hash)" "$METADATA_LOG"
check "the only diagnostic of that run is the revision it read" \
    test "$(printf '%s\n' "$ERR" | grep -c .)" -eq 1
check "that line is the revision it read" \
    grep -Eq '^project-memory: read revision 4/2/[0-9a-f]{12}$' "$WORK/err"

# The launcher's own variable still wins: a run whose launcher resolved the
# ticket is not re-derived from the marker it left behind.
MULTICA_TICKET=mir-374
export MULTICA_TICKET
: > "$METADATA_LOG"
inject "$WORKSPACE"
check "the launcher's ticket wins over the marker's issue" \
    grep -Eq '^mir-374 memory-revision 4/2/' "$METADATA_LOG"
unset MULTICA_TICKET

# The off arm, as a pair: no section and no stamp, on the same run shape.
: > "$METADATA_LOG"
MULTICA_MEMORY_DISABLE=1
export MULTICA_MEMORY_DISABLE
inject "$WORKSPACE"
check "the kill switch leaves a run with no checkout uninjected" test -z "$OUT"
check "the kill switch leaves that run's ticket unstamped" test ! -s "$METADATA_LOG"
check "the kill switch logs nothing for that run" test -z "$ERR"
unset MULTICA_MEMORY_DISABLE

# A checkout is the run's own repository and is resolved before the project is
# consulted: a project naming a different repository does not move it.
FAKE_PROJECT_RESOURCES=$OTHER
export FAKE_PROJECT_RESOURCES
inject "$CHECKS"
check "a checkout resolves the repository before the project does" \
    grep -Fq 'Facts: revision 4' "$WORK/out"
FAKE_PROJECT_RESOURCES=$RESOURCES
export FAKE_PROJECT_RESOURCES

# Two repositories name no single store: a diagnostic, never a guess.
FAKE_PROJECT_RESOURCES=$MANY
export FAKE_PROJECT_RESOURCES
inject "$WORKSPACE"
silent_case "a project naming two repositories injects nothing" 'names 2 repositories'
FAKE_PROJECT_RESOURCES=$RESOURCES
export FAKE_PROJECT_RESOURCES

FAKE_ISSUE_FAIL=1
export FAKE_ISSUE_FAIL
inject "$WORKSPACE"
silent_case "an unreadable ticket injects nothing" 'cannot read the issue'
unset FAKE_ISSUE_FAIL

FAKE_RESOURCE_FAIL=1
export FAKE_RESOURCE_FAIL
inject "$WORKSPACE"
silent_case "an unreadable project injects nothing" "its project's resources cannot be read"
unset FAKE_RESOURCE_FAIL

MANYLESS=$WORK/resources-empty.json
printf '[]\n' > "$MANYLESS"
FAKE_PROJECT_RESOURCES=$MANYLESS
export FAKE_PROJECT_RESOURCES
inject "$WORKSPACE"
silent_case "a project naming no repository injects nothing" 'names no repository'
FAKE_PROJECT_RESOURCES=$RESOURCES
export FAKE_PROJECT_RESOURCES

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
check "a fresh agent dir is seeded with the extension" \
    test -f "$AGENT/agent/extensions/project-memory/index.ts"
check "a fresh agent dir records the image digest" \
    grep -Fxq 'sha256:fresh' "$AGENT/.sbx-seed"
check "a fresh agent dir is seeded with the memory writer" \
    test -x "$AGENT/agent/bin/memory"
check "a fresh agent dir gets ~/.pi" test -L "$WORK/home/.pi"

AGENT=$WORK/agents/stale
mkdir -p "$AGENT/sessions" "$AGENT/agent"
printf 'sha256:older\n' > "$AGENT/.sbx-seed"
printf 'a session that must survive\n' > "$AGENT/sessions/one.jsonl"
printf 'stale settings\n' > "$AGENT/agent/settings.json"
seed "$AGENT" sha256:current
check "an older digest gains the extension" \
    test -f "$AGENT/agent/extensions/project-memory/index.ts"
check "an older digest keeps the files the image does not own" \
    grep -Fq 'a session that must survive' "$AGENT/sessions/one.jsonl"
check "an older digest is re-seeded over a stale baseline file" \
    test "$(cat "$AGENT/agent/settings.json")" = "$(cat "$REPO/image/agent/baseline/agent/settings.json")"
check "an older digest records the new one" \
    grep -Fxq 'sha256:current' "$AGENT/.sbx-seed"

AGENT=$WORK/agents/current
mkdir -p "$AGENT/agent"
printf 'sha256:current\n' > "$AGENT/.sbx-seed"
printf 'kept settings\n' > "$AGENT/agent/settings.json"
seed "$AGENT" sha256:current
check "the current digest is not re-seeded" \
    test "$(cat "$AGENT/agent/settings.json")" = "kept settings"
check "the current digest seeds no extension" \
    test ! -e "$AGENT/agent/extensions/project-memory/index.ts"

printf '# %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
