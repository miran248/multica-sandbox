#!/bin/sh
# tests/run.sh — the launcher's external-behaviour suite.
#
# Every case drives bin/multica-pi-sbx through its process boundary: a fake sbx and a
# fake multica on PATH, a temporary HOME, and a tiny git repository fixture.
# The assertions read the overlay the launcher writes, the sbx invocations, the
# exit status and the files it leaves behind. No Docker and no microVM.
#
# The live checks (a real sandbox, virtiofs ownership, Docker/Compose and the
# image pin) run on the delivery tickets and the release; see spec 0003.

set -u

HERE=$(cd "$(dirname "$0")" && pwd -P) || exit 1
LAUNCHER=${MULTICA_PI_SBX_LAUNCHER:-$HERE/../bin/multica-pi-sbx}
WRAPPER=${MULTICA_DSH_WRAPPER:-$HERE/../bin/multica-dsh}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/multica-pi-sbx-tests.XXXXXX") || exit 1
trap 'rm -rf "$ROOT"' 0

# The platform doubles every case shares. They stay inline instead of adding a
# top-level shell file the repository's shellcheck list would not cover.
REAL_UNAME=$(command -v uname)
REAL_ENV=$(command -v env)
FAKES=$ROOT/fakes
mkdir -p "$FAKES"
cat > "$FAKES/uname" <<EOF
#!/bin/sh
if [ -n "\${SBX_FAKE_UNAME:-}" ]; then
    case "\${1:--s}" in
        -s) printf '%s\\n' "\$SBX_FAKE_UNAME" ;;
        -m)
            if [ "\$SBX_FAKE_UNAME" = Darwin ]; then
                printf 'arm64\\n'
            else
                printf 'aarch64\\n'
            fi
            ;;
        *) printf '%s\\n' "\$SBX_FAKE_UNAME" ;;
    esac
    exit 0
fi
exec "$REAL_UNAME" "\$@"
EOF
cat > "$FAKES/setsid" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "${SBX_SETSID_LOG:-/dev/null}"
if [ "${SBX_SETSID_FAIL:-0}" = 1 ]; then
    printf 'setsid failed\n' >&2
    exit 1
fi
exec "$@"
EOF
cat > "$FAKES/pgrep" <<'EOF'
#!/bin/sh
if [ "${SBX_FAKE_PGREP_EMPTY:-0}" = 1 ]; then exit 1; fi
printf '%s\n' "${SBX_FAKE_SANDBOXD_PID:-424242}"
EOF
cat > "$FAKES/env" <<EOF
#!/bin/sh
if [ "\${1:-}" != "-i" ]; then
    exec "$REAL_ENV" "\$@"
fi
shift
ef_assign=\$(mktemp "\${TMPDIR:-/tmp}/fake-env-assign.XXXXXX") || exit 1
ef_cmd=\$(mktemp "\${TMPDIR:-/tmp}/fake-env-cmd.XXXXXX") || exit 1
while [ "\$#" -gt 0 ]; do
    case "\$1" in
        *=*)
            if [ -n "\${SBX_START_ENV_LOG:-}" ]; then
                printf '%s\n' "\$1" >> "\$SBX_START_ENV_LOG"
            fi
            printf '%s\n' "\$1" >> "\$ef_assign"
            shift
            ;;
        *) break ;;
    esac
done
for ef_arg in "\$@"; do
    printf '%s\n' "\$ef_arg" >> "\$ef_cmd"
done
set --
while IFS= read -r ef_line; do set -- "\$@" "\$ef_line"; done < "\$ef_assign"
if [ -n "\${SBX_LOG+set}" ]; then set -- "\$@" "SBX_LOG=\$SBX_LOG"; fi
if [ -n "\${SBX_ENV_LOG+set}" ]; then set -- "\$@" "SBX_ENV_LOG=\$SBX_ENV_LOG"; fi
if [ -n "\${SBX_DAEMON_STATE+set}" ]; then set -- "\$@" "SBX_DAEMON_STATE=\$SBX_DAEMON_STATE"; fi
if [ -n "\${SBX_DAEMON_START_ERROR+set}" ]; then set -- "\$@" "SBX_DAEMON_START_ERROR=\$SBX_DAEMON_START_ERROR"; fi
if [ -n "\${SBX_DAEMON_START_STUCK+set}" ]; then set -- "\$@" "SBX_DAEMON_START_STUCK=\$SBX_DAEMON_START_STUCK"; fi
while IFS= read -r ef_line; do set -- "\$@" "\$ef_line"; done < "\$ef_cmd"
rm -f "\$ef_assign" "\$ef_cmd"
exec "$REAL_ENV" -i "\$@"
EOF
cat > "$FAKES/ps" <<'EOF'
#!/bin/sh
if [ "${SBX_FAKE_PS_ERROR:-0}" = 1 ]; then exit 1; fi
if [ "${SBX_FAKE_PS_EMPTY:-0}" = 1 ]; then exit 0; fi
ps_mode=
ps_pid=
ps_prev=
for ps_arg in "$@"; do
    case "$ps_arg" in
        pgid=*) ps_mode=pgid ;;
        eww) ps_mode=env ;;
        -p) ;;
        -p*) ps_pid=${ps_arg#-p} ;;
    esac
    if [ "$ps_prev" = "-p" ]; then ps_pid=$ps_arg; fi
    ps_prev=$ps_arg
done
case "$ps_mode" in
    pgid)
        if [ "$ps_pid" = "${SBX_FAKE_SANDBOXD_PID:-424242}" ]; then
            if [ "${SBX_FAKE_SANDBOXD_PGID_EMPTY:-0}" = 1 ]; then exit 0; fi
            printf '%s\n' "${SBX_FAKE_SANDBOXD_PGID:-1}"
        else
            printf '%s\n' "${SBX_FAKE_LAUNCHER_PGID:-77777}"
        fi
        ;;
    env)
        if [ "${SBX_FAKE_SANDBOXD_ENV_EMPTY:-0}" = 1 ]; then exit 0; fi
        ps_line="USER=agent HOME=${HOME:-/tmp}"
        if [ -n "${SBX_FAKE_SANDBOXD_ENV:-}" ]; then
            ps_line="$ps_line ${SBX_FAKE_SANDBOXD_ENV}"
        fi
        printf '%s\n' "$ps_line sandboxd --listen"
        ;;
    *)
        exit 1
        ;;
esac
EOF
cat > "$FAKES/launchctl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "${SBX_LAUNCHCTL_LOG:-/dev/null}"
loaded=${SBX_LAUNCHD_LOADED:-}
label=com.miran.multica-pi-sbx.sandboxd
case "${1:-}" in
    print)
        if [ -n "$loaded" ] && [ -f "$loaded" ]; then
            printf 'gui/%s/%s = { state = running }\n' "$(id -u)" "$label"
            exit 0
        fi
        exit 113
        ;;
    bootstrap)
        plist=${3:-}
        if [ -n "$loaded" ] && [ -f "$loaded" ]; then exit 5; fi
        if [ -z "$plist" ] || [ ! -f "$plist" ]; then
            printf 'Bootstrap failed: plist missing\n' >&2
            exit 5
        fi
        : > "$loaded"
        exit 0
        ;;
    kickstart)
        if [ "${SBX_LAUNCHCTL_KICKSTART_FAIL:-0}" = 1 ]; then
            printf 'kickstart failed\n' >&2
            exit 1
        fi
        if [ -n "${SBX_DAEMON_STATE:-}" ]; then
            printf 'running\n' > "$SBX_DAEMON_STATE"
        fi
        exit 0
        ;;
    bootout)
        if [ -n "$loaded" ]; then rm -f "$loaded"; fi
        exit 0
        ;;
esac
exit 0
EOF
chmod 755 "$FAKES/uname" "$FAKES/setsid" "$FAKES/pgrep" "$FAKES/ps" "$FAKES/env" "$FAKES/launchctl"

PASS=0
FAIL=0
CASE_NAME=
CASE=
RUN_PID=
RUN_STDIN=/dev/null
# The workspace every fixture run belongs to unless a case says otherwise, so the
# suite is hermetic: the real MULTICA_WORKSPACE_ID never reaches a run. The
# project is the one the fake CLI says the fixture's issue belongs to, so the
# marker derivation is exercised by every run that does not override it.
FIXTURE_WORKSPACE=11111111-2222-4333-8444-555555555555
FIXTURE_PROJECT=22222222-3333-4444-8555-666666666666

# The model catalog a pin carries: the two Pi RPC answers the platform's
# discovery probe asks for, escaped as the pin stores them.
PIN_RPC_STATE='{\"id\":\"multica-state\",\"type\":\"response\",\"command\":\"get_state\",\"success\":true,\"data\":{\"model\":{\"provider\":\"deepseek\",\"id\":\"deepseek-flash\"},\"thinkingLevel\":\"medium\"}}'
PIN_RPC_MODELS='{\"id\":\"multica-models\",\"type\":\"response\",\"command\":\"get_available_models\",\"success\":true,\"data\":{\"models\":[{\"id\":\"deepseek-flash\",\"provider\":\"deepseek\",\"reasoning\":true,\"thinkingLevelMap\":{\"minimal\":null,\"low\":\"low\",\"medium\":null,\"high\":\"high\",\"max\":\"max\"}}]}}'

ok() {
    PASS=$((PASS + 1))
    printf 'ok - %s - %s\n' "$CASE_NAME" "$1"
}

not_ok() {
    FAIL=$((FAIL + 1))
    printf 'not ok - %s - %s\n' "$CASE_NAME" "$1"
}

new_case() {
    CASE_NAME=$1
    CASE=$ROOT/$1
    mkdir -p "$CASE/home" "$CASE/bin"
    ln -s "$HERE/fake-sbx" "$CASE/bin/sbx"
    ln -s "$HERE/fake-multica" "$CASE/bin/multica"
    ln -s "$HERE/fake-docker" "$CASE/bin/docker"
    ln -s "$HERE/fake-security" "$CASE/bin/security"
    for fake in uname setsid pgrep ps env launchctl; do
        ln -s "$FAKES/$fake" "$CASE/bin/$fake"
    done
    HOME=$CASE/home
    export HOME
    # The durable temporary root `bootstrap` owns and every `sbx` invocation
    # runs under (spec 0003's tenth amendment). A case that asserts its absence,
    # its creation or its mode removes it first.
    mkdir -p "$HOME/.local/state/sbx/tmp"
    chmod 700 "$HOME/.local/state/sbx/tmp"
    PATH=$CASE/bin:/usr/bin:/bin:/usr/sbin:/sbin
    export PATH
    MULTICA_CLI_PATH=$CASE/bin/multica
    export MULTICA_CLI_PATH
    MULTICA_LOG=$CASE/multica.log
    export MULTICA_LOG
    DOCKER_LOG=$CASE/docker.log
    export DOCKER_LOG
    SBX_TEMPLATE_LIST=$CASE/templates.list
    export SBX_TEMPLATE_LIST
    SBX_DOCKER_IMAGES=$CASE/docker-images.list
    export SBX_DOCKER_IMAGES
    SBX_BUILD_TAG_FILE=$CASE/build-tag
    export SBX_BUILD_TAG_FILE
    SBX_POLICY_RULES=$CASE/policy.rules
    export SBX_POLICY_RULES
    SBX_POLICY_LOG=$CASE/policy.log
    export SBX_POLICY_LOG
    SBX_SETTINGS=$CASE/settings.list
    export SBX_SETTINGS
    SBX_SETTINGS_LOG=$CASE/settings.log
    export SBX_SETTINGS_LOG
    SBX_SETTINGS_LAST=$CASE/settings.last
    export SBX_SETTINGS_LAST
    unset XDG_STATE_HOME XDG_CONFIG_HOME XDG_CACHE_HOME SBX_PROJECT SBX_TICKET MULTICA_TASK_ID
    unset SBX_RUN
    # The seat's entrypoint exports its git identity; fixture runs resolve one
    # from a clean host, never inherit the seat's.
    unset SBX_GIT_NAME SBX_GIT_EMAIL
    unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
    unset MULTICA_TASK_CONFIG_ROOT MULTICA_AGENT_NAME MULTICA_PI_SBX_KEEP
    unset MULTICA_TICKET MULTICA_WORKSPACE_ID MULTICA_PROJECT_ID
    unset SBX_LS_ERROR SBX_CREATE_FAIL SBX_SECRET_FAIL SBX_PREFLIGHT_STATUS SBX_EXEC_STATUS
    unset SBX_DAEMON_STATE SBX_DAEMON_STATUS_ERROR SBX_DAEMON_STATUS_RAW
    unset SBX_DAEMON_START_ERROR SBX_DAEMON_START_STUCK
    unset SBX_LAUNCHD_LOADED SBX_LAUNCHCTL_LOG SBX_LAUNCHCTL_KICKSTART_FAIL
    unset SBX_SETSID_LOG SBX_SETSID_FAIL SBX_FAKE_UNAME
    unset SBX_FAKE_SANDBOXD_PID SBX_FAKE_SANDBOXD_PGID SBX_FAKE_LAUNCHER_PGID
    unset SBX_FAKE_SANDBOXD_ENV SBX_FAKE_PGREP_EMPTY
    unset SBX_FAKE_PS_ERROR SBX_FAKE_PS_EMPTY
    unset SBX_FAKE_SANDBOXD_PGID_EMPTY SBX_FAKE_SANDBOXD_ENV_EMPTY
    unset SBX_START_ENV_LOG MULTICA_TOKEN
    unset MULTICA_RUN_SCOPE
    unset SBX_TOOLCHAIN_FAIL
    unset SBX_ASDF_RESOLVE
    unset SBX_EXEC_SLEEP SBX_RM_FAIL FAKE_IDENTIFIER FAKE_LINKED_IDENTIFIER FAKE_PROJECT_ID
    unset SBX_EXEC_CONSUME SBX_EXEC_STDIN_LOG SBX_HOME_FALLBACK_READ
    unset SBX_IMAGE_DIR SBX_TEMPLATE_TAG SBX_TEMPLATE_DIGEST
    unset SBX_PI_VERSION SBX_PI_MODELS SBX_DOCKER_PLATFORM
    unset SBX_PI_RPC_STATE SBX_PI_RPC_MODELS SBX_PI_RPC_STATUS SBX_RPC_REQUESTS
    unset SBX_BUILD_DIGEST SBX_BUILD_FAIL
    unset SBX_POLICY_ALLOW_FAIL SBX_POLICY_ERROR
    unset SBX_SETTINGS_ERROR SBX_SETTINGS_SET_FAIL SBX_SETTINGS_SET_FAIL_KEY SBX_SETTINGS_EMPTY
    unset SBX_LOGIN_ERROR SBX_LOGIN_MARKER SBX_LOGIN_STDIN
    unset DSH_MODE DSH_STATUS RUN_BIN
    unset FAKE_KEYCHAIN_ACCOUNT FAKE_KEYCHAIN_TOKEN FAKE_KEYCHAIN_LOG
    unset MULTICA_PI_SBX_KEYCHAIN_SERVICE MULTICA_PI_SBX_KEYCHAIN_ACCOUNT
    FAKE_KEYCHAIN_LOG=$CASE/keychain.log
    export FAKE_KEYCHAIN_LOG
    SBX_DAEMON_STATE=$CASE/daemon.state
    printf 'running\n' > "$SBX_DAEMON_STATE"
    SBX_LAUNCHD_LOADED=$CASE/launchd.loaded
    SBX_LAUNCHCTL_LOG=$CASE/launchctl.log
    SBX_SETSID_LOG=$CASE/setsid.log
    export SBX_DAEMON_STATE SBX_LAUNCHD_LOADED SBX_LAUNCHCTL_LOG SBX_SETSID_LOG
    : > "$CASE/launchctl.log"
    : > "$CASE/setsid.log"
    MULTICA_WORKSPACE_ID=$FIXTURE_WORKSPACE
    export MULTICA_WORKSPACE_ID
    FAKE_PROJECT_ID=$FIXTURE_PROJECT
    export FAKE_PROJECT_ID
    : > "$CASE/keychain.log"
    : > "$CASE/sbx.log"
    SBX_ENV_LOG=$CASE/sbx.env
    export SBX_ENV_LOG
    : > "$CASE/sbx.env"
    : > "$CASE/exec.log"
    : > "$CASE/rm.log"
    : > "$CASE/secret.log"
    : > "$CASE/multica.log"
    : > "$CASE/prune.log"
    : > "$CASE/docker.log"
    : > "$CASE/templates.list"
    : > "$CASE/docker-images.list"
    : > "$CASE/build-tag"
    : > "$CASE/sandboxes.list"
    : > "$CASE/policy.rules"
    : > "$CASE/policy.log"
    : > "$CASE/settings.list"
    : > "$CASE/settings.log"
    : > "$CASE/settings.last"
    : > "$CASE/status"
    : > "$CASE/out"
    : > "$CASE/err"
    RUN_STDIN=/dev/null
}

# set_daemon_state writes the state the fake sbx daemon reports: running or
# stopped. A case starts running from new_case; a start transitions it.
set_daemon_state() {
    printf '%s\n' "$1" > "$CASE/daemon.state"
}

write_pin() {
    mkdir -p "$HOME/.local/state/sbx"
    cat > "$HOME/.local/state/sbx/image.json" <<EOF
{
  "image": "sbx-pi:1.6.0-1",
  "digest": "sha256:deadbeef",
  "pi_version": "1.6.0",
  "models": [
    "deepseek/deepseek-v4-flash",
    "deepseek/deepseek-v4"
  ],
  "rpc_state": "$PIN_RPC_STATE",
  "rpc_models": "$PIN_RPC_MODELS",
  "built_at": "2026-11-29T00:00:00Z",
  "platform": "darwin/arm64"
}
EOF
}

# write_pin_without_catalog writes the pin a launcher before the model catalog
# wrote: the discovery probe must refuse it instead of answering without levels.
write_pin_without_catalog() {
    mkdir -p "$HOME/.local/state/sbx"
    cat > "$HOME/.local/state/sbx/image.json" <<'EOF'
{
  "image": "sbx-pi:1.6.0-1",
  "digest": "sha256:deadbeef",
  "pi_version": "1.6.0",
  "models": [
    "deepseek/deepseek-flash"
  ],
  "built_at": "2026-11-29T00:00:00Z",
  "platform": "darwin/arm64"
}
EOF
}

write_layers() {
    mkdir -p "$HOME/.config/multica-sbx/credentials/miran248"
    cat > "$HOME/.config/multica-sbx/global.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
env:
  GLOBAL_FLAG: "one"
EOF
    cat > "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
env:
  REPO_FLAG: "two"
secrets:
  github:
    command: gh auth token
bindings:
  github:
    apiKey:
      domains:
        - api.github.com
EOF
}

# write_workspace_layer ID writes the workspace layer a run merges, carrying one
# workspace fact as environment.
write_workspace_layer() {
    mkdir -p "$HOME/.config/multica-sbx/workspaces"
    cat > "$HOME/.config/multica-sbx/workspaces/$1.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
env:
  CLOUDFLARE_ACCOUNT_ID: "acct-workspace-one"
EOF
    chmod 600 "$HOME/.config/multica-sbx/workspaces/$1.yaml"
}

# write_workspace_sidecar ID writes the mode-0600 sidecar that declares one
# custom proxy service for the workspace: an environment variable, its
# placeholder and the host command that answers the real value.
write_workspace_sidecar() {
    mkdir -p "$HOME/.config/multica-sbx/workspaces"
    cat > "$HOME/.config/multica-sbx/workspaces/$1.secrets.yaml" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    env: CLOUDFLARE_API_TOKEN
    placeholder: sbx-cs-test-one
    command: security find-generic-password -s sbx-cf -w
EOF
    chmod 600 "$HOME/.config/multica-sbx/workspaces/$1.secrets.yaml"
}

# write_project_layer ID writes the project layer a run merges, carrying one
# project fact as environment: the same surface as the workspace layer, one
# level more specific.
write_project_layer() {
    mkdir -p "$HOME/.config/multica-sbx/projects"
    cat > "$HOME/.config/multica-sbx/projects/$1.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
env:
  CLOUDFLARE_ACCOUNT_ID: "acct-project-one"
EOF
    chmod 600 "$HOME/.config/multica-sbx/projects/$1.yaml"
}

# write_project_sidecar ID writes the project's custom-secret sidecar: one
# service the workspace sidecar repeats, so the more specific one wins.
write_project_sidecar() {
    mkdir -p "$HOME/.config/multica-sbx/projects"
    cat > "$HOME/.config/multica-sbx/projects/$1.secrets.yaml" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    env: CLOUDFLARE_API_TOKEN
    placeholder: sbx-cs-project
    command: security find-generic-password -s sbx-project-cf -w
EOF
    chmod 600 "$HOME/.config/multica-sbx/projects/$1.secrets.yaml"
}

# write_repo_sidecar writes the repository-scope sidecar beside the fixture's
# repository layer: the more specific of the two scopes, so it wins a service
# name the workspace sidecar repeats.
write_repo_sidecar() {
    cat > "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.secrets.yaml" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    env: CLOUDFLARE_API_TOKEN
    placeholder: sbx-cs-repo
    command: security find-generic-password -s sbx-repo-cf -w
EOF
    chmod 600 "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.secrets.yaml"
}

# write_env_sidecar ID writes the mode-0600 sidecar the readback's cases resolve:
# one service whose declared placeholder is the value a sandbox would hold, and a
# second whose source is a literal the fixture owns, so a readback that resolved
# rather than reported would print it.
write_env_sidecar() {
    mkdir -p "$HOME/.config/multica-sbx/workspaces"
    cat > "$HOME/.config/multica-sbx/workspaces/$1.secrets.yaml" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    env: CLOUDFLARE_API_TOKEN
    placeholder: sbx-cs-test-one
    command: security find-generic-password -s sbx-cf -w
  grafana:
    host: grafana.example.test
    env: GRAFANA_TOKEN
    placeholder: sbx-cs-grafana
    value: sbx-secret-value-4310
EOF
    chmod 600 "$HOME/.config/multica-sbx/workspaces/$1.secrets.yaml"
}

make_repo() {
    repo=$1
    mkdir -p "$repo/.multica"
    cat > "$repo/.multica/daemon_task_context.json" <<'EOF'
{"managed_by":"multica-daemon-task","issue_id":"01a2294e-356d-7b73-9258-85053846ccbf"}
EOF
    printf 'schemaVersion: "1"\nname: fixture\n' > "$repo/AGENTS.md"
    git -C "$repo" init -q 2>/dev/null
    git -C "$repo" remote add origin https://github.com/miran248/multica-sandbox.git
}

# make_fixture_repo commits the tiny repository a fixture cache is filled from,
# under an identity the fixture owns rather than the host's.
make_fixture_repo() {
    make_repo "$1"
    git -C "$1" config user.name "Fixture"
    git -C "$1" config user.email "fixture@example.test"
    git -C "$1" add -A
    git -C "$1" commit -qm "the fixture's first commit"
}

# make_daemon_checkout creates the shape the daemon hands a run: a bare cache
# holding a branch and the repository's own origin, plus the linked worktree
# `git worktree add` makes, whose .git is a one-line pointer into that cache
# (MIR-470, ADR 0007). Git runs for real against it, so what the assertions read
# is Git's answer rather than a stub's.
make_daemon_checkout() {
    mdc_source=$1
    mdc_cache=$2
    mdc_worktree=$3
    mdc_branch=${4:-agent/implementer/abcd1234}
    git init -q --bare "$mdc_cache" || return 1
    git -C "$mdc_cache" config remote.origin.url https://github.com/miran248/multica-sandbox.git
    git -C "$mdc_cache" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
    git -C "$mdc_source" push -q "$mdc_cache" "HEAD:refs/heads/$mdc_branch" || return 1
    git -C "$mdc_cache" symbolic-ref HEAD "refs/heads/$mdc_branch" || return 1
    git -C "$mdc_cache" worktree add -q "$mdc_worktree" "$mdc_branch" || return 1
}

# assert_checkout_local asserts the workdir's Git directory resolves inside the
# workdir, which is the contract's first clause, and that no staging directory
# was left beside it.
assert_checkout_local() {
    acl_dir=$1
    if [ -d "$acl_dir/.git" ]; then
        ok "$acl_dir/.git is a Git directory"
    else
        not_ok "$acl_dir/.git is not a Git directory"
        return
    fi
    acl_gitdir=$(git -C "$acl_dir" rev-parse --git-dir 2>/dev/null)
    if [ "$acl_gitdir" = ".git" ]; then
        ok "rev-parse --git-dir answers .git"
    else
        not_ok "rev-parse --git-dir answers [$acl_gitdir] (want [.git])"
    fi
    if [ -z "$(find "$acl_dir" -maxdepth 1 -name .git.sbx-new 2>/dev/null)" ]; then
        ok "no staging directory is left beside the pointer"
    else
        not_ok "a staging directory is left beside the pointer"
    fi
}

# assert_overlay_readonly asserts the run overlay mounts <path> exactly once and
# read-only -- the one row the mount set gained, in the only form it may take.
assert_overlay_readonly() {
    aor_path=$1
    aor_count=$(grep -c -F -e "  - path: \"$aor_path\"" "$CASE/overlay.yaml")
    if [ "$aor_count" = "1" ]; then
        ok "overlay mounts $aor_path exactly once"
    else
        not_ok "overlay mounts $aor_path $aor_count times (want 1)"
        return
    fi
    aor_block=$(awk -v head="  - path: \"$aor_path\"" '
        $0 == head { inblock = 1; print; next }
        inblock {
            if ($0 ~ /^  - path:/) exit
            print
        }
    ' "$CASE/overlay.yaml")
    case "$aor_block" in
        *"readOnly: true"*) ok "overlay mounts $aor_path read-only" ;;
        *) not_ok "overlay mount $aor_path is not read-only: $aor_block" ;;
    esac
}

# assert_overlay_unmounted asserts the overlay mounts <path> nowhere: a broader
# scope's credential directory that a more specific scope's displaces.
assert_overlay_unmounted() {
    aou_count=$(grep -c -F -e "  - path: \"$1\"" "$CASE/overlay.yaml")
    if [ "$aou_count" = "0" ]; then
        ok "overlay mounts no $1"
    else
        not_ok "overlay mounts $1 $aou_count times (want 0)"
    fi
}

# assert_status_clean asserts the checkout reads clean at the branch and its
# carried upstream: the tracked form is the one difference from the line the
# daemon's own linked worktree printed before the conversion.
assert_status_clean() {
    asc_dir=$1
    asc_branch=$2
    asc_got=$(git -C "$asc_dir" status --short --branch 2>&1)
    asc_want="## $asc_branch...origin/$asc_branch"
    if [ "$asc_got" = "$asc_want" ]; then
        ok "status reads \"$asc_want\" and nothing changed"
    else
        not_ok "status (want [$asc_want], got [$asc_got])"
    fi
}

# assert_sbx_tmpdir asserts every `sbx` invocation the launcher made carried
# the durable root as TMPDIR, read from the fake's per-invocation record so the
# daemon status probe and any start are asserted the same way the run's own
# calls are.
assert_sbx_tmpdir() {
    ast_want=${1:-$HOME/.local/state/sbx/tmp}
    if [ ! -s "$CASE/sbx.env" ]; then
        not_ok "no sbx invocation recorded the environment it was handed"
        return
    fi
    ast_stray=$(grep -v -e "^TMPDIR=$ast_want " "$CASE/sbx.env")
    if [ -z "$ast_stray" ]; then
        ok "every sbx invocation carries TMPDIR=$ast_want"
    else
        not_ok "sbx invocations without TMPDIR=$ast_want: $(printf '%s' "$ast_stray" | head -n 3 | tr '\n' ' ')"
    fi
}

# assert_scratch_under_root asserts an invocation saw one of the launcher's own
# scratch files inside <root>: its mktemp ran under the exported TMPDIR, not the
# directory the run inherited.
assert_scratch_under_root() {
    asr_root=${1:-$HOME/.local/state/sbx/tmp}
    if grep -q -e "^TMPDIR=$asr_root scratch=$asr_root/multica-pi-sbx\." "$CASE/sbx.env"; then
        ok "the launcher's scratch file is created under $asr_root"
    else
        not_ok "no sbx invocation saw a scratch file under $asr_root: $(head -n 3 "$CASE/sbx.env")"
    fi
}

# assert_scratch_removed asserts the launcher left none of its own scratch files
# in <root>: the root outlives the run, what a run writes in it does not.
assert_scratch_removed() {
    asrr_root=${1:-$HOME/.local/state/sbx/tmp}
    asrr_left=$(find "$asrr_root" -maxdepth 1 -name 'multica-pi-sbx.*' 2>/dev/null)
    if [ -z "$asrr_left" ]; then
        ok "no scratch file is left in $asrr_root"
    else
        not_ok "scratch files left in $asrr_root: $asrr_left"
    fi
}

# assert_no_per_task_root asserts the durable root is still exactly the one
# directory bootstrap wrote: a run creates no root of its own under it and
# removes neither it nor anything in it.
assert_no_per_task_root() {
    anp_root=${1:-$HOME/.local/state/sbx/tmp}
    if [ ! -d "$anp_root" ]; then
        not_ok "the durable root $anp_root is gone"
        return
    fi
    anp_left=$(find "$anp_root" -mindepth 1 2>/dev/null)
    if [ -z "$anp_left" ]; then
        ok "the run created no directory under $anp_root"
    else
        not_ok "the run left entries under $anp_root: $anp_left"
    fi
}

