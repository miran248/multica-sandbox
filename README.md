# multica-sandbox

One Docker Sandbox per run, with Pi inside, on the machine that runs the agent.
The `multica-pi-sbx` launcher creates the sandbox, mounts the run's paths, runs
the project's preflight, execs Pi, streams the task and removes the sandbox. The
project's services run in the sandbox's own Docker Engine; a stateful database
stays outside. The host keeps Docker, `sbx`, the launcher and the image — no
`msbx` box or its host-side state.

The contract is [spec 0003](docs/specs/0003-docker-sandboxes-harness.md); the
decision and the rejected alternatives are
[ADR 0003](docs/adr/0003-docker-sandboxes-harness.md). [ADR
0005](docs/adr/0005-repository-docs-as-memory.md) records what the repository
keeps in its own documents, and that nothing is injected into a run from
outside it.

## Status

Spec 0003 is approved and released to `main` as `95c9fc9`. The first amendment,
[MIR-340](https://multica.ai/miran248/issues/MIR-340), renamed the launcher to
`multica-pi-sbx` and is released to `main` as `f1cb3d6`
([MIR-343](https://multica.ai/miran248/issues/MIR-343)). The current slice,
[MIR-357](https://multica.ai/miran248/issues/MIR-357), amends the spec for
keychain sign-in, the image configuration and the cutover runbook: the spec
amendment and these documents into `MIR-357` first, then the image and launcher
children, then the release to `main` and the host cutover. The previous slice
(MIR-332) delivered the launcher, the image, the host bootstrap and the
cutover; the `msbx` engine is gone.

The memory slice that spec 0004 carried is retired: it shipped in two parts —
the store and its injection
([MIR-368](https://multica.ai/miran248/issues/MIR-368), released by
[MIR-376](https://multica.ai/miran248/issues/MIR-376)) and the run records
([MIR-383](https://multica.ai/miran248/issues/MIR-383), released by
[MIR-385](https://multica.ai/miran248/issues/MIR-385)) — and
[ADR 0005](docs/adr/0005-repository-docs-as-memory.md) records why the
repository's own documents replace them.

## A run

```
daemon → multica-pi-sbx (host)
       → ensure the shared sbx daemon is running outside this run's process tree
       → renew an expired sbx session from the keychain
       → resolve repo key + project + ticket + run + workspace
       → resolve the run root and the declaration set it reads
       → merge global → workspace → project → repo → run overlays
       → sbx env create --name sbx-<repo-key>-<ticket>-<run8> --force <global> <workspace> <project> <repo> <run>
       → [custom proxy secrets, registered on this sandbox and removed with it]
       → [the per-run /home/agent/.tool-versions fallback and the declared toolchains]
       → .multica/preflight, inside
       → sbx env exec -i --name <name> -w <run root> <global> <workspace> <project> <repo> <run> -- pi "$@"
       → sbx rm --force <name>
```

Pi, the in-image Multica CLI and the project's services run inside the
sandbox. The launcher propagates Pi's exit status, removes the sandbox on a
signal, and leaves no host process behind.

The run's git identity is the account's, and the launcher resolves it once:
`SBX_GIT_NAME`/`SBX_GIT_EMAIL` for a run started by hand, else the profile's
`git_name`/`git_email`, else the host's global git config, else the profile's
`name`/`email`. The entrypoint writes it into the sandbox's global git config
and exports `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and
`GIT_COMMITTER_EMAIL` from the same pair before Pi starts, so no run sets one —
a run that picks its own author writes a different name on every commit, and a
squash keeps the last of them in `main` (spec 0003's eleventh amendment,
[ADR 0010](docs/adr/0010-the-run-commits-as-the-account.md)). The exported pair
outranks a `git -c user.*` override; the config write is the fallback for tools
that read config. Absence starts the run and the entrypoint says so on stderr.

## Mounts

The mount set is closed, and every path keeps its identical absolute path
inside the sandbox:

| Path | Mode |
| --- | --- |
| the task workdir | rw |
| `MULTICA_TASK_CONFIG_ROOT` | rw |
| the session dir (`dirname(--session)`) | rw |
| the agent dir (`$XDG_STATE_HOME/sbx/agents/<agent-name>`) | rw |
| the credential group's `kube/`, `aws/`, `gcloud/` | ro |

There is no host `$HOME`, no SSH key, no `~/.config`, no host Docker socket and
no ambient checkout. The sandbox has its own Docker daemon.

## Overlays

Five `sbxenv.yaml` layers, merged in order (later overrides earlier):

1. `~/.config/multica-sbx/global.yaml` — shared host defaults.
2. `~/.config/multica-sbx/workspaces/<MULTICA_WORKSPACE_ID>.yaml` — the workspace's
   layer, keyed by the daemon's workspace id. Optional, and `env:` only.
3. `~/.config/multica-sbx/projects/<MULTICA_PROJECT_ID>.yaml` — the project's layer,
   keyed by the run's project. Optional, and `env:` only.
4. `~/.config/multica-sbx/credentials/<owner>/<repo>.yaml` — the repository's layer,
   keyed by the normalized `origin`.
5. `$XDG_STATE_HOME/sbx/runs/<name>/sbxenv.yaml` — generated per run, keyed by
   the sandbox name.

Every scoped credential group — the workspace's, the project's and the
repository's — carries the same surfaces: `env:`, a `.secrets.yaml` sidecar and
`kube/`, `aws/` and `gcloud/` directories. They differ in specificity, not
capability. The global layer is `sbx`'s own host layer (its `env:` and built-in
`secrets:`/`bindings:`, no custom service); the run overlay is generated and
mounts the directories the groups resolved. The run layer wins on the sandbox
name, the workdir, the mount set and the image pin; a global, workspace, project
or repository layer cannot redirect them. The run layer carries `agent: shell`
(the image is `sandboxOptions.template`),
`pullPolicy: never`, the `MULTICA_*` allowlist, the proxy services and bindings,
and the read-only credential directories. It publishes no port and declares no
host lifecycle command.

## Credentials

| Delivery | For | How |
| --- | --- | --- |
| proxy | GitHub, Terraform Cloud, Cloudflare, wrangler | built-in services through the overlay's `secrets:`/`bindings:`; a custom service from a mode-0600 sidecar, registered per run with `sbx secret set-custom --sandbox`; the sandbox sees the placeholder |
| read-only directory | kubectl, AWS, gcloud — tools that sign or run an exec plugin | `kube/`, `aws/`, `gcloud/` mounted read-only at their host paths, pointed at by `KUBECONFIG`, `AWS_*` and `CLOUDSDK_CONFIG` |
| environment | the model provider key, and any other non-proxied value | the explicit `env:` of the run overlay |

The group lives outside every checkout, under
`${XDG_CONFIG_HOME:-$HOME/.config}/multica-sbx` — not `~/.config/sbx`, whose
sensitive-state mount guard in Docker Sandboxes 0.57.0 rejects every sandbox
mount source with 403 unless `mounts.allowSensitiveState` is enabled; that
setting stays at its secure default `false`. `multica-pi-sbx bootstrap` creates
it:

| Path | Mode |
| --- | --- |
| `~/.config/multica-sbx/global.yaml` | 0600 |
| `~/.config/multica-sbx/workspaces/<MULTICA_WORKSPACE_ID>.yaml` | 0600 |
| `~/.config/multica-sbx/workspaces/<MULTICA_WORKSPACE_ID>.secrets.yaml` | 0600 |
| `~/.config/multica-sbx/projects/<MULTICA_PROJECT_ID>.yaml` | 0600 |
| `~/.config/multica-sbx/projects/<MULTICA_PROJECT_ID>.secrets.yaml` | 0600 |
| `~/.config/multica-sbx/credentials/<owner>/<repo>.yaml` | 0600 |
| `~/.config/multica-sbx/credentials/<owner>/<repo>.secrets.yaml` | 0600 |
| `~/.config/multica-sbx/workspaces/<id>/`, `projects/<id>/` and `credentials/<owner>/<repo>/`, each with `kube/`, `aws/`, `gcloud/` | 0700 |

The per-repository file bootstrap creates declares the built-in `github` proxy
source — `command: gh auth token`, approved for `api.github.com` and
`github.com` — so the source needs `gh` authenticated on the host.

A **custom** proxy service — Terraform Cloud, Cloudflare, wrangler — is
declared in the sidecar beside the layer whose scope it belongs to: the
workspace's sidecar for an account-wide token, the project's for one project's,
the repository's for one repository. The launcher reads the sidecars in scope
order, writes the declared placeholder into that run's `env:`, registers one
entry on that sandbox with
`sbx secret set-custom --sandbox <name> --placeholder …` after create and before
the preflight, and removes it with the sandbox. The sidecar is never handed to
`sbx`, and no host-wide `sbx secret set-custom` is used or recommended: an entry
with no `--sandbox` reaches every sandbox on the host, which is what this layout
replaces.

`bootstrap` never overwrites an existing layer; it only enforces the mode, so the
operator's credential group is preserved. No credential value is written to these
files. The more specific layer wins: a repository's over its project's, the
project's over its workspace's, the workspace's over the global one. A value never enters a checkout or the
sandbox for a proxied credential; `docker inspect` inside the sandbox still exposes a
service's environment, which is a stated limit.

The group is readable without creating a sandbox. `multica-pi-sbx env --print
--json` names every `env:` key and the four tool configuration paths with the
credential scope that supplied each, prints a sidecar name's declared placeholder
or names a built-in service by its service name with `proxied` instead of a value,
and answers with the `sbx` daemon stopped: it reads files and calls no `sbx`
verb. `--print` names the default rendering, so `env --print --json` is
`env --json`. The host seat's shell gets the values from
`~/bin/multica-dsh`, which exports the paths and the layer `env:` values and no
proxied name at all — there is no proxy on the host to substitute a placeholder.

The read-only directories follow the same rule, and exactly one per role is
mounted: the most specific scope that carries a `kube/`, `aws/` or `gcloud/`
directory names it in `KUBECONFIG`, `AWS_*` and `CLOUDSDK_CONFIG`, and a broader
scope's directory is not mounted in that run. A project or repository with no
directory is the closed behaviour: the run starts and says nothing.

## Services and databases

- **Inside** — the sandbox's private Docker Engine and Compose start the
  project's services. The app runs in the sandbox; nothing is published to the
  host.
- **Throwaway** — a database inside the sandbox, seeded from a tiny fixture and
  removed with the run. There is no dump store, no `seed.dump` and no promotion.
- **Stateful** — a cluster service reached with `kubectl port-forward`, or a
  host Compose service reached at `host.docker.internal:<port>`. Its data
  survives the run.

## Egress

One global allow: `sbx policy allow network --protocol tcp '**'`. UDP and ICMP
stay off. The host-side proxy still applies credential injection, and an
organization policy can narrow the rule. A curated allowlist is a later,
case-by-case change. Ingress is opt-in: a human runs `sbx port publish`; the
launcher never does.

## Image

One locally built image for every repository: Pi, the in-image `multica` CLI,
git/gh, terraform, wrangler, hcloud, scw, kubectl, the CodeGraph CLI, Docker CLI
and Compose, `sudo`, jq, ripgrep and, beyond the base template's own tools, the
toolchain manager `asdf` and `just`. It owns no toolchain version: Node, Go and
Python arrive with the template, and a run installs the toolchain its repository
declares through the manager. `multica-pi-sbx image build` builds it, saves it,
loads it with `sbx template load`, resolves the digest and records `pi --version`,
`pi --list-models` and Pi's model catalog in
`$XDG_STATE_HOME/sbx/image.json`. Every run names the digest with
`pullPolicy: never`; a moved tag is refused. A rebuild without a version bump
reuses the tag and produces a new digest, and on a host whose pin already names
a digest it needs `--force`: the pin is replaced and the previous image and
digest are recorded in `$XDG_CONFIG_HOME/multica-sbx/rollback/image.json`. The tag is
`sbx-pi:<version>` — the repository version
[spec 0007](docs/specs/0007-the-image-version-story.md) defines, read from
`.release-please-manifest.json`, which release-please maintains. There is no
registry and no per-repository image.

## Preflight

`.multica/preflight` is optional. When present, it runs inside the sandbox after
create and before Pi, from the run root — the workdir when it is a checkout, the
single checkout it holds, else the workdir — as the sandbox user. It may start
Compose services, seed a throwaway database, start a `kubectl port-forward` or
run any image tool. A non-zero exit fails the run before Pi starts. It runs no
host command. When it is absent, the agent takes over.

The toolchain install reads every `.tool-versions` the run can see — the run
root's and each checkout's under the workdir — installs each pair once, and
asserts in the directory that declares it that the version which would run is
one the file names. `/home/agent/.tool-versions` is the launcher's, written per
run and only for a run that declared nothing: it carries `system` for `nodejs`,
`golang` and `python`, so a repository that declares no toolchain still runs on
the image's.

## Probes

`multica-pi-sbx --version`, `--probe` and `--list-models` answer from the
image pin with no project, no sandbox and no checkout. A missing pin exits 1
with the build/load instruction. Any other argv is a task run.

The platform's model discovery is the one argv that answers from the pin
without being a probe: `--mode rpc` with `--no-session` and no run context
replays the pin's recorded catalog (`rpc_state`, `rpc_models`) instead of
creating a sandbox. It is what tells the platform which thinking levels the
image advertises, so a declared `high` reaches `pi --thinking high` instead of
being refused.

## Commands

```sh
multica-pi-sbx [harness args...]          # create, preflight, exec Pi, remove
multica-pi-sbx --version | --probe | --list-models
multica-pi-sbx --mode rpc --no-session ...  # model discovery, answered from the pin
multica-pi-sbx image build|load|pin|show  # build, load, pin, print the pin
multica-pi-sbx bootstrap [--check] [--workspace <uuid>] [--project <uuid>] [--repo <owner>/<repo>]...
                                          # host setup, the macOS LaunchAgent and the credential layout
multica-pi-sbx env [--print] [--json|--export] [--workspace <uuid>] [--project <uuid>] \
                   [--repo <owner>/<repo>] [--role kube|aws|gcloud]
                                          # the group a run of this scope would carry, with no sandbox and no sbx call
multica-dsh [harness args...]             # the Dsh seat's command: export the group, exec the harness
multica-pi-sbx gc [--dry-run]             # sweep orphaned sandboxes
```

## Host setup

On a fresh host:

1. `multica-pi-sbx bootstrap` — install `sbx` when it is missing (the one
   privileged host step), install and load the macOS LaunchAgent
   `com.miran.multica-pi-sbx.sandboxd` under `~/Library/LaunchAgents` that owns
   the shared daemon's start path, create the credential layout and report the
   image pin. When its installer or the privilege it needs is unavailable,
   bootstrap prints the platform command and exits 1 instead of prompting:
   - macOS: `brew trust docker/tap && brew install docker/tap/sbx`
   - Ubuntu: `curl -fsSL https://get.docker.com | sudo SBX=1 sh`
2. `sbx login` — the one interactive host step; it stores the Docker account
   credential in the host keychain. Add a read-scoped access token as the
   keychain item so the launcher renews the session (see
   [Session renewal](#session-renewal)).
3. `multica-pi-sbx bootstrap` again — verify the login, add the one global
   `**` TCP egress rule, and declare the four sbx settings a run never uses. A
   repeat run reads the existing active rule and adds no duplicate. `--check`
   reports the same host state without changing anything.
   Without `--repo` it lays out the checkout it runs from; pass `--repo
   <owner>/<repo>` (repeatable) for another repository. `workspaces/` and
   `projects/` are created either way; pass `--workspace <uuid>` (or set
   `MULTICA_WORKSPACE_ID`) to scaffold that workspace's layer, sidecar and
   three directories, and `--project <uuid>` (or set `MULTICA_PROJECT_ID`) to
   scaffold a project's.
   `--check` reports every scope path it resolved — a typo'd id shows up here
   rather than in a run that silently merged nothing. It is read-only: it
   probes `sbx daemon status --json` once, reports the daemon and LaunchAgent
   state, skips policy and settings reads when the daemon is stopped, and fails
   on a missing, differing or unloaded LaunchAgent plist/job or a stopped
   daemon.
4. `~/bin/multica-dsh` — written by every `bootstrap` run from the launcher's
   own directory, mode 0755, and only when the installed content differs;
   `--check` reports it `[ok]` or `[missing]` with the path, beside the other
   layout facts. It is the Dsh profile's command: it exports the credential
   group's `env:` values and the four tool configuration paths, exports no
   proxied name, and execs `~/bin/dsh`, so the harness's exit status is its own.
   Pointing the profile at it is a host step rather than bootstrap's, because a
   profile is Multica state:
   `multica runtime profile update <dsh-profile-id> --command-name
   "$HOME/bin/multica-dsh"`, with `--command-name "$HOME/bin/dsh"` the one-call
   rollback. `~/bin/multica-pi-sbx` stays the operator's cutover step: it is the
   file every seat's harness names, and a bootstrap that rewrote it would let a
   checkout become every running seat's launcher.
5. `multica-pi-sbx image build` — build, load and pin the image.
6. Register the profile:
   `multica runtime profile create --display-name Pi --runtime-type pi
   --command-name "$HOME/bin/multica-pi-sbx"`. The value is the per-machine
   absolute path: the daemon resolves the command against its own `PATH` and
   does not carry `~/bin`. On a host whose Pi profile already exists, the same
   move is one call, `multica runtime profile update <profile-id>` with
   `--command-name "$HOME/bin/multica-pi-sbx"`; the id, type, enabled state and
   the agent bindings are unchanged, so the seats stay online.

The four settings sit beside the credential layout, on the same terms: they are
host state, `bootstrap` writes them, `--check` reports them, and a repeat run
writes nothing.

| Setting | Declared value | Takes effect | Why a run does not need it |
| --- | --- | --- | --- |
| `model.server.enabled` | `false` | next daemon start | llmman serves `sbx run --model`; the launcher never calls `sbx run` |
| `browser.enabled` | `false` | immediately | no run opens a host browser URL; the seats are headless |
| `ssh.agentForwardingEnabled` | `false` | next daemon start | the mount set carries no SSH key and no agent socket |
| `telemetry.disabled` | `true` | next daemon start | no harness function reads sbx telemetry |

`bootstrap` writes only a value that differs, so a repeat run changes nothing,
and `--check` reports a mismatch as `[missing]` with the observed value and
exits 1. A value you re-enable is drift: the next `bootstrap` undoes it. To keep
a capability, change the row in `bin/multica-pi-sbx` in a reviewed diff, or run
that sandbox on a host this bootstrap does not manage. The `telemetry.disabled`
row is the one with a cost outside this repository: `sbx` stops sending its
diagnostics to Docker, so restore that row when you are chasing a support
thread.

Three of the four take effect at the next daemon start, so the run that writes
one prints a `[human]` line naming them. No code path here stops or restarts a
running daemon — a restart kills every live sandbox — so the moment is yours.
`--check` stays green through it: `sbx settings get` reads the stored state, so a
green check means the host's declared sbx state matches, and whether the running
daemon has picked it up is the restart you have not taken yet.

Every `sbx` invocation the launcher makes runs under one durable temporary root,
`$XDG_STATE_HOME/sbx/tmp` (`~/.local/state/sbx/tmp` by default), mode 0700.
`bootstrap` creates it and `--check` reports it `[ok]`, `[missing]` or `[fix]`;
every run reuses it and no run removes it, and a run that finds it absent stops
before any `sbx` verb and names `multica-pi-sbx bootstrap`. It is the `TMPDIR`
the launcher hands `sbx`, including the daemon status probe and any
OS-supervised daemon start, so the shared daemon inherits a directory that
outlives the task: `sbx` derives a `command:` credential's workdir from the
resolving process's `$TMPDIR` and never creates it, so a per-task directory
there breaks every `github` resolve once that task ends.

The shared `sandboxd` has to outlive every run's cleanup. Before its first `sbx`
call — a normal run, `gc`, `image build/load/verify` and write-mode `bootstrap`
— the launcher runs one ensure: `sbx daemon status --json` is the only liveness
and readiness probe, and a stopped daemon is started only through an
OS-supervised path outside this run's lineage:

- On Linux: `setsid env -i HOME=… TMPDIR=… PATH=… [XDG_*=…] sbx daemon start
  --detach` with only the host allowlist `HOME`, the durable `TMPDIR`, `XDG_*`
  when set and `PATH`, and no `MULTICA_*`, then wait for status to report
  `running`.
- On macOS: kickstart the bootstrap-owned LaunchAgent
  `com.miran.multica-pi-sbx.sandboxd` at
  `~/Library/LaunchAgents/com.miran.multica-pi-sbx.sandboxd.plist`. The plist
  runs `env -u MULTICA_RUN_SCOPE sbx daemon start` in the foreground with
  `RunAtLoad` and `KeepAlive` off and `EnvironmentVariables` for `HOME`, the
  durable `TMPDIR`, `XDG_*` when set and `PATH`, with no `MULTICA_*`. `bootstrap`
  installs and loads the job; `bootstrap --check` reports it read-only, and a
  missing job fails the check and makes the ensure fail closed naming
  `multica-pi-sbx bootstrap`.

After a start the ensure waits up to 15 s (0.5 s poll) for `sbx daemon status
--json` to report `running`, then verifies the daemon's process group differs
from this launcher's and, when `MULTICA_RUN_SCOPE` is set, that the daemon's
environment carries no `MULTICA_RUN_SCOPE` token of this run. An unreadable
status, a failed or unavailable start, or a running in-scope daemon exits 1 with
a clear error before a sandbox is created. A running out-of-scope daemon is never
stopped, restarted, booted out or force-kickstarted; `bootstrap --check` is a
read-only status probe and skips policy and settings reads when the daemon is
stopped. A restart you take by hand inherits your shell's `TMPDIR`, so take it
with the root exported (`TMPDIR="${XDG_STATE_HOME:-$HOME/.local/state}/sbx/tmp" sbx
daemon restart`); no code path stops or restarts a running daemon. The launcher's
own scratch files (`multica-pi-sbx.XXXXXX`) live under that root too and are
still removed on exit and on a signal — the removal, not the location, is what
keeps them temporary.

`bootstrap` performs the `sbx` install non-interactively (`brew` on macOS,
`sudo -n` for the Ubuntu script); it prints the command only when that is not
available. `sbx login` is the only interactive step; every other host step is
scriptable and idempotent.

`~/bin/multica-pi-sbx` is the install. The previous launcher is kept at its old
path as the rollback half until the release readback, so the rollback is one
`--command-name` call back to it; the release records the path.

## Session renewal

A run does not stop for a host prompt. When `sbx` reports no session, the
launcher reads a Docker access token from a macOS generic-password item and
signs in again before it creates the sandbox:

```sh
security add-generic-password -s multica-pi-sbx -a <docker-user> -w
```

The service defaults to `multica-pi-sbx` and the account to the item's own
account attribute, which must be the Docker login;
`MULTICA_PI_SBX_KEYCHAIN_SERVICE` and `MULTICA_PI_SBX_KEYCHAIN_ACCOUNT` override
them. The token needs Docker Hub read scope and reaches
`sbx login --username <account> --password-stdin` on stdin only — never argv,
the environment, a file or the launcher's output. Without the item the run
stops with both recoveries named: `sbx login` on the host, or add the item.

The item is read by the launcher, the host process the daemon starts — not by
the agent's tool sandbox, whose file policy cannot write the login keychain
(`UNIX[Operation not permitted]`). Renewing the session from the host is
therefore the scriptable second half of the one interactive step.

## Cutover and rollback

Cutover builds and pins the image, registers the Pi profile, binds the agents,
proves one real ticket end to end, and merges MIR-332 into `main`. What it did
is history: it bound all five seats to Pi and kept the DSH profile and
`~/bin/dsh` as the rollback pair until the first green delivery ticket, which
was [MIR-366](https://multica.ai/miran248/issues/MIR-366).

The standing shape has two harnesses on the host: `general` runs Dsh
permanently, the four delivery seats — `planner`, `implementer`, `reviewer`,
`release` — run Pi, and MIR-366's per-role `provider` pin makes `just sync`
hold that split. The DSH profile and `~/bin/dsh` are therefore kept, not held
as a temporary rollback; rollback of a delivery seat is one
`multica agent update <id> --runtime-id <dsh>` plus re-pinning `1.6.0-11` from
the record at `$XDG_CONFIG_HOME/multica-sbx/rollback/`, which stays as the image
rollback for those four seats. The retired `sbx-run` is not a rollback path.
The ordered cutover and readback are in the spec; MIR-366 settles the host
seat, and MIR-363 narrows the retirement the MIR-357 amendment left open to
this prose.

## Repository

`bin/multica-pi-sbx` is the launcher, `image/` the pinned image, `tests/` the
shell tests, and `docs/` the decisions and the contracts. There is no build step
and no binary to distribute: the `msbx` Cargo workspace, cargo-dist and the
Homebrew formula are retired with the box.

```sh
shellcheck bin/multica-pi-sbx
tests/run.sh
bin/multica-pi-sbx --probe
```
