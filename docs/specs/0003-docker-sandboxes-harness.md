# 0003 — Sandbox-native harness: Pi per run in Docker Sandboxes

Status: approved; merged into `spec/mir-332` and released to `main` as
`95c9fc9`. Amended by [MIR-340](https://multica.ai/miran248/issues/MIR-340):
the launcher is `multica-pi-sbx` — see
[Amendment](#amendment--the-launcher-is-multica-pi-sbx). The amendment is
approved when its pull request merges into `spec/mir-340`.
Epic: [MIR-332](https://multica.ai/miran248/issues/MIR-332); the amendment's
epic is [MIR-340](https://multica.ai/miran248/issues/MIR-340).
integration: MIR-332. Integration branch: `spec/mir-332`. Amendment
integration: MIR-340; branch `spec/mir-340`.
Supersedes [ADR 0001](../adr/0001-per-epic-sandbox.md), ADR 0002 (recorded on
the never-released `spec/mir-270` integration branch) and
[spec 0001](0001-per-epic-sandbox.md).
[ADR 0003](../adr/0003-docker-sandboxes-harness.md) records the decision and
the rejected alternatives.

## Problem Statement

Every task still runs its harness on the host. That means the host's filesystem
and environment, every agent config under one user, and every project's values.
What a seat sees in its prompt is ambient: skills and rules nobody bound. The
harness is host infrastructure, so a harness change is a host change and every
project shares one runtime. Project separation is a convention, not a boundary.

At the same time the repository carries an `msbx` service box that no workspace
repository uses. It allocates a block of loopback ports, runs an `msbx.test`
resolver, generates Compose overrides, tunnels remote services, records a lease,
sweeps with `gc` and renders a service env store — a second environment
substrate beside `.multica/environments.toml`, and roughly ten thousand lines
of Rust to maintain. It protects services from port collisions; it does not
protect the machine from the agent.

The previous epic, [MIR-270](https://multica.ai/miran248/issues/MIR-270), moved
the harness into a per-run container but kept the box and keyed it by scope.
Its container work never reached `main`, and its contract still assumes a
service box that nothing declares. The direction is right; the substrate and
the box are not.

## Solution

For every task the daemon launches `multica-pi-sbx`, the runtime profile's
command. It resolves the project, the ticket and the run; merges a global, a
per-repository and a generated run overlay; creates one Docker Sandbox from
the digest-pinned image; mounts the task workdir, the task config root, the
session dir and the agent dir at their identical absolute paths; runs the
repository's optional `.multica/preflight`; execs Pi with the run's argv;
streams stdin, stdout and stderr; propagates the exit status; and removes the
sandbox.

The project's services, and any throwaway database, run in the sandbox's own
Docker Engine. A stateful database stays outside as a cluster or host Compose
service, reached through a port-forward or `host.docker.internal`. Credentials
come from a global file, a per-repository file keyed by `origin`, and
per-repository credential directories, and reach the run only through the
proxy, a read-only directory mount, or an explicit environment variable. One
locally built image serves every repository and is loaded with
`sbx template load` and pinned by digest.

The host keeps Docker, `sbx`, `multica-pi-sbx` and the image. It keeps no
`msbx` box, resolver, port block, tunnel, lease, store or service state.
`sbx login` is the one human host step; every other host step is scriptable.

## User Stories

1. As the daemon, I want to launch a sandboxed Pi through the profile's command,
   so that every run gets the same contract without a Multica product change.
2. As an agent, I want the task workdir mounted at its host absolute path, so
   that a path in a session, a config or an argument resolves to the same file.
3. As an agent, I want the task config root, the session dir and the agent dir
   mounted at their host paths, so that resume and the in-image CLI keep
   working.
4. As an agent, I want the project's services inside the sandbox, so that I can
   start a stack and run tests without a host port allocation.
5. As an agent, I want a throwaway database inside the sandbox, seeded from a
   tiny fixture, so that a test starts from a known state.
6. As an agent, I want a stateful database outside the sandbox, reached through
   a port-forward or `host.docker.internal`, so that its data survives a run.
7. As an agent, I want Docker, Compose and `sudo` inside the sandbox, so that I
   can build and start what the project declares.
8. As a project owner, I want an optional `.multica/preflight`, so that setup
   is declarative and runs before the agent starts.
9. As a project owner, I want no preflight to mean the agent takes over, so
   that a small repository needs no ceremony.
10. As a project owner, I want a failed preflight to fail the launch loudly, so
    that a broken setup never looks like a working run.
11. As a project owner, I want the preflight to run no host command, so that a
    repository cannot change what a later host invocation does.
12. As a security owner, I want GitHub, Terraform Cloud, Cloudflare and
    wrangler tokens proxy-injected, so that the sandbox sees a sentinel and the
    real value stays on the host.
13. As a security owner, I want kube, AWS and gcloud credentials mounted
    read-only, so that a signing tool or an exec plugin works while the
    credential stays unwritable.
14. As a security owner, I want the remaining credentials through explicit
    environment variables, so that the contract names what is exposed.
15. As a security owner, I want no host home, SSH key, `~/.config` or Docker
    socket in the sandbox, so that the blast radius is the checkout, the
    session and the task token.
16. As an operator, I want one global `**` TCP egress allow, so that I do not
    curate a per-repository allowlist before the workspace has consumers.
17. As an operator, I want the host proxy and organization policy to still see
    and narrow traffic, so that `**` is not the whole security story.
18. As an operator, I want one image for every repository, so that I build,
    pin and roll back the harness once.
19. As an operator, I want the image loaded with `sbx template load` and pinned
    by digest, so that a moved tag cannot silently change a run.
20. As an operator, I want `--version`, `--probe` and `--list-models` to answer
    without a project or a sandbox, so that discovery is cheap and cannot fail
    on a missing checkout.
21. As an operator, I want a deterministic sandbox name, so that an orphan is
    findable and a live run is never mistaken for one.
22. As an operator, I want the launcher to remove its sandbox on normal exit
    and on a signal, so that a run does not leak a microVM.
23. As an operator, I want an orphan sweep for a crashed launcher, so that a
    kill -9 does not leak a sandbox forever.
24. As an operator, I want a clear failure for a missing `sbx`, a stopped
    daemon or an expired login, so that the fix is one command away.
25. As an operator, I want no fallback to a host harness, so that a broken
    sandbox is visible instead of silently degrading isolation.
26. As a maintainer, I want `multica-pi-sbx` as a POSIX shell script, so that
    there is no binary to build, sign or distribute.
27. As a maintainer, I want the Cargo workspace, cargo-dist and the Homebrew
    formula deleted, so that the repository carries no dead engine.
28. As a maintainer, I want the resolver, port block, tunnels, leases and the
    service env store deleted, so that the host keeps no `msbx` state.
29. As a maintainer, I want `README.md`, `GLOSSARY.md` and `AGENTS.md` in the
    new vocabulary, so that the repository describes what it actually owns.
30. As a reviewer, I want the overlay merge order defined, so that I can check
    which layer wins for a name, a mount, an environment value or a secret.
31. As a reviewer, I want the mount set to be closed, so that I can check the
    isolation boundary without reading the launcher line by line.
32. As a reviewer, I want the preflight contract and its failure semantics, so
    that a run is reproducible and a failure is unambiguous.
33. As a reviewer, I want the orphan sweep to respect a live run record, so that it
    cannot remove a running sandbox.
34. As a human, I want `sbx login` to be the only interactive host step, so
    that bootstrap and cutover are scriptable.
35. As a human, I want a rollback pair that survives until the first green
    `main`, so that the cutover is reversible.
36. As the Planner, I want the release readback after the release merge, so
    that the cutover is accepted on recorded evidence rather than a claim.
37. As a future maintainer, I want ADR 0003 to record the rejected
    alternatives, so that the direction is not relitigated from memory.

## Implementation Decisions

### The run and the vocabulary

[GLOSSARY.md](../../GLOSSARY.md) is binding. A **sandbox** is the per-run
Docker Sandbox microVM. A **run** is one daemon task. A **run overlay** is the
`sbxenv.yaml` generated for one run. A **credential group** is the global,
per-repository and per-repository-directory credential set. A **preflight** is
the repository's `.multica/preflight`. An **image pin** is the digest the run
names. The words *scope*, *lease*, *ticket box*, *block*, *zone*, *store*,
*envelope*, *tunnels* and *driver* are retired: they name the removed engine and
do not describe the current contract.

The keys:

- **Project** — `SBX_PROJECT` when set; else the repository name from the
  checkout's normalized `origin`; else the checkout basename. `[a-z0-9][a-z0-9-]{0,31}`.
- **Ticket** — the issue identifier from `.multica/daemon_task_context.json`
  (`issue_id` → `multica issue get` → identifier lowercased), else the worktree
  branch `agent/<role>/<ticket>[-<slug>]`, else `SBX_TICKET`. A chat run has no
  ticket and uses `chat-` plus the first eight characters of its session id.
  An invalid key is a loud error; there is no silent default.
- **Run** — `MULTICA_TASK_ID` first eight characters, lowercased, else a random
  eight-character lowercase suffix. The suffix distinguishes retries.
- **Workdir** — the launcher's current directory, under `$HOME` and never under
  `~/projects`. A path outside `$HOME` or inside `~/projects` is refused before
  any sandbox is created.
- **Name** — `sbx-<project>-<ticket>-<run8>`, lowercased, dots and hyphens
  allowed, 2–63 characters. A long name is shortened by truncating the project
  and ticket components while keeping the run suffix. A name that already
  belongs to a live run record is an error, never a reattachment.

The launcher is `bin/multica-pi-sbx`, POSIX `sh`, no build step. It is the
profile's `command_name`; the daemon discovers its version with `--version`.

### The mount set and path identity

The sandbox mounts exactly these host paths, each at its identical absolute
path inside the sandbox (no `target:` override):

| Path | Layer | Mode |
| --- | --- | --- |
| the task workdir | `workspace` | rw |
| `MULTICA_TASK_CONFIG_ROOT` | `additionalWorkspaces` | rw |
| the session dir (`dirname(--session)`) | `additionalWorkspaces` | rw |
| the agent dir | `additionalWorkspaces` | rw |
| the credential group's `kube/`, `aws/`, `gcloud/` | `additionalWorkspaces` | ro |

The first four exist only when their source exists; a probe run mounts none.
The agent dir is `$XDG_STATE_HOME/sbx/agents/<agent-name>` (default
`~/.local/state/sbx/agents/...`), keyed by `MULTICA_AGENT_NAME` sanitized. It is
mounted at its host path and the image entrypoint points Pi's home (`~/.pi`) at
it; the baseline is seeded once from the image, then per-role overlays are
applied. It is never the host's real `~/.pi`.

There is no `$HOME`, `~/.ssh`, `~/.config`, Docker socket or ambient checkout in
the sandbox. The sandbox's own Docker daemon is at `/var/run/docker.sock`; the
host daemon is not reachable.

**Daemon reach.** The in-image Multica CLI addresses the daemon at
`127.0.0.1:$MULTICA_DAEMON_PORT`, which inside the sandbox is the sandbox
itself. The image entrypoint runs a loopback forwarder from
`127.0.0.1:$MULTICA_DAEMON_PORT` to
`host.docker.internal:$MULTICA_DAEMON_PORT` (socat, present in the image); the
`**` egress policy permits the connection. The forwarder is detached from the
exec's stdin/stdout/stderr: it must not hold the run's output open after Pi
exits. The path the CLI sends is the
identical workdir path, which the daemon writes on the host and the sandbox
sees through the bind. `MULTICA_CLI_PATH` is rewritten to the in-image CLI at
`/usr/local/bin/multica`; every other `MULTICA_*` name passes through.

**Identity.** The sandbox's agent user owns the run. The launcher records the
host UID/GID, the sandbox `id -u` and the owner of a file written through the
workdir. The mounts must be readable and writable from inside and keep the host
owner; the observation is recorded, not assumed (see Verification). If
ownership is not preserved, the delivery fixes the mount or the exec user
before the release; the run is not shipped on an unverified assumption.

### The run overlay and the merge order

`<overlays>` below is the three paths in merge order. `sbx` merges environment
files in the order given, with Compose `-f` semantics:
later scalars override earlier ones, nested mappings merge by key, and most
lists append. The launcher passes three files in this order:

1. `~/.config/sbx/global.yaml` — the shared host defaults.
2. `~/.config/sbx/credentials/<owner>/<repo>.yaml` — the per-repository layer,
   keyed by the normalized `origin` (`github.com/miran248/multica-sandbox` →
   `<owner>/<repo>` lowercased, `.git` stripped, non-alphanumerics `-`).
3. `$XDG_STATE_HOME/sbx/runs/<run8>/sbxenv.yaml` — the generated run overlay.

The run overlay is written mode 0600 outside every checkout and removed with
the run. It is the only layer the launcher generates. It carries:

```yaml
schemaVersion: "1"
name: sbx-<project>-<ticket>-<run8>
agent: shell
workspace: <absolute task workdir>
additionalWorkspaces: [<config root>, <session dir>, <agent dir>, <credential dirs readOnly>]
sandboxOptions:
  template: <pinned digest>
  pullPolicy: never
  skills: off
env: { <MULTICA_* allowlist>, <model provider key>, <credential dir pointers> }
secrets: { <built-in proxy services with command: sources> }
bindings: { <service>: { apiKey: { domains: [...] } } }
ports: []
```

`agent: shell` is the passthrough workload: the image is `sandboxOptions.template`,
and the launcher runs Pi with `sbx env exec`, not with the environment file's
`entrypoint`/`cmd`. The run overlay never publishes a port and declares no
`lifecycle` command: the preflight runs inside the sandbox, not on the host.

The run layer wins on `name`, `workspace`, `additionalWorkspaces` targets,
`sandboxOptions.template`, `pullPolicy` and the mount set: a global or
per-repository layer cannot redirect the workdir or the image. The per-repository
layer may add proxy services and environment names; the launcher materializes
the credential directories into the run layer's mount set. The global layer is
the shared host defaults. A layer that tries to add a
repository-controlled host command, write a credential directory, or mount a
path other than the run's four task paths and the credential dirs is refused
before `sbx env create` runs.

`${{ env.projectDir }}` is defined by `sbx` from the command's project directory,
which is the directory of the first environment path (or the working directory),
not the task workdir. The launcher therefore writes absolute paths and does not
depend on it; stage 2 records the observed `projectDir` for an environment file
outside the checkout, so the two are proven equivalent or the explicit absolute
path is the contract.

### Credential groups

Three layers, all outside every checkout. The credential files and the run
overlay are mode 0600; the per-repository credential directories are 0700, the
only traversable mode that keeps them private:

| Layer | Path | Reaches |
| --- | --- | --- |
| global | `~/.config/sbx/global.yaml` | every repository |
| per-repository | `~/.config/sbx/credentials/<owner>/<repo>.yaml` | one repository |
| per-repository directories | `~/.config/sbx/credentials/<owner>/<repo>/kube/`, `aws/`, `gcloud/` | read-only mounts |

A repository's layer wins over the global one for the same name; the run layer
wins over both. A group declares, for each repository:

- **Proxy services** — a service name, the exact host or wildcard, the
  environment name the sandbox sees, the header (default `Authorization`), the
  format (default `Bearer %s`), and the source (`command:` reading the value
  from the credential file, or `ref:`). Built-in services (`github`) are
  declared in the overlay's `secrets:` and `bindings:`;
  a custom service is set with
  `sbx secret set-custom --sandbox <name> --host <host> --env <name>
  --header <header> --format '<format>' --command <source>` after create and
  before the preflight. The sandbox sees the placeholder; the value stays on the
  host. Secrets are scoped to the sandbox and removed with it.
- **Read-only directories** — `kube/`, `aws/`, `gcloud/`, mounted at their
  identical host path with `readOnly: true`, and pointed at with `KUBECONFIG`,
  `AWS_CONFIG_FILE`/`AWS_SHARED_CREDENTIALS_FILE` and `CLOUDSDK_CONFIG`. They
  are for tools that sign requests or run an exec plugin; the proxy cannot sign
  for them.
- **Environment** — the model provider key and any other non-proxied value.
  These are the explicit exceptions; the overlay is mode 0600 and outside every
  checkout.

A proxied value never enters a checkout, a manifest, the run overlay's text, a
log line, an `sbx` plan's stdout or the sandbox. An environment-delivered value
is an explicit exception: it lives in the mode-0600 run overlay, outside every
checkout, and in the sandbox's environment because the consumer needs it. `docker inspect`
inside the sandbox still exposes a container's environment; that is a stated
limit, not a promise. A credential file inside a checkout, a writable
credential directory, a proxy service with no binding, an unknown service and a
declared name with no value are errors before the sandbox is created.

### The preflight and the run's services

`.multica/preflight` at the repository root is optional. When present, the
launcher runs it inside the sandbox after create, before Pi:

```sh
sbx env exec --name <name> -w <workdir> <overlays> -- sh -e ./.multica/preflight
```

It runs from the task workdir, as the sandbox's agent user, with the sandbox's
environment and its own Docker daemon. It may start Compose services, seed a
database, start a `kubectl port-forward`, or run any image tool
(`docker`, `docker compose`, `sudo`, `kubectl`, `terraform`, `wrangler`,
`hcloud`, `scw`, `git`, `gh`, `jq`, `rg`, the language toolchains). Its stdout
and stderr stream to the run's log. A non-zero exit fails the run before Pi
starts; the sandbox is removed and the launch exits non-zero. When it is
absent, the launcher starts Pi directly and the agent takes over.

The preflight runs no host command. It cannot reach the host filesystem beyond
the mount set, the host Docker daemon or a credential directory. It gets the
project's services:

- **Inside.** The sandbox's private Docker Engine and Compose run the project's
  services. The app process runs in the sandbox; a service is reached at its
  Compose name and container port. Nothing is published to the host.
- **Throwaway database.** A service in the sandbox's Compose, seeded from a
  tiny fixture in the repository. It dies with the sandbox. There is no dump
  store, no `seed.dump` and no promotion step.
- **Stateful database.** A cluster service reached with
  `kubectl port-forward`, or a host Compose service reached at
  `host.docker.internal:<port>` with a sandbox-scoped allow if the `**` rule is
  ever narrowed. Its state survives the run; the preflight must not re-create
  it.
- **No ingress.** A host port is published only when a human asks for one with
  `sbx port publish`; the run itself publishes nothing.

### Egress

One global rule, installed by bootstrap and reported by `--check`:

```sh
sbx policy allow network --protocol tcp '**'
```

UDP and ICMP stay off. Curated allowlists are a later, case-by-case change;
nothing in this repository depends on one. The host-side proxy still applies
credential injection for a proxied service, and an organization policy can
narrow the rule. `host.docker.internal` is the name for a host service; the
sandbox-side proxy maps it to the host's loopback. A human who needs a service
published to the host runs `sbx port publish <name> <host>:<sandbox>`; the
launcher never does.

### The image and the pin

One locally built image for every repository, pinned by digest.

- **Base.** The pinned `docker/sandbox-templates:shell-docker` template:
  Ubuntu with the non-root `agent` user and passwordless `sudo`, the
  in-sandbox Docker Engine (`dockerd`, containerd, runc), Docker CLI and
  Compose, and the common toolchains. The engine exists only in the
  engine-enabled `-docker` template variants; a plain Debian base has no
  daemon and cannot run the project's Compose services.
- **Contents.** Pi at a pinned version and its
  pinned packages (including `pi-subagents`); the in-image `multica` CLI at the
  workspace version; git, gh, jq, ripgrep, socat, ca-certificates; terraform,
  wrangler, hcloud, scw, kubectl; Docker CLI and Compose; `sudo`; the
  workspace's language toolchains (Node with pnpm, Rust with rustfmt and
  clippy, Go matching the product module, Python 3); the entrypoint; the
  baseline agent dir and role overlays.
- **Build and load.** `bin/multica-pi-sbx image build` builds the image, tags
  `sbx-pi:<pi>-<n>`, saves it as a tar, runs `sbx template load <tar>`, resolves
  the digest, records `pi --version` and `pi --list-models` once in a throwaway
  sandbox at build time, and writes
  `$XDG_STATE_HOME/sbx/image.json` with `{image, digest, pi_version, models,
  built_at, platform}`. The pin is the digest.
- **Pin.** The run overlay names the digest with `pullPolicy: never`. A tag is
  never used at run time. A moved tag cannot change a run:
  `multica-pi-sbx image build` refuses to replace a pin with a different digest
  unless `--force`, and it records the replaced digest as rollback material. A
  missing pin or an image that `sbx` cannot resolve fails the launch with the
  build/load instruction.
- **No runtime install.** The sandbox installs nothing for the harness: every
  package, extension and toolchain version is in the image manifest. A missing
  runtime is an image change, not a project change.

### Probes

`--version`, `--probe` and `--list-models` answer from the pin and the build
manifest. They resolve no project, no ticket and no run; they create no
sandbox, no run record and no mount; they do not require a checkout. `--version`
prints the pinned Pi version, `--probe` prints the version and exits 0,
`--list-models` prints the recorded model list. A missing pin exits 1 with the
build/load instruction. Any other argv is a task run and follows the sandbox
contract. The probe manifest is refreshed by every `image build`, so a model
list is as fresh as the image.

### Sandbox lifecycle, naming and the orphan sweep

1. **Create.** `sbx env create --name <name> --force <overlays>` (non-interactive;
   `--force` approves the plan for this invocation). A partial sandbox is
   removed before the launcher exits.
2. **Secrets.** Custom proxy services are set with
   `sbx secret set-custom --sandbox <name> ...` after create and before the
   preflight.
3. **Preflight.** The optional `.multica/preflight`, as above.
4. **Exec.** `sbx env exec -i --name <name> <overlays> -- pi "$@"`, with stdin,
   stdout and stderr attached. The shim exits with Pi's status; `sbx` reserves
   125 for "could not run the command" and 127 for a missing executable.
5. **Remove.** On normal exit, `INT`, `TERM` or `HUP`, the launcher runs
   `sbx rm --force <name>`, removes the run record and the run overlay, and keeps
   the agent dir. `MULTICA_PI_SBX_KEEP=1` keeps the sandbox and prints its name
   for debugging; that sandbox is then the orphan sweep's responsibility.

The run record is `$XDG_STATE_HOME/sbx/runs/<run8>.json`: name, host PID, start
time and overlay path, written before create and removed after `sbx rm`. A
run record is stale when its PID is gone or it is older than 24 hours.

`bin/multica-pi-sbx gc [--dry-run]` is the sweep. It lists `sbx ls --json`,
selects names matching `sbx-<project>-<ticket>-<run8>`, and removes a sandbox
when its run record is missing or stale, or when the sandbox is stopped. It
never removes a sandbox with a live run record. It can also run
`sbx prune --filter until=<24h>` for stopped sandboxes whose run record is
gone. `--dry-run` prints what it would remove. The launch sweeps its own run's
orphan before it creates, so a repeated run cannot accumulate sandboxes.

### Failure modes

| Situation | Result |
| --- | --- |
| `sbx` missing, daemon stopped | exit 1, name the install/start command, no fallback |
| `sbx login` missing or expired | sign in from the keychain token once, else exit 1 naming both |
| image pin or template missing | exit 1, name `multica-pi-sbx image build\|load\|pin` |
| workdir outside `$HOME` or under `~/projects` | exit 1 before create |
| ticket unresolved | exit 1, name the marker, the branch and the fix |
| name already live | exit 1 before create |
| `sbx env create` fails | remove a partial sandbox, exit 1 |
| preflight non-zero | remove the sandbox, exit 1, Pi never starts |
| `sbx env exec` returns 125 | remove the sandbox, exit 1, print the `sbx` error |
| Pi exits 0–124 or 126–255 | propagate verbatim |
| signal | remove the sandbox, exit `128 + signal` |
| `--probe` / `--list-models` | no project, no sandbox, exit 0 |

There is no `MSBX_RUN_SOFT` and no host-harness fallback. A sandbox failure is
visible; a silent degradation would give a run the host isolation the spec is
removing.

### Profile registration

```sh
multica runtime profile create --display-name Pi --runtime-type pi \
  --command-name "$HOME/bin/multica-pi-sbx"
```

The profile carries no fixed args. `command_name` is the per-machine absolute
path to the installed launcher — `~/bin/multica-pi-sbx`, which the daemon can
resolve — never a bare name, because the daemon resolves a bare name against
its own `PATH` and does not carry `~/bin`. `multica runtime profile set-path`
is state of the CLI profile it runs against, not of the daemon's, so it is not
the registration mechanism. Renaming an existing profile is one
`--command-name` call to that path: the id, `runtime_type: pi`, `enabled`, the
empty `fixed_args` and the five agent bindings are unchanged, so exactly one
runtime stays online and every seat keeps its binding. The catalog stops
hard-coding `dsh` and names the model by the id the pinned image lists at
cutover. The registration and the catalog change are the release's work; the
launcher only has to answer `--version`, `--probe` and `--list-models` before
the profile exists.

### Cutover and rollback

`sbx login` is the one human host step. Everything else is scriptable:

1. **Bootstrap the host** — `multica-pi-sbx bootstrap` installs `sbx`
   non-interactively (the one privileged step; it prints the platform command
   instead when its installer or the privilege is unavailable), then
   `sbx login` is the one human step. Re-running it installs the global egress
   rule, creates the credential layout (`~/.config/sbx/global.yaml`,
   `~/.config/sbx/credentials/<owner>/<repo>.yaml`, the `kube/`, `aws/` and
   `gcloud/` directories) with the files mode 0600 and the directories 0700,
   and writes the built-in `github` proxy source (`command: gh auth token`)
   into the per-repository file. A custom proxy host is set with
   `sbx secret set-custom`; an environment value is supplied by the run
   overlay. `multica-pi-sbx bootstrap --check` reports without changing the
   host.
2. **Build, load and pin the image** — record the digest and the probe manifest.
3. **Register the profile** — confirm `--version`, `--probe`, `--list-models`
   and one probe launch answer from the image.
4. **Bind the five agents** to the Pi runtime; remove the DSH profile.
5. **Prove one real ticket end to end** — the preflight starts the services,
   Pi runs in the sandbox, the in-image CLI reaches the daemon, a published
   role is reachable inside the sandbox, a follow-up resumes the session, and a
   file written through the workdir is owned by the host user.
6. **Remove the DSH host install** (`~/.dsh`, the wrapper and the runtime
   directory), leaving one online runtime.
7. **Merge `spec/mir-332` into `main`** as one squash of the slice.

Rollback material is kept outside every checkout at
`$XDG_CONFIG_HOME/sbx/rollback/` until the first green `main`: the previous
profile, an archive of the DSH profile and host install, and the previous image
digest. Before DSH removal, rollback is re-binding the agents to DSH. After
removal, rollback is restoring the archive, creating the profile and
re-binding. The `msbx` configuration and state (`~/.config/msbx`,
`~/.local/state/msbx`) are archived there and removed only after the first
green ticket. After the first green `main`, the release is the rollback and the
archive is removed.

## Testing Decisions

A good test here checks the launcher's external behaviour: the overlay it
writes, the name it derives, the exit status it returns, the command it hands
to `sbx`, and the sandbox it leaves behind. It does not reach into a function.
The existing seams are preferred: the launcher process boundary (`sbx` on
`PATH`), the filesystem layout of the overlays and run records, and the repository
fixture. There is one new seam, the fake `sbx` command, and it is the highest
one available: a test can assert every `sbx` invocation and every overlay
without a microVM. A live sandbox is the integration test, and it is run by the
delivery ticket and the release, with the result recorded on the ticket.

**Unit tests** (`tests/run.sh`, shell, no Docker): overlay merge and the run
layer's wins; name derivation and truncation; ticket resolution from the
marker, the branch and `SBX_TICKET`; the probe from a stub pin; workdir refusal;
credential group resolution (proxy/dir/env); missing-file and missing-value
errors; the failure-mode table; the orphan sweep's run record check. A fake `sbx`
and a fake `multica` are on `PATH`; fixtures are tiny repositories with a
`.multica/preflight` and a manifest.

**Integration tests** (recorded on the delivery tickets and the release):

- A real sandbox from the pinned image is created, execs Pi, streams stdin,
  stdout and stderr, and returns Pi's status; a non-zero Pi exit is propagated
  verbatim.
- A host path mounted at the sandbox's UID is readable and writable for the
  workdir and the agent dir; the file written inside is owned by the host user.
  The host UID, the sandbox `id -u` and the owner are recorded on macOS 15 and
  Linux.
- `${{ env.projectDir }}` resolves to the value `sbx` chooses when the
  environment file lives outside the checkout; the global, per-repository and
  run overlays merge in that order. The observed `projectDir` and the merged
  result are recorded.
- Docker CLI and Compose work inside as the agent user, `sudo` works, and a
  preflight can run `docker compose up -d --wait`.
- `sbx template load` loads the locally built image; a run that names the pinned
  digest uses it; re-loading a different image under the same tag does not
  change the pinned run, and a moved tag is refused.
- `sbx login` is the only human host step; every other host step in cutover is
  scriptable, and `bootstrap --check` reports without changing the host.
- `--probe` and `--list-models` answer with no project and no sandbox, and exit
  0; a missing pin exits 1 with the build instruction.
- `multica-pi-sbx gc --dry-run` finds a sandbox whose run record is stale and a
  stopped sandbox, and never a sandbox with a live run record.
- A failed preflight exits non-zero before Pi starts and removes the sandbox; a
  missing `sbx` fails loudly with no fallback.

## Out of Scope

- A harness other than Pi. Other harnesses are a later exploration.
- Serialising a shared remote database across runs; that is a separate problem.
- Curated egress allowlists, UDP, ICMP and ingress.
- A registry, per-repository images and a toolbox catalog.
- Windows and WSL.
- A Multica daemon or product change beyond the profile registration and the
  catalog selector.
- Publishing a port to the host by default.
- A stateful-database snapshot, dump or promotion step.
- A package release: cargo-dist and the Homebrew formula are retired, not
  replaced.

## Proposed breakdown

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 1 | [MIR-333](https://multica.ai/miran248/issues/MIR-333) | — | This spec, ADR 0003, the vocabulary retirement and the proposed breakdown; closes on merge into `spec/mir-332`. |
| 2 | [MIR-334](https://multica.ai/miran248/issues/MIR-334) | — | `bin/multica-pi-sbx` with the overlay merge, mount set, naming, preflight, probe, failure modes and orphan sweep; the Cargo workspace, box, resolver, ports, tunnels, leases, store and msbx docs are deleted. |
| 3 | [MIR-335](https://multica.ai/miran248/issues/MIR-335) | — | The one pinned image: Pi, the in-image CLI, the tools and toolchains; build, `sbx template load`, digest pin and the probe manifest. |
| 4 | [MIR-336](https://multica.ai/miran248/issues/MIR-336) | — | Host bootstrap and the credential group layout: `sbx login` as the one human step, the `**` egress rule, the global/per-repository files and directories, and the proxy/dir/env delivery. |
| 5 | [MIR-337](https://multica.ai/miran248/issues/MIR-337) | — | The release: cut over to the Pi profile, prove one real ticket, remove DSH, merge `spec/mir-332` into `main`, and keep the rollback pair. |

This is the MIR-332 set, delivered; the MIR-340 amendment's set is at the end
of this document. The merge approved this spec and the set. Every child was
published `backlog` before the pull request left `spec_progress`; the release
child is last and final-stage. The stage barrier is the platform's; there is no
cross-slice blocker in this slice.

## Further Notes

The repository's `main` is the last `msbx` release (MIR-263). The MIR-270
container work lives only on its never-released `spec/mir-270` integration
branch; ADR 0002 and spec 0002 are kept there as history. This spec supersedes
them wholesale and re-records the decisions that survive with *run* replacing
*scope*, so the new integration branch does not carry the abandoned container
harness or its code.

Risks to record and watch:

- `sbx env` is experimental; the file schema and the flag names can change.
  The launcher pins the `sbx` version it was verified against in
  `bootstrap --check`, and a schema change is an image/launcher change.
- `sbx template load` and a digest reference to a loaded template are the two
  places the pin can break. The delivery records both, and a moved tag is the
  failure the pin exists for.
- virtiofs ownership on macOS is measured, not promised. Linux is the
  fall-back host; the release records both.
- `**` egress is broad. The proxy still injects credentials, but a non-HTTP
  connection leaves the sandbox without a credential boundary. The egress rule
  is a deliberate v1 choice, not an accident.
- The sandbox's private Docker daemon costs boot time and disk per run; a
  stateful database outside is the only state that survives.
- `sbx login` can expire. The launcher signs in again from a Docker access token
  kept as a keychain generic password (service `multica-pi-sbx`, account = the
  Docker username), so an expired session renews inside the run instead of
  stopping it. Without the item the failure is loud and one command from fixed;
  there is no other fallback, and the token is a long-lived host credential —
  scope it to read (`Read`) and revoke it with the account.
- The keychain item is read by the launcher — the profile command the daemon
  starts on the host. It is not reachable from an agent's tool sandbox, which
  cannot write the login keychain; a login attempted there fails with
  `saving credentials: Keychain Error`. This is why the renewal lives in the
  launcher rather than in a task command.

After the release merge, the Planner's acceptance reads back the cutover on
the released head; the cancelled sweep runs in the run that cancels the epic.
A real change after the freeze is a new epic, and the affected acceptance is
recorded as superseded and cited.

## Amendment — the launcher is `multica-pi-sbx`

integration: MIR-340; integration branch `spec/mir-340`. Approved when this
amendment's pull request merges into `spec/mir-340`. Epic:
[MIR-340](https://multica.ai/miran248/issues/MIR-340).

This amendment changes one command name and the one host step that points at
it. It is a real change after the freeze the MIR-332 slice landed (ADR 0019), so
a new epic owns it. The MIR-332 naming acceptance — the launcher name delivered
by [MIR-334](https://multica.ai/miran248/issues/MIR-334) and registered by
[MIR-337](https://multica.ai/miran248/issues/MIR-337) — is superseded by this
amendment and cited here. ADR 0003 records the same change as Revision 2; see
[the revision](../adr/0003-docker-sandboxes-harness.md#launcher-revision).
Nothing else in the approved contract above moves: the overlay merge, the mount
set, the preflight, the probes, the image pin, the sandbox name, the credential
delivery, egress and the orphan sweep are unchanged, and no argument changes
meaning.

### The name

The launcher's command read as a subcommand of Docker's `sbx` Sandboxes CLI and
collided with any other `sbx-*` tool on the host, so the command is now
`multica-pi-sbx`, the executable `bin/multica-pi-sbx`, and the host install one
copy at `~/bin/multica-pi-sbx`. The former name survives only in git history and
in the MIR-340 record; ADR 0003's revision record names the change without
repeating it, and no live document names the former command. The delivery child
removes the last live references from `bin/`, `tests/` and `.github/`. The
launcher-specific debug switch moves with it: `MULTICA_PI_SBX_KEEP=1` keeps a
sandbox for debugging.

What keeps the `sbx` name is the substrate, not the launcher: the `sbx` CLI and
its subcommands (`sbx login`, `sbx env`, `sbx exec`, `sbx rm`, `sbx ls`,
`sbx prune`, `sbx template`, `sbx secret`, `sbx policy`, `sbx port`), the
`SBX_*` values that configure `sbx` itself, the sandbox name
`sbx-<project>-<ticket>-<run8>`, and the state and config under
`$XDG_STATE_HOME/sbx/` and `~/.config/sbx/`. `sbx login` is unchanged and stays
the one interactive host step. `SBX_PROJECT` and `SBX_TICKET` are the
launcher's contract inputs and keep their names: they name the substrate, not
the command.

### Registration and the rollback

`command_name` is the per-machine absolute path to the installed launcher,
`~/bin/multica-pi-sbx`; the bare name resolves only on a host whose install
directory is on the daemon's `PATH`, and `~/bin` is not. The registration and
the rename of an existing profile are one call:

```sh
multica runtime profile update <profile-id> \
  --command-name "$HOME/bin/multica-pi-sbx"
```

A fresh host registers with the same value using `multica runtime profile
create` and `--runtime-type pi`. The Pi profile keeps its id,
`runtime_type: pi`, `enabled`, its empty `fixed_args` and the five agent
bindings; only `command_name` moves, so no profile is recreated, no agent is
re-bound and the seats stay online across the rename.
`multica runtime profile set-path` is state of the CLI profile it runs against,
not of the daemon's, so it is not the registration mechanism.

The rollback is one `--command-name` call back to the previous launcher's path.
The release keeps the previous launcher at its old path as the rollback half
until the Planner's release readback passes, and records both paths on its
ticket; after the readback the release is the rollback, as for every slice, and
the old file is removed.

### Testing the rename

The rename is checked at the process boundary the suite already uses:
shellcheck and both shell suites run at `bin/multica-pi-sbx`, `--version`,
`--probe` and `--list-models` answer from a stub pin, and a repository grep
proves the former command name is not a live reference anywhere — not in
`bin/`, `tests/`, `.github/`, `docs/`, `README.md`, `AGENTS.md` or
`GLOSSARY.md` — while the `sbx` references are untouched. The live evidence is
the release's: one task runs Pi through the installed launcher, a real sandbox
is created from the pinned image, and the profile shows the absolute path
online with the five bindings.

### Proposed breakdown (MIR-340)

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 1 | [MIR-341](https://multica.ai/miran248/issues/MIR-341) | — | This amendment: the ADR and spec naming, `README.md`, `AGENTS.md`, `GLOSSARY.md`, `docs/` and `image/`; closes on merge into `spec/mir-340`. |
| 2 | [MIR-342](https://multica.ai/miran248/issues/MIR-342) | — | `bin/multica-pi-sbx` with its usage, prints and switch, the shell suites and CI at the new path; no behaviour change. |
| 3 | [MIR-343](https://multica.ai/miran248/issues/MIR-343) | — | The release: the host reinstall at `~/bin/multica-pi-sbx`, the one `--command-name` call, the end-to-end proof and the squash of `spec/mir-340` into `main`. |

The merge of this amendment's pull request approves this set. Every child is
published `backlog` before that pull request leaves `spec_progress`; the release
child is last and final-stage. The stage barrier is the platform's; there is no
cross-slice blocker in this slice.