run_in() {
    run_dir=$1
    shift
    : > "$CASE/sbx.log"
    : > "$CASE/exec.log"
    : > "$CASE/rm.log"
    : > "$CASE/secret.log"
    : > "$CASE/multica.log"
    : > "$CASE/prune.log"
    : > "$CASE/docker.log"
    : > "$CASE/policy.log"
    : > "$CASE/settings.log"
    : > "$CASE/settings.last"
    : > "$CASE/out"
    : > "$CASE/err"
    : > "$CASE/sbx.env"
    : > "$CASE/start.env"
    : > "$CASE/launchctl.log"
    : > "$CASE/setsid.log"
    rm -f "$CASE/overlay.yaml"
    (
        cd "$run_dir" || exit 99
        SBX_LOG="$CASE/sbx.log" \
        SBX_ENV_LOG="$CASE/sbx.env" \
        SBX_EXEC_LOG="$CASE/exec.log" \
        SBX_RM_LOG="$CASE/rm.log" \
        SBX_PRUNE_LOG="$CASE/prune.log" \
        SBX_SECRET_LOG="$CASE/secret.log" \
        SBX_LIST="$CASE/sandboxes.list" \
        SBX_CAPTURE="$CASE/overlay.yaml" \
        SBX_POLICY_RULES="$CASE/policy.rules" \
        SBX_POLICY_LOG="$CASE/policy.log" \
        SBX_POLICY_ALLOW_FAIL="${SBX_POLICY_ALLOW_FAIL:-0}" \
        SBX_POLICY_ERROR="${SBX_POLICY_ERROR:-}" \
        SBX_SETTINGS="$CASE/settings.list" \
        SBX_SETTINGS_LOG="$CASE/settings.log" \
        SBX_SETTINGS_LAST="$CASE/settings.last" \
        SBX_SETTINGS_ERROR="${SBX_SETTINGS_ERROR:-}" \
        SBX_SETTINGS_EMPTY="${SBX_SETTINGS_EMPTY:-}" \
        SBX_SETTINGS_SET_FAIL="${SBX_SETTINGS_SET_FAIL:-0}" \
        SBX_SETTINGS_SET_FAIL_KEY="${SBX_SETTINGS_SET_FAIL_KEY:-}" \
        SBX_LS_ERROR="${SBX_LS_ERROR:-}" \
        MULTICA_RUN_SCOPE="${MULTICA_RUN_SCOPE:-}" \
        SBX_DAEMON_STATE="${SBX_DAEMON_STATE:-$CASE/daemon.state}" \
        SBX_DAEMON_STATUS_ERROR="${SBX_DAEMON_STATUS_ERROR:-}" \
        SBX_DAEMON_STATUS_RAW="${SBX_DAEMON_STATUS_RAW:-}" \
        SBX_DAEMON_START_ERROR="${SBX_DAEMON_START_ERROR:-}" \
        SBX_DAEMON_START_STUCK="${SBX_DAEMON_START_STUCK:-0}" \
        SBX_LAUNCHD_LOADED="${SBX_LAUNCHD_LOADED:-$CASE/launchd.loaded}" \
        SBX_LAUNCHCTL_LOG="${SBX_LAUNCHCTL_LOG:-$CASE/launchctl.log}" \
        SBX_LAUNCHCTL_KICKSTART_FAIL="${SBX_LAUNCHCTL_KICKSTART_FAIL:-0}" \
        SBX_SETSID_LOG="${SBX_SETSID_LOG:-$CASE/setsid.log}" \
        SBX_SETSID_FAIL="${SBX_SETSID_FAIL:-0}" \
        SBX_FAKE_UNAME="${SBX_FAKE_UNAME:-}" \
        SBX_FAKE_SANDBOXD_PID="${SBX_FAKE_SANDBOXD_PID:-424242}" \
        SBX_FAKE_SANDBOXD_PGID="${SBX_FAKE_SANDBOXD_PGID:-1}" \
        SBX_FAKE_LAUNCHER_PGID="${SBX_FAKE_LAUNCHER_PGID:-77777}" \
        SBX_FAKE_SANDBOXD_ENV="${SBX_FAKE_SANDBOXD_ENV:-}" \
        SBX_FAKE_SANDBOXD_PGID_EMPTY="${SBX_FAKE_SANDBOXD_PGID_EMPTY:-0}" \
        SBX_FAKE_SANDBOXD_ENV_EMPTY="${SBX_FAKE_SANDBOXD_ENV_EMPTY:-0}" \
        SBX_FAKE_PGREP_EMPTY="${SBX_FAKE_PGREP_EMPTY:-0}" \
        SBX_FAKE_PS_ERROR="${SBX_FAKE_PS_ERROR:-0}" \
        SBX_FAKE_PS_EMPTY="${SBX_FAKE_PS_EMPTY:-0}" \
        SBX_START_ENV_LOG="$CASE/start.env" \
        MULTICA_TOKEN="${MULTICA_TOKEN:-}" \
        SBX_CREATE_FAIL="${SBX_CREATE_FAIL:-0}" \
        SBX_SECRET_FAIL="${SBX_SECRET_FAIL:-0}" \
        SBX_PREFLIGHT_STATUS="${SBX_PREFLIGHT_STATUS:-0}" \
        SBX_EXEC_STATUS="${SBX_EXEC_STATUS:-0}" \
        SBX_TOOLCHAIN_FAIL="${SBX_TOOLCHAIN_FAIL:-}" \
        SBX_ASDF_RESOLVE="${SBX_ASDF_RESOLVE:-}" \
        SBX_EXEC_SLEEP="${SBX_EXEC_SLEEP:-0}" \
        SBX_EXEC_CONSUME="${SBX_EXEC_CONSUME:-0}" \
        SBX_EXEC_STDIN_LOG="${SBX_EXEC_STDIN_LOG:-}" \
        SBX_HOME_FALLBACK_READ="${SBX_HOME_FALLBACK_READ:-}" \
        SBX_RM_FAIL="${SBX_RM_FAIL:-0}" \
        MULTICA_PI_SBX_KEEP="${MULTICA_PI_SBX_KEEP:-0}" \
        SBX_IMAGE_DIR="${SBX_IMAGE_DIR:-}" \
        SBX_TEMPLATE_TAG="${SBX_TEMPLATE_TAG:-}" \
        SBX_TEMPLATE_DIGEST="${SBX_TEMPLATE_DIGEST:-}" \
        SBX_PI_VERSION="${SBX_PI_VERSION:-}" \
        SBX_PI_MODELS="${SBX_PI_MODELS:-}" \
        SBX_PI_RPC_STATE="${SBX_PI_RPC_STATE:-}" \
        SBX_PI_RPC_MODELS="${SBX_PI_RPC_MODELS:-}" \
        SBX_PI_RPC_STATUS="${SBX_PI_RPC_STATUS:-0}" \
        SBX_RPC_REQUESTS="${SBX_RPC_REQUESTS:-}" \
        SBX_DOCKER_PLATFORM="${SBX_DOCKER_PLATFORM:-}" \
        SBX_BUILD_DIGEST="${SBX_BUILD_DIGEST:-}" \
        SBX_BUILD_FAIL="${SBX_BUILD_FAIL:-0}" \
            "${RUN_BIN:-$LAUNCHER}" "$@" > "$CASE/out" 2> "$CASE/err" < "$RUN_STDIN"
    )
    printf '%s' "$?" > "$CASE/status"
}

# run_wrapper runs the installed wrapper from DIR with ARGS, the way the daemon
# starts the seat: the wrapper takes no flags of its own, so every argument
# belongs to the harness. The status is the child's -- a harness that dies on a
# signal leaves 128 + the number -- and the subshell's own notice of that death
# is discarded because it is the suite's, not the wrapper's.
run_wrapper() {
    rw_dir=$1
    shift
    : > "$CASE/out"
    : > "$CASE/err"
    rm -f "$CASE/dsh.env" "$CASE/dsh.args"
    (
        cd "$rw_dir" || exit 99
        DSH_ENV=$CASE/dsh.env DSH_ARGS=$CASE/dsh.args \
            "$HOME/bin/multica-dsh" "$@" > "$CASE/out" 2> "$CASE/err" < /dev/null
        printf '%s' "$?" > "$CASE/status"
    ) 2>/dev/null
}

# install_wrapper puts the wrapper where the profile names it, with the launcher
# beside it and a fixture harness that records the environment and the arguments
# it received: the wrapper's whole contract is the child's view.
install_wrapper() {
    mkdir -p "$HOME/bin"
    cp "$WRAPPER" "$HOME/bin/multica-dsh"
    chmod 755 "$HOME/bin/multica-dsh"
    ln -sf "$LAUNCHER" "$HOME/bin/multica-pi-sbx"
    cat > "$HOME/bin/dsh" <<'EOF'
#!/bin/sh
env > "$DSH_ENV"
: > "$DSH_ARGS"
for arg in "$@"; do printf '%s\n' "$arg" >> "$DSH_ARGS"; done
case "${DSH_MODE:-}" in
    signal) kill -TERM $$ ;;
esac
exit "${DSH_STATUS:-0}"
EOF
    chmod 755 "$HOME/bin/dsh"
}

run_signal() {
    run_dir=$1
    shift
    : > "$CASE/sbx.log"
    : > "$CASE/exec.log"
    : > "$CASE/rm.log"
    : > "$CASE/secret.log"
    : > "$CASE/err"
    (
        cd "$run_dir" || exit 99
        export SBX_LOG="$CASE/sbx.log"
        export SBX_ENV_LOG="$CASE/sbx.env"
        export SBX_EXEC_LOG="$CASE/exec.log"
        export SBX_RM_LOG="$CASE/rm.log"
        export SBX_SECRET_LOG="$CASE/secret.log"
        export SBX_LIST="$CASE/sandboxes.list"
        export SBX_EXEC_SLEEP="${SBX_EXEC_SLEEP:-2}"
        exec "$LAUNCHER" "$@" > "$CASE/out" 2> "$CASE/err" < /dev/null
    ) &
    RUN_PID=$!
}

status_of() {
    cat "$CASE/status" 2>/dev/null || printf 'missing'
}

assert_status() {
    got=$(status_of)
    if [ "$got" = "$1" ]; then
        ok "exit $1"
    else
        not_ok "exit (want $1, got $got)"
    fi
}

assert_out_eq() {
    got=$(cat "$CASE/out")
    if [ "$got" = "$1" ]; then
        ok "stdout is $1"
    else
        not_ok "stdout (want [$1], got [$got])"
    fi
}

# assert_out_is compares stdout with the exact rendering in FILE, so a
# rendering's order, its omissions and its line count are assertions rather
# than a set a reader has to reconstruct.
assert_out_is() {
    if diff -u "$1" "$CASE/out" > "$CASE/diff"; then
        ok "stdout is exactly $(basename "$1")"
    else
        not_ok "stdout differs from $(basename "$1"): $(cat "$CASE/diff")"
    fi
}

assert_out_contains() {
    if grep -Fq -e "$1" "$CASE/out"; then
        ok "stdout contains $1"
    else
        not_ok "stdout missing [$1]: $(cat "$CASE/out")"
    fi
}

assert_err_contains() {
    if grep -Fq -e "$1" "$CASE/err"; then
        ok "stderr contains $1"
    else
        not_ok "stderr missing [$1]: $(cat "$CASE/err")"
    fi
}

# assert_report asserts one report line by its tag and its payload, without
# pinning report()'s `%-7s` padding: the tag is the text between the brackets
# with its spaces removed, so widening the column is not a test failure.
assert_report() {
    if TAG="$1" PAYLOAD="$2" awk '
        $0 ~ /^\[/ {
            i = index($0, "] ")
            if (i == 0) next
            tag = substr($0, 2, i - 2)
            gsub(/ /, "", tag)
            if (tag == ENVIRON["TAG"] && substr($0, i + 2) == ENVIRON["PAYLOAD"]) found = 1
        }
        END { exit found ? 0 : 1 }
    ' "$CASE/out"; then
        ok "report [$1] $2"
    else
        not_ok "report missing [$1] $2: $(cat "$CASE/out")"
    fi
}

assert_out_not_contains() {
    if grep -Fq -e "$1" "$CASE/out"; then
        not_ok "stdout has [$1]: $(cat "$CASE/out")"
    else
        ok "stdout lacks $1"
    fi
}

assert_err_not_contains() {
    if grep -Fq -e "$1" "$CASE/err"; then
        not_ok "stderr has [$1]: $(cat "$CASE/err")"
    else
        ok "stderr lacks $1"
    fi
}

# assert_output_ascii reads the case's combined output as bytes: LC_ALL=C makes
# the trim a byte check, so a UTF-8 glyph fails whatever the host locale is.
assert_output_ascii() {
    stray=$(LC_ALL=C cat "$CASE/out" "$CASE/err" | LC_ALL=C tr -d '\000-\177')
    if [ -z "$stray" ]; then
        ok "output is ASCII"
    else
        not_ok "output has non-ASCII bytes: $(printf '%s' "$stray" | LC_ALL=C od -An -tx1 | tr -d '\n')"
    fi
}

assert_file_exists() {
    if [ -f "$1" ]; then
        ok "exists $1"
    else
        not_ok "missing $1"
    fi
}

assert_dir_exists() {
    if [ -d "$1" ]; then
        ok "exists $1"
    else
        not_ok "missing $1"
    fi
}

assert_file_absent() {
    if [ -e "$1" ]; then
        not_ok "still present $1"
    else
        ok "absent $1"
    fi
}

assert_file_empty() {
    if [ -s "$1" ]; then
        not_ok "$1 is not empty"
    else
        ok "$1 is empty"
    fi
}

assert_file_contains() {
    if grep -Fq -e "$2" "$1" 2>/dev/null; then
        ok "$1 contains $2"
    else
        not_ok "$1 missing [$2]"
    fi
}

assert_file_not_contains() {
    if grep -Fq -e "$2" "$1" 2>/dev/null; then
        not_ok "$1 has [$2]"
    else
        ok "$1 lacks [$2]"
    fi
}

assert_sbx_contains() {
    if grep -Fq -e "$1" "$CASE/sbx.log"; then
        ok "sbx: $1"
    else
        not_ok "sbx log missing [$1]: $(cat "$CASE/sbx.log")"
    fi
}

assert_sbx_not_contains() {
    if grep -Fq -e "$1" "$CASE/sbx.log"; then
        not_ok "sbx log has [$1]"
    else
        ok "sbx log lacks [$1]"
    fi
}

assert_exec_contains() {
    if grep -Fq -e "$1" "$CASE/exec.log"; then
        ok "exec: $1"
    else
        not_ok "exec log missing [$1]: $(cat "$CASE/exec.log")"
    fi
}

assert_exec_not_contains() {
    if grep -Fq -e "$1" "$CASE/exec.log"; then
        not_ok "exec log has [$1]"
    else
        ok "exec log lacks [$1]"
    fi
}

# assert_exec_at asserts one exec line both places its command at <dir> with
# `-w` and runs the command named: the placement and the command are one
# invocation, so neither can be satisfied by two different ones.
assert_exec_at() {
    if grep -F -e "-w $1 " "$CASE/exec.log" | grep -Fq -e "$2"; then
        ok "exec at $1: $2"
    else
        not_ok "no exec at $1 runs [$2]: $(cat "$CASE/exec.log")"
    fi
}

# assert_exec_order passes only when every argument appears on a later exec-log
# line than the argument before it.
assert_exec_order() {
    prev=0
    for want in "$@"; do
        line=$(grep -F -n -e "$want" "$CASE/exec.log" | head -n 1)
        n=${line%%:*}
        if [ -z "$n" ]; then
            not_ok "exec log missing [$want]"
            return
        fi
        if [ "$n" -le "$prev" ]; then
            not_ok "exec order: [$want] does not follow the step before it"
            return
        fi
        prev=$n
    done
    ok "exec order: $*"
}

# assert_out_order passes only when every string appears on a later stdout line
# than the string before it.
assert_out_order() {
    prev=0
    for want in "$@"; do
        line=$(grep -F -n -e "$want" "$CASE/out" | head -n 1)
        n=${line%%:*}
        if [ -z "$n" ]; then
            not_ok "stdout missing [$want]"
            return
        fi
        if [ "$n" -le "$prev" ]; then
            not_ok "stdout order: [$want] does not follow the line before it"
            return
        fi
        prev=$n
    done
    ok "stdout order: $*"
}

# assert_overlay_mount asserts the run overlay mounts <path> at <target>,
# read-write.
assert_overlay_mount() {
    block=$(awk -v head="  - path: \"$1\"" '
        $0 == head { inblock = 1; print; next }
        inblock {
            if ($0 ~ /^  - path:/) exit
            print
        }
    ' "$CASE/overlay.yaml")
    case "$block" in
        *"target: \"$2\""*) ;;
        *)
            not_ok "overlay mount $1 has no target $2: $block"
            return
            ;;
    esac
    case "$block" in
        *"readOnly: false"*) ok "overlay mounts $1 at $2 read-write" ;;
        *) not_ok "overlay mount $1 at $2 is not read-write: $block" ;;
    esac
}

# assert_overlay_workspace_mount asserts <path> is the overlay's workspace and
# is bind-mounted read-write at its identical absolute path: its mount row has
# no target override.
assert_overlay_workspace_mount() {
    awm_path=$1
    if grep -Fq -e "workspace: \"$awm_path\"" "$CASE/overlay.yaml"; then
        ok "overlay sets the workspace to $awm_path"
    else
        not_ok "overlay workspace is not $awm_path"
    fi
    awm_block=$(awk -v head="  - path: \"$awm_path\"" '
        $0 == head { inblock = 1; print; next }
        inblock {
            if ($0 ~ /^  - path:/) exit
            print
        }
    ' "$CASE/overlay.yaml")
    case "$awm_block" in
        *"target: "*)
            not_ok "workdir mount $awm_path has a target override: $awm_block"
            return
            ;;
    esac
    case "$awm_block" in
        *"readOnly: false"*)
            ok "overlay mounts the workdir $awm_path read-write at its identical absolute path"
            ;;
        *)
            not_ok "workdir mount $awm_path is not read-write: $awm_block"
            ;;
    esac
}

file_mode() {
    if stat -c '%a' "$1" >/dev/null 2>&1; then
        stat -c '%a' "$1"
    else
        stat -f '%Lp' "$1"
    fi
}

assert_mode() {
    got=$(file_mode "$1" 2>/dev/null || printf 'missing')
    if [ "$got" = "$2" ]; then
        ok "mode $2"
    else
        not_ok "mode (want $2, got $got)"
    fi
}

assert_create_order() {
    line=$(grep -F -e 'env create' "$CASE/sbx.log" | head -n 1)
    case "$line" in
        *global.yaml*multica-sandbox.yaml*runs/"$1"/sbxenv.yaml)
            ok "the three layers are passed in merge order"
            ;;
        *)
            not_ok "create order: $line"
            ;;
    esac
}

