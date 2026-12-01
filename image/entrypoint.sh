#!/bin/sh
# sbx-entrypoint — the harness image's entrypoint and its `pi` command.
#
# The run overlay mounts the agent dir at its host path and passes it as
# SBX_AGENT_DIR. This script seeds that dir once from the image's baseline,
# applies the seat's role overlay, points Pi's home (~/.pi) at it, starts the
# daemon loopback forwarder, and execs the real Pi binary.
#
# `sbx env exec -- pi` runs this script, so the forwarder and the seeded home
# exist for both an exec'd `pi` and an interactive `sbx run`.
set -eu

PI_BIN=/opt/sbx/pi/pi
BASELINE=/opt/sbx/agent/baseline
ROLES=/opt/sbx/agent/roles

if [ ! -x "$PI_BIN" ]; then
    echo "sbx-entrypoint: $PI_BIN is missing; rebuild the image" >&2
    exit 127
fi

if [ -n "${SBX_AGENT_DIR:-}" ]; then
    if [ ! -f "$SBX_AGENT_DIR/.sbx-seed" ]; then
        mkdir -p "$SBX_AGENT_DIR"
        if [ -d "$BASELINE" ]; then
            cp -a "$BASELINE/." "$SBX_AGENT_DIR/"
        fi
        printf '%s\n' "${SBX_IMAGE_DIGEST:-unknown}" > "$SBX_AGENT_DIR/.sbx-seed"
    fi
    role=$(printf '%s' "${MULTICA_AGENT_NAME:-}" \
        | LC_ALL=C tr '[:upper:]' '[:lower:]' \
        | LC_ALL=C sed -e 's/[^a-z0-9-]/-/g' -e 's/--*/-/g' -e 's/^-//' -e 's/-$//')
    if [ -n "$role" ] && [ -d "$ROLES/$role" ]; then
        cp -a "$ROLES/$role/." "$SBX_AGENT_DIR/"
    fi
    mkdir -p "${HOME:-/home/agent}"
    ln -sfn "$SBX_AGENT_DIR" "${HOME:-/home/agent}/.pi"
fi

# The in-image CLI hard-codes 127.0.0.1 for the daemon. Inside the sandbox
# that is the sandbox itself, so forward the daemon port from loopback to the
# host through the sbx proxy. The `**` egress policy permits the connection.
if [ -n "${MULTICA_DAEMON_PORT:-}" ]; then
    # Detach the forwarder from the exec session's stdio. If it inherits the
    # run's stdout/stderr, `sbx env exec` waits for the forwarder after Pi
    # exits, so the run never reaches a terminal state.
    socat \
        "TCP-LISTEN:${MULTICA_DAEMON_PORT},bind=127.0.0.1,fork,reuseaddr" \
        "TCP:host.docker.internal:${MULTICA_DAEMON_PORT}" \
        </dev/null >/dev/null 2>&1 &
fi

# HTTPS remotes need a credential helper. `gh` reads GH_TOKEN from the
# environment the run overlay supplied.
if [ -n "${GH_TOKEN:-}" ] && command -v gh >/dev/null 2>&1; then
    gh auth setup-git >/dev/null 2>&1 || {
        echo "sbx-entrypoint: gh auth setup-git failed; git HTTPS pushes may not authenticate" >&2
    }
fi

exec "$PI_BIN" "$@"
