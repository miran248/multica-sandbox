# The harness image

One image, built locally from this directory, loaded with
`sbx template load`, and pinned by digest. It serves every repository and all
five seats (`general`, `planner`, `implementer`, `reviewer`, `release`): Pi, the
pinned Pi packages, the baseline agent dir and role overlays, the Linux Multica
CLI, the infrastructure CLIs, the CodeGraph CLI, the toolchain manager and
`just`. It owns no toolchain version: a run installs the ones its repository
declares. It carries CPython's build prerequisites, installed at build time with
no version pin, so the `python` plugin can compile a declared CPython from
source; the Node and Rust plugins install prebuilt toolchains and need none.
There is no registry, no per-repository image and no pull; everything the image
installs happens at build time, and a toolchain is not the harness.

```
image/
  Dockerfile       the one build; pinned versions arrive as build args, and
                   the unversioned distro prerequisites as apt package names
  manifest.json    the only source of pinned versions, images, digests and checksums
  entrypoint.sh    daemon forwarder, agent-dir seed, gh auth, git identity, exec pi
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
version to the Dockerfile as a build arg, and builds `sbx-pi:<version>` — the
repository version release-please maintains in
`.release-please-manifest.json`. It saves the image to a tar, runs
`sbx template load`, resolves the digest and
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
`$XDG_CONFIG_HOME/multica-sbx/rollback/image.json` as rollback material.

The build resolves the digest from the sandbox runtime's own template store
(`sbx template ls --all --digests --json`, whose `repository` and `tag` are
separate fields) and falls back to the local Docker image's repo digest. The
probe sandbox supplies the manifest's placeholder provider key so
`pi --list-models` lists the image's model catalog without a real secret; the
recorded `models` are the provider/model IDs. A listing with no models fails the
build instead of pinning a warning.

## What it carries

Two kinds of thing, and the difference matters: what the build pins, and what
the base template happens to carry. The build pins the rows it installs and
asserts each version; a row from the template is the template's own, asserted
and labelled as such, and asdf shadows it wherever a repository declares a
version. The CPython build prerequisites are distro packages installed from the
base's Ubuntu archive at build time without a version pin, asserted by header
and library probes, and are not a toolchain version.

| Path | Contents |
| --- | --- |
| `/opt/sbx/pi` | Pi standalone, read-only |
| `/opt/sbx/pi-packages` | the pinned `pi-subagents` and `pi-web-access` packages, read-only |
| `/opt/sbx/agent/baseline` | Pi's baseline settings and prompt templates |
| `/opt/sbx/agent/roles/<role>` | the seat's overlay |
| `/usr/local/bin/pi` | the entrypoint, which execs the pinned Pi |
| `/usr/local/bin/multica` | the in-image Multica CLI at the workspace version |
| `/usr/local/bin/{terraform,wrangler,hcloud,scw,kubectl}` | the infrastructure CLIs |
| `/opt/codegraph` | the pinned CodeGraph CLI bundle with its bundled `node` and `lib/`, read-only |
| `/usr/local/bin/codegraph` | the CodeGraph CLI wrapper; index state lives in a checkout's `.codegraph/` and the run's `$HOME` |
| `/usr/local/bin/asdf` | the toolchain manager, pinned; a run installs through it |
| `/usr/local/bin/just` | the task runner, pinned |
| `build-essential`, `zlib1g-dev`, `libssl-dev`, `libbz2-dev`, `libreadline-dev`, `libsqlite3-dev`, `libffi-dev`, `liblzma-dev`, `libncurses-dev`, `xz-utils` | CPython's core build prerequisites, installed at build time with no version pin and asserted by command, header and library probes; not a toolchain version |
| `/var/lib/sbx/asdf` | the cache's guest path and the `shims` dir that leads PATH |
| `/usr/local/go`, `/usr/bin/node`, Python | the base template's own tools, shadowed by asdf where a repository declares a version |
| `/usr/bin/dockerd`, `/usr/bin/containerd`, `/usr/bin/runc` | the in-sandbox Docker Engine from the template |
| `/usr/bin/docker`, `/usr/libexec/docker/cli-plugins/docker-compose` | the template's Docker CLI and Compose |

The base template's tools arrive with the template, not with the build: the
image asserts and labels their versions as the template's, never as a toolchain
it installed, and asdf shadows them wherever a repository declares a version.
The image carries no fallback `.tool-versions` either: the launcher writes
`/home/agent/.tool-versions` per run, and only for a run that declares no
toolchain anywhere (spec 0008, D4).

What a run installs: exactly the `tool version` pairs the declarations it can
see name — the run root's `.tool-versions` and each checkout's under the workdir
— into the host cache mounted read-write at `/var/lib/sbx/asdf`. `ASDF_DATA_DIR`
is that path and PATH begins with its `shims` directory, so an installed tool
wins over the base template's. The run adds each plugin from the asdf index,
asserts each install, and asserts in the directory that declares it that the
version which would run is one the file names, before the agent starts; a
declaration it cannot satisfy fails the run, naming the tool and the version.
The `python` plugin's `python-build` compiles CPython from source and uses the
image's CPython build prerequisites; the Node and Rust plugins install prebuilt
toolchains and need none. The image still owns no Python version: a run
installs and asserts the declared Python into `/var/lib/sbx/asdf` like every
other declared toolchain. The manager itself is the only toolchain the build
installs.

The image extends the pinned `docker/sandbox-templates:shell-docker` template
(the engine-enabled variant). It carries the non-root `agent` user with
passwordless `sudo`, the in-sandbox Docker Engine, the Docker CLI and Compose,
Node, Go, Python and the common tools. The sandbox runtime starts `dockerd` on
the template's `/var/lib/docker` block volume, so the project's Compose
services run inside. The manager, `just` and the remaining CLIs are pinned
release artifacts, each verified by checksum at build time.

The build asserts every version it pins. A missing or moved tool fails the
build, so the manager and `just` cannot silently disappear. A toolchain version
is not the image's to own: a moved pin is one repository's change and needs no
image rebuild.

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
5. Write the run's git identity into the sandbox's global git config from
   `SBX_GIT_NAME`/`SBX_GIT_EMAIL`, which the launcher resolved from the account,
   and export `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and
   `GIT_COMMITTER_EMAIL` from the same pair before it execs Pi (spec 0003's
   eleventh amendment, spec 0010). With neither set it writes and exports
   nothing and says so on stderr; a run never sets an identity of its own.
6. `exec` the real Pi binary with the run's argv.

Sessions do not live in the agent dir; the daemon passes `--session` in its own
store, mounted at the identical path. A baseline change is a manual reset:

```sh
rm -rf "$XDG_STATE_HOME/sbx/agents/<agent-name>"
```

## What the image does not do

- No registry push or pull; it is built and loaded locally.
- No per-repository image and no toolbox catalog.
- No Node, Rust or pnpm version it owns on PATH: the manager, `just` and the
  base template's own tools are the only versions the build asserts, and Pi's
  version check is off. CodeGraph's bundled `node` stays private to
  `/opt/codegraph`.
- No host mount beyond the run's task paths, the read-only credential
  directories and the toolchain cache; there is no `$HOME`, `~/.ssh`,
  `~/.config` or host Docker socket beyond them.