# create_layers prints the layer files `env create` handed sbx, in the order it
# handed them.
create_layers() {
    cl_line=$(grep -F -e 'env create' "$CASE/sbx.log" | head -n 1)
    cl_line=${cl_line#*--force }
    printf '%s' "$cl_line"
}

# exec_layers prints the layer files the run's own `env exec` handed sbx, in the
# order it handed them: the same merge order the create received.
exec_layers() {
    el_line=$(grep -F -e ' -- pi' "$CASE/exec.log" | head -n 1)
    el_line=${el_line#*--name }
    el_line=${el_line#* }
    # The session's directory is placed with `-w` and is no layer: it is read out
    # before the merge order is compared (spec 0008, D1).
    case "$el_line" in
        '-w '*)
            el_line=${el_line#-w }
            el_line=${el_line#* }
            ;;
    esac
    el_line=${el_line%% -- pi*}
    printf '%s' "$el_line"
}

# assert_create_layer_order asserts `env create` received exactly the layers
# given, in that order: the scope list is the merge order whatever scopes this
# run resolved.
assert_create_layer_order() {
    aclo_want="$*"
    aclo_got=$(create_layers)
    if [ "$aclo_got" = "$aclo_want" ]; then
        ok "env create passes the layers in merge order"
    else
        not_ok "create layers (want [$aclo_want], got [$aclo_got])"
    fi
}

# assert_exec_layer_order asserts `env exec` received exactly the layers given,
# in that order: a layer is prepended in reverse so the direction cannot invert
# the merge.
assert_exec_layer_order() {
    aelo_want="$*"
    aelo_got=$(exec_layers)
    if [ "$aelo_got" = "$aelo_want" ]; then
        ok "env exec passes the layers in merge order"
    else
        not_ok "exec layers (want [$aelo_want], got [$aelo_got])"
    fi
}

# assert_sbx_order passes only when every argument appears on a later line of
# the fake's invocation log than the argument before it. The log holds every
# verb, so it is the run's timeline.
assert_sbx_order() {
    prev=0
    for want in "$@"; do
        line=$(grep -F -n -e "$want" "$CASE/sbx.log" | head -n 1)
        n=${line%%:*}
        if [ -z "$n" ]; then
            not_ok "sbx log missing [$want]"
            return
        fi
        if [ "$n" -le "$prev" ]; then
            not_ok "sbx order: [$want] does not follow the step before it"
            return
        fi
        prev=$n
    done
    ok "sbx order: $*"
}

# assert_sbx_first asserts the first `sbx` invocation in this run's log: the
# daemon ensure's `daemon status --json` probe.
assert_sbx_first() {
    asf_first=$(head -n 1 "$CASE/sbx.log")
    if [ "$asf_first" = "$1" ]; then
        ok "first sbx call is [$1]"
    else
        not_ok "first sbx call (want [$1], got [$asf_first])"
    fi
}

# assert_no_daemon_lifecycle asserts no ensuring command started, stopped,
# restarted, booted out or kickstarted the shared daemon.
assert_no_daemon_lifecycle() {
    if grep -Eq 'daemon (start|stop|restart)' "$CASE/sbx.log"; then
        not_ok "sbx log has a daemon lifecycle call: $(grep -E 'daemon (start|stop|restart)' "$CASE/sbx.log")"
    else
        ok "sbx log has no daemon start, stop or restart"
    fi
    if [ -s "$CASE/setsid.log" ]; then
        not_ok "setsid was invoked: $(cat "$CASE/setsid.log")"
    else
        ok "setsid was not invoked"
    fi
    if grep -Fq -e 'bootout' "$CASE/launchctl.log" 2>/dev/null; then
        not_ok "launchctl bootout was invoked"
    else
        ok "launchctl bootout was not invoked"
    fi
    if grep -Fq -e 'kickstart' "$CASE/launchctl.log" 2>/dev/null; then
        not_ok "launchctl kickstart was invoked: $(grep -F 'kickstart' "$CASE/launchctl.log")"
    else
        ok "launchctl kickstart was not invoked"
    fi
}

# assert_sbx_start_clean_env asserts the one OS-supervised start invocation
# ran under setsid with a scrubbed host environment: durable TMPDIR, no
# MULTICA_* variable (MULTICA_RUN_SCOPE and MULTICA_TOKEN included), and only
# the host allowlist HOME, TMPDIR, PATH and any set XDG_*.
assert_sbx_start_clean_env() {
    asce_root=$1
    asce_count=$(grep -c -F -e ' cmd=daemon start' "$CASE/sbx.env")
    asce_line=$(grep -F -e ' cmd=daemon start' "$CASE/sbx.env" | head -n 1)
    if [ "$asce_count" = "1" ] \
        && printf '%s' "$asce_line" | grep -Fq -e "TMPDIR=$asce_root " \
        && printf '%s' "$asce_line" | grep -Fq -e 'scope=<unset> token=<unset>'; then
        ok "the daemon start ran with MULTICA_RUN_SCOPE and MULTICA_TOKEN absent and TMPDIR=$asce_root"
    else
        not_ok "the daemon start environment is not clean: $(cat "$CASE/sbx.env")"
    fi
    if grep -Fq 'env -i ' "$CASE/setsid.log" \
        && grep -Fq "TMPDIR=$asce_root" "$CASE/setsid.log" \
        && grep -Fq 'sbx daemon start --detach' "$CASE/setsid.log" \
        && ! grep -Eq 'MULTICA_[A-Za-z0-9_]*=' "$CASE/setsid.log"; then
        ok "the daemon start ran under setsid with a scrubbed host environment"
    else
        not_ok "the setsid start command is not scrubbed: $(cat "$CASE/setsid.log")"
    fi
    if [ -s "$CASE/start.env" ] \
        && grep -Fq "HOME=$HOME" "$CASE/start.env" \
        && grep -Fq "TMPDIR=$asce_root" "$CASE/start.env" \
        && grep -Eq '^PATH=' "$CASE/start.env" \
        && ! grep -Evq '^(HOME|TMPDIR|PATH|XDG_[A-Za-z0-9_]*)=' "$CASE/start.env"; then
        ok "the daemon start environment carries only host allowlist variables"
    else
        not_ok "the daemon start environment allowlist is wrong: $(cat "$CASE/start.env" 2>/dev/null)"
    fi
}

# ---------------------------------------------------------------- cases ----

case_probes() {
    new_case probes
    write_pin
    run_in "$HOME" --version
    assert_status 0
    assert_out_eq "1.6.0"
    assert_file_empty "$CASE/sbx.log"

    run_in "$HOME" --probe
    assert_status 0
    assert_out_eq "1.6.0"

    run_in "$HOME" --list-models
    assert_status 0
    assert_out_contains "deepseek/deepseek-v4-flash"
    assert_out_contains "deepseek/deepseek-v4"

    cat > "$HOME/.local/state/sbx/image.json" <<'EOF'
{"image":"sbx-pi:1.6.0-1","digest":"sha256:deadbeef","pi_version":"1.6.0","models":["one/model","two/model"]}
EOF
    run_in "$HOME" --list-models
    assert_status 0
    assert_out_contains "one/model"
    assert_out_contains "two/model"
}

case_missing_pin() {
    new_case missing_pin
    run_in "$HOME" --version
    assert_status 1
    assert_err_contains "image build"
}

case_run() {
    new_case run
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 0
    # The run key is the id's tail, not its timestamp prefix.
    assert_sbx_contains "env create --name sbx-multica-sandbox-mir-334-00001111 --force"
    assert_create_order sbx-multica-sandbox-mir-334-00001111
    assert_sbx_contains "env exec -i --name sbx-multica-sandbox-mir-334-00001111"
    assert_sbx_not_contains "rm --force sbx-multica-sandbox-mir-334-00001111"
    assert_err_contains "keeping sandbox sbx-multica-sandbox-mir-334-00001111"
    assert_file_exists "$CASE/overlay.yaml"
    assert_file_contains "$CASE/overlay.yaml" 'name: "sbx-multica-sandbox-mir-334-00001111"'
    repo_real=$(cd "$HOME/work/repo" && pwd -P)
    assert_file_contains "$CASE/overlay.yaml" "workspace: \"$repo_real\""
    assert_file_contains "$CASE/overlay.yaml" 'template: "sha256:deadbeef"'
    assert_file_contains "$CASE/overlay.yaml" 'pullPolicy: never'
    assert_file_contains "$CASE/overlay.yaml" "MULTICA_TASK_ID"
    assert_file_contains "$CASE/overlay.yaml" 'MULTICA_CLI_PATH: "/usr/local/bin/multica"'
    assert_file_contains "$CASE/overlay.yaml" 'MULTICA_TICKET: "mir-334"'
    assert_file_contains "$CASE/overlay.yaml" 'MULTICA_REPO_CHECKOUT_MODE: "isolated"'
    mode_rows=$(grep -c 'MULTICA_REPO_CHECKOUT_MODE:' "$CASE/overlay.yaml")
    if [ "$mode_rows" = "1" ]; then
        ok "the checkout mode is emitted exactly once"
    else
        not_ok "the checkout mode is emitted $mode_rows times (want 1)"
    fi
    assert_file_contains "$CASE/overlay.yaml" "SBX_AGENT_DIR"
    assert_file_contains "$CASE/overlay.yaml" "SBX_IMAGE_DIGEST"
    assert_file_contains "$CASE/overlay.yaml" "secrets:"
    assert_file_contains "$CASE/overlay.yaml" "bindings:"
    assert_file_contains "$CASE/overlay.yaml" "github:"
    assert_dir_exists "$HOME/.local/state/sbx/agents/general"
    # The record and the run overlay are keyed by the sandbox name, and the
    # record keeps the full task id beside the shortened run key.
    run_record=$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-00001111
    assert_file_exists "$run_record.json"
    assert_file_contains "$run_record.json" '"name":"sbx-multica-sandbox-mir-334-00001111"'
    assert_file_contains "$run_record.json" '"task_id":"abcd1234-0000-1111"'
    assert_file_exists "$run_record/sbxenv.yaml"
    assert_mode "$run_record/sbxenv.yaml" 600

    MULTICA_TASK_ID=abcd1234-0000-1111 run_in "$HOME/work/repo"
    assert_status 0
    assert_err_contains "removing the orphan sandbox sbx-multica-sandbox-mir-334-00001111"
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-00001111"
    assert_file_absent "$run_record.json"
    assert_file_absent "$run_record/sbxenv.yaml"
}

case_git_identity() {
    # The run's git identity is the account's, resolved by the launcher: a
    # sandbox has none of its own, so a run that invents one puts a different
    # author on every commit -- `planner <planner@local>`, `Multica Release
    # <release@multica.ai>`, `agent@sbx-workdir-...`, or a hard `Committer
    # identity unknown`. The precedence is the profile's git fields, then the
    # host's global git config, then the profile's name and address.
    new_case git_identity_explicit
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_RUN=00000001 SBX_GIT_NAME="Explicit Name" \
    SBX_GIT_EMAIL="explicit@example.test" \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'SBX_GIT_NAME: "Explicit Name"'
    assert_file_contains "$CASE/overlay.yaml" 'SBX_GIT_EMAIL: "explicit@example.test"'

    new_case git_identity_profile
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    # The profile's own git fields win over the host shell's git config.
    git config --file "$HOME/.gitconfig" user.name "Host Name"
    git config --file "$HOME/.gitconfig" user.email "host@example.test"
    SBX_RUN=00000002 FAKE_PROFILE_NAME=miran FAKE_PROFILE_EMAIL=miran@248.sh \
    FAKE_PROFILE_GIT_NAME="Miran Profile" FAKE_PROFILE_GIT_EMAIL="profile@example.test" \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'SBX_GIT_NAME: "Miran Profile"'
    assert_file_contains "$CASE/overlay.yaml" 'SBX_GIT_EMAIL: "profile@example.test"'

    new_case git_identity_host
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    git config --file "$HOME/.gitconfig" user.name "Host Name"
    git config --file "$HOME/.gitconfig" user.email "host@example.test"
    SBX_RUN=00000003 FAKE_PROFILE_NAME=miran FAKE_PROFILE_EMAIL=miran@248.sh \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'SBX_GIT_NAME: "Host Name"'
    assert_file_contains "$CASE/overlay.yaml" 'SBX_GIT_EMAIL: "host@example.test"'

    new_case git_identity_account
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_RUN=00000003 FAKE_PROFILE_NAME=miran FAKE_PROFILE_EMAIL=miran@248.sh \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'SBX_GIT_NAME: "miran"'
    assert_file_contains "$CASE/overlay.yaml" 'SBX_GIT_EMAIL: "miran@248.sh"'

    # Absence is not a refusal: the run starts, emits no identity, and the
    # entrypoint says so rather than letting a seat invent one.
    new_case git_identity_absent
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_RUN=00000005 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_not_contains "$CASE/overlay.yaml" 'SBX_GIT_NAME'
    assert_file_not_contains "$CASE/overlay.yaml" 'SBX_GIT_EMAIL'
}

case_live_name() {
    new_case live_name
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf '{"name":"sbx-multica-sandbox-mir-334-12121212","pid":%s,"started_at":%s,"overlay":""}\n' \
        "$$" "$(date +%s)" > "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-12121212.json"
    printf 'sbx-multica-sandbox-mir-334-12121212\n' > "$CASE/sandboxes.list"
    MULTICA_TASK_ID=12121212 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "already belongs to a live run"
    assert_err_contains "sbx-multica-sandbox-mir-334-12121212.json"
    assert_err_contains "wait for it to finish or remove its record"
    assert_sbx_not_contains "env create"
}

# A run names itself; an unnamed run fails before the daemon is asked anything
# or the pin is read, and SBX_RUN is the escape for a run started by hand.
case_run_identity() {
    new_case run_id_unset
    make_repo "$HOME/work/repo"
    MULTICA_AGENT_NAME=planner MULTICA_TASK_CONFIG_ROOT=$CASE \
        run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "cannot identify this run"
    assert_err_contains "MULTICA_TASK_ID is unset"
    assert_err_contains "MULTICA_AGENT_NAME='planner'"
    assert_err_contains "MULTICA_TASK_CONFIG_ROOT='$CASE'"
    assert_err_contains "SBX_RUN"
    assert_err_not_contains "image pin"
    assert_file_empty "$CASE/sbx.log"

    new_case run_id_short
    make_repo "$HOME/work/repo"
    MULTICA_TASK_ID=1234567 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "fewer than eight alphanumerics"
    assert_err_contains "SBX_RUN"
    assert_file_empty "$CASE/sbx.log"

    new_case run_id_override
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_RUN=deadbeef run_in "$HOME/work/repo"
    assert_status 0
    assert_sbx_contains "env create --name sbx-multica-sandbox-mir-334-deadbeef"
    assert_file_contains "$CASE/overlay.yaml" 'name: "sbx-multica-sandbox-mir-334-deadbeef"'

    new_case run_id_override_invalid
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_RUN=dead run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "SBX_RUN=dead is not eight lowercase alphanumerics"
    assert_file_empty "$CASE/sbx.log"

    # It is the value itself, not what filtering it would leave.
    SBX_RUN=x-deadbeef run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "SBX_RUN=x-deadbeef is not eight lowercase alphanumerics"
    assert_file_empty "$CASE/sbx.log"

    SBX_RUN=DEADBEEF run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "SBX_RUN=DEADBEEF is not eight lowercase alphanumerics"
    assert_file_empty "$CASE/sbx.log"
}

# Two tasks minted in one 65.536 s window share a UUIDv7 timestamp prefix, and
# two chats opened in one window share theirs. Each still reaches Pi: the run
# key is the ids' tails, and a live record never blocks another sandbox.
case_run_window() {
    new_case run_window
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    mkdir -p "$HOME/.local/state/sbx/runs"
    # The run in flight from the same window: a different ticket, recorded
    # under the timestamp-prefix key every task in the window used to share.
    printf '{"name":"sbx-multica-sandbox-mir-424-01a2466a","pid":%s,"started_at":%s,"overlay":""}\n' \
        "$$" "$(date +%s)" > "$HOME/.local/state/sbx/runs/01a2466a.json"
    MULTICA_TASK_ID=01a2466a-e87c-7b73-9258-11111111 \
    FAKE_IDENTIFIER=MIR-424 \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_sbx_contains "env create --name sbx-multica-sandbox-mir-424-11111111"
    assert_exec_contains " -- pi"

    MULTICA_TASK_ID=01a2466a-c8fc-7b73-9258-22222222 \
    FAKE_IDENTIFIER=MIR-425 \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_sbx_contains "env create --name sbx-multica-sandbox-mir-425-22222222"
    assert_exec_contains " -- pi"

    # A live record for another sandbox at this run's record path is not this
    # run's record and must not block it. Two of them are written: one at the
    # key this run's id shared under the old layout, one at its own name.
    new_case run_foreign_record
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf '{"name":"sbx-multica-sandbox-mir-334-ffffffff","pid":%s,"started_at":%s,"overlay":""}\n' \
        "$$" "$(date +%s)" > "$HOME/.local/state/sbx/runs/12121212.json"
    printf '{"name":"sbx-multica-sandbox-mir-334-ffffffff","pid":%s,"started_at":%s,"overlay":""}\n' \
        "$$" "$(date +%s)" > "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-12121212.json"
    MULTICA_TASK_ID=12121212 run_in "$HOME/work/repo"
    assert_status 0
    assert_err_not_contains "already belongs to a live run"
    assert_sbx_contains "env create --name sbx-multica-sandbox-mir-334-12121212"
    assert_exec_contains " -- pi"

    # Two chats opened in one window: their session ids share the timestamp
    # prefix, so the chat key is their tails too. Pi names a session file
    # `<id>.jsonl`, and the extension is not part of the id.
    new_case chat_window
    make_repo "$HOME/work/repo"
    rm -f "$HOME/work/repo/.multica/daemon_task_context.json"
    write_pin
    write_layers
    mkdir -p "$CASE/sessions" "$HOME/.local/state/sbx/runs"
    : > "$CASE/sessions/01a2466a-e87c-7b73-9258-11111111.jsonl"
    : > "$CASE/sessions/01a2466a-c8fc-7b73-9258-22222222.jsonl"
    printf '{"name":"sbx-multica-sandbox-chat-11111111-11111111","pid":%s,"started_at":%s,"overlay":""}\n' \
        "$$" "$(date +%s)" > "$HOME/.local/state/sbx/runs/01a2466a.json"
    MULTICA_TASK_ID=01a2466a-e87c-7b73-9258-11111111 \
        run_in "$HOME/work/repo" --session "$CASE/sessions/01a2466a-e87c-7b73-9258-11111111.jsonl"
    assert_status 0
    assert_sbx_contains "env create --name sbx-multica-sandbox-chat-11111111-11111111"

    MULTICA_TASK_ID=01a2466a-c8fc-7b73-9258-22222222 \
        run_in "$HOME/work/repo" --session "$CASE/sessions/01a2466a-c8fc-7b73-9258-22222222.jsonl"
    assert_status 0
    assert_sbx_contains "env create --name sbx-multica-sandbox-chat-22222222-22222222"
}

case_create_failure() {
    new_case create_failure
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_CREATE_FAIL=1 MULTICA_TASK_ID=13131313 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "sbx env create failed"
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-13131313"
    assert_file_absent "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-13131313.json"
    assert_file_absent "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-13131313/sbxenv.yaml"
}

case_ticket_sources() {
    new_case ticket_branch
    make_repo "$HOME/work/repo"
    rm -f "$HOME/work/repo/.multica/daemon_task_context.json"
    git -C "$HOME/work/repo" checkout -q -b agent/implementer/mir-777-deadbeef
    write_pin
    write_layers
    MULTICA_TASK_ID=22222222 run_in "$HOME/work/repo"
    assert_status 0
    assert_sbx_contains "sbx-multica-sandbox-mir-777-22222222"
    # The run exports the ticket it resolved, in the name's lowercase form.
    assert_file_contains "$CASE/overlay.yaml" 'MULTICA_TICKET: "mir-777"'

    new_case ticket_env
    make_repo "$HOME/work/repo"
    rm -f "$HOME/work/repo/.multica/daemon_task_context.json"
    write_pin
    write_layers
    SBX_TICKET=mir-888 MULTICA_TASK_ID=33333333 run_in "$HOME/work/repo"
    assert_status 0
    assert_sbx_contains "sbx-multica-sandbox-mir-888-33333333"
    assert_file_contains "$CASE/overlay.yaml" 'MULTICA_TICKET: "mir-888"'

    new_case ticket_missing
    make_repo "$HOME/work/repo"
    rm -f "$HOME/work/repo/.multica/daemon_task_context.json"
    write_pin
    MULTICA_TASK_ID=44444444 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "cannot resolve the ticket"
    assert_err_contains "SBX_TICKET"
    assert_sbx_not_contains "env create"

    # A chat run resolves to a session key, not a ticket: the overlay exports
    # no ticket at all.
    new_case ticket_chat
    make_repo "$HOME/work/repo"
    rm -f "$HOME/work/repo/.multica/daemon_task_context.json"
    mkdir -p "$CASE/sessions"
    : > "$CASE/sessions/chat.json"
    write_pin
    write_layers
    MULTICA_TASK_ID=55555555 \
        run_in "$HOME/work/repo" --session "$CASE/sessions/chat.json"
    assert_status 0
    assert_sbx_contains "sbx-multica-sandbox-chat-"
    assert_file_not_contains "$CASE/overlay.yaml" 'MULTICA_TICKET'

    # The launcher writes this name; a value inherited from the environment is
    # the run that started this one, never the ticket this run serves.
    new_case ticket_inherited
    make_repo "$HOME/work/repo"
    rm -f "$HOME/work/repo/.multica/daemon_task_context.json"
    mkdir -p "$CASE/sessions"
    : > "$CASE/sessions/chat.json"
    write_pin
    write_layers
    MULTICA_TICKET=mir-999 MULTICA_TASK_ID=66666666 \
        run_in "$HOME/work/repo" --session "$CASE/sessions/chat.json"
    assert_status 0
    assert_file_not_contains "$CASE/overlay.yaml" 'MULTICA_TICKET'

    new_case ticket_inherited_resolved
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_TICKET=mir-999 MULTICA_TASK_ID=77777777 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'MULTICA_TICKET: "mir-334"'
    assert_file_not_contains "$CASE/overlay.yaml" 'mir-999'

    # The launcher asks for the compact projected read the in-image CLI
    # answers server-side: only identifier and project_id are needed, and the
    # projection drops the linked issues' payload rather than making the
    # launcher parse past it. The run is still named for the issue it serves.
    new_case ticket_projected
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    FAKE_LINKED_IDENTIFIER=MIR-111 MULTICA_TASK_ID=88888888 \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/multica.log" \
        "issue get 01a2294e-356d-7b73-9258-85053846ccbf --compact --fields identifier,project_id --output json"
    assert_sbx_contains "sbx-multica-sandbox-mir-334-88888888"
    assert_file_contains "$CASE/overlay.yaml" 'MULTICA_TICKET: "mir-334"'
    assert_file_not_contains "$CASE/overlay.yaml" 'mir-111'
}

case_workdir() {
    new_case workdir_outside
    write_pin
    mkdir -p "$CASE/outside"
    outside=$CASE/outside
    run_in "$outside"
    assert_status 1
    assert_err_contains "outside \$HOME"
    assert_sbx_not_contains "env create"

    new_case workdir_projects
    make_repo "$HOME/projects/miran248/multica-sandbox"
    write_pin
    write_layers
    MULTICA_TASK_ID=12345678 \
        run_in "$HOME/projects/miran248/multica-sandbox"
    assert_status 0
    assert_sbx_contains "env create"
    repo_real=$(cd "$HOME/projects/miran248/multica-sandbox" && pwd -P)
    assert_overlay_workspace_mount "$repo_real"
}

case_mount_refusal() {
    new_case mount_outside
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx"
    cat > "$HOME/.config/multica-sbx/global.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
additionalWorkspaces:
  - path: /etc
EOF
    MULTICA_TASK_ID=55555555 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "outside the closed set"
    assert_sbx_not_contains "env create"

    new_case mount_cred_rw
    make_repo "$HOME/work/repo"
    write_pin
    cred=$HOME/.config/multica-sbx/credentials/miran248
    mkdir -p "$cred/multica-sandbox/kube"
    cat > "$cred/multica-sandbox.yaml" <<EOF
schemaVersion: "1"
agent: shell
additionalWorkspaces:
  - path: $cred/multica-sandbox/kube
    readOnly: false
EOF
    MULTICA_TASK_ID=56565656 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "readOnly: true"
    assert_sbx_not_contains "env create"

    new_case lifecycle
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx"
    cat > "$HOME/.config/multica-sbx/global.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
lifecycle:
  initialize:
    - command: echo no
EOF
    MULTICA_TASK_ID=57575757 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "lifecycle"
    assert_sbx_not_contains "env create"
}

case_mount_refusal_more() {
    new_case mount_flow
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx"
    cat > "$HOME/.config/multica-sbx/global.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
additionalWorkspaces: [{path: /etc}]
EOF
    MULTICA_TASK_ID=58585858 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "flow-style"
    assert_sbx_not_contains "env create"

    new_case mount_flow_multiline
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx"
    cat > "$HOME/.config/multica-sbx/global.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
additionalWorkspaces:
  [{path: /etc}]
EOF
    MULTICA_TASK_ID=58595959 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "flow-style"
    assert_sbx_not_contains "env create"

    new_case ports_refused
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx"
    cat > "$HOME/.config/multica-sbx/global.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
ports: ["8080:80"]
EOF
    MULTICA_TASK_ID=59595959 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "publishes ports"
    assert_sbx_not_contains "env create"

    new_case task_path_ro
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx"
    cat > "$HOME/.config/multica-sbx/global.yaml" <<EOF
schemaVersion: "1"
agent: shell
additionalWorkspaces:
  - path: $HOME/work/repo
    readOnly: true
EOF
    MULTICA_TASK_ID=60606060 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "read-write"
    assert_sbx_not_contains "env create"
}

case_keys() {
    new_case key_project
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_PROJECT=Bad_Project MULTICA_TASK_ID=61616161 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "SBX_PROJECT"
    assert_sbx_not_contains "env create"

    new_case key_ticket
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_TICKET=Bad_Ticket MULTICA_TASK_ID=62626262 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "SBX_TICKET"
    assert_sbx_not_contains "env create"
}

case_bootstrap() {
    new_case bootstrap_check_empty
    run_in "$HOME" bootstrap --check
    assert_status 1
    assert_out_contains "sbx login"
    assert_out_contains "egress"
    assert_out_contains "global.yaml"
    assert_file_absent "$HOME/.config/multica-sbx/global.yaml"
    assert_sbx_not_contains "policy allow"

    new_case bootstrap_empty
    run_in "$HOME" bootstrap
    assert_status 0
    assert_file_exists "$HOME/.config/multica-sbx/global.yaml"
    assert_mode "$HOME/.config/multica-sbx/global.yaml" 600
    assert_dir_exists "$HOME/.config/multica-sbx/credentials"
    assert_mode "$HOME/.config/multica-sbx/credentials" 700
    assert_file_contains "$HOME/.config/multica-sbx/global.yaml" 'schemaVersion: "1"'
    assert_sbx_contains "policy allow network --protocol tcp **"
    assert_file_contains "$CASE/policy.rules" "allow|global|**|net:connect:tcp"
    assert_out_contains "sbx login"
    assert_output_ascii

    # A ready host: a repeat reads the rule back and adds no duplicate.
    run_in "$HOME" bootstrap
    assert_status 0
    assert_out_contains "existing rule"
    assert_file_empty "$CASE/policy.log"
    assert_file_contains "$CASE/policy.rules" "allow|global|**|net:connect:tcp"

    # An operator's layer is never overwritten, only its mode is enforced.
    printf '# operator marker\n' >> "$HOME/.config/multica-sbx/global.yaml"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_file_contains "$HOME/.config/multica-sbx/global.yaml" "# operator marker"

    new_case bootstrap_check_ready
    run_in "$HOME" bootstrap
    run_in "$HOME" bootstrap --check
    assert_status 0
    assert_out_contains "[ok"

    new_case bootstrap_repo
    make_repo "$HOME/work/repo"
    run_in "$HOME/work/repo" bootstrap
    assert_status 0
    repo_cred=$HOME/.config/multica-sbx/credentials/miran248
    assert_file_exists "$repo_cred/multica-sandbox.yaml"
    assert_mode "$repo_cred/multica-sandbox.yaml" 600
    assert_file_contains "$repo_cred/multica-sandbox.yaml" "miran248/multica-sandbox"
    assert_file_contains "$repo_cred/multica-sandbox.yaml" "command: gh auth token"
    assert_file_contains "$repo_cred/multica-sandbox.yaml" "bindings:"
    assert_dir_exists "$repo_cred/multica-sandbox/kube"
    assert_dir_exists "$repo_cred/multica-sandbox/aws"
    assert_dir_exists "$repo_cred/multica-sandbox/gcloud"
    assert_mode "$repo_cred/multica-sandbox" 700
    assert_mode "$repo_cred/multica-sandbox/kube" 700
    assert_file_absent "$HOME/work/repo/.config/multica-sbx/global.yaml"

    new_case bootstrap_repo_flag
    run_in "$HOME" bootstrap --repo acme/widget
    assert_status 0
    assert_file_exists "$HOME/.config/multica-sbx/credentials/acme/widget.yaml"
    assert_mode "$HOME/.config/multica-sbx/credentials/acme/widget.yaml" 600
    assert_dir_exists "$HOME/.config/multica-sbx/credentials/acme/widget/kube"

    # The run keys the layer from origin_slug; a `.git` suffix and a URL must
    # land on the same key, not create a second layer the run never reads.
    run_in "$HOME" bootstrap --repo acme/widget.git
    assert_status 0
    assert_file_exists "$HOME/.config/multica-sbx/credentials/acme/widget.yaml"
    assert_file_absent "$HOME/.config/multica-sbx/credentials/acme/widget-git.yaml"

    run_in "$HOME" bootstrap --repo https://github.com/acme/gadget.git
    assert_status 0
    assert_file_exists "$HOME/.config/multica-sbx/credentials/acme/gadget.yaml"

    run_in "$HOME" bootstrap --repo a/b/c
    assert_status 1
    assert_err_contains "not <owner>/<repo>"

    new_case bootstrap_policy_existing
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_out_contains "existing rule"
    assert_file_empty "$CASE/policy.log"

    # A disabled allow does not satisfy the contract: bootstrap adds an active
    # one rather than reporting the disabled rule as existing.
    new_case bootstrap_policy_disabled
    printf 'allow|global|**|net:connect:tcp|network|disabled\n' > "$CASE/policy.rules"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_sbx_contains "policy allow network --protocol tcp **"
    assert_file_contains "$CASE/policy.log" "network --protocol tcp **"

    new_case bootstrap_policy_fail
    SBX_POLICY_ALLOW_FAIL=1 run_in "$HOME" bootstrap
    assert_status 1
    assert_err_contains "could not add the global ** TCP egress rule"

    # The four declared sbx settings (spec 0003's eighth amendment): one table
    # walked in order, `settings get` per key, `set` only where the host differs.
    # sbx's own defaults -- a fresh host, or a host after `sbx reset` -- are the
    # four-difference case: `--check` names every key with its observed value,
    # fails and writes nothing; bootstrap then writes one `set` per difference.
    new_case bootstrap_settings_defaults
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    run_in "$HOME" bootstrap --check
    assert_status 1
    assert_report missing "settings: model.server.enabled is true; run \`multica-pi-sbx bootstrap\`"
    assert_report missing "settings: browser.enabled is true; run \`multica-pi-sbx bootstrap\`"
    assert_report missing "settings: ssh.agentForwardingEnabled is true; run \`multica-pi-sbx bootstrap\`"
    assert_report missing "settings: telemetry.disabled is false; run \`multica-pi-sbx bootstrap\`"
    assert_file_empty "$CASE/settings.log"
    assert_out_not_contains "pending restart for"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_file_contains "$CASE/settings.last" "telemetry.disabled true"
    sets=$(wc -l < "$CASE/settings.log" | tr -d ' ')
    if [ "$sets" = "4" ]; then
        ok "four settings sets, one per difference"
    else
        not_ok "settings set count (want 4, got $sets)"
    fi
    assert_sbx_not_contains "daemon restart"

    # A host that already carries all four is four `ok` lines and no write.
    new_case bootstrap_settings_ok
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    cat > "$CASE/settings.list" <<'EOF'
model.server.enabled false
browser.enabled false
ssh.agentForwardingEnabled false
telemetry.disabled true
EOF
    run_in "$HOME" bootstrap
    assert_status 0
    for declared in model.server.enabled=false browser.enabled=false \
        ssh.agentForwardingEnabled=false telemetry.disabled=true; do
        assert_report ok "settings: $declared"
    done
    assert_out_order "egress:" \
        "settings: model.server.enabled=false" \
        "settings: browser.enabled=false" \
        "settings: ssh.agentForwardingEnabled=false" \
        "settings: telemetry.disabled=true" \
        "sbx login" \
        "image pin"
    assert_sbx_contains "settings get model.server.enabled"
    assert_file_empty "$CASE/settings.log"
    assert_out_not_contains "pending restart for"
    assert_sbx_not_contains "daemon restart"

    # One differing value: `added` for that key alone, exactly one `set`, and no
    # pending-restart line -- the browser applies immediately. A repeat run reads
    # the value back and writes nothing.
    new_case bootstrap_settings_added
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    cat > "$CASE/settings.list" <<'EOF'
model.server.enabled false
browser.enabled true
ssh.agentForwardingEnabled false
telemetry.disabled true
EOF
    run_in "$HOME" bootstrap
    assert_status 0
    assert_report added "settings: browser.enabled=false"
    assert_report ok "settings: model.server.enabled=false"
    assert_file_contains "$CASE/settings.last" "browser.enabled false"
    assert_out_not_contains "pending restart for"
    assert_sbx_not_contains "daemon restart"
    sets=$(wc -l < "$CASE/settings.log" | tr -d ' ')
    if [ "$sets" = "1" ]; then
        ok "one settings set"
    else
        not_ok "settings set count (want 1, got $sets)"
    fi
    run_in "$HOME" bootstrap
    assert_status 0
    assert_report ok "settings: browser.enabled=false"
    assert_file_empty "$CASE/settings.log"

    # More than one difference: one `set` each, and the pending-restart line
    # names the restart-class keys written -- in table order, and only those.
    new_case bootstrap_settings_many
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    cat > "$CASE/settings.list" <<'EOF'
model.server.enabled true
browser.enabled true
ssh.agentForwardingEnabled false
telemetry.disabled false
EOF
    run_in "$HOME" bootstrap
    assert_status 0
    assert_report added "settings: model.server.enabled=false"
    assert_report added "settings: browser.enabled=false"
    assert_report ok "settings: ssh.agentForwardingEnabled=false"
    assert_report added "settings: telemetry.disabled=true"
    assert_report human "settings: pending restart for model.server.enabled, telemetry.disabled at the next \`sbx daemon start\`; a restart stops every live sandbox, so the moment is yours to pick"
    sets=$(wc -l < "$CASE/settings.log" | tr -d ' ')
    if [ "$sets" = "3" ]; then
        ok "three settings sets, one per difference"
    else
        not_ok "settings set count (want 3, got $sets)"
    fi
    assert_sbx_not_contains "daemon restart"

    # A restart-class key: one `[human]` line naming the keys written, and no
    # restart from any code path -- a restart kills every live sandbox.
    new_case bootstrap_settings_restart
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    cat > "$CASE/settings.list" <<'EOF'
model.server.enabled true
browser.enabled false
ssh.agentForwardingEnabled false
telemetry.disabled true
EOF
    run_in "$HOME" bootstrap
    assert_status 0
    assert_report added "settings: model.server.enabled=false"
    want="settings: pending restart for model.server.enabled at the next \`sbx daemon start\`; a restart stops every live sandbox, so the moment is yours to pick"
    assert_report human "$want"
    pending=$(grep -c 'pending restart for' "$CASE/out")
    if [ "$pending" = "1" ]; then
        ok "one pending-restart line, naming only the key written"
    else
        not_ok "pending-restart line count (want 1, got $pending)"
    fi
    assert_sbx_not_contains "daemon restart"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_out_not_contains "pending restart for"
    assert_file_empty "$CASE/settings.log"

    # --check reports a difference as missing, names the observed value and the
    # bootstrap command, and fails; it writes nothing and reports no restart.
    new_case bootstrap_settings_check
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    cat > "$CASE/settings.list" <<'EOF'
model.server.enabled false
browser.enabled false
ssh.agentForwardingEnabled false
telemetry.disabled true
EOF
    run_in "$HOME" bootstrap
    assert_status 0
    printf 'model.server.enabled false\nbrowser.enabled true\nssh.agentForwardingEnabled false\ntelemetry.disabled true\n' \
        > "$CASE/settings.list"
    run_in "$HOME" bootstrap --check
    assert_status 1
    assert_report missing "settings: browser.enabled is true; run \`multica-pi-sbx bootstrap\`"
    assert_report ok "settings: model.server.enabled=false"
    assert_file_empty "$CASE/settings.log"
    assert_out_not_contains "pending restart for"
    assert_sbx_not_contains "daemon restart"
    # The declared host exits 0.
    printf 'model.server.enabled false\nbrowser.enabled false\nssh.agentForwardingEnabled false\ntelemetry.disabled true\n' \
        > "$CASE/settings.list"
    run_in "$HOME" bootstrap --check
    assert_status 0
    assert_report ok "settings: browser.enabled=false"

    # A key the host cannot answer is a failure, not a setting declared over
    # nothing -- and a renamed key fails here, at the fake sbx seam.
    new_case bootstrap_settings_unreadable
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    SBX_SETTINGS_ERROR="the daemon is not answering" run_in "$HOME" bootstrap --check
    assert_status 1
    assert_err_contains "cannot read the sbx setting model.server.enabled"
    assert_err_contains "the daemon is not answering"
    assert_file_empty "$CASE/settings.log"

    # An empty answer on a success status is the same unreadable key, not a
    # setting reported as `is ;`.
    new_case bootstrap_settings_empty
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    SBX_SETTINGS_EMPTY=1 run_in "$HOME" bootstrap --check
    assert_status 1
    assert_err_contains "cannot read the sbx setting model.server.enabled"
    assert_err_contains "answered nothing"
    assert_out_not_contains "is ;"
    assert_file_empty "$CASE/settings.log"

    new_case bootstrap_settings_set_fail
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    SBX_SETTINGS_SET_FAIL=1 run_in "$HOME" bootstrap
    assert_status 1
    assert_err_contains "could not set sbx model.server.enabled=false"
    assert_err_contains "the daemon refused the setting"
    assert_out_not_contains "pending restart for"

    # A `set` that fails part-way through the table still names the
    # restart-class keys written before it, so the operator learns of the
    # pending restart from the run that caused it -- and nothing restarts the
    # daemon for them.
    new_case bootstrap_settings_set_fail_mid
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    cat > "$CASE/settings.list" <<'EOF'
model.server.enabled true
browser.enabled false
ssh.agentForwardingEnabled true
telemetry.disabled true
EOF
    SBX_SETTINGS_SET_FAIL_KEY=ssh.agentForwardingEnabled run_in "$HOME" bootstrap
    assert_status 1
    assert_err_contains "could not set sbx ssh.agentForwardingEnabled=false"
    assert_report added "settings: model.server.enabled=false"
    assert_report human "settings: pending restart for model.server.enabled at the next \`sbx daemon start\`; a restart stops every live sandbox, so the moment is yours to pick"
    assert_sbx_not_contains "daemon restart"

    # The same story from the read side: a `get` that fails part-way through
    # the table names the restart-class keys this run already wrote before it
    # exits, so the restart is announced by the run that caused it. The third
    # row is the one left unanswered, because a failure on the first row would
    # say nothing about a key written before it. fake-sbx's settings switches
    # cover the whole table, so this case wraps it to fail one key.
    new_case bootstrap_settings_get_fail_mid
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    cat > "$CASE/settings.list" <<'EOF'
model.server.enabled true
browser.enabled false
ssh.agentForwardingEnabled false
telemetry.disabled true
EOF
    mkdir -p "$CASE/path"
    cat > "$CASE/path/sbx" <<EOF
#!/bin/sh
if [ "\${1:-}" = settings ] && [ "\${2:-}" = get ] && [ "\${3:-}" = ssh.agentForwardingEnabled ]; then
    printf 'unknown setting: %s\n' "\${3:-}" >&2
    exit 1
fi
exec "$HERE/fake-sbx" "\$@"
EOF
    chmod +x "$CASE/path/sbx"
    PATH="$CASE/path:$PATH" run_in "$HOME" bootstrap
    assert_status 1
    assert_report added "settings: model.server.enabled=false"
    assert_report human "settings: pending restart for model.server.enabled at the next \`sbx daemon start\`; a restart stops every live sandbox, so the moment is yours to pick"
    assert_err_contains "cannot read the sbx setting ssh.agentForwardingEnabled"
    assert_err_contains "unknown setting: ssh.agentForwardingEnabled"
    assert_report ok "settings: browser.enabled=false"
    assert_sbx_not_contains "daemon restart"

    # A `get` that answers nothing on a success status is the same unreadable
    # key, and the line is printed on that branch too: the operator reads the
    # same pending restart whether the daemon refused the read or answered it
    # with nothing.
    cat > "$CASE/settings.list" <<'EOF'
model.server.enabled true
browser.enabled false
ssh.agentForwardingEnabled false
telemetry.disabled true
EOF
    cat > "$CASE/path/sbx" <<EOF
#!/bin/sh
if [ "\${1:-}" = settings ] && [ "\${2:-}" = get ] && [ "\${3:-}" = ssh.agentForwardingEnabled ]; then
    exit 0
fi
exec "$HERE/fake-sbx" "\$@"
EOF
    chmod +x "$CASE/path/sbx"
    PATH="$CASE/path:$PATH" run_in "$HOME" bootstrap
    assert_status 1
    assert_report human "settings: pending restart for model.server.enabled at the next \`sbx daemon start\`; a restart stops every live sandbox, so the moment is yours to pick"
    assert_err_contains "cannot read the sbx setting ssh.agentForwardingEnabled"
    assert_err_contains "answered nothing"

    new_case bootstrap_mode
    mkdir -p "$HOME/.config/multica-sbx"
    printf 'schemaVersion: "1"\nagent: shell\n# keep me\n' > "$HOME/.config/multica-sbx/global.yaml"
    chmod 644 "$HOME/.config/multica-sbx/global.yaml"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_mode "$HOME/.config/multica-sbx/global.yaml" 600
    assert_file_contains "$HOME/.config/multica-sbx/global.yaml" "# keep me"

    new_case bootstrap_no_sbx
    PATH=/usr/bin:/bin:/usr/sbin:/sbin run_in "$HOME" bootstrap --check
    assert_status 1
    assert_out_contains "sbx: not installed"
    assert_out_contains "install"

    # bootstrap installs sbx with the platform command when it is missing, then
    # re-checks the host; --check never installs.
    new_case bootstrap_install
    rm -f "$CASE/bin/sbx"
    mkdir -p "$CASE/install"
    cat > "$CASE/install/uname" <<'EOF'
#!/bin/sh
printf 'Darwin\n'
EOF
    cat > "$CASE/install/brew" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$CASE/install.log"
if [ "\$1" = "install" ]; then
    ln -s "$HERE/fake-sbx" "$CASE/bin/sbx"
fi
EOF
    chmod +x "$CASE/install/uname" "$CASE/install/brew"
    PATH="$CASE/install:$CASE/bin:/usr/bin:/bin:/usr/sbin:/sbin" run_in "$HOME" bootstrap
    assert_status 0
    assert_file_contains "$CASE/install.log" "trust docker/tap"
    assert_file_contains "$CASE/install.log" "install docker/tap/sbx"
    assert_file_exists "$HOME/.config/multica-sbx/global.yaml"
    assert_sbx_contains "policy allow network --protocol tcp **"

    new_case bootstrap_check_no_install
    rm -f "$CASE/bin/sbx"
    mkdir -p "$CASE/install"
    cat > "$CASE/install/uname" <<'EOF'
#!/bin/sh
printf 'Darwin\n'
EOF
    cat > "$CASE/install/brew" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$CASE/install.log"
ln -s "$HERE/fake-sbx" "$CASE/bin/sbx"
EOF
    chmod +x "$CASE/install/uname" "$CASE/install/brew"
    PATH="$CASE/install:$CASE/bin:/usr/bin:/bin:/usr/sbin:/sbin" run_in "$HOME" bootstrap --check
    assert_status 1
    assert_out_contains "sbx: not installed"
    assert_file_absent "$CASE/install.log"
    assert_file_absent "$HOME/.config/multica-sbx/global.yaml"

    # An installer or a privilege that is not available falls back to printing
    # the documented command instead of prompting.
    new_case bootstrap_install_unavailable
    rm -f "$CASE/bin/sbx"
    mkdir -p "$CASE/install"
    cat > "$CASE/install/uname" <<'EOF'
#!/bin/sh
printf 'Darwin\n'
EOF
    chmod +x "$CASE/install/uname"
    PATH="$CASE/install:$CASE/bin:/usr/bin:/bin:/usr/sbin:/sbin" run_in "$HOME" bootstrap
    assert_status 1
    assert_out_contains "sbx: not installed"
    assert_out_contains "brew install docker/tap/sbx"

    new_case bootstrap_install_no_privilege
    rm -f "$CASE/bin/sbx"
    mkdir -p "$CASE/install"
    cat > "$CASE/install/uname" <<'EOF'
#!/bin/sh
printf 'Linux\n'
EOF
    cat > "$CASE/install/sudo" <<'EOF'
#!/bin/sh
exit 1
EOF
    chmod +x "$CASE/install/uname" "$CASE/install/sudo"
    PATH="$CASE/install:$CASE/bin:/usr/bin:/bin:/usr/sbin:/sbin" run_in "$HOME" bootstrap
    assert_status 1
    assert_out_contains "sudo SBX=1 sh"

    new_case bootstrap_login
    SBX_LS_ERROR="sbx login required" run_in "$HOME" bootstrap --check
    assert_status 1
    assert_out_contains "sbx login"

    # The workspace layout: `workspaces/` is always scaffolded; with an id, that
    # workspace's layer and its sidecar are too, at 0600 and never overwritten.
    new_case bootstrap_workspace
    run_in "$HOME" bootstrap --workspace "$FIXTURE_WORKSPACE"
    assert_status 0
    ws_dir=$HOME/.config/multica-sbx/workspaces
    ws_layer=$ws_dir/$FIXTURE_WORKSPACE.yaml
    ws_sidecar=$ws_dir/$FIXTURE_WORKSPACE.secrets.yaml
    assert_dir_exists "$ws_dir"
    assert_mode "$ws_dir" 700
    assert_file_exists "$ws_layer"
    assert_mode "$ws_layer" 600
    assert_file_exists "$ws_sidecar"
    assert_mode "$ws_sidecar" 600
    assert_out_contains "$ws_layer 0600"
    assert_out_contains "$ws_sidecar 0600"

    printf 'env:\n  OPERATOR_MARKER: "one"\n' >> "$ws_layer"
    printf '# operator sidecar marker\n' >> "$ws_sidecar"
    run_in "$HOME" bootstrap --workspace "$FIXTURE_WORKSPACE"
    assert_status 0
    assert_file_contains "$ws_layer" 'OPERATOR_MARKER: "one"'
    assert_file_contains "$ws_sidecar" "operator sidecar marker"

    # --check reports the resolved layer path for the id it was given.
    run_in "$HOME" bootstrap --check --workspace "$FIXTURE_WORKSPACE"
    assert_status 0
    assert_out_contains "$ws_layer 0600"
    assert_out_contains "$ws_sidecar 0600"

    # No id: the directory is reported, no path is claimed and the input it
    # lacks is named.
    unset MULTICA_WORKSPACE_ID
    run_in "$HOME" bootstrap --check
    assert_status 0
    assert_out_contains "$ws_dir 700"
    assert_out_not_contains "$ws_layer"
    assert_out_contains "pass --workspace <uuid>"

    # A value that is not a UUID is refused rather than turned into a path.
    run_in "$HOME" bootstrap --workspace ../../etc
    assert_status 1
    assert_err_contains "is not a UUID"

    # The retired advice: no skeleton recommends a host-wide set-custom.
    # The workspace and the project are the same scoped group: the layer and its
    # sidecar at 0600, the directory and its three credential roles at 0700, and
    # `--check` reports every path it resolved (spec 0003's seventh amendment).
    new_case bootstrap_scopes
    run_in "$HOME" bootstrap --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    assert_status 0
    for group in "workspaces/$FIXTURE_WORKSPACE" "projects/$FIXTURE_PROJECT"; do
        group_root=$HOME/.config/multica-sbx/$group
        assert_dir_exists "$group_root"
        assert_mode "$group_root" 700
        assert_file_exists "$group_root.yaml"
        assert_mode "$group_root.yaml" 600
        assert_file_exists "$group_root.secrets.yaml"
        assert_mode "$group_root.secrets.yaml" 600
        for role in kube aws gcloud; do
            assert_dir_exists "$group_root/$role"
            assert_mode "$group_root/$role" 700
        done
        assert_out_contains "$group_root.yaml 0600"
        assert_out_contains "$group_root.secrets.yaml 0600"
        assert_out_contains "$group_root/kube 700"
    done

    # Nothing that exists is overwritten.
    project_root=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT
    printf 'env:\n  OPERATOR_MARKER: "one"\n' >> "$project_root.yaml"
    printf '# operator sidecar marker\n' >> "$project_root.secrets.yaml"
    run_in "$HOME" bootstrap --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    assert_status 0
    assert_file_contains "$project_root.yaml" 'OPERATOR_MARKER: "one"'
    assert_file_contains "$project_root.secrets.yaml" "operator sidecar marker"

    # --check reports the same paths without changing them.
    run_in "$HOME" bootstrap --check --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    assert_status 0
    assert_out_contains "$project_root.yaml 0600"
    assert_out_contains "$project_root.secrets.yaml 0600"
    assert_out_contains "$project_root/gcloud 700"

    # No project id: the directory is reported and the input it lacks is named.
    run_in "$HOME" bootstrap --check --workspace "$FIXTURE_WORKSPACE"
    assert_status 0
    assert_out_contains "$HOME/.config/multica-sbx/projects 700"
    assert_out_not_contains "projects/$FIXTURE_PROJECT"
    assert_out_contains "pass --project <uuid>"

    # A project id that is not a UUID is refused rather than turned into a path.
    run_in "$HOME" bootstrap --project ../../etc
    assert_status 1
    assert_err_contains "is not a UUID"

    # The retired advice: no skeleton recommends a host-wide set-custom.
    new_case bootstrap_skeletons
    make_repo "$HOME/work/repo"
    run_in "$HOME/work/repo" bootstrap --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    assert_status 0
    for skeleton in \
        "$HOME/.config/multica-sbx/global.yaml" \
        "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.yaml" \
        "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" \
        "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml" \
        "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml" \
        "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.secrets.yaml"; do
        if grep -F 'set-custom' "$skeleton" | grep -Fqv -- '--sandbox'; then
            not_ok "$skeleton recommends set-custom without --sandbox"
        else
            ok "$(basename "$skeleton") names no host-wide set-custom"
        fi
    done
    assert_file_contains "$HOME/.config/multica-sbx/global.yaml" "sbx secret set-custom"
    assert_file_contains "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml" "placeholder:"
    assert_file_contains "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.secrets.yaml" "placeholder:"
    assert_file_contains "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml" "env:"
}

# The durable temporary root `sbx` runs under (spec 0003's tenth amendment):
# `sbx` derives a `command:` credential's workdir from the resolving process's
# TMPDIR and never creates it, so every verb the launcher runs carries a root
# that outlives the task -- while the launcher's own scratch stays temporary
# inside it.
case_durable_tmp_root() {
    new_case tmp_root_run
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    run_root=$HOME/.local/state/sbx/tmp
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 0
    # The first `sbx` call is the status probe that precedes the login check,
    # so the durable root reaches the daemon probe and every call after it.
    assert_sbx_first "daemon status --json"
    assert_sbx_contains "ls --json"
    assert_sbx_tmpdir "$run_root"
    assert_scratch_under_root "$run_root"
    assert_scratch_removed "$run_root"
    assert_no_per_task_root "$run_root"
    assert_dir_exists "$run_root"
    assert_mode "$run_root" 700
    # The export reaches no sandbox: the overlay carries the MULTICA_ allowlist
    # and nothing else, so the sandbox's own temporary directory is its own.
    assert_file_not_contains "$CASE/overlay.yaml" "TMPDIR"

    # A run that finds the root absent stops before its first `sbx` verb and
    # names the command that creates it: there is no fallback to the inherited
    # TMPDIR and no root the run makes for itself.
    new_case tmp_root_absent
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    run_root=$HOME/.local/state/sbx/tmp
    rm -rf "$run_root"
    MULTICA_TASK_ID=abcd1234-0000-1111 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "$run_root"
    assert_err_contains "multica-pi-sbx bootstrap"
    assert_file_empty "$CASE/sbx.log"
    assert_file_absent "$run_root"

    # bootstrap writes the root once and reports it afterwards; --check reports
    # it and writes nothing.
    new_case tmp_root_bootstrap
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    boot_root=$HOME/.local/state/sbx/tmp
    rm -rf "$HOME/.local/state/sbx"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_report created "$boot_root 700"
    assert_dir_exists "$boot_root"
    assert_mode "$boot_root" 700
    assert_sbx_tmpdir "$boot_root"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_report ok "$boot_root 700"
    assert_out_not_contains "created $boot_root"
    # --check with the root gone: reported, failing, and no `sbx` verb runs --
    # there is no durable TMPDIR to hand one.
    rm -rf "$boot_root"
    run_in "$HOME" bootstrap --check
    assert_status 1
    assert_report missing "$boot_root"
    assert_file_empty "$CASE/sbx.log"
    assert_file_absent "$boot_root"
    # Another mode is the layout's [fix] line, with the layout's failing exit.
    mkdir -p "$boot_root"
    chmod 755 "$boot_root"
    run_in "$HOME" bootstrap --check
    assert_status 1
    assert_report fix "$boot_root mode 755, want 700"
}

case_proxy_validation() {
    new_case proxy_no_binding
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx"
    cat > "$HOME/.config/multica-sbx/global.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
secrets:
  github:
    command: gh auth token
EOF
    MULTICA_TASK_ID=63636363 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "has no binding"
    assert_sbx_not_contains "env create"

    new_case proxy_no_secret
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx"
    cat > "$HOME/.config/multica-sbx/global.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
bindings:
  github:
    apiKey:
      domains:
        - api.github.com
EOF
    MULTICA_TASK_ID=64646464 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "has no secret source"
    assert_sbx_not_contains "env create"

    new_case proxy_no_value
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx"
    cat > "$HOME/.config/multica-sbx/global.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
secrets:
  github:
    refresh: 55m
bindings:
  github:
    apiKey:
      domains:
        - api.github.com
EOF
    MULTICA_TASK_ID=65656565 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "declares no value"
    assert_sbx_not_contains "env create"
}

case_name_truncation() {
    new_case name_truncation
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_PROJECT=abcdefghijklmnopqrstuvwxyzabcdef \
    SBX_TICKET=mir-1234567890123456789012345678901234567890 \
    MULTICA_TASK_ID=abcdef12 \
        run_in "$HOME/work/repo"
    assert_status 0
    name=$(sed -n 's/.*env create --name \([^ ]*\) --force.*/\1/p' "$CASE/sbx.log" | head -n 1)
    if [ ${#name} -le 63 ]; then
        ok "the sandbox name is at most 63 characters (${#name})"
    else
        not_ok "the sandbox name is ${#name} characters"
    fi
    case "$name" in
        sbx-*-abcdef12) ok "the run suffix survives truncation ($name)" ;;
        *) not_ok "run suffix missing from $name" ;;
    esac
}

case_preflight() {
    new_case preflight_fail
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf '#!/bin/sh\nexit 3\n' > "$HOME/work/repo/.multica/preflight"
    SBX_PREFLIGHT_STATUS=3 MULTICA_TASK_ID=66666666 run_in "$HOME/work/repo"
    assert_status 1
    assert_exec_contains ".multica/preflight"
    assert_exec_not_contains " -- pi"
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-66666666"
    assert_file_absent "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-66666666.json"

    new_case preflight_ok
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf '#!/bin/sh\nexit 0\n' > "$HOME/work/repo/.multica/preflight"
    SBX_PREFLIGHT_STATUS=0 MULTICA_TASK_ID=77777777 run_in "$HOME/work/repo"
    assert_status 0
    assert_exec_contains ".multica/preflight"
    assert_exec_contains " -- pi"
}

case_exec_status() {
    new_case exec42
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_EXEC_STATUS=42 MULTICA_TASK_ID=88888888 run_in "$HOME/work/repo"
    assert_status 42
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-88888888"

    new_case exec125
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_EXEC_STATUS=125 MULTICA_TASK_ID=99999999 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "125"
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-99999999"
}

case_stream() {
    new_case stream
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf 'hello-stdin\n' > "$CASE/stdin"
    RUN_STDIN=$CASE/stdin MULTICA_TASK_ID=aaaaaaaa run_in "$HOME/work/repo"
    assert_status 0
    assert_out_contains "hello-stdin"

    # The run's input is the agent's alone, and the fake can now take it: in the
    # consuming mode an `env exec` the launcher issues without `-i` drains the
    # caller's stdin, which is what the release met on the host. The workdir
    # holds no checkout and declares nothing, so the fallback seed step is the
    # one exec between `env create` and Pi -- and a launcher that hands it the
    # run's input loses the first line before Pi reads it (spec 0009, D1).
    new_case stream_preagent
    mkdir -p "$HOME/work/tooling"
    write_pin
    printf 'hello-stdin\n' > "$CASE/stdin"
    SBX_EXEC_CONSUME=1 SBX_EXEC_STDIN_LOG=$CASE/exec.stdin \
    RUN_STDIN=$CASE/stdin SBX_TICKET=mir-334 MULTICA_TASK_ID=d1d1d1d1 \
        run_in "$HOME/work/tooling"
    assert_status 0
    # The line Pi saw, never the redirect that was meant to carry it.
    assert_out_contains "hello-stdin"
    assert_err_contains "declarations: none"
    # And the same run's execs, in the order it issued them: every exec before
    # the agent is `closed` -- given no input at all -- and the agent's is the
    # one that read it. A later pre-agent step that re-opens the stream fails
    # here instead of shipping (D1).
    if [ ! -s "$CASE/exec.stdin" ]; then
        not_ok "the consuming mode recorded no exec: $(cat "$CASE/exec.stdin" 2>/dev/null)"
    elif grep -v '^closed ' "$CASE/exec.stdin" | grep -v -F -e ' -- pi' -q; then
        not_ok "an exec before the agent took the run's stdin: $(cat "$CASE/exec.stdin")"
    else
        ok "no exec before the agent was given the run's stdin"
    fi
}

case_signal() {
    new_case signal
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_TASK_ID=5e551234 SBX_EXEC_SLEEP=5 run_signal "$HOME/work/repo"
    # Wait for the sandbox and the traps instead of assuming the launcher
    # reaches create within a fixed second: a loaded host would otherwise
    # signal the launcher during its setup and test the wrong thing.
    n=0
    while [ "$n" -lt 100 ]; do
        if grep -Fq 'env create' "$CASE/sbx.log" 2>/dev/null; then
            break
        fi
        sleep 0.1
        n=$((n + 1))
    done
    killed_at=$(date +%s)
    kill -TERM "$RUN_PID" 2>/dev/null || true
    wait "$RUN_PID"
    got=$?
    elapsed=$(( $(date +%s) - killed_at ))
    if [ "$got" = "143" ]; then
        ok "signal exit 143"
    else
        not_ok "signal exit (want 143, got $got)"
    fi
    if [ "$elapsed" -lt 4 ]; then
        ok "cleanup happens on the signal, not the child's natural exit"
    else
        not_ok "cleanup was deferred ($elapsed s after the signal for a 5 s exec)"
    fi
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-"
    assert_err_contains "received signal"
    # The signal removes the launcher's scratch file but not the durable root it
    # sits in.
    assert_sbx_tmpdir "$HOME/.local/state/sbx/tmp"
    assert_scratch_under_root "$HOME/.local/state/sbx/tmp"
    assert_scratch_removed "$HOME/.local/state/sbx/tmp"
    assert_dir_exists "$HOME/.local/state/sbx/tmp"
}

case_gc() {
    new_case gc
    write_pin
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf 'sbx-proj-mir-334-deadbeef\n' > "$CASE/sandboxes.list"
    run_in "$HOME" gc --dry-run
    assert_status 0
    assert_out_contains "would remove sbx-proj-mir-334-deadbeef"
    assert_sbx_not_contains "rm --force sbx-proj-mir-334-deadbeef"

    run_in "$HOME" gc
    assert_status 0
    assert_sbx_contains "rm --force sbx-proj-mir-334-deadbeef"

    new_case gc_live
    write_pin
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf '{"name":"sbx-proj-mir-334-1a5ebeef","pid":%s,"started_at":%s,"overlay":""}\n' \
        "$$" "$(date +%s)" > "$HOME/.local/state/sbx/runs/sbx-proj-mir-334-1a5ebeef.json"
    printf 'sbx-proj-mir-334-1a5ebeef\n' > "$CASE/sandboxes.list"
    run_in "$HOME" gc
    assert_status 0
    assert_sbx_not_contains "rm --force sbx-proj-mir-334-1a5ebeef"

    new_case gc_stale
    write_pin
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf '{"name":"sbx-proj-mir-334-5a1e9999","pid":999999,"started_at":0,"overlay":""}\n' \
        > "$HOME/.local/state/sbx/runs/sbx-proj-mir-334-5a1e9999.json"
    printf 'sbx-proj-mir-334-5a1e9999\n' > "$CASE/sandboxes.list"
    run_in "$HOME" gc
    assert_status 0
    assert_sbx_contains "rm --force sbx-proj-mir-334-5a1e9999"
    assert_file_absent "$HOME/.local/state/sbx/runs/sbx-proj-mir-334-5a1e9999.json"

    new_case gc_foreign
    write_pin
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf 'sbx-template-abcdefgh\n' > "$CASE/sandboxes.list"
    run_in "$HOME" gc
    assert_status 0
    assert_sbx_not_contains "rm --force sbx-template-abcdefgh"

    # An image probe is not a run, but it carries a live record for its own
    # lifetime: a concurrent gc must leave it alone, and a crashed probe's
    # stale record must still let gc sweep it.
    new_case gc_probe_live
    write_pin
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf '{"name":"sbx-pi-probe-1a2b3c4d","pid":%s,"started_at":%s,"overlay":""}\n' \
        "$$" "$(date +%s)" > "$HOME/.local/state/sbx/runs/sbx-pi-probe-1a2b3c4d.json"
    printf 'sbx-pi-probe-1a2b3c4d\n' > "$CASE/sandboxes.list"
    run_in "$HOME" gc
    assert_status 0
    assert_sbx_not_contains "rm --force sbx-pi-probe-1a2b3c4d"

    new_case gc_probe_stale
    write_pin
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf '{"name":"sbx-pi-probe-1a2b3c4d","pid":999999,"started_at":0,"overlay":""}\n' \
        > "$HOME/.local/state/sbx/runs/sbx-pi-probe-1a2b3c4d.json"
    printf 'sbx-pi-probe-1a2b3c4d\n' > "$CASE/sandboxes.list"
    run_in "$HOME" gc
    assert_status 0
    assert_sbx_contains "rm --force sbx-pi-probe-1a2b3c4d"
    assert_file_absent "$HOME/.local/state/sbx/runs/sbx-pi-probe-1a2b3c4d.json"

    # A record is keyed by its sandbox's name. A dead record whose sandbox is
    # gone from `sbx ls` is an orphan, from an earlier layout or a differently
    # shortened name; nothing else would ever sweep it. A live orphan stays: its
    # launcher may not have created the sandbox yet.
    new_case gc_orphan_record
    write_pin
    mkdir -p "$HOME/.local/state/sbx/runs/sbx-proj-mir-334-0ffee123"
    printf '{"name":"sbx-proj-mir-334-0ffee123","pid":999999,"started_at":0,"overlay":""}\n' \
        > "$HOME/.local/state/sbx/runs/sbx-proj-mir-334-0ffee123.json"
    printf '{"name":"sbx-proj-mir-424-01a2466a","pid":999999,"started_at":0,"overlay":""}\n' \
        > "$HOME/.local/state/sbx/runs/01a2466a.json"
    printf '{"name":"sbx-proj-mir-334-0a0a0a0a","pid":%s,"started_at":%s,"overlay":""}\n' \
        "$$" "$(date +%s)" > "$HOME/.local/state/sbx/runs/sbx-proj-mir-334-0a0a0a0a.json"
    : > "$CASE/sandboxes.list"
    run_in "$HOME" gc
    assert_status 0
    assert_out_contains "removing $HOME/.local/state/sbx/runs/sbx-proj-mir-334-0ffee123.json"
    assert_file_absent "$HOME/.local/state/sbx/runs/sbx-proj-mir-334-0ffee123.json"
    assert_file_absent "$HOME/.local/state/sbx/runs/sbx-proj-mir-334-0ffee123"
    assert_file_absent "$HOME/.local/state/sbx/runs/01a2466a.json"
    assert_file_exists "$HOME/.local/state/sbx/runs/sbx-proj-mir-334-0a0a0a0a.json"
}

case_config_root() {
    # The credential root is ~/.config/multica-sbx (MIR-943): layers, sidecars,
    # credential directories, the run record and the rollback record all resolve
    # there, and nothing reads or mounts the old ~/.config/sbx root.
    new_case config_root_layers
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=93000001 run_in "$HOME/work/repo"
    assert_status 0
    assert_create_layer_order \
        "$HOME/.config/multica-sbx/global.yaml" \
        "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" \
        "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.yaml" \
        "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-93000001/sbxenv.yaml"
    assert_file_not_contains "$CASE/overlay.yaml" "$HOME/.config/sbx"
    record=$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-93000001.json
    assert_file_contains "$record" "\"workspace_layer\":\"$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml\""

    # A layer left under the old root is not a fallback: it is neither merged
    # nor mounted, and its mount source never reaches the overlay.
    new_case config_root_old_ignored
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/sbx/workspaces/$FIXTURE_WORKSPACE/kube"
    : > "$HOME/.config/sbx/workspaces/$FIXTURE_WORKSPACE/kube/config"
    cat > "$HOME/.config/sbx/global.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
env:
  OLD_ROOT_FLAG: "stale"
additionalWorkspaces:
  - path: /etc
EOF
    cat > "$HOME/.config/sbx/workspaces/$FIXTURE_WORKSPACE.yaml" <<EOF
schemaVersion: "1"
agent: shell
env:
  OLD_WORKSPACE_FLAG: "stale"
additionalWorkspaces:
  - path: $HOME/.config/sbx/workspaces/$FIXTURE_WORKSPACE/kube
    readOnly: true
EOF
    chmod 600 "$HOME/.config/sbx/workspaces/$FIXTURE_WORKSPACE.yaml"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=93000002 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_not_contains "$CASE/overlay.yaml" "OLD_ROOT_FLAG"
    assert_file_not_contains "$CASE/overlay.yaml" "OLD_WORKSPACE_FLAG"
    assert_file_not_contains "$CASE/overlay.yaml" "$HOME/.config/sbx"
    record=$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-93000002.json
    assert_file_contains "$record" "\"workspace_layer\":\"$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml\""

    # bootstrap writes the layout under the new root and never touches the old.
    new_case config_root_bootstrap
    run_in "$HOME" bootstrap --workspace "$FIXTURE_WORKSPACE"
    assert_status 0
    assert_file_exists "$HOME/.config/multica-sbx/global.yaml"
    assert_dir_exists "$HOME/.config/multica-sbx/workspaces"
    assert_file_absent "$HOME/.config/sbx/global.yaml"
}

case_workspace_layer() {
    # The fourth layer merges second and carries a workspace fact into the
    # overlay; the run with another workspace id merges none of it (spec 0003's
    # sixth amendment).
    new_case workspace_layer_present
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91010001 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_ACCOUNT_ID: "acct-workspace-one"'
    assert_file_contains "$CASE/overlay.yaml" "MULTICA_WORKSPACE_ID: \"$FIXTURE_WORKSPACE\""
    assert_create_layer_order \
        "$HOME/.config/multica-sbx/global.yaml" \
        "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" \
        "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.yaml" \
        "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91010001/sbxenv.yaml"
    assert_exec_layer_order \
        "$HOME/.config/multica-sbx/global.yaml" \
        "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" \
        "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.yaml" \
        "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91010001/sbxenv.yaml"
    ws_layer=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml
    record=$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91010001.json
    assert_file_contains "$record" "\"workspace_id\":\"$FIXTURE_WORKSPACE\""
    assert_file_contains "$record" "\"workspace_layer\":\"$ws_layer\""
    assert_file_contains "$record" '"custom_services":[]'
    assert_file_empty "$CASE/secret.log"

    # A different workspace id reads its own layer, so the account id is not
    # there to merge.
    new_case workspace_layer_other
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    other=99999999-8888-4777-8666-555555555555
    MULTICA_WORKSPACE_ID=$other MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91010002 \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_file_not_contains "$CASE/overlay.yaml" "CLOUDFLARE_ACCOUNT_ID"
    assert_file_not_contains "$CASE/overlay.yaml" "$FIXTURE_WORKSPACE"
    assert_file_contains "$CASE/overlay.yaml" "MULTICA_WORKSPACE_ID: \"$other\""
    if grep -F 'env create' "$CASE/sbx.log" | grep -Fq 'workspaces/'; then
        not_ok "create carried a workspace layer that does not exist"
    else
        ok "create carried no workspace layer, because this id has none"
    fi
    record=$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91010002.json
    assert_file_contains "$record" "\"workspace_layer\":\"$HOME/.config/multica-sbx/workspaces/$other.yaml\""

    # The layer is optional: an absent file is the closed behaviour and the
    # record still names the path it resolved.
    new_case workspace_layer_absent
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91010003 run_in "$HOME/work/repo"
    assert_status 0
    record=$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91010003.json
    assert_file_contains "$record" "\"workspace_layer\":\"$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml\""

    # Identity fails closed: no variable, no run, and nothing is asked of sbx.
    new_case workspace_id_unset
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    unset MULTICA_WORKSPACE_ID
    MULTICA_TASK_ID=91010004 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "MULTICA_WORKSPACE_ID is unset"
    assert_err_contains "--workspace <uuid>"
    assert_err_not_contains "image pin"
    assert_file_empty "$CASE/sbx.log"

    # Not a UUID: refused rather than sanitized into a path.
    new_case workspace_id_not_uuid
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_WORKSPACE_ID=../../etc MULTICA_TASK_ID=91010005 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "is not a UUID"
    assert_file_empty "$CASE/sbx.log"

    # A run started by hand names its workspace on the command line, and the
    # flag is the launcher's: Pi never sees it.
    new_case workspace_by_hand
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    unset MULTICA_WORKSPACE_ID
    SBX_RUN=91010006 run_in "$HOME/work/repo" --workspace "$FIXTURE_WORKSPACE" \
        --model deepseek/deepseek-v4-flash
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_ACCOUNT_ID: "acct-workspace-one"'
    assert_file_contains "$CASE/overlay.yaml" "MULTICA_WORKSPACE_ID: \"$FIXTURE_WORKSPACE\""
    assert_exec_not_contains "--workspace"
}

case_workspace_custom_secrets() {
    # One registration per sidecar entry, after create and before the preflight,
    # named to this sandbox alone; the overlay carries the placeholder and no
    # custom-secret block (spec 0003's sixth amendment).
    new_case workspace_sidecar
    make_repo "$HOME/work/repo"
    printf '#!/bin/sh\n' > "$HOME/work/repo/.multica/preflight"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91010007 run_in "$HOME/work/repo"
    assert_status 0
    sandbox=sbx-multica-sandbox-mir-334-91010007
    assert_sbx_contains "secret set-custom --sandbox $sandbox --host api.cloudflare.com --env CLOUDFLARE_API_TOKEN --placeholder sbx-cs-test-one --command security find-generic-password -s sbx-cf -w"
    assert_sbx_order "env create --name $sandbox" "secret set-custom --sandbox $sandbox" ".multica/preflight"
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_API_TOKEN: "sbx-cs-test-one"'
    assert_file_not_contains "$CASE/overlay.yaml" "customSecrets"
    assert_file_not_contains "$CASE/overlay.yaml" "custom:"
    assert_file_not_contains "$CASE/overlay.yaml" "security find-generic-password"
    if grep -F 'set-custom' "$CASE/sbx.log" | grep -Fqv -- '--sandbox'; then
        not_ok "a set-custom ran without --sandbox"
    else
        ok "every set-custom named a sandbox"
    fi
    record=$HOME/.local/state/sbx/runs/$sandbox.json
    assert_file_contains "$record" '"custom_services":["cloudflare"]'
    assert_file_contains "$record" "\"workspace_layer\":\"$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml\""
    # MULTICA_PI_SBX_KEEP keeps the entry, the sandbox and the record together:
    # the registration is logged and no removal follows it.
    assert_file_contains "$CASE/secret.log" "secret set-custom --sandbox $sandbox"
    assert_file_not_contains "$CASE/secret.log" "secret rm"
    assert_err_contains "keeping sandbox $sandbox"

    # A normal exit removes exactly the entries the run registered.
    new_case workspace_sidecar_removal
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    MULTICA_TASK_ID=91010008 run_in "$HOME/work/repo"
    assert_status 0
    sandbox=sbx-multica-sandbox-mir-334-91010008
    assert_file_contains "$CASE/secret.log" "secret rm --sandbox $sandbox --placeholder sbx-cs-test-one --force"
    rows=$(grep -c -F 'secret rm' "$CASE/secret.log")
    if [ "$rows" = "1" ]; then
        ok "one removal for the one entry registered"
    else
        not_ok "removal rows (want 1, got $rows): $(cat "$CASE/secret.log")"
    fi
    assert_file_absent "$HOME/.local/state/sbx/runs/$sandbox.json"
    assert_file_absent "$HOME/.local/state/sbx/runs/$sandbox/secrets"

    # A registration that fails removes the partial sandbox and fails the
    # launch, so Pi never starts in a sandbox the declaration did not reach.
    new_case workspace_sidecar_failure
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    SBX_SECRET_FAIL=1 MULTICA_TASK_ID=91010015 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "could not register a custom proxy secret"
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-91010015"
    assert_file_absent "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91010015.json"
    assert_exec_not_contains " -- pi"

    # A signalled run removes them too.
    new_case workspace_sidecar_signal
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    MULTICA_TASK_ID=91010009 SBX_EXEC_SLEEP=5 run_signal "$HOME/work/repo"
    n=0
    while [ "$n" -lt 100 ]; do
        if grep -Fq 'secret set-custom' "$CASE/sbx.log" 2>/dev/null; then
            break
        fi
        sleep 0.1
        n=$((n + 1))
    done
    kill -TERM "$RUN_PID" 2>/dev/null || true
    wait "$RUN_PID"
    assert_file_contains "$CASE/secret.log" "secret rm --sandbox sbx-multica-sandbox-mir-334-91010009 --placeholder sbx-cs-test-one --force"
}

# One sidecar per scope, read in merge order: the per-repository sidecar wins a
# service name the workspace sidecar repeats, and a service that is one file's
# last entry and the next file's first is still two declarations.
case_sidecar_precedence() {
    # The boundary case: one service in each sidecar, declared last in the
    # repository's and first in the workspace's, and the same name in both.
    new_case sidecar_boundary
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    write_repo_sidecar
    MULTICA_TASK_ID=91010101 run_in "$HOME/work/repo"
    assert_status 0
    sandbox=sbx-multica-sandbox-mir-334-91010101
    assert_sbx_contains "secret set-custom --sandbox $sandbox --host api.cloudflare.com --env CLOUDFLARE_API_TOKEN --placeholder sbx-cs-repo --command security find-generic-password -s sbx-repo-cf -w"
    rows=$(grep -c -F 'secret set-custom' "$CASE/sbx.log")
    if [ "$rows" = "1" ]; then
        ok "one registration for the service both scopes declare"
    else
        not_ok "registrations (want 1, got $rows): $(cat "$CASE/sbx.log")"
    fi
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_API_TOKEN: "sbx-cs-repo"'
    assert_file_not_contains "$CASE/overlay.yaml" "sbx-cs-test-one"
    assert_file_not_contains "$CASE/overlay.yaml" "sbx-repo-cf"

    # Two services, one per scope: both are registered, each from its own file.
    new_case sidecar_two_scopes
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    cat > "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.secrets.yaml" <<'EOF'
schemaVersion: "1"
custom:
  grafana:
    host: grafana.example.test
    env: GRAFANA_TOKEN
    placeholder: sbx-cs-grafana
    command: sbxc-read grafana
EOF
    chmod 600 "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.secrets.yaml"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91010102 run_in "$HOME/work/repo"
    assert_status 0
    sandbox=sbx-multica-sandbox-mir-334-91010102
    assert_sbx_contains "secret set-custom --sandbox $sandbox --host grafana.example.test --env GRAFANA_TOKEN --placeholder sbx-cs-grafana --command sbxc-read grafana"
    assert_sbx_contains "secret set-custom --sandbox $sandbox --host api.cloudflare.com --env CLOUDFLARE_API_TOKEN --placeholder sbx-cs-test-one"
    assert_file_contains "$CASE/overlay.yaml" 'GRAFANA_TOKEN: "sbx-cs-grafana"'
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_API_TOKEN: "sbx-cs-test-one"'
    assert_file_contains "$HOME/.local/state/sbx/runs/$sandbox.json" '"custom_services":["grafana","cloudflare"]'

    # A more specific entry declares host substitution only and puts nothing
    # into the sandbox's environment -- no `env:`, no `placeholder:` -- while a
    # broader sidecar repeats the same service name with both. The run
    # registers the specific entry without `--env`, so the sandbox holds no
    # such variable, and the readback reports none either: the filtered
    # extraction still marks the service seen, because `host:` is selected too.
    new_case sidecar_specific_without_env
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    cat > "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.secrets.yaml" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    command: security find-generic-password -s sbx-repo-cf -w
EOF
    chmod 600 "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.secrets.yaml"
    MULTICA_TASK_ID=91010109 run_in "$HOME/work/repo"
    assert_status 0
    sandbox=sbx-multica-sandbox-mir-334-91010109
    assert_sbx_contains "secret set-custom --sandbox $sandbox --host api.cloudflare.com --command security find-generic-password -s sbx-repo-cf -w"
    assert_file_not_contains "$CASE/overlay.yaml" "CLOUDFLARE_API_TOKEN"
    run_in "$HOME/work/repo" env --workspace "$FIXTURE_WORKSPACE"
    assert_status 0
    assert_out_not_contains "CLOUDFLARE_API_TOKEN"
    assert_out_not_contains "sbx-cs-test-one"

    # The project sidecar is between the two: it wins a service name the
    # workspace sidecar repeats and loses one the repository's declares.
    new_case sidecar_project_beats_workspace
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    write_project_sidecar "$FIXTURE_PROJECT"
    MULTICA_TASK_ID=91010107 run_in "$HOME/work/repo"
    assert_status 0
    sandbox=sbx-multica-sandbox-mir-334-91010107
    assert_sbx_contains "secret set-custom --sandbox $sandbox --host api.cloudflare.com --env CLOUDFLARE_API_TOKEN --placeholder sbx-cs-project --command security find-generic-password -s sbx-project-cf -w"
    rows=$(grep -c -F 'secret set-custom' "$CASE/sbx.log")
    if [ "$rows" = "1" ]; then
        ok "one registration for the service the workspace and project sidecars declare"
    else
        not_ok "registrations (want 1, got $rows): $(cat "$CASE/sbx.log")"
    fi
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_API_TOKEN: "sbx-cs-project"'
    assert_file_not_contains "$CASE/overlay.yaml" "sbx-cs-test-one"

    new_case sidecar_repo_beats_project
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    write_project_sidecar "$FIXTURE_PROJECT"
    write_repo_sidecar
    MULTICA_TASK_ID=91010108 run_in "$HOME/work/repo"
    assert_status 0
    sandbox=sbx-multica-sandbox-mir-334-91010108
    assert_sbx_contains "secret set-custom --sandbox $sandbox --host api.cloudflare.com --env CLOUDFLARE_API_TOKEN --placeholder sbx-cs-repo --command security find-generic-password -s sbx-repo-cf -w"
    rows=$(grep -c -F 'secret set-custom' "$CASE/sbx.log")
    if [ "$rows" = "1" ]; then
        ok "one registration for the service all three sidecars declare"
    else
        not_ok "registrations (want 1, got $rows): $(cat "$CASE/sbx.log")"
    fi
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_API_TOKEN: "sbx-cs-repo"'
    assert_file_not_contains "$CASE/overlay.yaml" "sbx-cs-project"

    # An inline comment is a comment, not part of the value: the spec's own
    # sidecar example annotates header: and format:, and an unstripped comment
    # would travel into set-custom as the host's tail.
    new_case sidecar_inline_comments
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    mkdir -p "$HOME/.config/multica-sbx/workspaces"
    cat > "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com            # the workspace's host
    env: CLOUDFLARE_API_TOKEN
    placeholder: sbx-cs-test-one        # the sandbox sees this
    header: Authorization               # optional; the default
    format: "Bearer %s"                 # optional; the default
    command: security find-generic-password -s sbx-cf -w   # the host source
EOF
    chmod 600 "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml"
    MULTICA_TASK_ID=91010103 run_in "$HOME/work/repo"
    assert_status 0
    sandbox=sbx-multica-sandbox-mir-334-91010103
    assert_sbx_contains "secret set-custom --sandbox $sandbox --host api.cloudflare.com --env CLOUDFLARE_API_TOKEN --placeholder sbx-cs-test-one --header Authorization --format Bearer %s --command security find-generic-password -s sbx-cf -w"
    assert_sbx_not_contains "# the workspace's host"
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_API_TOKEN: "sbx-cs-test-one"'

    # The run directory keeps the selectors alone: a value: literal lives in the
    # declaration the launch resolved, never in the record `gc` reads.
    new_case sidecar_selectors_only
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    mkdir -p "$HOME/.config/multica-sbx/workspaces"
    cat > "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    env: CLOUDFLARE_API_TOKEN
    placeholder: sbx-cs-test-one
    value: the-literal-credential
EOF
    chmod 600 "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91010104 run_in "$HOME/work/repo"
    assert_status 0
    sandbox=sbx-multica-sandbox-mir-334-91010104
    run_dir=$HOME/.local/state/sbx/runs/$sandbox
    assert_sbx_contains "secret set-custom --sandbox $sandbox --host api.cloudflare.com --env CLOUDFLARE_API_TOKEN --placeholder sbx-cs-test-one --value the-literal-credential"
    assert_file_contains "$run_dir/secrets" "sbx-cs-test-one"
    assert_file_not_contains "$run_dir/secrets" "the-literal-credential"
    assert_mode "$run_dir/secrets" 600

    # A mode of its own, not merely "not group-readable": a 0700 sidecar is
    # refused like a 0644 one.
    new_case sidecar_mode_700
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    chmod 700 "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml"
    MULTICA_TASK_ID=91010105 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "is mode 700"
    assert_sbx_not_contains "env create"

    # The launcher's own env: names are the run layer's to write: a workspace
    # layer naming one adds no second row to the mapping.
    new_case workspace_env_no_duplicate
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    mkdir -p "$HOME/.config/multica-sbx/workspaces"
    cat > "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" <<EOF
schemaVersion: "1"
agent: shell
env:
  MULTICA_REPO_CHECKOUT_MODE: "isolated"
  MULTICA_WORKSPACE_ID: "00000000-0000-4000-8000-000000000000"
  CLOUDFLARE_ACCOUNT_ID: "acct-workspace-one"
EOF
    chmod 600 "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91010106 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_ACCOUNT_ID: "acct-workspace-one"'
    mode_rows=$(grep -c 'MULTICA_REPO_CHECKOUT_MODE:' "$CASE/overlay.yaml")
    if [ "$mode_rows" = "1" ]; then
        ok "the launcher's checkout-mode row is written once"
    else
        not_ok "checkout-mode rows (want 1, got $mode_rows)"
    fi
    ws_rows=$(grep -c 'MULTICA_WORKSPACE_ID:' "$CASE/overlay.yaml")
    if [ "$ws_rows" = "1" ]; then
        ok "the resolved workspace id is written once"
    else
        not_ok "workspace id rows (want 1, got $ws_rows)"
    fi
    assert_file_contains "$CASE/overlay.yaml" "MULTICA_WORKSPACE_ID: \"$FIXTURE_WORKSPACE\""
    assert_file_not_contains "$CASE/overlay.yaml" "00000000-0000-4000-8000-000000000000"
}

case_workspace_refusals() {
    # A declaration that sets env: and no placeholder: would create a sandbox
    # holding the real value, so it is refused before the sandbox exists.
    new_case sidecar_no_placeholder
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    sidecar=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml
    mkdir -p "$(dirname "$sidecar")"
    cat > "$sidecar" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    env: CLOUDFLARE_API_TOKEN
    command: security find-generic-password -s sbx-cf -w
EOF
    chmod 600 "$sidecar"
    MULTICA_TASK_ID=91010010 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "sets env: CLOUDFLARE_API_TOKEN with no placeholder:"
    assert_sbx_not_contains "env create"

    # A sidecar at a wider mode is refused: it names a host command that
    # answers a credential.
    new_case sidecar_wider_mode
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_workspace_sidecar "$FIXTURE_WORKSPACE"
    chmod 644 "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml"
    MULTICA_TASK_ID=91010011 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "is mode 644"
    assert_err_contains "must be 0600"
    assert_sbx_not_contains "env create"

    # A sidecar inside the checkout is refused even when its layer is absent:
    # a checkout is the one place a run's credentials never live.
    new_case sidecar_in_checkout
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/work/repo/cfg/multica-sbx/workspaces"
    cat > "$HOME/work/repo/cfg/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    env: CLOUDFLARE_API_TOKEN
    placeholder: sbx-cs-test-one
    command: security find-generic-password -s sbx-cf -w
EOF
    chmod 600 "$HOME/work/repo/cfg/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml"
    XDG_CONFIG_HOME=$HOME/work/repo/cfg MULTICA_TASK_ID=91010012 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "is inside the checkout"
    assert_sbx_not_contains "env create"

    new_case sidecar_placeholder_without_env
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    sidecar=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml
    mkdir -p "$(dirname "$sidecar")"
    cat > "$sidecar" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    placeholder: sbx-cs-test-one
    command: security find-generic-password -s sbx-cf -w
EOF
    chmod 600 "$sidecar"
    MULTICA_TASK_ID=91010013 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "declares a placeholder: but no env:"
    assert_sbx_not_contains "env create"

    new_case sidecar_two_sources
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    sidecar=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.secrets.yaml
    mkdir -p "$(dirname "$sidecar")"
    cat > "$sidecar" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    env: CLOUDFLARE_API_TOKEN
    placeholder: sbx-cs-test-one
    command: security find-generic-password -s sbx-cf -w
    value: literal
EOF
    chmod 600 "$sidecar"
    MULTICA_TASK_ID=91010014 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "declares two sources"
    assert_sbx_not_contains "env create"
}

case_workspace_widening() {
    # The fourth layer may name values and never widen the run: validate_layer's
    # refusals apply to it unchanged.
    new_case ws_lifecycle
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx/workspaces"
    cat > "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
lifecycle:
  initialize:
    - command: echo no
EOF
    MULTICA_TASK_ID=91010020 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "lifecycle"
    assert_sbx_not_contains "env create"

    new_case ws_ports
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx/workspaces"
    cat > "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
ports: ["8080:80"]
EOF
    MULTICA_TASK_ID=91010021 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "publishes ports"
    assert_sbx_not_contains "env create"

    new_case ws_flow_workspaces
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx/workspaces"
    cat > "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
additionalWorkspaces: [{path: /etc}]
EOF
    MULTICA_TASK_ID=91010022 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "flow-style"
    assert_sbx_not_contains "env create"

    new_case ws_workdir_redirect
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx/workspaces" "$CASE/elsewhere"
    cat > "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" <<EOF
schemaVersion: "1"
agent: shell
workspace: $CASE/elsewhere
EOF
    MULTICA_TASK_ID=91010023 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "redirect the workdir"
    assert_sbx_not_contains "env create"

    new_case ws_mount_outside
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx/workspaces"
    cat > "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
additionalWorkspaces:
  - path: /etc
EOF
    MULTICA_TASK_ID=91010024 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "outside the closed set"
    assert_sbx_not_contains "env create"

    new_case ws_in_checkout
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/work/repo/cfg/multica-sbx/workspaces"
    cat > "$HOME/work/repo/cfg/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
env:
  CLOUDFLARE_ACCOUNT_ID: "acct-workspace-one"
EOF
    XDG_CONFIG_HOME=$HOME/work/repo/cfg MULTICA_TASK_ID=91010025 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "is inside the checkout"
    assert_sbx_not_contains "env create"
}

case_project_layer() {
    # The project layer merges third, between the workspace and the repository,
    # and its facts reach the overlay (spec 0003's seventh amendment).
    new_case project_layer_present
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_project_layer "$FIXTURE_PROJECT"
    MULTICA_PROJECT_ID=$FIXTURE_PROJECT MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91020001 \
        run_in "$HOME/work/repo"
    assert_status 0
    sandbox=sbx-multica-sandbox-mir-334-91020001
    record=$HOME/.local/state/sbx/runs/$sandbox.json
    overlay=$HOME/.local/state/sbx/runs/$sandbox/sbxenv.yaml
    project_layer=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml
    # The more specific scope declares the name, so its value is the one the
    # overlay carries and the workspace's is shadowed.
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_ACCOUNT_ID: "acct-project-one"'
    assert_file_not_contains "$CASE/overlay.yaml" 'acct-workspace-one'
    assert_create_layer_order \
        "$HOME/.config/multica-sbx/global.yaml" \
        "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" \
        "$project_layer" \
        "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.yaml" \
        "$overlay"
    assert_exec_layer_order \
        "$HOME/.config/multica-sbx/global.yaml" \
        "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" \
        "$project_layer" \
        "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.yaml" \
        "$overlay"
    assert_file_contains "$record" "\"project_id\":\"$FIXTURE_PROJECT\""
    assert_file_contains "$record" "\"project_layer\":\"$project_layer\""

    # Another project id reads its own layer, so the fixture's project fact is
    # not there to merge.
    new_case project_layer_other
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_project_layer "$FIXTURE_PROJECT"
    other=33333333-4444-4555-8666-777777777777
    MULTICA_PROJECT_ID=$other MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91020002 \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_file_not_contains "$CASE/overlay.yaml" "CLOUDFLARE_ACCOUNT_ID"
    # The absent scope is skipped without reordering the rest: the sequence is
    # asserted whole rather than by the absence of a `projects/` substring.
    assert_create_layer_order \
        "$HOME/.config/multica-sbx/global.yaml" \
        "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.yaml" \
        "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91020002/sbxenv.yaml"
    assert_exec_layer_order \
        "$HOME/.config/multica-sbx/global.yaml" \
        "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.yaml" \
        "$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91020002/sbxenv.yaml"
    record=$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91020002.json
    assert_file_contains "$record" "\"project_id\":\"$other\""
    assert_file_contains "$record" "\"project_layer\":\"$HOME/.config/multica-sbx/projects/$other.yaml\""

    # The identity the platform does not supply is derived from the ticket: the
    # fake CLI answers `issue get` with the project its issue belongs to, so the
    # derivation is asserted rather than assumed.
    new_case project_from_marker
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_project_layer "$FIXTURE_PROJECT"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91020003 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_ACCOUNT_ID: "acct-project-one"'
    assert_sbx_contains "projects/$FIXTURE_PROJECT.yaml"
    record=$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91020003.json
    assert_file_contains "$record" "\"project_id\":\"$FIXTURE_PROJECT\""

    # The variable wins over the marker: a run handed an id needs no derivation.
    new_case project_id_env
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_project_layer "$FIXTURE_PROJECT"
    FAKE_PROJECT_ID='' MULTICA_PROJECT_ID=$FIXTURE_PROJECT MULTICA_PI_SBX_KEEP=1 \
        MULTICA_TASK_ID=91020004 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_ACCOUNT_ID: "acct-project-one"'

    # The flag wins over the host variable, and the sandbox names the id the run
    # merged rather than the copy the host shell carried.
    new_case project_flag_over_env
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_project_layer "$FIXTURE_PROJECT"
    other=33333333-4444-4555-8666-777777777777
    MULTICA_PROJECT_ID=$other MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91020006 \
        run_in "$HOME/work/repo" --project "$FIXTURE_PROJECT"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_ACCOUNT_ID: "acct-project-one"'
    assert_file_contains "$CASE/overlay.yaml" "MULTICA_PROJECT_ID: \"$FIXTURE_PROJECT\""
    assert_file_not_contains "$CASE/overlay.yaml" "$other"

    # No project, no layer, no directory: the run starts, carries nothing and
    # says nothing.
    new_case project_absent
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_project_layer "$FIXTURE_PROJECT"
    FAKE_PROJECT_ID='' MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91020005 \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_file_not_contains "$CASE/overlay.yaml" "CLOUDFLARE_ACCOUNT_ID"
    if grep -F 'env create' "$CASE/sbx.log" | grep -Fq 'projects/'; then
        not_ok "create carried a project layer for a run with no project"
    else
        ok "create carried no project layer, because the run resolved no project"
    fi
    record=$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-334-91020005.json
    assert_file_contains "$record" '"project_id":""'
    assert_file_contains "$record" '"project_layer":""'
    assert_err_not_contains "$FIXTURE_PROJECT"

    # A run started by hand names its project on the command line, and the flag
    # is the launcher's: Pi never sees it.
    new_case project_by_hand
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_project_layer "$FIXTURE_PROJECT"
    FAKE_PROJECT_ID='' SBX_RUN=91020006 \
        run_in "$HOME/work/repo" --project "$FIXTURE_PROJECT" \
        --model deepseek/deepseek-v4-flash
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" 'CLOUDFLARE_ACCOUNT_ID: "acct-project-one"'
    assert_exec_not_contains "--project"

    # A project id that is not a UUID is refused rather than sanitized into a
    # path, on the workspace's terms.
    new_case project_id_not_uuid
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_PROJECT_ID=../../etc MULTICA_TASK_ID=91020007 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "is not a UUID"
    assert_sbx_not_contains "env create"

    # Only the marker reaches an issue: a ticket resolved from SBX_TICKET names
    # no issue and so derives no project.
    new_case project_not_from_ticket
    make_repo "$HOME/work/repo"
    rm -f "$HOME/work/repo/.multica/daemon_task_context.json"
    write_pin
    write_layers
    write_project_layer "$FIXTURE_PROJECT"
    SBX_TICKET=mir-999 MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91020008 \
        run_in "$HOME/work/repo"
    assert_status 0
    assert_file_not_contains "$CASE/overlay.yaml" "CLOUDFLARE_ACCOUNT_ID"
    record=$HOME/.local/state/sbx/runs/sbx-multica-sandbox-mir-999-91020008.json
    assert_file_contains "$record" '"project_id":""'
}

case_project_credentials() {
    # Exactly one credential directory per role is mounted and named, at the most
    # specific scope that carries one; the broader scopes' directories appear in
    # neither the overlay's env: nor its mount set (spec 0003's seventh
    # amendment).
    new_case workspace_kube_only
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    ws_dirs=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE
    mkdir -p "$ws_dirs/kube"
    : > "$ws_dirs/kube/config"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91030001 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" "KUBECONFIG: \"$ws_dirs/kube/config\""
    assert_overlay_readonly "$ws_dirs/kube"
    assert_file_not_contains "$CASE/overlay.yaml" "AWS_CONFIG_FILE"

    new_case project_kube_wins
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    ws_dirs=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE
    pr_dirs=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT
    mkdir -p "$ws_dirs/kube" "$pr_dirs/kube"
    : > "$ws_dirs/kube/config"
    : > "$pr_dirs/kube/config"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91030002 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" "KUBECONFIG: \"$pr_dirs/kube/config\""
    assert_overlay_readonly "$pr_dirs/kube"
    assert_overlay_unmounted "$ws_dirs/kube"

    new_case repo_kube_wins
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    ws_dirs=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE
    pr_dirs=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT
    cred=$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox
    mkdir -p "$ws_dirs/kube" "$pr_dirs/kube" "$cred/kube"
    : > "$ws_dirs/kube/config"
    : > "$pr_dirs/kube/config"
    : > "$cred/kube/config"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91030003 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" "KUBECONFIG: \"$cred/kube/config\""
    assert_overlay_readonly "$cred/kube"
    assert_overlay_unmounted "$ws_dirs/kube"
    assert_overlay_unmounted "$pr_dirs/kube"
    assert_file_not_contains "$CASE/overlay.yaml" "$HOME/.config/multica-sbx/projects"

    # The roles resolve one at a time: the most specific holder of each role wins
    # that role, and the other two are a broader scope's.
    new_case roles_resolve_apart
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    ws_dirs=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE
    pr_dirs=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT
    mkdir -p "$ws_dirs/aws" "$pr_dirs/gcloud"
    : > "$ws_dirs/aws/config"
    : > "$ws_dirs/aws/credentials"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91030004 run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" "AWS_CONFIG_FILE: \"$ws_dirs/aws/config\""
    assert_file_contains "$CASE/overlay.yaml" "AWS_SHARED_CREDENTIALS_FILE: \"$ws_dirs/aws/credentials\""
    assert_file_contains "$CASE/overlay.yaml" "CLOUDSDK_CONFIG: \"$pr_dirs/gcloud\""
    assert_overlay_readonly "$ws_dirs/aws"
    assert_overlay_readonly "$pr_dirs/gcloud"
    assert_file_not_contains "$CASE/overlay.yaml" "KUBECONFIG"
}

# --------------------------------------------------------- the env readback ----
#
# `env` is proved over the fake's invocation log and a fixture $HOME: it answers
# from files, so no sandbox, no image pin and no `sbx` verb is involved, and its
# renderings carry a sidecar's declared placeholder rather than any value.

case_env_readback() {
    # The default rendering: one NAME=VALUE line per name, name-sorted, the four
    # path names at the most specific scope that carries each directory, a
    # sidecar's declared placeholder for a proxied name, and one service line
    # after the names -- with the daemon unreachable and no image pin written.
    new_case env_print
    make_repo "$HOME/work/repo"
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_project_layer "$FIXTURE_PROJECT"
    write_env_sidecar "$FIXTURE_WORKSPACE"
    ws_dirs=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE
    pr_dirs=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT
    repo_dirs=$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox
    mkdir -p "$ws_dirs/kube" "$pr_dirs/aws" "$repo_dirs/gcloud"
    SBX_LS_ERROR="the daemon is not running"
    export SBX_LS_ERROR
    run_in "$HOME/work/repo" env --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    unset SBX_LS_ERROR
    assert_status 0
    cat > "$CASE/want" <<EOF
AWS_CONFIG_FILE=$pr_dirs/aws/config
AWS_SHARED_CREDENTIALS_FILE=$pr_dirs/aws/credentials
CLOUDFLARE_ACCOUNT_ID=acct-project-one
CLOUDFLARE_API_TOKEN=sbx-cs-test-one
CLOUDSDK_CONFIG=$repo_dirs/gcloud
GLOBAL_FLAG=one
GRAFANA_TOKEN=sbx-cs-grafana
KUBECONFIG=$ws_dirs/kube/config
REPO_FLAG=two
service github (proxied)
EOF
    assert_out_is "$CASE/want"
    # The value a fixture sidecar declares is in no rendering and in no stderr:
    # the readback reads an entry's env: and its placeholder:, never its source.
    assert_out_not_contains "sbx-secret-value-4310"
    assert_err_not_contains "sbx-secret-value-4310"
    # No sandbox, no image pin and no `sbx` verb at all: the fake logs every
    # invocation, so an empty log is the proof, and a stopped daemon is not this
    # verb's problem.
    assert_file_empty "$CASE/sbx.log"
    assert_file_absent "$HOME/.local/state/sbx/runs"

    # The four path names follow the most-specific-scope rule: the repository's
    # kube/ displaces the project's and the workspace's, and neither broader
    # directory is named.
    new_case env_most_specific_path
    make_repo "$HOME/work/repo"
    write_layers
    ws_dirs=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE
    pr_dirs=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT
    repo_dirs=$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox
    mkdir -p "$ws_dirs/kube" "$pr_dirs/kube" "$repo_dirs/kube"
    run_in "$HOME/work/repo" env --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    assert_status 0
    assert_out_contains "KUBECONFIG=$repo_dirs/kube/config"
    assert_out_not_contains "$ws_dirs/kube"
    assert_out_not_contains "$pr_dirs/kube"
    assert_out_contains "REPO_FLAG=two"

    # A scope that carries no directory contributes none of the four names, and
    # the readback names the role on stderr: the same closed behaviour a run has,
    # with the reason a seat asking about the missing name needs.
    new_case env_no_dirs
    make_repo "$HOME/work/repo"
    write_layers
    run_in "$HOME/work/repo" env --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    assert_status 0
    assert_out_contains "GLOBAL_FLAG=one"
    assert_out_not_contains "KUBECONFIG"
    assert_out_not_contains "AWS_CONFIG_FILE"
    assert_out_not_contains "CLOUDSDK_CONFIG"
    assert_err_contains "no kube credential directory"
    assert_err_contains "no aws credential directory"
    assert_err_contains "no gcloud credential directory"
}

case_env_rendering() {
    # --json is the parity read: the resolved scope, each name with its value and
    # the scope that supplied it, a proxied name marked with its declared
    # placeholder, and a built-in service by its service name with neither a
    # variable name nor a value.
    new_case env_json
    make_repo "$HOME/work/repo"
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_project_layer "$FIXTURE_PROJECT"
    write_env_sidecar "$FIXTURE_WORKSPACE"
    ws_dirs=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE
    mkdir -p "$ws_dirs/kube"
    run_in "$HOME/work/repo" env --json --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    assert_status 0
    assert_out_contains '"workspace":"'"$FIXTURE_WORKSPACE"'"'
    assert_out_contains '"project":"'"$FIXTURE_PROJECT"'"'
    assert_out_contains '"repo":"miran248/multica-sandbox"'
    assert_out_contains '{"name":"GLOBAL_FLAG","value":"one","scope":"global","proxied":false}'
    assert_out_contains '{"name":"REPO_FLAG","value":"two","scope":"repo","proxied":false}'
    assert_out_contains '{"name":"CLOUDFLARE_ACCOUNT_ID","value":"acct-project-one","scope":"project","proxied":false}'
    assert_out_contains '{"name":"KUBECONFIG","value":"'"$ws_dirs/kube/config"'","scope":"workspace","proxied":false}'
    assert_out_contains '{"name":"CLOUDFLARE_API_TOKEN","value":"sbx-cs-test-one","scope":"workspace","proxied":true}'
    assert_out_contains '{"service":"github","scope":"repo","proxied":true}'
    assert_out_not_contains "sbx-secret-value-4310"
    cp "$CASE/out" "$CASE/json.out"

    # --print names the default rendering and composes with a machine mode, so
    # `env --print --json` is `env --json`.
    run_in "$HOME/work/repo" env --print --json --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    assert_status 0
    if cmp -s "$CASE/json.out" "$CASE/out"; then
        ok "--print --json answers as --json"
    else
        not_ok "--print --json differs from --json: $(cat "$CASE/out")"
    fi

    # One resolution, one rendering: naming both machine modes is refused with
    # the usage line and a failing exit.
    run_in "$HOME/work/repo" env --json --export
    assert_status 2
    assert_err_contains "usage: multica-pi-sbx"
    assert_file_empty "$CASE/out"

    # A role outside the three is refused rather than silently ignored.
    run_in "$HOME/work/repo" env --role docker
    assert_status 2
    assert_err_contains "usage: multica-pi-sbx"
}

case_env_export() {
    # --export prints only the names that carry a value, shell-quoted, so a
    # sourced shell never holds a placeholder.
    new_case env_export
    make_repo "$HOME/work/repo"
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_project_layer "$FIXTURE_PROJECT"
    write_env_sidecar "$FIXTURE_WORKSPACE"
    cat >> "$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE.yaml" <<'EOF'
  QUOTED_FLAG: "it's two words"
EOF
    run_in "$HOME/work/repo" env --export --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    assert_status 0
    cat > "$CASE/want" <<EOF
export CLOUDFLARE_ACCOUNT_ID='acct-project-one'
export GLOBAL_FLAG='one'
export QUOTED_FLAG='it'\\''s two words'
export REPO_FLAG='two'
EOF
    assert_out_is "$CASE/want"
    assert_out_not_contains "CLOUDFLARE_API_TOKEN"
    assert_out_not_contains "GRAFANA_TOKEN"
    assert_out_not_contains "service github"
    assert_out_not_contains "sbx-secret-value-4310"
    # The rendering is shell-quoted, not merely quoted: sourcing it yields the
    # layer's value rather than words split on its spaces.
    got=$( (eval "$(cat "$CASE/out")"; printf '%s|%s' "$QUOTED_FLAG" "$GLOBAL_FLAG") )
    if [ "$got" = "it's two words|one" ]; then
        ok "sourcing --export yields the layer's values"
    else
        not_ok "sourcing --export yields [$got]"
    fi
}

case_env_scope() {
    # A missing workspace, project or checkout is a named non-answer on stderr
    # with an exit 0: inside a command substitution a refusal would read as "no
    # names", which is what hides the typo the stderr line reports.
    new_case env_lenient
    mkdir -p "$HOME/elsewhere"
    unset MULTICA_WORKSPACE_ID
    run_in "$HOME/elsewhere" env
    MULTICA_WORKSPACE_ID=$FIXTURE_WORKSPACE
    export MULTICA_WORKSPACE_ID
    assert_status 0
    assert_out_eq ""
    assert_err_contains "MULTICA_WORKSPACE_ID is unset"
    assert_err_contains "MULTICA_PROJECT_ID is unset"
    assert_err_contains "no checkout"
    assert_file_empty "$CASE/sbx.log"

    # An id that is not a UUID is the same non-answer, not the refusal a run
    # makes: `bootstrap --check` is where a typo'd id is reported.
    new_case env_bad_workspace_id
    mkdir -p "$HOME/elsewhere"
    MULTICA_WORKSPACE_ID=not-a-uuid
    export MULTICA_WORKSPACE_ID
    run_in "$HOME/elsewhere" env
    MULTICA_WORKSPACE_ID=$FIXTURE_WORKSPACE
    export MULTICA_WORKSPACE_ID
    assert_status 0
    assert_err_contains "not a UUID"
    assert_out_eq ""

    # --repo reads a scope from a directory that is not its checkout, and the
    # readback then names no missing checkout because none was needed.
    new_case env_repo_override
    mkdir -p "$HOME/elsewhere"
    write_layers
    run_in "$HOME/elsewhere" env --repo miran248/multica-sandbox
    assert_status 0
    assert_out_contains "REPO_FLAG=two"
    assert_out_contains "service github (proxied)"
    assert_err_not_contains "no checkout"

    # --role narrows the read to that role's names and the scope that supplied
    # its directory, and suppresses the service list and the layers' values.
    new_case env_role_narrows
    make_repo "$HOME/work/repo"
    write_layers
    write_env_sidecar "$FIXTURE_WORKSPACE"
    pr_dirs=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT
    mkdir -p "$pr_dirs/aws"
    run_in "$HOME/work/repo" env --role aws --workspace "$FIXTURE_WORKSPACE" --project "$FIXTURE_PROJECT"
    assert_status 0
    cat > "$CASE/want" <<EOF
AWS_CONFIG_FILE=$pr_dirs/aws/config
AWS_SHARED_CREDENTIALS_FILE=$pr_dirs/aws/credentials
EOF
    assert_out_is "$CASE/want"
    assert_out_not_contains "GLOBAL_FLAG"
    assert_out_not_contains "CLOUDFLARE_API_TOKEN"
    assert_out_not_contains "service github"

    # A role with no directory contributes nothing and is named on stderr like
    # any other absent scope.
    new_case env_role_absent
    make_repo "$HOME/work/repo"
    write_layers
    run_in "$HOME/work/repo" env --role kube --workspace "$FIXTURE_WORKSPACE"
    assert_status 0
    assert_out_eq ""
    assert_err_contains "no kube credential directory"
}

# ------------------------------------------------------ the host wrapper ----
#
# `bin/multica-dsh` is the Dsh profile's command: it exports what the launcher's
# `env --export` answers -- the layer `env:` values and the four path names, no
# proxied name -- and execs the harness, so the child's status and its signal are
# its own. `bootstrap` installs it and `--check` reports it beside every other
# host fact. The fixture harness records the environment and the arguments it
# received, so what the assertions read is the child's view.

case_wrapper_install() {
    # Absent: --check names the path and the command that writes it, writes
    # nothing itself, and is the only check that fails -- so the failing exit is
    # the wrapper's rather than the fixture host's.
    new_case wrapper_check_absent
    run_in "$HOME" bootstrap
    assert_status 0
    rm -f "$HOME/bin/multica-dsh"
    run_in "$HOME" bootstrap --check
    assert_status 1
    assert_report missing "$HOME/bin/multica-dsh; run \`multica-pi-sbx bootstrap\`"
    assert_file_absent "$HOME/bin/multica-dsh"
    others=$(grep -F '[missing]' "$CASE/out" | grep -vcF "$HOME/bin/multica-dsh")
    if [ "$others" = 0 ]; then
        ok "the wrapper is the only failed check"
    else
        not_ok "the failing exit is not the wrapper's: $(cat "$CASE/out")"
    fi

    # bootstrap writes the launcher's companion, mode 0755, and a repeat run
    # writes nothing: the install is the content, not the act.
    new_case wrapper_install
    run_in "$HOME" bootstrap
    assert_status 0
    assert_report created "$HOME/bin/multica-dsh 0755"
    assert_file_exists "$HOME/bin/multica-dsh"
    assert_mode "$HOME/bin/multica-dsh" 755
    if cmp -s "$WRAPPER" "$HOME/bin/multica-dsh"; then
        ok "the install is bin/multica-dsh"
    else
        not_ok "the install differs from bin/multica-dsh"
    fi
    touch -t 202001010000 "$CASE/stamp" "$HOME/bin/multica-dsh"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_report ok "$HOME/bin/multica-dsh 0755"
    if [ -n "$(find "$HOME/bin/multica-dsh" -newer "$CASE/stamp" -print 2>/dev/null)" ]; then
        not_ok "a repeated bootstrap rewrote the wrapper"
    else
        ok "a repeated bootstrap wrote nothing"
    fi

    # Stale: a wrapper older than the launcher beside it is named, fails the
    # check, and one bootstrap replaces it.
    printf '# stale\n' >> "$HOME/bin/multica-dsh"
    run_in "$HOME" bootstrap --check
    assert_status 1
    assert_report missing "$HOME/bin/multica-dsh; run \`multica-pi-sbx bootstrap\`"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_report created "$HOME/bin/multica-dsh 0755"
    if cmp -s "$WRAPPER" "$HOME/bin/multica-dsh"; then
        ok "the stale wrapper is replaced"
    else
        not_ok "the stale wrapper survives a bootstrap"
    fi

    # Right content, wrong mode: the profile could not exec it, so --check names
    # the mode and a bootstrap restores it without rewriting the file.
    chmod 644 "$HOME/bin/multica-dsh"
    run_in "$HOME" bootstrap --check
    assert_status 1
    assert_report fix "$HOME/bin/multica-dsh mode 644, want 0755"
    run_in "$HOME" bootstrap
    assert_status 0
    assert_report fixed "$HOME/bin/multica-dsh 0755"
    assert_mode "$HOME/bin/multica-dsh" 755

    # Run from the launcher's own install -- README's host setup step 4, and the
    # invocation stage 7's drill makes. The companion's source and destination are
    # then one file: nothing can be compared or copied, so an absent wrapper is
    # named with the checkout carrying it, the reports after it still print, and
    # the run fails at the end instead of aborting on a copy onto itself.
    new_case wrapper_installed_launcher
    mkdir -p "$HOME/bin"
    cp "$LAUNCHER" "$HOME/bin/multica-pi-sbx"
    chmod 755 "$HOME/bin/multica-pi-sbx"
    RUN_BIN=$HOME/bin/multica-pi-sbx
    run_in "$HOME" bootstrap
    unset RUN_BIN
    assert_status 1
    assert_report missing "$HOME/bin/multica-dsh; run \`multica-pi-sbx bootstrap\` from the checkout carrying \`bin/multica-dsh\`"
    assert_file_absent "$HOME/bin/multica-dsh"
    assert_report added "egress: global network allow ** over tcp"
    assert_report added "settings: telemetry.disabled=true"
    assert_report next "no image pin; run \`multica-pi-sbx image build\` before a run"

    # Present and executable is the whole report from here: there is no second
    # copy to differ from, and no bootstrap run rewrites it.
    cp "$WRAPPER" "$HOME/bin/multica-dsh"
    chmod 755 "$HOME/bin/multica-dsh"
    RUN_BIN=$HOME/bin/multica-pi-sbx
    run_in "$HOME" bootstrap --check
    unset RUN_BIN
    assert_status 0
    assert_report ok "$HOME/bin/multica-dsh 0755"
    RUN_BIN=$HOME/bin/multica-pi-sbx
    run_in "$HOME" bootstrap
    unset RUN_BIN
    assert_status 0
    assert_report ok "$HOME/bin/multica-dsh 0755"

    # The same absent state reached by a relative spelling from the directory
    # itself: `cd ~/bin && ./multica-pi-sbx bootstrap` has no companion beside it
    # either, so it reports the checkout instead of copying a file that is not
    # there -- and the reports after it still print.
    new_case wrapper_installed_relative
    mkdir -p "$HOME/bin"
    cp "$LAUNCHER" "$HOME/bin/multica-pi-sbx"
    chmod 755 "$HOME/bin/multica-pi-sbx"
    RUN_BIN=./multica-pi-sbx
    run_in "$HOME/bin" bootstrap
    unset RUN_BIN
    assert_status 1
    assert_report missing "$HOME/bin/multica-dsh; run \`multica-pi-sbx bootstrap\` from the checkout carrying \`bin/multica-dsh\`"
    assert_file_absent "$HOME/bin/multica-dsh"
    assert_report added "egress: global network allow ** over tcp"
}

case_wrapper() {
    # The group reaches the child: the layer `env:` values, the four path names at
    # the scope carrying each directory, and no proxied name of either class -- a
    # placeholder in a host shell is a token that authenticates nothing. Every
    # argument is the harness's, and one `sbx` verb is invoked by none of it.
    new_case wrapper_inject
    make_repo "$HOME/work/repo"
    write_layers
    write_workspace_layer "$FIXTURE_WORKSPACE"
    write_project_layer "$FIXTURE_PROJECT"
    write_env_sidecar "$FIXTURE_WORKSPACE"
    MULTICA_PROJECT_ID=$FIXTURE_PROJECT
    export MULTICA_PROJECT_ID
    ws_dirs=$HOME/.config/multica-sbx/workspaces/$FIXTURE_WORKSPACE
    pr_dirs=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT
    repo_dirs=$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox
    mkdir -p "$ws_dirs/kube" "$pr_dirs/aws" "$repo_dirs/gcloud"
    install_wrapper
    run_wrapper "$HOME/work/repo" --model deepseek/deepseek-flash --thinking high
    assert_status 0
    assert_out_eq ""
    assert_file_empty "$CASE/err"
    assert_file_contains "$CASE/dsh.env" "GLOBAL_FLAG=one"
    assert_file_contains "$CASE/dsh.env" "CLOUDFLARE_ACCOUNT_ID=acct-project-one"
    assert_file_contains "$CASE/dsh.env" "REPO_FLAG=two"
    assert_file_contains "$CASE/dsh.env" "KUBECONFIG=$ws_dirs/kube/config"
    assert_file_contains "$CASE/dsh.env" "AWS_CONFIG_FILE=$pr_dirs/aws/config"
    assert_file_contains "$CASE/dsh.env" "AWS_SHARED_CREDENTIALS_FILE=$pr_dirs/aws/credentials"
    assert_file_contains "$CASE/dsh.env" "CLOUDSDK_CONFIG=$repo_dirs/gcloud"
    assert_file_not_contains "$CASE/dsh.env" "CLOUDFLARE_API_TOKEN"
    assert_file_not_contains "$CASE/dsh.env" "GRAFANA_TOKEN"
    assert_file_not_contains "$CASE/dsh.env" "sbx-secret-value-4310"
    assert_file_contains "$CASE/dsh.args" "--model"
    assert_file_contains "$CASE/dsh.args" "deepseek/deepseek-flash"
    assert_file_contains "$CASE/dsh.args" "--thinking"
    assert_file_contains "$CASE/dsh.args" "high"
    assert_file_empty "$CASE/sbx.log"
    assert_file_absent "$HOME/.local/state/sbx/runs"

    # The harness's status is the wrapper's: exec replaces the wrapper, so a child
    # that exits 3 leaves 3, with no removal path of its own behind it.
    DSH_STATUS=3
    export DSH_STATUS
    run_wrapper "$HOME/work/repo"
    unset DSH_STATUS
    assert_status 3

    # A child that dies on SIGTERM leaves the wrapper dead by the same signal,
    # which the shell reports as 128 + 15.
    DSH_MODE=signal
    export DSH_MODE
    run_wrapper "$HOME/work/repo"
    unset DSH_MODE
    assert_status 143

    # A launcher that is there and fails is named, and the seat still starts: an
    # older launcher without the verb, or a read that died, would otherwise leave
    # the seat with an empty group and no lead.
    mv "$HOME/bin/multica-pi-sbx" "$CASE/launcher-link"
    cat > "$HOME/bin/multica-pi-sbx" <<'EOF'
#!/bin/sh
exit 1
EOF
    chmod 755 "$HOME/bin/multica-pi-sbx"
    run_wrapper "$HOME/work/repo"
    assert_status 0
    assert_err_contains "env --export\` failed"
    assert_err_contains "no credential name reached this run"
    assert_file_exists "$CASE/dsh.env"
    rm -f "$HOME/bin/multica-pi-sbx"
    mv "$CASE/launcher-link" "$HOME/bin/multica-pi-sbx"

    # A missing harness is the one refusal: one stderr line naming the path, exit
    # 1, and nothing started.
    rm -f "$HOME/bin/dsh"
    run_wrapper "$HOME/work/repo"
    assert_status 1
    assert_out_eq ""
    assert_err_contains "no harness at $HOME/bin/dsh"
    assert_err_contains "install Dsh"

    # A missing scope is named on stderr and the run still starts: the host seat
    # is the one seat a wrapper may not take offline over a layer it could not
    # read.
    new_case wrapper_missing_scope
    install_wrapper
    mkdir -p "$HOME/elsewhere"
    unset MULTICA_WORKSPACE_ID
    run_wrapper "$HOME/elsewhere"
    MULTICA_WORKSPACE_ID=$FIXTURE_WORKSPACE
    export MULTICA_WORKSPACE_ID
    assert_status 0
    assert_err_contains "MULTICA_WORKSPACE_ID is unset"
    assert_err_contains "no checkout"
    assert_out_eq ""
    assert_file_exists "$CASE/dsh.env"
}

case_project_refusals() {
    # A project layer names values and cannot widen the run: validate_layer's
    # refusals reach it on the workspace's and repository's terms.
    new_case project_lifecycle
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx/projects"
    cat > "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
lifecycle:
  initialize:
    - command: echo no
EOF
    chmod 600 "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml"
    MULTICA_TASK_ID=91040001 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "lifecycle"
    assert_sbx_not_contains "env create"

    new_case project_ports
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx/projects"
    cat > "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
ports: ["8080:80"]
EOF
    chmod 600 "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml"
    MULTICA_TASK_ID=91040002 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "publishes ports"
    assert_sbx_not_contains "env create"

    new_case project_flow_workspaces
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx/projects"
    cat > "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
additionalWorkspaces: [{path: /etc}]
EOF
    chmod 600 "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml"
    MULTICA_TASK_ID=91040003 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "flow-style"
    assert_sbx_not_contains "env create"

    new_case project_workdir_redirect
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx/projects" "$CASE/elsewhere"
    cat > "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml" <<EOF
schemaVersion: "1"
agent: shell
workspace: $CASE/elsewhere
EOF
    chmod 600 "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml"
    MULTICA_TASK_ID=91040004 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "redirect the workdir"
    assert_sbx_not_contains "env create"

    new_case project_mount_outside
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/.config/multica-sbx/projects"
    cat > "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
additionalWorkspaces:
  - path: /etc
EOF
    chmod 600 "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml"
    MULTICA_TASK_ID=91040005 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "outside the closed set"
    assert_sbx_not_contains "env create"

    new_case project_in_checkout
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/work/repo/cfg/multica-sbx/projects"
    cat > "$HOME/work/repo/cfg/multica-sbx/projects/$FIXTURE_PROJECT.yaml" <<'EOF'
schemaVersion: "1"
agent: shell
env:
  CLOUDFLARE_ACCOUNT_ID: "acct-project-one"
EOF
    chmod 600 "$HOME/work/repo/cfg/multica-sbx/projects/$FIXTURE_PROJECT.yaml"
    XDG_CONFIG_HOME=$HOME/work/repo/cfg MULTICA_TASK_ID=91040006 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "is inside the checkout"
    assert_sbx_not_contains "env create"

    # The project's credential directories are admitted read-only, beside the
    # workspace's and the repository's, and by no other path or mode.
    new_case project_kube_admitted
    make_repo "$HOME/work/repo"
    write_pin
    pr_dirs=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT
    mkdir -p "$pr_dirs/kube"
    : > "$pr_dirs/kube/config"
    cat > "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml" <<EOF
schemaVersion: "1"
agent: shell
additionalWorkspaces:
  - path: $pr_dirs/kube
    readOnly: true
EOF
    chmod 600 "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml"
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=91040007 run_in "$HOME/work/repo"
    assert_status 0
    assert_overlay_readonly "$pr_dirs/kube"

    new_case project_kube_read_write
    make_repo "$HOME/work/repo"
    write_pin
    pr_dirs=$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT
    mkdir -p "$pr_dirs/kube"
    cat > "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml" <<EOF
schemaVersion: "1"
agent: shell
additionalWorkspaces:
  - path: $pr_dirs/kube
    readOnly: false
EOF
    chmod 600 "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.yaml"
    MULTICA_TASK_ID=91040008 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "readOnly: true"
    assert_sbx_not_contains "env create"

    new_case project_sidecar_wider_mode
    make_repo "$HOME/work/repo"
    write_pin
    write_project_sidecar "$FIXTURE_PROJECT"
    chmod 644 "$HOME/.config/multica-sbx/projects/$FIXTURE_PROJECT.secrets.yaml"
    MULTICA_TASK_ID=91040009 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "is mode 644"
    assert_sbx_not_contains "env create"

    new_case project_sidecar_in_checkout
    make_repo "$HOME/work/repo"
    write_pin
    mkdir -p "$HOME/work/repo/cfg/multica-sbx/projects"
    cat > "$HOME/work/repo/cfg/multica-sbx/projects/$FIXTURE_PROJECT.secrets.yaml" <<'EOF'
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    env: CLOUDFLARE_API_TOKEN
    placeholder: sbx-cs-project
    command: security find-generic-password -s sbx-project-cf -w
EOF
    chmod 600 "$HOME/work/repo/cfg/multica-sbx/projects/$FIXTURE_PROJECT.secrets.yaml"
    XDG_CONFIG_HOME=$HOME/work/repo/cfg MULTICA_TASK_ID=91040010 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "is inside the checkout"
    assert_sbx_not_contains "env create"
}

case_gc_custom_secrets() {
    # `gc` removes a sandbox-scoped entry only when it can attribute it to a
    # sandbox `sbx ls` does not list; --dry-run changes nothing.
    new_case gc_orphan_entry
    write_pin
    orphans=$HOME/.local/state/sbx/runs/sbx-proj-mir-334-33334444
    mkdir -p "$orphans"
    printf '{"name":"sbx-proj-mir-334-33334444","pid":999999,"started_at":0,"overlay":"","workspace_id":"%s","workspace_layer":"","custom_services":["cloudflare"]}\n' \
        "$FIXTURE_WORKSPACE" > "$orphans.json"
    printf 'cloudflare\037api.cloudflare.com\037CLOUDFLARE_API_TOKEN\037sbx-cs-orphan\n' \
        > "$orphans/secrets"
    : > "$CASE/sandboxes.list"
    run_in "$HOME" gc --dry-run
    assert_status 0
    assert_out_contains "would remove the custom secret cloudflare"
    assert_file_empty "$CASE/secret.log"
    assert_file_exists "$orphans/secrets"

    run_in "$HOME" gc
    assert_status 0
    assert_file_contains "$CASE/secret.log" "secret rm --sandbox sbx-proj-mir-334-33334444 --placeholder sbx-cs-orphan --force"
    assert_file_absent "$orphans.json"
    assert_file_absent "$orphans/secrets"

    # A sandbox `sbx ls` still lists takes its entries with it when `sbx rm`
    # drops it, so gc removes the sandbox and touches no entry: only an
    # unattributable sandbox needs its entries removed one by one.
    new_case gc_listed_entry
    write_pin
    listed=$HOME/.local/state/sbx/runs/sbx-proj-mir-334-55556666
    mkdir -p "$listed"
    printf '{"name":"sbx-proj-mir-334-55556666","pid":999999,"started_at":0,"overlay":"","workspace_id":"%s","workspace_layer":"","custom_services":["cloudflare"]}\n' \
        "$FIXTURE_WORKSPACE" > "$listed.json"
    printf 'cloudflare\037api.cloudflare.com\037CLOUDFLARE_API_TOKEN\037sbx-cs-listed\n' \
        > "$listed/secrets"
    printf 'sbx-proj-mir-334-55556666\n' > "$CASE/sandboxes.list"
    run_in "$HOME" gc
    assert_status 0
    assert_sbx_contains "rm --force sbx-proj-mir-334-55556666"
    assert_file_empty "$CASE/secret.log"

    new_case gc_live_entry
    write_pin
    live=$HOME/.local/state/sbx/runs/sbx-proj-mir-334-77778888
    mkdir -p "$live"
    printf '{"name":"sbx-proj-mir-334-77778888","pid":%s,"started_at":%s,"overlay":"","workspace_id":"%s","workspace_layer":"","custom_services":["cloudflare"]}\n' \
        "$$" "$(date +%s)" "$FIXTURE_WORKSPACE" > "$live.json"
    printf 'cloudflare\037api.cloudflare.com\037CLOUDFLARE_API_TOKEN\037sbx-cs-live\n' \
        > "$live/secrets"
    printf 'sbx-proj-mir-334-77778888\n' > "$CASE/sandboxes.list"
    run_in "$HOME" gc
    assert_status 0
    assert_sbx_not_contains "rm --force sbx-proj-mir-334-77778888"
    assert_file_empty "$CASE/secret.log"
}

case_environment_failures() {
    new_case no_sbx
    make_repo "$HOME/work/repo"
    write_pin
    PATH=/usr/bin:/bin:/usr/sbin:/sbin MULTICA_TASK_ID=bbbbbbbb run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "sbx is not installed"
    assert_sbx_not_contains "env create"

    new_case expired_login
    make_repo "$HOME/work/repo"
    write_pin
    SBX_LS_ERROR="sbx login required" MULTICA_TASK_ID=cccccccc run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "sbx login"
    assert_err_contains "no keychain item for service multica-pi-sbx"

    new_case keychain_signin
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    FAKE_KEYCHAIN_ACCOUNT=miran248 \
    FAKE_KEYCHAIN_TOKEN=dckr_pat_fixture \
    SBX_LS_ERROR="sbx login required" \
    SBX_LOGIN_MARKER="$CASE/logged-in" \
    SBX_LOGIN_STDIN="$CASE/login.stdin" \
    MULTICA_TASK_ID=dddddddd run_in "$HOME/work/repo"
    assert_status 0
    assert_err_contains "signed in from the keychain"
    assert_sbx_contains "login --username miran248 --password-stdin"
    assert_sbx_contains "env create --name sbx-multica-sandbox-mir-334-dddddddd"
    assert_file_contains "$CASE/login.stdin" "dckr_pat_fixture"
    assert_file_contains "$CASE/keychain.log" "find-generic-password -s multica-pi-sbx -a miran248 -w"

    new_case keychain_signin_overrides
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    FAKE_KEYCHAIN_ACCOUNT=dockeruser \
    FAKE_KEYCHAIN_TOKEN=dckr_pat_second \
    SBX_LS_ERROR="sbx login required" \
    SBX_LOGIN_MARKER="$CASE/logged-in" \
    SBX_LOGIN_STDIN="$CASE/login.stdin" \
    MULTICA_PI_SBX_KEYCHAIN_SERVICE=multica-sbx-custom \
    MULTICA_PI_SBX_KEYCHAIN_ACCOUNT=dockeruser \
    MULTICA_TASK_ID=edededed run_in "$HOME/work/repo"
    assert_status 0
    assert_sbx_contains "login --username dockeruser --password-stdin"
    assert_file_contains "$CASE/keychain.log" "find-generic-password -s multica-sbx-custom -a dockeruser -w"
    assert_file_contains "$CASE/login.stdin" "dckr_pat_second"

    new_case keychain_signin_fails
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    FAKE_KEYCHAIN_ACCOUNT=miran248 \
    FAKE_KEYCHAIN_TOKEN=dckr_pat_fixture \
    SBX_LS_ERROR="sbx login required" \
    SBX_LOGIN_ERROR="saving credentials: Keychain Error. (100001)" \
    MULTICA_TASK_ID=eeeeeeee run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "keychain sign-in failed"
    assert_err_contains "Keychain Error"
    assert_sbx_not_contains "env create"

    new_case keychain_signin_token_missing
    make_repo "$HOME/work/repo"
    write_pin
    FAKE_KEYCHAIN_ACCOUNT=miran248 \
    SBX_LS_ERROR="sbx login required" \
    MULTICA_TASK_ID=efefefef run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "cannot read the keychain item multica-pi-sbx/miran248"
    assert_sbx_not_contains "login"
    assert_sbx_not_contains "env create"

    new_case daemon_stopped
    make_repo "$HOME/work/repo"
    write_pin
    SBX_LS_ERROR="cannot connect to the sbx daemon" MULTICA_TASK_ID=cdcdcdcd run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "daemon is not reachable"
    assert_sbx_first "daemon status --json"
    assert_sbx_order "daemon status --json" "ls --json"
}

case_credentials() {
    new_case credentials
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    cred=$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox
    mkdir -p "$cred/kube" "$cred/aws" "$cred/gcloud"
    : > "$cred/kube/config"
    : > "$cred/aws/config"
    : > "$cred/aws/credentials"
    MULTICA_TASK_ID=dddddddd run_in "$HOME/work/repo"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" "$cred/kube"
    assert_file_contains "$CASE/overlay.yaml" "$cred/aws"
    assert_file_contains "$CASE/overlay.yaml" "$cred/gcloud"
    assert_file_contains "$CASE/overlay.yaml" "readOnly: true"
    assert_file_contains "$CASE/overlay.yaml" "KUBECONFIG"
    assert_file_contains "$CASE/overlay.yaml" "AWS_CONFIG_FILE"
    assert_file_contains "$CASE/overlay.yaml" "AWS_SHARED_CREDENTIALS_FILE"
    assert_file_contains "$CASE/overlay.yaml" "CLOUDSDK_CONFIG"
}

case_mounts() {
    new_case mounts
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    mkdir -p "$CASE/configroot" "$CASE/sessions"
    : > "$CASE/sessions/s.json"
    MULTICA_TASK_CONFIG_ROOT=$CASE/configroot \
    MULTICA_TASK_ID=eeeeeeee \
        run_in "$HOME/work/repo" --session "$CASE/sessions/s.json"
    assert_status 0
    assert_file_contains "$CASE/overlay.yaml" "$CASE/configroot"
    assert_file_contains "$CASE/overlay.yaml" "$CASE/sessions"
    assert_file_contains "$CASE/overlay.yaml" "$HOME/.local/state/sbx/agents/general"
    # The toolchain cache is mounted at a fixed guest path, not mirrored.
    assert_overlay_mount "$HOME/.cache/sbx/asdf" /var/lib/sbx/asdf
}

# Pi's managed MCP extension is written by the daemon under the host TMPDIR,
# which is outside the sandbox's closed mount set. The launcher stages such a
# host --extension file into the task config root and rewrites the argument,
# while files already inside the mount set and paths with no host file pass
# through untouched.
case_extension_args() {
    new_case extension_args
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    mkdir -p "$CASE/configroot" "$CASE/hosttmp/multica-pi-mcp-1234"
    configroot=$(cd "$CASE/configroot" && pwd -P)
    ext=$CASE/hosttmp/multica-pi-mcp-1234/mcp-extension.mjs
    printf '%s\n' 'export default function (pi) {}' > "$ext"
    inside=$configroot/inside.mjs
    printf '%s\n' '// already mounted' > "$inside"

    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_CONFIG_ROOT=$configroot \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" \
        --extension "$ext" \
        --extension="$inside" \
        --extension missing-relative.mjs \
        --extension "$CASE/missing-host.mjs" \
        --model deepseek/deepseek-v4-flash
    assert_status 0
    staged=$configroot/.multica-pi-mcp/sbx-multica-sandbox-mir-334-00001111-0-mcp-extension.mjs
    assert_file_exists "$staged"
    assert_file_contains "$staged" 'export default function (pi) {}'
    assert_exec_contains "--extension $staged"
    assert_exec_not_contains "--extension $ext"
    assert_exec_contains "--extension $inside"
    assert_exec_contains "--extension missing-relative.mjs"
    assert_exec_contains "--extension $CASE/missing-host.mjs"

    MULTICA_TASK_CONFIG_ROOT=$configroot \
    MULTICA_TASK_ID=abcd1234-0000-2222 \
        run_in "$HOME/work/repo" --extension "$ext"
    assert_status 0
    staged2=$configroot/.multica-pi-mcp/sbx-multica-sandbox-mir-334-00002222-0-mcp-extension.mjs
    assert_exec_contains "--extension $staged2"
    assert_file_absent "$staged2"
}

# The checkout a run is handed is task-local over a read-only cache (MIR-470,
# spec 0003's fourth amendment, ADR 0007). The fixture is the daemon's shape -- a
# bare cache with a branch and its origin, plus a linked worktree -- and Git runs
# for real, so the assertions are about Git's own answers.
case_task_local_checkout() {
    new_case task_local_checkout
    make_fixture_repo "$CASE/source"
    tip=$(git -C "$CASE/source" rev-parse HEAD)
    mkdir -p "$HOME/work"
    make_daemon_checkout "$CASE/source" "$CASE/cache.git" "$HOME/work/repo"
    write_pin
    write_layers

    # The boundary reproduced before the launcher runs: .git is a pointer at the
    # cache, which is outside the workdir the run can reach.
    assert_file_contains "$HOME/work/repo/.git" "gitdir: $CASE/cache.git/worktrees/"

    cache_refs=$(git -C "$CASE/cache.git" show-ref)
    cache_objects=$(git -C "$CASE/cache.git" count-objects -v)
    worktree_records=$(cd "$CASE/cache.git/worktrees" && find . -type f | LC_ALL=C sort | xargs cat | cksum)

    MULTICA_TASK_ID=11112222-3333 run_in "$HOME/work/repo"
    assert_status 0

    # The Git directory resolves inside the workdir, at the daemon's branch tip,
    # with an index that reads clean and the upstream carried.
    assert_checkout_local "$HOME/work/repo"
    assert_status_clean "$HOME/work/repo" agent/implementer/abcd1234
    marker=$(git -C "$HOME/work/repo" config --get multica.checkout-mode 2>/dev/null)
    if [ "$marker" = "isolated" ]; then
        ok "the converted checkout carries multica.checkout-mode=isolated"
    else
        not_ok "converted checkout marker [$marker] (want isolated)"
    fi
    head=$(git -C "$HOME/work/repo" rev-parse HEAD 2>/dev/null)
    if [ "$head" = "$tip" ]; then
        ok "HEAD is the cache's tip"
    else
        not_ok "HEAD (want $tip, got $head)"
    fi
    assert_file_contains "$HOME/work/repo/.git/objects/info/alternates" "$CASE/cache.git/objects"
    url=$(git -C "$HOME/work/repo" config --get remote.origin.url 2>/dev/null)
    if [ "$url" = "https://github.com/miran248/multica-sandbox.git" ]; then
        ok "remote.origin.url is the cache's own"
    else
        not_ok "remote.origin.url (want the cache's, got [$url])"
    fi

    # The mount set gains exactly one row, the cache at its host path, read-only.
    assert_overlay_readonly "$CASE/cache.git"

    # The four commands a lane needs, against the fixture: task-local writes all
    # land under the workdir.
    if git -C "$HOME/work/repo" config --worktree user.name "Fixture Lane" 2>/dev/null; then
        ok "git config --worktree user.name succeeds"
    else
        not_ok "git config --worktree user.name failed"
    fi
    git -C "$HOME/work/repo" config --worktree user.email fixture@example.test 2>/dev/null
    assert_file_contains "$HOME/work/repo/.git/config.worktree" "Fixture Lane"
    printf 'two\n' >> "$HOME/work/repo/AGENTS.md"
    if git -C "$HOME/work/repo" add -A 2>/dev/null && git -C "$HOME/work/repo" commit -qm "the run's commit" 2>/dev/null; then
        ok "git add -A and git commit succeed"
    else
        not_ok "git add -A and git commit failed"
    fi
    committed=$(git -C "$HOME/work/repo" rev-parse HEAD 2>/dev/null)
    if [ -n "$committed" ] && [ "$committed" != "$tip" ]; then
        ok "the run's commit moved the task-local branch"
    else
        not_ok "the run's commit did not move HEAD"
    fi
    later=$(git -C "$HOME/work/repo" status --short --branch 2>&1)
    if [ "$later" = "## agent/implementer/abcd1234...origin/agent/implementer/abcd1234 [ahead 1]" ]; then
        ok "a second status reads the ahead form"
    else
        not_ok "status after the commit (got [$later])"
    fi

    # A fetch between two fixture repositories, off the network.
    git clone -q --bare "$CASE/source" "$CASE/remote.git"
    if git -C "$HOME/work/repo" fetch -q "$CASE/remote.git" '+refs/heads/*:refs/remotes/other/*' 2>/dev/null; then
        ok "a fetch from another fixture repository succeeds"
    else
        not_ok "a fetch from another fixture repository failed"
    fi
    assert_file_exists "$HOME/work/repo/.git/FETCH_HEAD"

    # The run's new objects are under the workdir and the cache is untouched.
    local_objects=$(git -C "$HOME/work/repo" count-objects -v | sed -n 's/^count: //p')
    if [ -n "$local_objects" ] && [ "$local_objects" -gt 0 ]; then
        ok "the run's objects are under the workdir"
    else
        not_ok "no objects were written under the workdir"
    fi
    if [ "$(git -C "$CASE/cache.git" show-ref)" = "$cache_refs" ]; then
        ok "the cache's refs are identical"
    else
        not_ok "the cache's refs moved"
    fi
    if [ "$(git -C "$CASE/cache.git" count-objects -v)" = "$cache_objects" ]; then
        ok "the cache's object count is identical"
    else
        not_ok "the cache's object count moved"
    fi
    if [ "$(cd "$CASE/cache.git/worktrees" && find . -type f | LC_ALL=C sort | xargs cat | cksum)" = "$worktree_records" ]; then
        ok "the daemon's worktrees record is byte-identical"
    else
        not_ok "the daemon's worktrees record changed"
    fi
}

# The preparation is idempotent and self-describing: a second launch converts
# nothing, writes nothing under the workdir and keeps the commit the first one
# made (ADR 0007, Continuity).
case_checkout_continuity() {
    new_case checkout_continuity
    make_fixture_repo "$CASE/source"
    mkdir -p "$HOME/work"
    make_daemon_checkout "$CASE/source" "$CASE/cache.git" "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_TASK_ID=22223333 run_in "$HOME/work/repo"
    assert_status 0
    git -C "$HOME/work/repo" config --worktree user.name "Fixture Lane" 2>/dev/null
    git -C "$HOME/work/repo" config --worktree user.email fixture@example.test 2>/dev/null
    printf 'two\n' >> "$HOME/work/repo/AGENTS.md"
    git -C "$HOME/work/repo" add -A 2>/dev/null
    git -C "$HOME/work/repo" commit -qm "the first run's commit" 2>/dev/null
    kept=$(git -C "$HOME/work/repo" rev-parse HEAD)
    worktree_records=$(cd "$CASE/cache.git/worktrees" && find . -type f | LC_ALL=C sort | xargs cat | cksum)

    touch "$CASE/marker"
    sleep 1
    MULTICA_TASK_ID=22224444 run_in "$HOME/work/repo"
    assert_status 0
    newer=$(find "$HOME/work/repo/.git" -newer "$CASE/marker" 2>/dev/null | head -n 5)
    if [ -z "$newer" ]; then
        ok "a second launch writes nothing under the workdir"
    else
        not_ok "a second launch wrote under the workdir: $newer"
    fi
    head=$(git -C "$HOME/work/repo" rev-parse HEAD 2>/dev/null)
    if [ "$head" = "$kept" ]; then
        ok "the commit the first launch made is still HEAD"
    else
        not_ok "HEAD moved on the second launch (want $kept, got $head)"
    fi
    later=$(git -C "$HOME/work/repo" status --short --branch 2>&1)
    if [ "$later" = "## agent/implementer/abcd1234...origin/agent/implementer/abcd1234 [ahead 1]" ]; then
        ok "the branch and its upstream survive the second launch"
    else
        not_ok "status after the second launch (got [$later])"
    fi
    if [ "$(cd "$CASE/cache.git/worktrees" && find . -type f | LC_ALL=C sort | xargs cat | cksum)" = "$worktree_records" ]; then
        ok "the daemon's worktrees record is still byte-identical"
    else
        not_ok "the daemon's worktrees record changed"
    fi
    marker=$(git -C "$HOME/work/repo" config --get multica.checkout-mode 2>/dev/null)
    if [ "$marker" = "isolated" ]; then
        ok "the marker survives the second launch"
    else
        not_ok "the marker after the second launch is [$marker] (want isolated)"
    fi
    # The mount row is the one thing derived again from the checkout it left.
    assert_overlay_readonly "$CASE/cache.git"
}

# The launcher selects the checkout mode for every run and never inherits a
# value from the parent: one row, and the value is `isolated` (spec 0003's fifth
# amendment).
case_checkout_mode_env() {
    new_case checkout_mode_env
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_REPO_CHECKOUT_MODE=bogus MULTICA_TASK_ID=33334444 run_in "$HOME/work/repo"
    assert_status 0
    mode_rows=$(grep -c 'MULTICA_REPO_CHECKOUT_MODE:' "$CASE/overlay.yaml")
    if [ "$mode_rows" = "1" ]; then
        ok "the inherited checkout mode is replaced, not duplicated"
    else
        not_ok "checkout mode rows: $mode_rows (want 1)"
    fi
    assert_file_contains "$CASE/overlay.yaml" 'MULTICA_REPO_CHECKOUT_MODE: "isolated"'
    assert_file_not_contains "$CASE/overlay.yaml" 'MULTICA_REPO_CHECKOUT_MODE: "bogus"'
}

# A checkout the launcher cannot make task-local fails the launch before the
# sandbox exists, naming the boundary and the two presentations a lane otherwise
# meets, and leaves the worktree exactly as it was found.
case_checkout_refused() {
    new_case checkout_pointer_absent
    make_fixture_repo "$CASE/source"
    mkdir -p "$HOME/work"
    make_daemon_checkout "$CASE/source" "$CASE/cache.git" "$HOME/work/repo"
    write_pin
    write_layers
    pointer=$(cat "$HOME/work/repo/.git")
    rm -rf "$CASE/cache.git"
    MULTICA_TASK_ID=33334455 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "cannot be made task-local"
    assert_err_contains "$HOME/work/repo"
    assert_err_contains "$CASE/cache.git/worktrees/"
    assert_err_contains "Operation not permitted"
    assert_err_contains "fatal: not a git repository"
    assert_sbx_not_contains "env create"
    assert_file_absent "$CASE/overlay.yaml"
    if [ "$(cat "$HOME/work/repo/.git")" = "$pointer" ]; then
        ok "the pointer is left exactly as it was found"
    else
        not_ok "the pointer was rewritten"
    fi
    assert_file_absent "$HOME/work/repo/.git.sbx-new"

    # The cache the record names exists but is not a Git object store any more.
    new_case checkout_cache_unreadable
    make_fixture_repo "$CASE/source"
    mkdir -p "$HOME/work"
    make_daemon_checkout "$CASE/source" "$CASE/cache.git" "$HOME/work/repo"
    write_pin
    write_layers
    pointer=$(cat "$HOME/work/repo/.git")
    rm -rf "$CASE/cache.git/objects"
    MULTICA_TASK_ID=33346655 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "cannot be made task-local"
    assert_err_contains "not readable as a Git object store"
    assert_err_contains "Operation not permitted"
    assert_err_contains "fatal: not a git repository"
    assert_sbx_not_contains "env create"
    assert_file_absent "$CASE/overlay.yaml"
    if [ "$(cat "$HOME/work/repo/.git")" = "$pointer" ]; then
        ok "the pointer is left exactly as it was found"
    else
        not_ok "the pointer was rewritten"
    fi

    # The host Git below the floor refuses too: an unprepared checkout must
    # never be handed over, and `git config --worktree` needs 2.20.
    new_case checkout_git_floor
    make_fixture_repo "$CASE/source"
    mkdir -p "$HOME/work"
    make_daemon_checkout "$CASE/source" "$CASE/cache.git" "$HOME/work/repo"
    write_pin
    write_layers
    cat > "$CASE/bin/git" <<'EOF'
#!/bin/sh
if [ "$1" = "--version" ]; then
    printf 'git version 2.19.6\n'
    exit 0
fi
exit 1
EOF
    chmod +x "$CASE/bin/git"
    MULTICA_TASK_ID=33348866 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "cannot be made task-local"
    assert_err_contains "2.19.6"
    assert_err_contains "2.20 is the floor"
    assert_sbx_not_contains "env create"
    assert_file_absent "$CASE/overlay.yaml"

    # A cache mounted read-write in a credential layer is refused before the
    # sandbox exists: the isolation is the point of the contract.
    new_case checkout_cache_rw
    make_fixture_repo "$CASE/source"
    mkdir -p "$HOME/work"
    make_daemon_checkout "$CASE/source" "$CASE/cache.git" "$HOME/work/repo"
    write_pin
    write_layers
    cat > "$HOME/.config/multica-sbx/credentials/miran248/multica-sandbox.yaml" <<EOF
schemaVersion: "1"
agent: shell
additionalWorkspaces:
  - path: $CASE/cache.git
    readOnly: false
EOF
    MULTICA_TASK_ID=33347755 run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "readOnly: true"
    assert_sbx_not_contains "env create"
}

# A workdir that borrows no cache gains no row, and a checkout that is already
# task-local is left alone.
case_checkout_no_cache() {
    new_case checkout_plain
    make_fixture_repo "$HOME/work/plain"
    write_pin
    write_layers
    MULTICA_TASK_ID=44445566 run_in "$HOME/work/plain"
    assert_status 0
    assert_dir_exists "$HOME/work/plain/.git"
    assert_file_absent "$HOME/work/plain/.git.sbx-new"
    # The mount set is unchanged: the workdir, the agent directory and the
    # toolchain cache at its fixed guest path, and no read-only row at all.
    rows=$(grep -c -F -e '  - path: ' "$CASE/overlay.yaml")
    if [ "$rows" = "3" ]; then
        ok "the mount set gains no row for a checkout that borrows no cache"
    else
        not_ok "the mount set has $rows rows (want 3): $(cat "$CASE/overlay.yaml")"
    fi
    assert_file_not_contains "$CASE/overlay.yaml" "readOnly: true"

    # No checkout at all: a run outside a repository prepares nothing.
    new_case checkout_absent
    write_pin
    write_layers
    mkdir -p "$HOME/work/tooling"
    SBX_TICKET=mir-334 MULTICA_TASK_ID=44446677 run_in "$HOME/work/tooling"
    assert_status 0
    assert_file_absent "$HOME/work/tooling/.git.sbx-new"
    assert_file_not_contains "$CASE/overlay.yaml" "readOnly: true"
}

# `--probe` and `--list-models` answer from the pin, so they prepare nothing and
# mount nothing: the pointer is still the pointer afterwards.
case_checkout_probe() {
    new_case checkout_probe
    make_fixture_repo "$CASE/source"
    mkdir -p "$HOME/work"
    make_daemon_checkout "$CASE/source" "$CASE/cache.git" "$HOME/work/repo"
    write_pin
    run_in "$HOME/work/repo" --probe
    assert_status 0
    assert_out_eq "1.6.0"
    assert_file_contains "$HOME/work/repo/.git" "gitdir: $CASE/cache.git/worktrees/"
    assert_file_empty "$CASE/sbx.log"

    run_in "$HOME/work/repo" --list-models
    assert_status 0
    assert_out_contains "deepseek/deepseek-v4-flash"
    assert_file_contains "$HOME/work/repo/.git" "gitdir: $CASE/cache.git/worktrees/"
    assert_file_empty "$CASE/sbx.log"
}

# The toolchain cache is one host directory at a fixed guest path (spec 0005,
# D2), and the run installs and asserts each pair the workdir declares before
# the preflight and the agent (D6).
case_toolchains() {
    new_case toolchains_absent
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_TASK_ID=abababab run_in "$HOME/work/repo"
    assert_status 0
    assert_dir_exists "$HOME/.cache/sbx/asdf"
    assert_mode "$HOME/.cache/sbx/asdf" 700
    assert_overlay_mount "$HOME/.cache/sbx/asdf" /var/lib/sbx/asdf
    assert_exec_not_contains "asdf"
    assert_exec_contains " -- pi"
    # The image ships no fallback file any more, so the launcher writes it per run
    # -- and only for a run whose declaration set is empty (spec 0008, D4).
    assert_exec_contains "rm -f /home/agent/.tool-versions"
    assert_exec_contains "nodejs system"
    assert_exec_contains "golang system"
    assert_exec_contains "python system"

    new_case toolchains_declared
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf '# the versions this repository declares\nnodejs 26.12.0\nrust 1.99.0\n' \
        > "$HOME/work/repo/.tool-versions"
    MULTICA_TASK_ID=acacacac run_in "$HOME/work/repo"
    assert_status 0
    assert_exec_order \
        "asdf plugin add nodejs" \
        "asdf install nodejs 26.12.0" \
        "asdf where nodejs 26.12.0" \
        "asdf plugin add rust" \
        "asdf install rust 1.99.0" \
        "asdf where rust 1.99.0"
    assert_exec_contains "flock /var/lib/sbx/asdf/install.lock asdf plugin add nodejs"
    assert_exec_contains "flock /var/lib/sbx/asdf/install.lock asdf install nodejs 26.12.0"
    assert_exec_contains "flock /var/lib/sbx/asdf/install.lock asdf install rust 1.99.0"
    adds=$(grep -c -F 'asdf plugin add' "$CASE/exec.log")
    if [ "$adds" = "2" ]; then
        ok "the comment line declares no pair"
    else
        not_ok "want 2 plugin adds, got $adds"
    fi
    assert_exec_contains " -- pi"

    # The Multica shape, which the suite could not see until now: the workdir is
    # the parent of the checkout the run works in, not the repository. The run
    # root is that checkout, so the install, the preflight and the Pi exec are
    # all placed there, the checkout's own .tool-versions is the file read, and
    # no `system` line is written -- the workdir declares nothing and owns
    # nothing (spec 0008, D1/D2/D4/D6).
    new_case toolchains_run_root
    make_repo "$HOME/work/task/checkout"
    write_pin
    printf 'nodejs 26.12.0\n' > "$HOME/work/task/checkout/.tool-versions"
    printf '#!/bin/sh\nexit 0\n' > "$HOME/work/task/checkout/.multica/preflight"
    # The task marker is the runtime's, written at the workdir rather than at the
    # checkout: it is what a run of this shape has instead of a repository.
    mkdir -p "$HOME/work/task/.multica"
    cat > "$HOME/work/task/.multica/daemon_task_context.json" <<'EOF'
{"managed_by":"multica-daemon-task","issue_id":"01a2294e-356d-7b73-9258-85053846ccbf"}
EOF
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=cacacaca run_in "$HOME/work/task"
    assert_status 0
    task=$(cd "$HOME/work/task" && pwd -P)
    checkout=$(cd "$HOME/work/task/checkout" && pwd -P)
    assert_exec_at "$checkout" "flock /var/lib/sbx/asdf/install.lock asdf install nodejs 26.12.0"
    assert_exec_at "$checkout" "asdf current nodejs"
    assert_exec_at "$checkout" "sh -e ./.multica/preflight"
    # No `asdf which <tool>`: it takes a command, never a tool name, and asdf
    # 0.20.3 answers `unknown command: nodejs` to it (spec 0008, D3 as amended).
    assert_exec_not_contains "asdf which"
    assert_exec_not_contains "-w $task --"
    root_pi=$(grep -F -e ' -- pi' "$CASE/exec.log" | head -n 1)
    case "$root_pi" in
        *"-w $checkout"*) ok "the Pi exec is placed at the run root" ;;
        *) not_ok "the Pi exec is not placed at $checkout: $root_pi" ;;
    esac
    # The mount must stay the workdir: the checkout lands inside it after create.
    assert_file_contains "$CASE/overlay.yaml" "workspace: \"$task\""
    # No version is exported and nothing is written into the workdir: the file
    # that declares a version is the only carrier of one (spec 0008, D8).
    assert_file_not_contains "$CASE/overlay.yaml" "ASDF_"
    # Nothing was declared anywhere but the checkout, so no fallback is written.
    assert_exec_contains "rm -f /home/agent/.tool-versions"
    assert_exec_not_contains "nodejs system"
    assert_err_contains "run root: $checkout"
    assert_err_contains "$checkout/.tool-versions (nodejs 26.12.0)"
    run_record=$HOME/.local/state/sbx/runs/sbx-task-mir-334-cacacaca.json
    assert_file_contains "$run_record" "\"run_root\":\"$checkout\""
    assert_file_contains "$run_record" "\"file\":\"$checkout/.tool-versions\""
    assert_file_contains "$run_record" '"versions":"26.12.0"'

    # Two checkouts under one workdir: there is no single root to choose, so the
    # run root is the workdir and every checkout's declaration is installed in
    # the directory that declares it. Neither file is the workdir's, so a
    # launcher that reads <workdir>/.tool-versions installs nothing at all
    # (spec 0008, D1/D2; user story 7).
    new_case toolchains_two_checkouts
    make_repo "$HOME/work/task/first"
    make_repo "$HOME/work/task/second"
    write_pin
    printf 'nodejs 26.12.0\n' > "$HOME/work/task/first/.tool-versions"
    printf 'shellcheck 0.10.0\n' > "$HOME/work/task/second/.tool-versions"
    mkdir -p "$HOME/work/task/.multica"
    cat > "$HOME/work/task/.multica/daemon_task_context.json" <<'EOF'
{"managed_by":"multica-daemon-task","issue_id":"01a2294e-356d-7b73-9258-85053846ccbf"}
EOF
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=cbcbcbcb run_in "$HOME/work/task"
    assert_status 0
    task=$(cd "$HOME/work/task" && pwd -P)
    first=$(cd "$HOME/work/task/first" && pwd -P)
    second=$(cd "$HOME/work/task/second" && pwd -P)
    # Each pair is installed and resolved in the checkout that declares it: the
    # placement and the command are one invocation, so `-w` cannot carry one
    # file's directory and another file's read.
    assert_exec_at "$first" "flock /var/lib/sbx/asdf/install.lock asdf install nodejs 26.12.0"
    assert_exec_at "$first" "asdf where nodejs 26.12.0"
    assert_exec_at "$first" "asdf current nodejs"
    assert_exec_at "$second" "flock /var/lib/sbx/asdf/install.lock asdf install shellcheck 0.10.0"
    assert_exec_at "$second" "asdf current shellcheck"
    # Two checkouts are two roots to choose between, so the run root is the
    # workdir and the session is placed there. Its directory is read by its flag
    # rather than by position -- the run's own env layer sits between `-w` and
    # the command -- and compared whole, because both checkouts share the
    # workdir's path prefix.
    pi_dir=
    pi_prev=
    for pi_word in $(grep -F -e ' -- pi' "$CASE/exec.log" | head -n 1); do
        if [ "$pi_prev" = "-w" ]; then
            pi_dir=$pi_word
        fi
        pi_prev=$pi_word
    done
    if [ "$pi_dir" = "$task" ]; then
        ok "the Pi exec is placed at the workdir"
    else
        not_ok "the Pi exec is placed at [$pi_dir], not at the workdir $task"
    fi
    # The start line names both files with their pairs, and the record carries
    # the same facts for a reader without a sandbox (D5).
    assert_err_contains "run root: $task"
    assert_err_contains "$first/.tool-versions (nodejs 26.12.0)"
    assert_err_contains "$second/.tool-versions (shellcheck 0.10.0)"
    run_record=$HOME/.local/state/sbx/runs/sbx-task-mir-334-cbcbcbcb.json
    assert_file_contains "$run_record" "\"run_root\":\"$task\""
    assert_file_contains "$run_record" "\"file\":\"$first/.tool-versions\""
    assert_file_contains "$run_record" "\"file\":\"$second/.tool-versions\""
    # The mount and the overlay's workspace stay the workdir the checkouts land
    # in, and no version travels as environment (D8).
    assert_file_contains "$CASE/overlay.yaml" "workspace: \"$task\""
    assert_file_not_contains "$CASE/overlay.yaml" "ASDF_"

    # The first fallback shape: a fresh task's workdir holds one checkout that
    # declares nothing, so the run root is the checkout, the declaration set is
    # empty, nothing is installed, and the launcher writes the three system lines
    # to $HOME itself -- the file the image no longer ships (D4, D6).
    new_case toolchains_fallback_none
    make_repo "$HOME/work/task/checkout"
    write_pin
    mkdir -p "$HOME/work/task/.multica"
    cat > "$HOME/work/task/.multica/daemon_task_context.json" <<'EOF'
{"managed_by":"multica-daemon-task","issue_id":"01a2294e-356d-7b73-9258-85053846ccbf"}
EOF
    MULTICA_PI_SBX_KEEP=1 MULTICA_TASK_ID=cdcdcdcd run_in "$HOME/work/task"
    assert_status 0
    checkout=$(cd "$HOME/work/task/checkout" && pwd -P)
    # Written at the run root this run resolved, not at the workdir the runtime
    # owns: the harness reads the workdir and writes nothing there.
    assert_exec_at "$checkout" "rm -f /home/agent/.tool-versions"
    assert_exec_at "$checkout" "nodejs system"
    assert_exec_contains "golang system"
    assert_exec_contains "python system"
    assert_exec_not_contains "asdf install"
    assert_exec_not_contains "asdf current"
    assert_err_contains "run root: $checkout; declarations: none"
    assert_file_contains "$HOME/.local/state/sbx/runs/sbx-task-mir-334-cdcdcdcd.json" '"declarations":[]'

    # The second fallback shape: a run that declares anything has the file
    # cleared and no system line written, so `system` cannot sit behind a
    # declaration and answer as if it were the pin (D4).
    new_case toolchains_fallback_declared
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf 'nodejs 26.12.0\n' > "$HOME/work/repo/.tool-versions"
    MULTICA_TASK_ID=cececece run_in "$HOME/work/repo"
    assert_status 0
    repo=$(cd "$HOME/work/repo" && pwd -P)
    assert_exec_order \
        "rm -f /home/agent/.tool-versions" \
        "asdf install nodejs 26.12.0"
    assert_exec_not_contains "nodejs system"
    assert_exec_not_contains "golang system"
    assert_exec_not_contains "python system"
    assert_err_contains "declarations: $repo/.tool-versions (nodejs 26.12.0)"

    # The readback is the assertion rather than the write: a file that does not
    # read back as written stops the run before the preflight and the agent,
    # naming the file, what it read and what it meant to write, and leaves no
    # sandbox (spec 0009, D2/D4). The fake answers the seed step as a file
    # holding something else would, in the shape a fresh task's workdir has.
    new_case toolchains_fallback_readback
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf '#!/bin/sh\nexit 0\n' > "$HOME/work/repo/.multica/preflight"
    SBX_HOME_FALLBACK_READ='nodejs system' MULTICA_TASK_ID=d2d2d2d2 \
        run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "/home/agent/.tool-versions did not read back as written"
    assert_err_contains "it read 'nodejs system'"
    assert_err_contains "this run meant to write 'nodejs system golang system python system'"
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-d2d2d2d2"
    assert_exec_not_contains ".multica/preflight"
    assert_exec_not_contains " -- pi"

    # Several versions on one line are several pairs, as asdf reads them.
    new_case toolchains_multi
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf 'nodejs 26.12.0 24.0.0\n' > "$HOME/work/repo/.tool-versions"
    MULTICA_TASK_ID=adadadad run_in "$HOME/work/repo"
    assert_status 0
    assert_exec_contains "asdf install nodejs 26.12.0"
    assert_exec_contains "asdf install nodejs 24.0.0"
    assert_exec_contains "asdf where nodejs 24.0.0"

    # A last line with no trailing newline is still a declaration: asdf's own
    # parser reads it, and a run that skipped it would silently keep the image's
    # tool.
    new_case toolchains_last_line
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf 'nodejs 26.12.0\nrust 1.99.0' > "$HOME/work/repo/.tool-versions"
    MULTICA_TASK_ID=acacacad run_in "$HOME/work/repo"
    assert_status 0
    assert_exec_contains "asdf install rust 1.99.0"
    assert_exec_contains "asdf where rust 1.99.0"

    # XDG_CACHE_HOME moves the one host directory; the guest path does not move.
    new_case toolchains_cache
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf 'nodejs 26.12.0\n' > "$HOME/work/repo/.tool-versions"
    XDG_CACHE_HOME=$CASE/cache MULTICA_TASK_ID=aeaeaeae run_in "$HOME/work/repo"
    assert_status 0
    assert_dir_exists "$CASE/cache/sbx/asdf"
    assert_mode "$CASE/cache/sbx/asdf" 700
    assert_overlay_mount "$CASE/cache/sbx/asdf" /var/lib/sbx/asdf
    assert_file_absent "$HOME/.cache/sbx/asdf"

    # A pair that cannot be installed stops the run before the preflight and the
    # agent, names the pair, and leaves no sandbox behind. Each stage of the
    # sequence is loud: the plugin, the install, and the assertion.
    new_case toolchains_fail
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf 'rust 1.99.0\n' > "$HOME/work/repo/.tool-versions"
    printf '#!/bin/sh\nexit 0\n' > "$HOME/work/repo/.multica/preflight"
    SBX_TOOLCHAIN_FAIL=plugin MULTICA_TASK_ID=afafafaf run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "rust 1.99.0"
    assert_err_contains "asdf plugin add rust failed"
    assert_err_contains "the sandbox was removed"
    assert_exec_contains "asdf uninstall rust 1.99.0"
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-afafafaf"
    assert_exec_not_contains ".multica/preflight"
    assert_exec_not_contains " -- pi"
    assert_file_absent "$HOME/.local/state/sbx/runs/afafafaf.json"

    new_case toolchains_install_fail
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf 'rust 1.99.0\n' > "$HOME/work/repo/.tool-versions"
    SBX_TOOLCHAIN_FAIL=install MULTICA_TASK_ID=abababac run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "asdf install rust 1.99.0 failed"
    assert_exec_contains "asdf plugin add rust"
    assert_exec_not_contains "asdf where rust 1.99.0"
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-abababac"
    assert_exec_not_contains " -- pi"

    # The assertion is the loud check: a pair that installs but cannot be where'd
    # stops the run too, before the preflight and the agent.
    new_case toolchains_assert_fail
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf 'rust 1.99.0\n' > "$HOME/work/repo/.tool-versions"
    printf '#!/bin/sh\nexit 0\n' > "$HOME/work/repo/.multica/preflight"
    SBX_TOOLCHAIN_FAIL=where MULTICA_TASK_ID=agagagag run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "asdf where rust 1.99.0 failed"
    assert_err_contains "rust 1.99.0"
    assert_exec_contains "asdf install rust 1.99.0"
    assert_exec_contains "asdf uninstall rust 1.99.0"
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-agagagag"
    assert_exec_not_contains ".multica/preflight"
    assert_exec_not_contains " -- pi"

    # A resolution outside the declared set fails the run: the pair is
    # uninstalled, the sandbox removed, and the message names the file, the pin
    # and what answered (spec 0008, D3). `system` is the answer the image gave
    # before this slice, and it must not pass as the repository's pin.
    new_case toolchains_unresolved
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf 'rust 1.99.0\n' > "$HOME/work/repo/.tool-versions"
    printf '#!/bin/sh\nexit 0\n' > "$HOME/work/repo/.multica/preflight"
    SBX_ASDF_RESOLVE=system MULTICA_TASK_ID=ahahahah run_in "$HOME/work/repo"
    assert_status 1
    assert_err_contains "the declared toolchain rust 1.99.0 in $HOME/work/repo/.tool-versions"
    assert_err_contains "asdf current rust answered 'rust system /home/agent/.tool-versions'"
    assert_exec_contains "asdf uninstall rust 1.99.0"
    assert_sbx_contains "rm --force sbx-multica-sandbox-mir-334-ahahahah"
    assert_exec_not_contains ".multica/preflight"
    assert_exec_not_contains " -- pi"

    # The same refusal in the Multica shape: the install succeeds, `asdf current`
    # answers the image's `system` from $HOME instead of the checkout's file, and
    # the run stops before the preflight and the agent naming that checkout's
    # file, its pin and what answered -- with the sandbox it made removed (D3).
    new_case toolchains_run_root_unresolved
    make_repo "$HOME/work/task/checkout"
    write_pin
    printf 'nodejs 26.12.0\n' > "$HOME/work/task/checkout/.tool-versions"
    printf '#!/bin/sh\nexit 0\n' > "$HOME/work/task/checkout/.multica/preflight"
    mkdir -p "$HOME/work/task/.multica"
    cat > "$HOME/work/task/.multica/daemon_task_context.json" <<'EOF'
{"managed_by":"multica-daemon-task","issue_id":"01a2294e-356d-7b73-9258-85053846ccbf"}
EOF
    SBX_ASDF_RESOLVE=system MULTICA_TASK_ID=cfcfcfcf run_in "$HOME/work/task"
    assert_status 1
    checkout=$(cd "$HOME/work/task/checkout" && pwd -P)
    assert_exec_contains "asdf install nodejs 26.12.0"
    assert_exec_at "$checkout" "asdf current nodejs"
    assert_exec_contains "asdf uninstall nodejs 26.12.0"
    assert_err_contains "the declared toolchain nodejs 26.12.0 in $checkout/.tool-versions does not resolve to it"
    assert_err_contains "asdf current nodejs answered 'nodejs system /home/agent/.tool-versions'"
    assert_sbx_contains "rm --force sbx-task-mir-334-cfcfcfcf"
    assert_file_absent "$HOME/.local/state/sbx/runs/sbx-task-mir-334-cfcfcfcf.json"
    assert_exec_not_contains ".multica/preflight"
    assert_exec_not_contains " -- pi"

    # A probe creates no sandbox, so it creates and installs nothing.
    new_case toolchains_probe
    write_pin
    run_in "$HOME" --probe
    assert_status 0
    assert_out_eq "1.6.0"
    assert_file_absent "$HOME/.cache/sbx/asdf"
    assert_file_empty "$CASE/sbx.log"
    assert_file_empty "$CASE/exec.log"
    run_in "$HOME" --list-models
    assert_status 0
    assert_file_absent "$HOME/.cache/sbx/asdf"
    assert_file_empty "$CASE/exec.log"
}

# ---------------------------------------------------------------- image ----

DIGEST_A=sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
DIGEST_B=sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
MODELS_TABLE="provider  model             context  max-out  thinking  images
deepseek  deepseek-flash    1M       384K     yes       yes
deepseek  deepseek-v4-pro   1M       384K     yes       no"

# The fake probe reports the manifest's Pi version, because `image build`
# refuses a probe that disagrees with it, and the fixture's tags carry the same
# value. Read from the manifest rather than restated, so a pin move is one file's
# change and not a sweep through this suite. `wrangler`'s checksum is read the
# same way: the build must pass the manifest's own value as its build arg.
PI_VERSION=$(sed -n 's/^  "pi_version": *"\([^"]*\)".*/\1/p' "$HERE/../image/manifest.json")
WRANGLER_SHA256=$(sed -n 's/^  "wrangler_sha256": *"\([^"]*\)".*/\1/p' "$HERE/../image/manifest.json")
CODEGRAPH_VERSION=$(sed -n 's/^  "codegraph_version": *"\([^"]*\)".*/\1/p' "$HERE/../image/manifest.json")
CODEGRAPH_SHA256_AMD64=$(sed -n 's/^  "codegraph_sha256_amd64": *"\([^"]*\)".*/\1/p' "$HERE/../image/manifest.json")
CODEGRAPH_SHA256_ARM64=$(sed -n 's/^  "codegraph_sha256_arm64": *"\([^"]*\)".*/\1/p' "$HERE/../image/manifest.json")
# The image tag is the repository version release-please maintains, read from
# the tree rather than restated here, so a release bumps no test.
RELEASE_VERSION=$(sed -n 's/^[[:space:]]*"\."[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
    "$HERE/../.release-please-manifest.json")
if [ -z "$PI_VERSION" ] || [ -z "$WRANGLER_SHA256" ] || [ -z "$RELEASE_VERSION" ] \
    || [ -z "$CODEGRAPH_VERSION" ] || [ -z "$CODEGRAPH_SHA256_AMD64" ] \
    || [ -z "$CODEGRAPH_SHA256_ARM64" ]; then
    printf 'not ok - image - the manifest carries no pi_version, wrangler_sha256 or codegraph pin, or the tree carries no release-please version\n'
    exit 1
fi

write_image_pin() {
    mkdir -p "$HOME/.local/state/sbx"
    printf '{"image":"%s","digest":"%s","pi_version":"%s","models":["deepseek/deepseek-flash","deepseek/deepseek-v4-pro"],"rpc_state":"%s","rpc_models":"%s","built_at":"2026-11-30T00:00:00Z","platform":"linux/arm64","probe_provider":"deepseek","probe_api_key_env":"DEEPSEEK_API_KEY","probe_api_key":"image-probe"}\n' \
        "$1" "$2" "${3:-$PI_VERSION}" "$PIN_RPC_STATE" "$PIN_RPC_MODELS" > "$HOME/.local/state/sbx/image.json"
}

case_image_check() {
    new_case image_check
    run_in "$HOME" image check
    assert_status 0
    assert_out_contains "image manifest ok"

    mkdir -p "$CASE/bad-image"
    sed 's#"base": *"[^"]*"#"base": "debian:bookworm-slim"#' \
        "$HERE/../image/manifest.json" > "$CASE/bad-image/manifest.json"
    SBX_IMAGE_DIR=$CASE/bad-image run_in "$HOME" image check
    assert_status 1
    assert_err_contains "not pinned by digest"

    sed 's#"base": *"[^"]*"#"base": "debian:bookworm-slim@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"#' \
        "$HERE/../image/manifest.json" > "$CASE/bad-image/manifest.json"
    SBX_IMAGE_DIR=$CASE/bad-image run_in "$HOME" image check
    assert_status 1
    assert_err_contains "engine-enabled shell-docker"

    # The manifest's three classes of pin, each refused when it is incomplete:
    # the base without its digest above, an artifact without one arch's
    # checksum, an artifact whose URL is not https, and a package a manager
    # resolves without its tarball checksum or without its tarball URL. The
    # refusals are the manifest read alone, so each is one edit to a fixture
    # rather than a build.
    sed 's#"hcloud_sha256_amd64": *"[^"]*"#"hcloud_sha256_amd64": ""#' \
        "$HERE/../image/manifest.json" > "$CASE/bad-image/manifest.json"
    SBX_IMAGE_DIR=$CASE/bad-image run_in "$HOME" image check
    assert_status 1
    assert_err_contains "hcloud_sha256_amd64 is not a sha256 checksum"

    sed 's#"kubectl_url_arm64": *"[^"]*"#"kubectl_url_arm64": "kubectl"#' \
        "$HERE/../image/manifest.json" > "$CASE/bad-image/manifest.json"
    SBX_IMAGE_DIR=$CASE/bad-image run_in "$HOME" image check
    assert_status 1
    assert_err_contains "kubectl_url_arm64 is not an https URL"

    sed 's#"wrangler_sha256": *"[^"]*"#"wrangler_sha256": "not-a-checksum"#' \
        "$HERE/../image/manifest.json" > "$CASE/bad-image/manifest.json"
    SBX_IMAGE_DIR=$CASE/bad-image run_in "$HOME" image check
    assert_status 1
    assert_err_contains "wrangler_sha256 is not a sha256 checksum"

    sed '/"wrangler_url":/d' \
        "$HERE/../image/manifest.json" > "$CASE/bad-image/manifest.json"
    SBX_IMAGE_DIR=$CASE/bad-image run_in "$HOME" image check
    assert_status 1
    assert_err_contains "wrangler_url is missing"

    # CodeGraph's pins are part of the same manifest contract, including the
    # amd64 keys this host does not build.
    sed 's#"codegraph_sha256_amd64": *"[^"]*"#"codegraph_sha256_amd64": ""#' \
        "$HERE/../image/manifest.json" > "$CASE/bad-image/manifest.json"
    SBX_IMAGE_DIR=$CASE/bad-image run_in "$HOME" image check
    assert_status 1
    assert_err_contains "codegraph_sha256_amd64 is not a sha256 checksum"

    sed '/"codegraph_version":/d' \
        "$HERE/../image/manifest.json" > "$CASE/bad-image/manifest.json"
    SBX_IMAGE_DIR=$CASE/bad-image run_in "$HOME" image check
    assert_status 1
    assert_err_contains "codegraph_version is missing"
}

case_image_build() {
    new_case image_build
    # The old tag shape in the fake docker's listing is exactly what the deleted
    # counter read: with `next_image_tag` present this fixture would build
    # `sbx-pi:$PI_VERSION-43`, and the tag below is the repository version.
    printf 'sbx-pi:%s-42\n' "$PI_VERSION" > "$CASE/docker-images.list"
    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_A \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 0
    assert_out_eq "$DIGEST_A"
    assert_file_exists "$HOME/.local/state/sbx/image.json"
    assert_file_contains "$HOME/.local/state/sbx/image.json" "$DIGEST_A"
    assert_file_contains "$HOME/.local/state/sbx/image.json" "\"image\": \"sbx-pi:$RELEASE_VERSION\""
    assert_file_contains "$HOME/.local/state/sbx/image.json" "\"pi_version\": \"$PI_VERSION\""
    assert_file_contains "$HOME/.local/state/sbx/image.json" '"deepseek/deepseek-flash"'
    assert_file_contains "$HOME/.local/state/sbx/image.json" '"probe_api_key_env": "DEEPSEEK_API_KEY"'
    assert_file_contains "$HOME/.local/state/sbx/image.json" '"platform": "linux/arm64"'
    assert_mode "$HOME/.local/state/sbx/image.json" 600
    assert_file_contains "$CASE/build-tag" "sbx-pi:$RELEASE_VERSION"
    assert_file_contains "$CASE/docker.log" "buildx build --load --platform linux/arm64"
    assert_file_contains "$CASE/docker.log" "--build-arg BASE_IMAGE=docker/sandbox-templates:shell-docker@sha256:b178ca62"
    assert_file_contains "$CASE/docker.log" "--build-arg NODE_VERSION=22.22.1"
    assert_file_contains "$CASE/docker.log" "--build-arg PI_VERSION=$PI_VERSION"
    assert_file_contains "$CASE/docker.log" "--build-arg WRANGLER_URL=https://registry.npmjs.org/wrangler/-/wrangler-"
    assert_file_contains "$CASE/docker.log" "--build-arg WRANGLER_SHA256=$WRANGLER_SHA256"
    assert_file_contains "$CASE/docker.log" "--build-arg CODEGRAPH_VERSION=$CODEGRAPH_VERSION"
    assert_file_contains "$CASE/docker.log" "--build-arg CODEGRAPH_URL_AMD64=https://github.com/colbymchenry/codegraph/releases/download/v$CODEGRAPH_VERSION/codegraph-linux-x64.tar.gz"
    assert_file_contains "$CASE/docker.log" "--build-arg CODEGRAPH_SHA256_AMD64=$CODEGRAPH_SHA256_AMD64"
    assert_file_contains "$CASE/docker.log" "--build-arg CODEGRAPH_URL_ARM64=https://github.com/colbymchenry/codegraph/releases/download/v$CODEGRAPH_VERSION/codegraph-linux-arm64.tar.gz"
    assert_file_contains "$CASE/docker.log" "--build-arg CODEGRAPH_SHA256_ARM64=$CODEGRAPH_SHA256_ARM64"
    assert_file_contains "$CASE/docker.log" "--tag sbx-pi:$RELEASE_VERSION"
    assert_file_contains "$CASE/docker.log" "image save sbx-pi:$RELEASE_VERSION -o"
    # The deletion's proof: the local listing is never read, so a tag of the old
    # shape sitting on the host changes nothing about the tag that is built.
    if grep -Fq 'image ls' "$CASE/docker.log"; then
        not_ok "the build reads no local image listing"
    else
        ok "the build reads no local image listing"
    fi
    if grep -Fq 'NODE_IMAGE' "$CASE/docker.log"; then
        not_ok "the build still passes a separate Node image"
    else
        ok "the build takes Node from the template"
    fi
    build_line=$(grep -F 'buildx build' "$CASE/docker.log" | head -n 1)
    image_dir=$(cd "$HERE/../image" && pwd -P)
    case "$build_line" in
        *" $image_dir") ok "the build context is $image_dir" ;;
        *) not_ok "the build context is not $image_dir: $build_line" ;;
    esac
    assert_sbx_contains "template load"
    assert_sbx_contains "env create --name sbx-pi-probe-"
    assert_file_contains "$CASE/overlay.yaml" "template: \"$DIGEST_A\""
    assert_file_contains "$CASE/overlay.yaml" "pullPolicy: never"
    assert_file_contains "$CASE/overlay.yaml" "DEEPSEEK_API_KEY"
    assert_exec_contains " -- pi --version"
    assert_exec_contains " -- pi --list-models"
    assert_exec_contains " -- pi --mode rpc --no-session"
    assert_file_contains "$HOME/.local/state/sbx/image.json" '"rpc_state"'
    assert_file_contains "$HOME/.local/state/sbx/image.json" '"rpc_models"'
    assert_file_contains "$HOME/.local/state/sbx/image.json" 'thinkingLevelMap'
    assert_sbx_contains "rm --force sbx-pi-probe-"
    assert_file_absent "$HOME/.local/state/sbx/image-probe"
    if [ -z "$(ls -A "$HOME/.local/state/sbx/runs" 2>/dev/null)" ]; then
        ok "the probe removes its run record"
    else
        not_ok "the probe left a run record: $(ls -A "$HOME/.local/state/sbx/runs")"
    fi
}

