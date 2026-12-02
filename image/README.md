# The harness image

One image, built locally from this directory, loaded with
`sbx template load`, and pinned by digest. It serves every repository and all
five seats (`general`, `planner`, `implementer`, `reviewer`, `release`): Pi, the
pinned Pi packages, the baseline agent dir and role overlays, the Linux Multica
CLI, the infrastructure CLIs and the workspace's language toolchains. There is
no registry, no per-repository image, no pull, and nothing is installed at run
time.

```
image/
  Dockerfile       the one build; every version arrives as a build arg
  manifest.json    the only version source (images, digests, versions, checksums)
  entrypoint.sh    daemon forwarder, agent-dir seed, gh auth, exec pi
  agent/
    baseline/      copied to /opt/sbx/agent/baseline in the image
    roles/<role>/  overlaid on the baseline for that seat
```

## Build, load and pin

```sh
bin/multica-pi-sbx image build     # docker buildx build --load, docker save,
                                   # sbx template load, resolve the digest,
                                   # probe, write $XDG_STATE_HOME/sbx/image.json
bin/multica-pi-sbx image check     # validate manifest.json without Docker
bin/multica-pi-sbx image verify    # create a sandbox from the pin, compare Pi
                                   # --version and --list-models with the pin
bin/multica-pi-sbx image load TAR  # load a tar another host built from its own
                                   # RepoTags, then pin it
bin/multica-pi-sbx image pin       # print the pinned digest
bin/multica-pi-sbx image show      # print the pin file
```

`image build` reads `manifest.json`, refuses an unpinned reference, passes every
version to the Dockerfile as a build arg, and builds `sbx-pi:<pi>-<n>`. It
saves the image to a tar, runs `sbx template load`, resolves the digest and
records `{image, digest, pi_version, models, built_at, platform}` in
`$XDG_STATE_HOME/sbx/image.json`. The pin is the digest.

A tag is never named at run time. The run overlay names the **digest alone**
with `pullPolicy: never`, so re-loading a different image under the same tag
cannot change a run. `sbx template load` stores the tar's own RepoTags and takes
no tag argument, so the pin names that tag; a tar without one is refused instead
of pinned under a name the runtime never stored. `image build` and `image load`
refuse to replace an existing pin with a different digest unless `--force`;
`image load` refuses a tar that would retag the pinned image *before* it loads,
and with `--force` the replaced digest is written to
`$XDG_CONFIG_HOME/sbx/rollback/image.json` as rollback material.

The build resolves the digest from the sandbox runtime's own template store
(`sbx template ls --all --digests --json`, whose `repository` and `tag` are
separate fields) and falls back to the local Docker image's repo digest. The
probe sandbox supplies the manifest's placeholder provider key so
`pi --list-models` lists the image's model catalog without a real secret; the
recorded `models` are the provider/model IDs. A listing with no models fails the
build instead of pinning a warning.

## What it carries

| Path | Contents |
| --- | --- |
| `/opt/sbx/pi` | Pi standalone, read-only |
| `/opt/sbx/pi-packages` | the pinned `pi-subagents` and `pi-web-access` packages, read-only |
| `/opt/sbx/agent/baseline` | Pi's baseline settings and prompt templates |
| `/opt/sbx/agent/roles/<role>` | the seat's overlay |
| `/usr/local/bin/pi` | the entrypoint, which execs the pinned Pi |
| `/usr/local/bin/multica` | the in-image Multica CLI at the workspace version |
| `/usr/local/bin/{terraform,wrangler,hcloud,scw,kubectl}` | the infrastructure CLIs |
| `/usr/bin/dockerd`, `/usr/bin/containerd`, `/usr/bin/runc` | the in-sandbox Docker Engine from the template |
| `/usr/bin/docker`, `/usr/libexec/docker/cli-plugins/docker-compose` | the template's Docker CLI and Compose |
| `/usr/local/cargo` | Rust with rustfmt and clippy |
| `/usr/local/go`, `/usr/bin/node` | the template's Go and Node, plus pnpm in the npm prefix |

The image extends the pinned `docker/sandbox-templates:shell-docker` template
(the engine-enabled variant). It carries the non-root `agent` user with
passwordless `sudo`, the in-sandbox Docker Engine, the Docker CLI and Compose,
Node, Go, Python and the common tools. The sandbox runtime starts `dockerd` on
the template's `/var/lib/docker` block volume, so the project's Compose
services run inside. Rust comes from the pinned upstream image; the remaining
CLIs are pinned release artifacts, each verified by checksum at build time.

The build asserts every version. A missing or moved tool fails the build, so a
missing runtime is an image change for every project, never a run-time install.

## Entrypoint and agent dir

`sbx env exec -- pi` runs `/usr/local/bin/pi`, which is the entrypoint:

1. If `SBX_AGENT_DIR` is set, seed it once from `/opt/sbx/agent/baseline`,
   write `.sbx-seed` with the image digest, then overlay
   `/opt/sbx/agent/roles/<role>/` from `MULTICA_AGENT_NAME`.
2. Symlink `~/.pi` to the agent dir, so Pi's home is the mounted host dir.
3. Start a `socat` forwarder from `127.0.0.1:$MULTICA_DAEMON_PORT` to
   `host.docker.internal:$MULTICA_DAEMON_PORT` when the daemon set the port, so
   the in-image CLI's hard-coded loopback reaches the daemon. The forwarder is
   detached from the exec's stdin/stdout/stderr, so it cannot keep the run's
   output open after Pi exits.
4. Run `gh auth setup-git` when `GH_TOKEN` is present, so HTTPS remotes push.
5. `exec` the real Pi binary with the run's argv.

Sessions do not live in the agent dir; the daemon passes `--session` in its own
store, mounted at the identical path. A baseline change is a manual reset:

```sh
rm -rf "$XDG_STATE_HOME/sbx/agents/<agent-name>"
```

## What the image does not do

- No registry push or pull; it is built and loaded locally.
- No per-repository image and no toolbox catalog.
- No runtime install: every package and toolchain version is in the manifest,
  and Pi's version check is off.
- No host mount beyond the run's four task paths and the read-only credential
  directories; there is no `$HOME`, `~/.ssh`, `~/.config` or host Docker socket
  beyond them.
