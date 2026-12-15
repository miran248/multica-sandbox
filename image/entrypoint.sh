#!/bin/sh
# sbx-entrypoint — the harness image's entrypoint and its `pi` command.
#
# The run overlay mounts the agent dir at its host path and passes it as
# SBX_AGENT_DIR. This script seeds that dir from the image's baseline whenever
# the image digest changes, applies the seat's role overlay, points Pi's home
# (~/.pi) at it, starts the daemon loopback forwarder, and execs the real Pi
# binary.
#
# `sbx env exec -- pi` runs this script, so the forwarder and the seeded home
# exist for both an exec'd `pi` and an interactive `sbx run`.
set -eu

# The three image paths; the tests point them at a fixture tree. A run overlay
# never sets them: only MULTICA_* host variables cross into the sandbox.
PI_BIN=${SBX_PI_BIN:-/opt/sbx/pi/pi}
BASELINE=${SBX_BASELINE_DIR:-/opt/sbx/agent/baseline}
ROLES=${SBX_ROLES_DIR:-/opt/sbx/agent/roles}

if [ ! -x "$PI_BIN" ]; then
    echo "sbx-entrypoint: $PI_BIN is missing; rebuild the image" >&2
    exit 127
fi

if [ -n "${SBX_AGENT_DIR:-}" ]; then
    # The seed gate is the image digest, not the marker's presence: a marker
    # alone would pin every agent dir to the image that created it, so a fixed
    # extension or settings file would never reach the seats that have been
    # running longest. Re-seeding replaces the trees the image owns — it clears
    # `agent/extensions` and `agent/bin` before copying, so the baseline decides
    # what they hold: a file an earlier image seeded and this one no longer
    # ships does not survive, and neither does an extension the seat put there
    # itself. Everything outside those two trees is left alone: sessions,
    # credentials and project state.
    digest=${SBX_IMAGE_DIGEST:-unknown}
    seeded=
    if [ -f "$SBX_AGENT_DIR/.sbx-seed" ]; then
        seeded=$(cat "$SBX_AGENT_DIR/.sbx-seed" 2>/dev/null) || seeded=
    fi
    if [ "$seeded" != "$digest" ]; then
        mkdir -p "$SBX_AGENT_DIR"
        if [ -d "$BASELINE" ]; then
            # Copying over a tree only adds. A global extension is loaded by
            # Pi from `agent/extensions/`, so one the image stops shipping
            # would keep loading on every seat that has run longest — the same
            # defect the digest gate exists to fix, one level up. These two
            # trees are the image's: cleared and re-copied together, so the
            # baseline decides what they hold.
            rm -rf "$SBX_AGENT_DIR/agent/extensions" "$SBX_AGENT_DIR/agent/bin"
            cp -a "$BASELINE/." "$SBX_AGENT_DIR/"
        fi
        printf '%s\n' "$digest" > "$SBX_AGENT_DIR/.sbx-seed"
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

# The run's git identity belongs to the host account, not to the seat: the
# launcher resolved it once (SBX_GIT_NAME/SBX_GIT_EMAIL), and this writes it
# where git reads it and exports the four standard identity variables so the
# environment outranks a per-command config override; no run has to invent one.
# A run that picks its own author gives every commit a different name, and a
# squash carries the last one into `main` forever (spec 0003's eleventh
# amendment; spec 0010; AGENTS.md).
if command -v git >/dev/null 2>&1; then
    if [ -n "${SBX_GIT_NAME:-}" ] && [ -n "${SBX_GIT_EMAIL:-}" ]; then
        git config --global user.name "$SBX_GIT_NAME"
        git config --global user.email "$SBX_GIT_EMAIL"
        export GIT_AUTHOR_NAME="$SBX_GIT_NAME"
        export GIT_AUTHOR_EMAIL="$SBX_GIT_EMAIL"
        export GIT_COMMITTER_NAME="$SBX_GIT_NAME"
        export GIT_COMMITTER_EMAIL="$SBX_GIT_EMAIL"
    else
        echo "sbx-entrypoint: the launcher resolved no git identity; a run must not set its own" >&2
    fi
fi

exec "$PI_BIN" "$@"