case_image_version_refused() {
    new_case image_version_refused
    # The tag's one input is the release-please manifest beside the image
    # directory. A missing, wrong or non-string value stops the build before
    # Docker runs, rather than after a fifteen-minute buildx run.
    mkdir -p "$CASE/checkout/image"
    cp "$HERE/../image/manifest.json" "$CASE/checkout/image/manifest.json"
    SBX_IMAGE_DIR=$CASE/checkout/image \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 1
    assert_err_contains "no release-please manifest"
    assert_file_empty "$CASE/docker.log"

    printf '{\n  ".": "1.0"\n}\n' > "$CASE/checkout/.release-please-manifest.json"
    SBX_IMAGE_DIR=$CASE/checkout/image \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 1
    assert_err_contains "is not a semver version"
    assert_file_empty "$CASE/docker.log"

    printf '{\n  ".": 1\n}\n' > "$CASE/checkout/.release-please-manifest.json"
    SBX_IMAGE_DIR=$CASE/checkout/image \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 1
    assert_err_contains "no version for the repository root"
    assert_file_empty "$CASE/docker.log"

    # A `+build` suffix is valid semver and not a valid docker tag, and a fourth
    # dot-group is not semver at all: both are refused here, not by `buildx`.
    printf '{\n  ".": "1.2.3+build"\n}\n' > "$CASE/checkout/.release-please-manifest.json"
    SBX_IMAGE_DIR=$CASE/checkout/image \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 1
    assert_err_contains "is not a semver version"
    assert_file_empty "$CASE/docker.log"

    printf '{\n  ".": "1.2.3.4"\n}\n' > "$CASE/checkout/.release-please-manifest.json"
    SBX_IMAGE_DIR=$CASE/checkout/image \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 1
    assert_err_contains "is not a semver version"
    assert_file_empty "$CASE/docker.log"
}

case_image_no_models() {
    new_case image_no_models
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="No models available. Use /login to log into a provider via OAuth or API key." \
        run_in "$HOME" image build
    assert_status 1
    assert_err_contains "listed no models"
    assert_file_absent "$HOME/.local/state/sbx/image.json"
}

case_image_moved_tag() {
    new_case image_moved_tag
    # A previous build at the same version: the tag is reused and the digest
    # moves, which is the rebuild D6 bounds with the pin and --force.
    write_image_pin "sbx-pi:$RELEASE_VERSION" "$DIGEST_A"
    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_B \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 1
    assert_err_contains "--force"
    assert_err_contains "rebuild"
    assert_err_not_contains "moved tag"
    assert_file_contains "$HOME/.local/state/sbx/image.json" "$DIGEST_A"
    assert_sbx_contains "template load"

    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_B \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build --force
    assert_status 0
    assert_out_eq "$DIGEST_B"
    assert_file_contains "$HOME/.local/state/sbx/image.json" "$DIGEST_B"
    assert_file_contains "$HOME/.config/multica-sbx/rollback/image.json" "$DIGEST_A"
}

case_image_load() {
    new_case image_load
    mkdir -p "$CASE/tar"
    printf '[{"Config":"config.json","RepoTags":["sbx-pi:%s"],"Layers":[]}]\n' "$RELEASE_VERSION" \
        > "$CASE/tar/manifest.json"
    tar -cf "$CASE/template.tar" -C "$CASE/tar" manifest.json
    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_A \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image load "$CASE/template.tar"
    assert_status 0
    assert_out_eq "$DIGEST_A"
    assert_file_contains "$HOME/.local/state/sbx/image.json" "$DIGEST_A"

    # `sbx template load` stores the tar's RepoTags and takes no tag argument,
    # so a tar without one cannot be pinned under a name the runtime never
    # stored; the load is refused before it touches the runtime.
    mkdir -p "$CASE/untagged"
    printf '[{"Config":"config.json","RepoTags":[],"Layers":[]}]\n' \
        > "$CASE/untagged/manifest.json"
    tar -cf "$CASE/untagged.tar" -C "$CASE/untagged" manifest.json
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image load "$CASE/untagged.tar"
    assert_status 1
    assert_err_contains "cannot read an image tag"
    assert_sbx_not_contains "template load"

    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_B \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image load "$CASE/template.tar"
    assert_status 1
    assert_err_contains "--force"
    assert_sbx_not_contains "template load"
    assert_file_contains "$HOME/.local/state/sbx/image.json" "$DIGEST_A"

    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_B \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image load "$CASE/template.tar" --force
    assert_status 0
    assert_out_eq "$DIGEST_B"
    assert_file_contains "$HOME/.local/state/sbx/image.json" "$DIGEST_B"
    assert_file_contains "$HOME/.config/multica-sbx/rollback/image.json" "$DIGEST_A"
}

case_image_verify() {
    new_case image_verify
    write_image_pin "sbx-pi:$PI_VERSION-1" "$DIGEST_A"
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image verify
    assert_status 0
    assert_out_contains "image verify ok"
    assert_sbx_contains "env create --name sbx-pi-probe-"
    assert_sbx_contains "rm --force sbx-pi-probe-"

    SBX_PI_VERSION=9.9.9 \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image verify
    assert_status 1
    assert_err_contains "pin records"

    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="provider  model       context  max-out  thinking  images
deepseek  other-model  1M       384K     yes       no" \
        run_in "$HOME" image verify
    assert_status 1
    assert_err_contains "model list"
}

# The probe's own line is `image verify`'s and `image build`'s only result: the
# runtime's plan is human-facing, is not ASCII, and its approval line is
# answered by --force.
case_image_probe_quiet() {
    new_case image_probe_quiet
    write_image_pin "sbx-pi:$PI_VERSION-1" "$DIGEST_A"
    cat > "$CASE/plan" <<'EOF'
✓ image — ready
· shell — now ships as a kit
○ workspace — needs your approval
! network — pending
Name:  probe
EOF

    SBX_CREATE_PLAN=$CASE/plan \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image verify
    assert_status 0
    assert_out_eq "image verify ok: $DIGEST_A pi $PI_VERSION (2 models)"
    assert_output_ascii
    assert_out_not_contains "needs your approval"
    assert_err_not_contains "needs your approval"
    assert_err_not_contains "now ships as a kit"

    SBX_CREATE_PLAN=$CASE/plan \
    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_A \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 0
    assert_out_eq "$DIGEST_A"
    assert_output_ascii
    assert_out_not_contains "needs your approval"
    assert_err_not_contains "needs your approval"

    # A failed probe still fails the command; its output is still the launcher's.
    SBX_CREATE_PLAN=$CASE/plan \
    SBX_CREATE_FAIL=1 \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image verify
    assert_status 1
    assert_out_not_contains "needs your approval"
    assert_err_not_contains "needs your approval"
    assert_output_ascii
}

case_image_no_catalog() {
    new_case image_no_catalog
    SBX_PI_RPC_STATUS=1 \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 1
    assert_err_contains "pi --mode rpc failed"
    assert_file_absent "$HOME/.local/state/sbx/image.json"

    SBX_PI_RPC_MODELS="not a response" \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 1
    assert_err_contains "answered no model catalog"
    assert_file_absent "$HOME/.local/state/sbx/image.json"
}

# The platform's model discovery runs Pi's RPC mode from a probe directory with
# no run context. It answers from the pin: no project, no checkout, no sandbox.
case_discovery() {
    new_case discovery
    write_pin_without_catalog
    printf '%s\n' '{"id":"multica-models","type":"get_available_models"}' > "$CASE/requests"
    RUN_STDIN=$CASE/requests \
        run_in "$HOME" --mode rpc --no-session --no-skills --no-prompt-templates --no-context-files
    assert_status 1
    assert_err_contains "records no model catalog"
    assert_sbx_not_contains "env create"

    write_image_pin "sbx-pi:$PI_VERSION-1" "$DIGEST_A"
    printf '%s\n' \
        '{"id":"multica-state","type":"get_state"}' \
        '{"id":"multica-models","type":"get_available_models"}' > "$CASE/requests"
    SBX_RPC_REQUESTS=$CASE/rpc-requests \
    RUN_STDIN=$CASE/requests \
        run_in "$HOME" --mode rpc --no-session --no-skills --no-prompt-templates --no-context-files
    assert_status 0
    assert_out_contains '"id":"multica-state"'
    assert_out_contains '"id":"multica-models"'
    assert_out_contains '"high":"high"'
    assert_sbx_not_contains "env create"
    assert_file_absent "$HOME/.local/state/sbx/runs"
    if grep -Fq 'get_available_models' "$CASE/rpc-requests" 2>/dev/null; then
        not_ok "discovery ran Pi in a sandbox"
    else
        ok "discovery ran no Pi"
    fi

    printf '%s\n' '{"id":"multica-other","type":"ping"}' > "$CASE/requests"
    RUN_STDIN=$CASE/requests run_in "$HOME" --mode rpc --no-session
    assert_status 0
    assert_out_contains '"success":false'

    # A run carries a session and a resolved ticket; it stays a run.
    repo=$HOME/work/repo
    make_repo "$repo"
    MULTICA_TASK_ID=5e55aaaa \
        run_in "$repo" --mode rpc --no-session --session "$CASE/session.jsonl"
    assert_sbx_contains "env create"
    assert_file_exists "$CASE/overlay.yaml"
}

# ---------------------------------------------------------- daemon lifecycle ----

case_daemon_ensure() {
    # Every ensuring command starts a stopped daemon through setsid on Linux,
    # before any sbx verb that can touch a sandbox.
    new_case daemon_ensure_run
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    set_daemon_state stopped
    MULTICA_TASK_ID=abcd1234-0000-1111 MULTICA_RUN_SCOPE=runscope123 \
    MULTICA_TOKEN=run-secret-token SBX_FAKE_UNAME=Linux \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_sbx_order "daemon status --json" "daemon start --detach" "ls --json" "env create --name"
    assert_sbx_start_clean_env "$HOME/.local/state/sbx/tmp"
    assert_sbx_tmpdir "$HOME/.local/state/sbx/tmp"
    assert_file_contains "$CASE/daemon.state" "running"

    new_case daemon_ensure_gc
    write_pin
    set_daemon_state stopped
    MULTICA_RUN_SCOPE=gcscope MULTICA_TOKEN=gc-secret-token \
    SBX_FAKE_UNAME=Linux run_in "$HOME" gc --dry-run
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_sbx_order "daemon status --json" "daemon start --detach" "ls --json"
    assert_sbx_start_clean_env "$HOME/.local/state/sbx/tmp"
    assert_file_contains "$CASE/daemon.state" "running"

    new_case daemon_ensure_image_build
    set_daemon_state stopped
    SBX_FAKE_UNAME=Linux \
    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_A \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_sbx_order "daemon status --json" "daemon start --detach" "template load"
    assert_sbx_start_clean_env "$HOME/.local/state/sbx/tmp"
    assert_file_contains "$CASE/daemon.state" "running"

    new_case daemon_ensure_image_load
    mkdir -p "$CASE/tar"
    printf '[{"Config":"config.json","RepoTags":["sbx-pi:%s"],"Layers":[]}]\n' "$RELEASE_VERSION" \
        > "$CASE/tar/manifest.json"
    tar -cf "$CASE/template.tar" -C "$CASE/tar" manifest.json
    set_daemon_state stopped
    SBX_FAKE_UNAME=Linux \
    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_A \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image load "$CASE/template.tar"
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_sbx_order "daemon status --json" "daemon start --detach" "template load"
    assert_sbx_start_clean_env "$HOME/.local/state/sbx/tmp"
    assert_file_contains "$CASE/daemon.state" "running"

    new_case daemon_ensure_image_verify
    write_image_pin "sbx-pi:$PI_VERSION-1" "$DIGEST_A"
    set_daemon_state stopped
    SBX_FAKE_UNAME=Linux \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image verify
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_sbx_order "daemon status --json" "daemon start --detach" "env create --name sbx-pi-probe-"
    assert_sbx_start_clean_env "$HOME/.local/state/sbx/tmp"
    assert_file_contains "$CASE/daemon.state" "running"

    new_case daemon_ensure_bootstrap
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    set_daemon_state stopped
    MULTICA_RUN_SCOPE=bootscope MULTICA_TOKEN=boot-secret-token \
    SBX_FAKE_UNAME=Linux run_in "$HOME" bootstrap
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_sbx_order "daemon status --json" "daemon start --detach" "ls --json" "policy ls --json"
    assert_sbx_start_clean_env "$HOME/.local/state/sbx/tmp"
    assert_file_contains "$CASE/daemon.state" "running"

    # bootstrap --check with a stopped daemon is read-only: only the status
    # probe runs, and every policy/settings read is skipped.
    new_case bootstrap_check_stopped
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    set_daemon_state stopped
    SBX_FAKE_UNAME=Linux run_in "$HOME" bootstrap --check
    assert_status 1
    assert_sbx_first "daemon status --json"
    lines=$(wc -l < "$CASE/sbx.log" | tr -d ' ')
    if [ "$lines" = "1" ]; then
        ok "only the daemon status probe ran"
    else
        not_ok "sbx calls with a stopped daemon: $(cat "$CASE/sbx.log")"
    fi
    assert_sbx_not_contains "daemon start"
    assert_sbx_not_contains "ls --json"
    assert_sbx_not_contains "policy"
    assert_sbx_not_contains "settings"
    assert_file_empty "$CASE/setsid.log"
    assert_out_contains "sbx daemon: stopped"
    assert_out_contains "until sbx is installed, the daemon is running and signed in"
    assert_out_not_contains "until sbx is installed and signed in"

    # With a running daemon, --check probes status first and then reads login,
    # policy and settings without any lifecycle call.
    new_case bootstrap_check_running_probe_order
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    SBX_FAKE_UNAME=Linux run_in "$HOME" bootstrap --check
    assert_status 1
    assert_sbx_first "daemon status --json"
    assert_sbx_order "daemon status --json" "ls --json" "policy ls --json" "settings get model.server.enabled"
    assert_no_daemon_lifecycle
    assert_file_contains "$CASE/daemon.state" "running"

    # A running out-of-scope daemon is never started, stopped, restarted, booted
    # out or force-kickstarted by any ensuring command.
    new_case daemon_running_untouched
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_image_pin "sbx-pi:$PI_VERSION-1" "$DIGEST_A"
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf 'sbx-proj-mir-334-deadbeef\n' > "$CASE/sandboxes.list"
    mkdir -p "$CASE/tar"
    printf '[{"Config":"config.json","RepoTags":["sbx-pi:%s"],"Layers":[]}]\n' "$RELEASE_VERSION" \
        > "$CASE/tar/manifest.json"
    tar -cf "$CASE/template.tar" -C "$CASE/tar" manifest.json
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"

    MULTICA_TASK_ID=abcd1234-0000-1111 SBX_FAKE_UNAME=Linux \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_no_daemon_lifecycle

    SBX_FAKE_UNAME=Linux run_in "$HOME" gc --dry-run
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_no_daemon_lifecycle

    SBX_FAKE_UNAME=Linux \
    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_A \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build --force
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_no_daemon_lifecycle

    SBX_FAKE_UNAME=Linux \
    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_A \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image load "$CASE/template.tar" --force
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_no_daemon_lifecycle

    SBX_FAKE_UNAME=Linux \
    SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image verify
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_no_daemon_lifecycle

    SBX_FAKE_UNAME=Linux run_in "$HOME" bootstrap
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_no_daemon_lifecycle
    assert_file_contains "$CASE/daemon.state" "running"
}

case_daemon_launchd() {
    # bootstrap owns the LaunchAgent: deterministic plist shape, mode 0644,
    # loaded only when absent, and a stopped daemon started by kickstart alone.
    new_case launchd_bootstrap_write
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    set_daemon_state stopped
    XDG_CACHE_HOME=$CASE/xdg-cache
    export XDG_CACHE_HOME
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap
    assert_status 0
    plist=$HOME/Library/LaunchAgents/com.miran.multica-pi-sbx.sandboxd.plist
    assert_file_exists "$plist"
    assert_mode "$plist" 644
    assert_file_contains "$plist" "<string>com.miran.multica-pi-sbx.sandboxd</string>"
    assert_file_contains "$plist" "<string>/usr/bin/env</string>"
    assert_file_contains "$plist" "<string>-u</string>"
    assert_file_contains "$plist" "<string>MULTICA_RUN_SCOPE</string>"
    assert_file_contains "$plist" "<string>sbx</string>"
    assert_file_contains "$plist" "<string>daemon</string>"
    assert_file_contains "$plist" "<string>start</string>"
    assert_file_contains "$plist" "<key>WorkingDirectory</key>"
    assert_file_contains "$plist" "<string>$HOME</string>"
    assert_file_contains "$plist" "<string>$HOME/.local/state/sbx/tmp</string>"
    assert_file_contains "$plist" "<key>XDG_CACHE_HOME</key>"
    assert_file_contains "$plist" "<string>$CASE/xdg-cache</string>"
    assert_file_contains "$plist" "<key>PATH</key>"
    assert_file_not_contains "$plist" "<key>MULTICA_"
    false_keys=$(grep -c -F '<false/>' "$plist")
    if [ "$false_keys" = "2" ]; then
        ok "RunAtLoad and KeepAlive are off"
    else
        not_ok "false keys (want 2, got $false_keys)"
    fi
    assert_file_contains "$CASE/launchctl.log" "bootstrap gui/$(id -u) $plist"
    assert_file_contains "$CASE/launchctl.log" "kickstart gui/$(id -u)/com.miran.multica-pi-sbx.sandboxd"
    assert_file_not_contains "$CASE/launchctl.log" "bootout"
    assert_file_not_contains "$CASE/launchctl.log" "kickstart -k"
    assert_sbx_first "daemon status --json"
    assert_sbx_order "daemon status --json" "ls --json" "policy ls --json"
    assert_sbx_not_contains "daemon start"
    assert_file_empty "$CASE/setsid.log"
    assert_file_contains "$CASE/daemon.state" "running"

    # A repeat bootstrap reports the plist and loaded job ok and loads or
    # kickstarts nothing.
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap
    unset XDG_CACHE_HOME
    assert_status 0
    assert_report ok "$plist 0644"
    assert_report ok "LaunchAgent com.miran.multica-pi-sbx.sandboxd loaded"
    assert_file_contains "$CASE/launchctl.log" "print gui/$(id -u)/com.miran.multica-pi-sbx.sandboxd"
    assert_file_not_contains "$CASE/launchctl.log" "bootstrap"
    assert_file_not_contains "$CASE/launchctl.log" "kickstart"

    # --check reports a missing plist and loaded job read-only and fails.
    new_case launchd_check_missing
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap --check
    assert_status 1
    plist=$HOME/Library/LaunchAgents/com.miran.multica-pi-sbx.sandboxd.plist
    assert_file_absent "$plist"
    assert_out_contains "$plist"
    assert_out_contains "not loaded"
    assert_file_contains "$CASE/launchctl.log" "print gui/$(id -u)/com.miran.multica-pi-sbx.sandboxd"
    assert_file_not_contains "$CASE/launchctl.log" "bootstrap"
    assert_file_not_contains "$CASE/launchctl.log" "kickstart"
    assert_file_not_contains "$CASE/launchctl.log" "bootout"
    assert_sbx_first "daemon status --json"

    # --check reports a differing plist and a bootstrap fixes it.
    new_case launchd_check_differs
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap
    assert_status 0
    plist=$HOME/Library/LaunchAgents/com.miran.multica-pi-sbx.sandboxd.plist
    printf '<!-- drift -->\n' >> "$plist"
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap --check
    assert_status 1
    assert_out_contains "$plist content differs"
    assert_file_not_contains "$CASE/launchctl.log" "bootstrap"
    assert_file_not_contains "$CASE/launchctl.log" "kickstart"
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap
    assert_status 0
    assert_report fixed "$plist 0644"

    # --check reports a plist mode drift read-only and fails; bootstrap fixes
    # the mode to 0644 without reloading a loaded job.
    new_case launchd_mode_drift
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap
    assert_status 0
    plist=$HOME/Library/LaunchAgents/com.miran.multica-pi-sbx.sandboxd.plist
    chmod 600 "$plist"
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap --check
    assert_status 1
    assert_out_contains "$plist mode 600, want 0644"
    assert_file_not_contains "$CASE/launchctl.log" "bootstrap"
    assert_file_not_contains "$CASE/launchctl.log" "kickstart"
    assert_mode "$plist" 600
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap
    assert_status 0
    assert_report fixed "$plist 0644"
    assert_mode "$plist" 644
    assert_file_not_contains "$CASE/launchctl.log" "bootstrap"
    assert_file_not_contains "$CASE/launchctl.log" "kickstart"

    # --check reports a missing loaded job read-only and fails.
    new_case launchd_check_unloaded
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap
    assert_status 0
    rm -f "$CASE/launchd.loaded"
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap --check
    assert_status 1
    assert_out_contains "not loaded"
    assert_file_contains "$CASE/launchctl.log" "print gui/$(id -u)/com.miran.multica-pi-sbx.sandboxd"
    assert_file_not_contains "$CASE/launchctl.log" "bootstrap"
    assert_file_not_contains "$CASE/launchctl.log" "kickstart"

    # --check with a stopped daemon reports the stopped daemon and fails without
    # kickstarting or loading anything.
    new_case launchd_check_stopped
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap
    assert_status 0
    set_daemon_state stopped
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap --check
    assert_status 1
    assert_out_contains "sbx daemon: stopped"
    assert_sbx_first "daemon status --json"
    lines=$(wc -l < "$CASE/sbx.log" | tr -d ' ')
    if [ "$lines" = "1" ]; then
        ok "only the daemon status probe ran"
    else
        not_ok "sbx calls with a stopped daemon: $(cat "$CASE/sbx.log")"
    fi
    assert_file_not_contains "$CASE/launchctl.log" "bootstrap"
    assert_file_not_contains "$CASE/launchctl.log" "kickstart"
    assert_file_not_contains "$CASE/launchctl.log" "bootout"

    # The mac ensure fails closed naming bootstrap when the plist is missing.
    new_case launchd_ensure_missing_plist
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    set_daemon_state stopped
    SBX_FAKE_UNAME=Darwin MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "LaunchAgent"
    assert_err_contains "multica-pi-sbx bootstrap"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_contains "$CASE/daemon.state" "stopped"
    assert_no_daemon_lifecycle

    # The mac ensure fails closed naming bootstrap when the job is not loaded.
    new_case launchd_ensure_unloaded
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    mkdir -p "$HOME/Library/LaunchAgents"
    printf '<plist/>\n' > "$HOME/Library/LaunchAgents/com.miran.multica-pi-sbx.sandboxd.plist"
    set_daemon_state stopped
    SBX_FAKE_UNAME=Darwin MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "not loaded"
    assert_err_contains "multica-pi-sbx bootstrap"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_not_contains "$CASE/launchctl.log" "kickstart"
    assert_file_not_contains "$CASE/launchctl.log" "bootstrap"
    assert_file_contains "$CASE/daemon.state" "stopped"

    # A running out-of-scope daemon is not kickstarted or booted out on macOS.
    new_case launchd_ensure_running
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_FAKE_UNAME=Darwin MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 0
    assert_sbx_first "daemon status --json"
    assert_no_daemon_lifecycle
    assert_file_empty "$CASE/launchctl.log"
    assert_file_contains "$CASE/daemon.state" "running"
}

case_daemon_refusals() {
    # An in-scope daemon (same process group) is refused by every ensuring
    # command before env create, rm, template load or policy/settings reads.
    new_case daemon_in_scope_pgid
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    write_image_pin "sbx-pi:$PI_VERSION-1" "$DIGEST_A"
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf 'sbx-proj-mir-334-deadbeef\n' > "$CASE/sandboxes.list"
    mkdir -p "$CASE/tar"
    printf '[{"Config":"config.json","RepoTags":["sbx-pi:%s"],"Layers":[]}]\n' "$RELEASE_VERSION" \
        > "$CASE/tar/manifest.json"
    tar -cf "$CASE/template.tar" -C "$CASE/tar" manifest.json
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"

    SBX_FAKE_UNAME=Linux SBX_FAKE_SANDBOXD_PGID=77777 \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "process group"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_sbx_not_contains "daemon start"
    assert_file_empty "$CASE/setsid.log"

    SBX_FAKE_UNAME=Linux SBX_FAKE_SANDBOXD_PGID=77777 run_in "$HOME" gc
    assert_status 1
    assert_err_contains "process group"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "rm --force"
    assert_sbx_not_contains "prune"
    assert_file_empty "$CASE/setsid.log"

    SBX_FAKE_UNAME=Linux SBX_FAKE_SANDBOXD_PGID=77777 \
    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_A SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image build --force
    assert_status 1
    assert_err_contains "process group"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "template load"
    assert_sbx_not_contains "env create"
    assert_file_empty "$CASE/docker.log"
    assert_file_empty "$CASE/setsid.log"

    SBX_FAKE_UNAME=Linux SBX_FAKE_SANDBOXD_PGID=77777 \
    SBX_TEMPLATE_TAG=sbx-pi:$RELEASE_VERSION \
    SBX_TEMPLATE_DIGEST=$DIGEST_A SBX_PI_VERSION=$PI_VERSION \
    SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image load "$CASE/template.tar"
    assert_status 1
    assert_err_contains "process group"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "template load"
    assert_sbx_not_contains "env create"
    assert_file_empty "$CASE/setsid.log"

    SBX_FAKE_UNAME=Linux SBX_FAKE_SANDBOXD_PGID=77777 \
    SBX_PI_VERSION=$PI_VERSION SBX_PI_MODELS="$MODELS_TABLE" \
        run_in "$HOME" image verify
    assert_status 1
    assert_err_contains "process group"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_empty "$CASE/setsid.log"

    SBX_FAKE_UNAME=Linux SBX_FAKE_SANDBOXD_PGID=77777 run_in "$HOME" bootstrap
    assert_status 1
    assert_err_contains "process group"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "policy"
    assert_sbx_not_contains "settings"
    assert_sbx_not_contains "ls --json"
    assert_file_empty "$CASE/setsid.log"

    # A daemon carrying this run's MULTICA_RUN_SCOPE token is refused too, and
    # a different token is not this run's.
    new_case daemon_in_scope_token
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    mkdir -p "$HOME/.local/state/sbx/runs"
    printf 'sbx-proj-mir-334-deadbeef\n' > "$CASE/sandboxes.list"
    MULTICA_RUN_SCOPE=thistoken123 SBX_FAKE_UNAME=Linux \
    SBX_FAKE_SANDBOXD_ENV="MULTICA_RUN_SCOPE=thistoken123" \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "MULTICA_RUN_SCOPE token"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_sbx_not_contains "daemon start"
    assert_file_empty "$CASE/setsid.log"

    MULTICA_RUN_SCOPE=thistoken123 SBX_FAKE_UNAME=Linux \
    SBX_FAKE_SANDBOXD_ENV="MULTICA_RUN_SCOPE=thistoken123" \
        run_in "$HOME" gc
    assert_status 1
    assert_err_contains "MULTICA_RUN_SCOPE token"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "rm --force"
    assert_file_empty "$CASE/setsid.log"

    new_case daemon_other_token_ok
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_RUN_SCOPE=thistoken123 SBX_FAKE_UNAME=Linux \
    SBX_FAKE_SANDBOXD_ENV="MULTICA_RUN_SCOPE=othertoken456" \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 0
    assert_sbx_contains "env create"

    # An unreadable process attribute fails closed.
    new_case daemon_pgrep_empty
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_FAKE_UNAME=Linux SBX_FAKE_PGREP_EMPTY=1 MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "cannot locate the running sandboxd process"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_empty "$CASE/setsid.log"

    new_case daemon_ps_error
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_FAKE_UNAME=Linux SBX_FAKE_PS_ERROR=1 MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "cannot read this run's process group"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_empty "$CASE/setsid.log"

    new_case daemon_ps_empty
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_FAKE_UNAME=Linux SBX_FAKE_PS_EMPTY=1 MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "cannot read this run's process group"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_empty "$CASE/setsid.log"

    new_case daemon_sandboxd_pgid_empty
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_FAKE_UNAME=Linux SBX_FAKE_SANDBOXD_PGID_EMPTY=1 \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "cannot read the process group of sandboxd pid"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_empty "$CASE/setsid.log"

    new_case daemon_sandboxd_env_empty
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    MULTICA_RUN_SCOPE=thistoken123 SBX_FAKE_UNAME=Linux \
    SBX_FAKE_SANDBOXD_ENV_EMPTY=1 MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "cannot read the environment of sandboxd pid"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_empty "$CASE/setsid.log"

    # The status probe is the only liveness probe: an error, an unknown status
    # or an empty answer exits 1 clear without starting anything.
    new_case daemon_status_error
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_FAKE_UNAME=Linux SBX_DAEMON_STATUS_ERROR="daemon socket gone" \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "cannot read the sbx daemon status"
    assert_err_contains "daemon socket gone"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_sbx_not_contains "daemon start"
    assert_file_empty "$CASE/setsid.log"

    new_case daemon_status_unknown
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_FAKE_UNAME=Linux SBX_DAEMON_STATUS_RAW='{"status":"starting"}' \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "cannot read the sbx daemon status"
    assert_err_contains "starting"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_empty "$CASE/setsid.log"

    new_case daemon_status_empty
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    SBX_FAKE_UNAME=Linux SBX_DAEMON_STATUS_RAW='{"status":""}' \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "cannot read the sbx daemon status"
    assert_err_contains "answered no status"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_empty "$CASE/setsid.log"

    # A start failure and an unavailable setsid both exit 1 clear.
    new_case daemon_start_error
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    set_daemon_state stopped
    SBX_FAKE_UNAME=Linux SBX_DAEMON_START_ERROR="daemon refused" \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "cannot start the sbx daemon"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_contains "$CASE/daemon.state" "stopped"
    assert_sbx_not_contains "daemon stop"
    assert_sbx_not_contains "daemon restart"

    new_case daemon_setsid_unavailable
    set_daemon_state stopped
    mkdir -p "$CASE/minbin"
    for tool in mktemp awk rm cat tr; do
        ln -s "$(command -v "$tool")" "$CASE/minbin/$tool"
    done
    ln -s "$HERE/fake-sbx" "$CASE/minbin/sbx"
    ln -s "$FAKES/uname" "$CASE/minbin/uname"
    PATH="$CASE/minbin" SBX_FAKE_UNAME=Linux run_in "$HOME" gc --dry-run
    assert_status 1
    assert_err_contains "setsid"
    assert_err_contains "not on PATH"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "rm --force"
    assert_file_empty "$CASE/setsid.log"
    assert_file_contains "$CASE/daemon.state" "stopped"

    new_case daemon_setsid_fail
    set_daemon_state stopped
    SBX_FAKE_UNAME=Linux SBX_SETSID_FAIL=1 run_in "$HOME" gc --dry-run
    assert_status 1
    assert_err_contains "cannot start the sbx daemon"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "rm --force"
    assert_sbx_not_contains "daemon stop"
    assert_sbx_not_contains "daemon restart"
    assert_file_contains "$CASE/daemon.state" "stopped"

    # A start that never reports running times out after the bounded wait.
    new_case daemon_start_stuck
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    set_daemon_state stopped
    SBX_FAKE_UNAME=Linux SBX_DAEMON_START_STUCK=1 \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "did not report running"
    assert_sbx_first "daemon status --json"
    assert_sbx_not_contains "env create"
    assert_file_contains "$CASE/daemon.state" "stopped"

    # A failed kickstart on macOS fails closed without bootout or restart.
    new_case launchd_kickstart_fails
    make_repo "$HOME/work/repo"
    write_pin
    write_layers
    printf 'allow|global|**|net:connect:tcp|network\n' > "$CASE/policy.rules"
    SBX_FAKE_UNAME=Darwin run_in "$HOME" bootstrap
    assert_status 0
    set_daemon_state stopped
    SBX_FAKE_UNAME=Darwin SBX_LAUNCHCTL_KICKSTART_FAIL=1 \
    MULTICA_TASK_ID=abcd1234-0000-1111 \
        run_in "$HOME/work/repo" --model deepseek/deepseek-v4-flash
    assert_status 1
    assert_err_contains "kickstart"
    assert_err_contains "cannot start the sbx daemon"
    assert_sbx_not_contains "env create"
    assert_file_not_contains "$CASE/launchctl.log" "bootout"
    assert_file_not_contains "$CASE/launchctl.log" "kickstart -k"
    assert_file_contains "$CASE/daemon.state" "stopped"
}

# ---------------------------------------------------------------- dispatch --

case_probes
case_missing_pin
case_run
case_git_identity
case_live_name
case_run_identity
case_run_window
case_create_failure
case_ticket_sources
case_workdir
case_mount_refusal
case_mount_refusal_more
case_keys
case_bootstrap
case_durable_tmp_root
case_proxy_validation
case_name_truncation
case_preflight
case_exec_status
case_stream
case_signal
case_gc
case_gc_custom_secrets
case_config_root
case_workspace_layer
case_workspace_custom_secrets
case_sidecar_precedence
case_workspace_refusals
case_workspace_widening
case_project_layer
case_project_credentials
case_env_readback
case_env_rendering
case_env_export
case_env_scope
case_wrapper_install
case_wrapper
case_project_refusals
case_environment_failures
case_credentials
case_mounts
case_extension_args
case_task_local_checkout
case_checkout_continuity
case_checkout_mode_env
case_checkout_refused
case_checkout_no_cache
case_checkout_probe
case_toolchains
case_image_check
case_image_build
case_image_version_refused
case_image_no_models
case_image_moved_tag
case_image_load
case_image_verify
case_image_probe_quiet
case_image_no_catalog
case_discovery
case_daemon_ensure
case_daemon_launchd
case_daemon_refusals

printf '# %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
