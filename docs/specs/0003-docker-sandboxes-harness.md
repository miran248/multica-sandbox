# 0003 — Sandbox-native harness: Pi per run in Docker Sandboxes

Status: approved; merged into MIR-332 and released to `main` as `95c9fc9`.
The first amendment ([MIR-340](https://multica.ai/miran248/issues/MIR-340))
renamed the launcher to `multica-pi-sbx` — see
[Amendment](#amendment--the-launcher-is-multica-pi-sbx); it is approved and
released to `main` as `f1cb3d6`
([MIR-343](https://multica.ai/miran248/issues/MIR-343)).
The second amendment ([MIR-357](https://multica.ai/miran248/issues/MIR-357))
settles keychain sign-in, the image configuration and the cutover runbook — see
[Amendment](#amendment--keychain-sign-in-image-configuration-and-the-cutover).
The third amendment ([MIR-409](https://multica.ai/miran248/issues/MIR-409)) moves
the toolchains out of the image into a per-run install from a host cache — see
[Amendment](#amendment--a-run-installs-the-toolchains-its-repository-declares).
The fourth amendment ([MIR-470](https://multica.ai/miran248/issues/MIR-470)) makes
the checkout a run is handed task-local, over the shared cache mounted read-only
— see
[Amendment](#amendment--the-checkout-a-run-is-handed-is-task-local-over-a-read-only-cache).
Epic: [MIR-332](https://multica.ai/miran248/issues/MIR-332); the first
amendment's epic is [MIR-340](https://multica.ai/miran248/issues/MIR-340); the
second amendment's epic is [MIR-357](https://multica.ai/miran248/issues/MIR-357);
the third amendment's epic is
[MIR-409](https://multica.ai/miran248/issues/MIR-409); the fourth amendment's
epic is [MIR-470](https://multica.ai/miran248/issues/MIR-470).
integration: MIR-332. Integration branch: MIR-332. First amendment integration:
MIR-340; branch MIR-340. Second amendment integration: MIR-357; branch MIR-357.
Third amendment integration: MIR-409; branch MIR-409. Fourth amendment
integration: MIR-470; branch MIR-470.
Supersedes [ADR 0001](../adr/0001-per-epic-sandbox.md), ADR 0002 (recorded on
the never-released MIR-270 integration branch) and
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
command. It prepares the workdir's checkout so the run's Git directory is inside
the workdir; resolves the project, the ticket and the run; merges a global, a
per-repository and a generated run overlay; creates one Docker Sandbox from
the digest-pinned image; mounts the task workdir, the task config root, the
session dir, the agent dir and the checkout's cache, the cache read-only, at
their identical absolute paths — and the toolchain cache at its fixed guest
path; installs and asserts the toolchains the
workdir's `.tool-versions` declares; runs the repository's optional
`.multica/preflight`; execs Pi with the run's argv;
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
`sbx login` is the one interactive host step; the launcher renews an expired
session from a keychain token kept on the host, and every other host step is
scriptable.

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
  ticket and uses `chat-` plus the last eight characters of its session id, the
  session file's name without its extension (Pi names it `<id>.jsonl`).
  An invalid key is a loud error; there is no silent default.
- **Run** — the last eight alphanumerics of `MULTICA_TASK_ID`, lowercased;
  `SBX_RUN` names a run started by hand, and must itself be eight lowercase
  alphanumerics; a filtered value is refused rather than shortened.
  The tail, never the head: the id is a UUIDv7, whose first eight hex are the
  millisecond it was minted, so a prefix would pair every task created in the
  same 65.536 s window with one run key. An absent `MULTICA_TASK_ID` or one
  that filters to fewer than eight characters is a loud error, not a random
  suffix; it is refused before the pin is read and before `sbx` is asked
  anything. The suffix distinguishes retries, and the full id is recorded in
  the run record as `task_id`.
- **Workdir** — the launcher's current directory, under `$HOME` and never under
  `~/projects`. A path outside `$HOME` or inside `~/projects` is refused before
  any sandbox is created.
- **Name** — `sbx-<project>-<ticket>-<run8>`, lowercased, dots and hyphens
  allowed, 2–63 characters. A long name is shortened by truncating the project
  and ticket components while keeping the run suffix. The run record and the
  run overlay directory are keyed by the name, so two runs that share a suffix
  cannot collide. A name that already belongs to a live run record of the same
  name is an error, never a reattachment; a record that names another sandbox
  never blocks one, even at the same path.

The launcher is `bin/multica-pi-sbx`, POSIX `sh`, no build step. It is the
profile's `command_name`; the daemon discovers its version with `--version`.

### The mount set and path identity

The sandbox mounts exactly these host paths. All but one are mounted at their
identical absolute path inside the sandbox, with no `target:` override; the
toolchain cache is mounted at its fixed guest path instead, for the reason the
third amendment gives below.

| Path | Layer | Mode |
| --- | --- | --- |
| the task workdir | `workspace` | rw |
| `MULTICA_TASK_CONFIG_ROOT` | `additionalWorkspaces` | rw |
| the session dir (`dirname(--session)`) | `additionalWorkspaces` | rw |
| the agent dir | `additionalWorkspaces` | rw |
| the toolchain cache, `${XDG_CACHE_HOME:-$HOME/.cache}/sbx/asdf` → `/var/lib/sbx/asdf` | `additionalWorkspaces` | rw |
| the credential group's `kube/`, `aws/`, `gcloud/` | `additionalWorkspaces` | ro |
| the checkout's cache, as a converted checkout's Git directory borrows it (the fourth and fifth amendments; a selected-mode checkout adds no row) | `additionalWorkspaces` | ro |

The workdir, the config root, the session dir and the agent dir exist only when
their source exists, and the credential rows only when the group does. The
toolchain cache is the exception: the launcher creates it before it creates the
sandbox, so every run mounts one. The checkout's cache row exists only when the
launcher converted a checkout that already existed at launch — a workdir with no
checkout (the usual case: the run's own `repo checkout` creates it later in the
daemon's isolated mode), or one that already carries its own objects, adds no
row. A probe run creates no sandbox and therefore mounts none of the rows above.
The agent dir is `$XDG_STATE_HOME/sbx/agents/<agent-name>` (default
`~/.local/state/sbx/agents/...`), keyed by `MULTICA_AGENT_NAME` sanitized. It is
mounted at its host path and the image entrypoint points Pi's home (`~/.pi`) at
it; the baseline is seeded once from the image, then per-role overlays are
applied. It is never the host's real `~/.pi`.

There is no `$HOME`, `~/.ssh`, `~/.config`, Docker socket or ambient checkout in
the sandbox. The one checkout a run has is the workdir's own, with its Git
directory inside that workdir; when the launcher converted a checkout that
existed at launch, the cache it borrows is mounted at its host path read-only and
is an object store the run reads — never a second checkout and never writable. A
checkout the daemon creates on demand in isolated mode is self-contained and
mounts no cache. The sandbox's own Docker daemon is at
`/var/run/docker.sock`; the host daemon is not reachable.

**The toolchain cache is the one mount outside path identity.** It is mounted at
`/var/lib/sbx/asdf`, not at its host path, and shared read-write by every run on
the host: a toolchain records absolute paths inside its own tree — rustup's
settings, the symlinks under a cargo home — so a mirrored path would be valid
only on the host that installed it and the cache would not be reusable. The
image, not the launcher, owns the two constants that reach it: `PATH` begins
with `/var/lib/sbx/asdf/shims` and `ASDF_DATA_DIR` is that path, so neither the
launcher nor a preflight exports them and an empty cache contributes nothing.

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
3. `$XDG_STATE_HOME/sbx/runs/<name>/sbxenv.yaml` — the generated run overlay.

The run overlay is written mode 0600 outside every checkout and removed with
the run. It is the only layer the launcher generates. It carries:

```yaml
schemaVersion: "1"
name: sbx-<project>-<ticket>-<run8>
agent: shell
workspace: <absolute task workdir>
additionalWorkspaces: [<config root>, <session dir>, <agent dir>, <checkout cache readOnly>, <credential dirs readOnly>]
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
path other than the run's four task paths, the checkout's cache read-only and
the credential dirs is refused before `sbx env create` runs.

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
`hcloud`, `scw`, `git`, `gh`, `jq`, `rg`, `just`, asdf and the toolchains it
manages). Its stdout and stderr stream to the run's log. A non-zero exit fails
the run before Pi starts; the sandbox is removed and the launch exits non-zero.
When it is absent, the launcher starts Pi directly and the agent takes over.

Installing a toolchain is not the preflight's step. The launcher installs and
asserts every pair the workdir's `.tool-versions` declares before the preflight
starts, so a preflight that needs a declared toolchain finds it on `PATH` and a
repository gains no second install path through its preflight.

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
  pinned packages (`pi-subagents` and `pi-web-access`); the in-image `multica`
  CLI at the workspace version; git, gh, jq, ripgrep, socat, ca-certificates;
  terraform, wrangler, hcloud, scw, kubectl; Docker CLI and Compose; `sudo`;
  asdf pinned, `just` pinned, and `/home/agent/.tool-versions` naming `nodejs`,
  `golang` and `python` as `system` with no version; the entrypoint; the
  baseline agent dir and role overlays. It carries no toolchain of its own: Go,
  Node and Python are the base template's, asserted and labelled as the
  template's, and a repository that declares a version gets that one through
  asdf instead.
- **Baseline settings.** `image/agent/baseline/agent/settings.json` carries the
  compaction override for the 1M-window DeepSeek models: `reserveTokens`
  200000 and `keepRecentTokens` 100000 for `deepseek/deepseek-flash` and
  `deepseek/deepseek-v4-pro`. With a 1M window that compacts at 800k and keeps
  100k of recent context; the 16384/20000 defaults would summarise about 963k
  and keep about 2%, which is the opposite of what the bigger window is for.
  The image entrypoint seeds an agent dir once (`.sbx-seed`), so an existing
  dir keeps its old settings across an image change; a release that changes the
  baseline re-seeds a stale dir (the role overlay is reapplied on every run and
  the session history stays), and a fresh dir seeds from the new image.
- **Build and load.** `bin/multica-pi-sbx image build` builds the image, tags
  `sbx-pi:<pi>-<n>`, saves it as a tar, runs `sbx template load <tar>`, resolves
  the digest, records `pi --version`, `pi --list-models` and Pi's model catalog
  once in a throwaway sandbox at build time, and writes
  `$XDG_STATE_HOME/sbx/image.json` with `{image, digest, pi_version, models,
  rpc_state, rpc_models, built_at, platform}`. The catalog is the two RPC
  answers the platform's model discovery asks for; it is the only record that
  carries a per-model level map. The pin is the digest.
- **Pin.** The run overlay names the digest with `pullPolicy: never`. A tag is
  never used at run time. A moved tag cannot change a run:
  `multica-pi-sbx image build` refuses to replace a pin with a different digest
  unless `--force`, and it records the replaced digest as rollback material. A
  missing pin or an image that `sbx` cannot resolve fails the launch with the
  build/load instruction.
- **The build pins the mechanism; the run installs the declarations.** Every
  version the build owns is in the image manifest — Pi, its packages, the CLIs,
  asdf and `just` — and nothing else installs for the harness. A toolchain is not
  the image's to own: a run installs and asserts exactly the `tool version` pairs
  its workdir's `.tool-versions` names, into the host cache, before the preflight
  and before Pi. A declaration it cannot satisfy fails the run naming the tool
  and the version; a repository that declares nothing keeps the base template's
  own tools. A moved pin is one repository's change and needs no image rebuild.

### Probes

`--version`, `--probe` and `--list-models` answer from the pin and the build
manifest. They resolve no project, no ticket and no run; they create no
sandbox, no run record and no mount; they do not require a checkout. `--version`
prints the pinned Pi version, `--probe` prints the version and exits 0,
`--list-models` prints the recorded model list. A missing pin exits 1 with the
build/load instruction. Any other argv is a task run and follows the sandbox
contract. The probe manifest is refreshed by every `image build`, so a model
list is as fresh as the image.

**Model discovery.** The platform checks a run's declared thinking level against
the model catalog, and obtains that catalog by running the runtime command as
`pi --mode rpc --no-session --no-skills --no-prompt-templates
--no-context-files` from a probe directory — no project, no checkout, no
session, no run. A task run always carries `--session` and a resolvable ticket,
so `--mode rpc` with `--no-session` and no run context is discovery, not a run:
the launcher creates no sandbox, writes no run record and replays the pin's
recorded answers, `rpc_state` for `get_state` and `rpc_models` for
`get_available_models`, answering `success: false` to any other request. A pin
recorded before the catalog was written fails discovery with the `image build`
instruction: answering without the level map is what makes the platform refuse
a declared level instead of passing it to `pi --thinking <level>`.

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

The run record is `$XDG_STATE_HOME/sbx/runs/<name>.json`: name, full task id,
host PID, start time and overlay path, written before create and removed after
`sbx rm`. A run record is stale when its PID is gone, it is older than 24 hours,
or it names another sandbox.

`bin/multica-pi-sbx gc [--dry-run]` is the sweep. It lists `sbx ls --json`,
selects names matching `sbx-<project>-<ticket>-<run8>`, and removes a sandbox
when its own run record is missing or stale, or when the sandbox is stopped. It
never removes a sandbox with a live run record of that name. It also sweeps a
dead record whose sandbox is not in `sbx ls`, so a record from an earlier layout
or a shortened name cannot orphan. It can also run
`sbx prune --filter until=<24h>` for stopped sandboxes whose run record is
gone. `--dry-run` prints what it would remove. The launch sweeps its own run's
orphan before it creates, so a repeated run cannot accumulate sandboxes.

### Failure modes

| Situation | Result |
| --- | --- |
| `sbx` missing, daemon stopped | exit 1, name the install/start command, no fallback |
| `sbx login` missing or expired | renew once from the keychain token; absent item or refused login: exit 1 naming both recoveries |
| image pin or template missing | exit 1, name `multica-pi-sbx image build\|load\|pin` |
| workdir outside `$HOME` or under `~/projects` | exit 1 before create |
| checkout cannot be made task-local (pointer target absent, cache unreadable, host Git below the floor) | exit 1 before create, name the boundary and the two presentations, leave the worktree untouched |
| ticket unresolved | exit 1, name the marker, the branch and the fix |
| run id absent, short or invalid | exit 1 before `read_pin` and `sbx ls`, print the observed `MULTICA_AGENT_NAME` and `MULTICA_TASK_CONFIG_ROOT`, name `SBX_RUN` |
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

`sbx login` is the one interactive host step. Everything else is scriptable,
and the launcher renews an expired session from the keychain token:

1. **Bootstrap the host** — `multica-pi-sbx bootstrap` installs `sbx`
   non-interactively (the one privileged step; it prints the platform command
   instead when its installer or the privilege is unavailable), then
   `sbx login` is the one interactive step; keep a read-scoped Docker access
   token as the keychain item so a run renews it. Re-running it installs the
   global egress rule, creates the credential layout
   (`~/.config/sbx/global.yaml`,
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
4. **Bind the seats** to the Pi runtime; keep the DSH profile as the rollback
   seat. The MIR-332 cutover bound all five, and `general` was moved back to
   Dsh by hand after the MIR-357 cutover; MIR-366 pins it there, so the standing
   binding is four delivery seats on Pi and `general` on Dsh.
5. **Prove one real ticket end to end** — the preflight starts the services,
   Pi runs in the sandbox, the in-image CLI reaches the daemon, a published
   role is reachable inside the sandbox, a follow-up resumes the session, and a
   file written through the workdir is owned by the host user.
6. **Keep the DSH host install** — the DSH profile and `~/bin/dsh` stay, not
   until a date: `general` runs the Dsh harness on the host permanently
   (MIR-366), so no ticket removes them; the retired `sbx-run` is not a
   rollback path.
7. **Merge MIR-332 into `main`** as one squash of the slice.

The current cutover is the MIR-357 one, recorded in [the
amendment](#amendment--keychain-sign-in-image-configuration-and-the-cutover):
it runs after the release merge, from a run still on Dsh, and every host step
precedes `just sync`.

The rollback boundary is the host, not an archive. The DSH profile and
`~/bin/dsh` are kept, not held as a temporary rollback, because `general` runs
the Dsh harness on the host permanently (MIR-366). Rollback of a delivery seat
is one `multica agent update <id> --runtime-id <dsh>` plus re-pinning
`1.6.0-11` from the record at `$XDG_CONFIG_HOME/sbx/rollback/`, which stays as
the image rollback for the four Pi seats. The `msbx` configuration and state
(`~/.config/msbx`, `~/.local/state/msbx`) are archived there and removed only
after the first green ticket.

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
errors; the failure-mode table; the run key from a task id's tail and the run
record keyed by name; the orphan sweep's run record check. A fake `sbx`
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
- `sbx login` is the only interactive host step; the launcher renews it from
  the keychain token, every other host step in cutover is scriptable, and
  `bootstrap --check` reports without changing the host.
- `--probe` and `--list-models` answer with no project and no sandbox, and exit
  0; a missing pin exits 1 with the build instruction.
- `multica-pi-sbx gc --dry-run` finds a sandbox whose run record is stale and a
  stopped sandbox, and never a sandbox with a live run record; it also sweeps a
  dead record whose sandbox is gone from `sbx ls`.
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
| 1 | [MIR-333](https://multica.ai/miran248/issues/MIR-333) | — | This spec, ADR 0003, the vocabulary retirement and the proposed breakdown; closes on merge into MIR-332. |
| 2 | [MIR-334](https://multica.ai/miran248/issues/MIR-334) | — | `bin/multica-pi-sbx` with the overlay merge, mount set, naming, preflight, probe, failure modes and orphan sweep; the Cargo workspace, box, resolver, ports, tunnels, leases, store and msbx docs are deleted. |
| 3 | [MIR-335](https://multica.ai/miran248/issues/MIR-335) | — | The one pinned image: Pi, the in-image CLI, the tools and toolchains; build, `sbx template load`, digest pin and the probe manifest. |
| 4 | [MIR-336](https://multica.ai/miran248/issues/MIR-336) | — | Host bootstrap and the credential group layout: `sbx login` as the one interactive step, the `**` egress rule, the global/per-repository files and directories, and the proxy/dir/env delivery. |
| 5 | [MIR-337](https://multica.ai/miran248/issues/MIR-337) | — | The release: cut over to the Pi profile, prove one real ticket, keep the DSH rollback pair, and merge MIR-332 into `main`. |

This is the MIR-332 set, delivered; the MIR-340 and MIR-357 amendments' sets are
at the end of this document. The merge approved this spec and the set. Every
child was published `backlog` before the pull request left `spec_progress`; the
release child is last and final-stage. The stage barrier is the platform's;
there is no cross-slice blocker in this slice.

## Further Notes

The repository's `main` is the last `msbx` release (MIR-263). The MIR-270
container work lives only on its never-released MIR-270 integration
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
- `sbx login` can expire. The launcher renews the session once from the Docker
  access token kept as a keychain generic password (service `multica-pi-sbx`,
  account = the Docker login), so a run does not stop for a host prompt.
  Without the item the failure is loud and names both recoveries, and there is
  no other fallback.

After the release merge, the Planner's acceptance reads back the cutover on
the released head; the cancelled sweep runs in the run that cancels the epic.
A real change after the freeze is a new epic, and the affected acceptance is
recorded as superseded and cited.

## Amendment — the launcher is `multica-pi-sbx`

integration: MIR-340; integration branch MIR-340. Approved and released to
`main` as `f1cb3d6` ([MIR-343](https://multica.ai/miran248/issues/MIR-343)).
Epic: [MIR-340](https://multica.ai/miran248/issues/MIR-340).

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
the one interactive host step. `SBX_PROJECT`, `SBX_TICKET` and `SBX_RUN` are the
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
| 1 | [MIR-341](https://multica.ai/miran248/issues/MIR-341) | — | This amendment: the ADR and spec naming, `README.md`, `AGENTS.md`, `GLOSSARY.md`, `docs/` and `image/`; closes on merge into MIR-340. |
| 2 | [MIR-342](https://multica.ai/miran248/issues/MIR-342) | — | `bin/multica-pi-sbx` with its usage, prints and switch, the shell suites and CI at the new path; no behaviour change. |
| 3 | [MIR-343](https://multica.ai/miran248/issues/MIR-343) | — | The release: the host reinstall at `~/bin/multica-pi-sbx`, the one `--command-name` call, the end-to-end proof and the squash of MIR-340 into `main`. |

The merge of this amendment's pull request approves this set. Every child is
published `backlog` before that pull request leaves `spec_progress`; the release
child is last and final-stage. The stage barrier is the platform's; there is no
cross-slice blocker in this slice.

## Amendment — keychain sign-in, image configuration and the cutover

integration: MIR-357; integration branch MIR-357. Approved when this
amendment's pull request merges into MIR-357. Epic:
[MIR-357](https://multica.ai/miran248/issues/MIR-357).

This amendment changes the launcher's sign-in, the image's package set and
baseline settings, and the cutover and rollback boundary. It keeps the approved
direction: the per-run sandbox, the closed mount set, the overlay order, the
preflight, the probes, the image pin, the credential delivery, the egress rule
and the orphan sweep are unchanged, and no argument changes meaning. It is a
real change after the freeze the MIR-332 slice landed, so a new epic owns it;
the MIR-332 acceptance that the cutover removes the DSH host install is
superseded and cited here.

### The sign-in contract

A run does not stop for a host prompt. Before it creates the sandbox the
launcher checks the `sbx` session; when the session is absent or expired it
renews it once from a macOS Keychain generic-password item.

- The item is service `multica-pi-sbx`, account = the Docker login. The
  explicit read is
  `security find-generic-password -s <service> -a <account> -w`.
- The sign-in is `sbx login --username <account> --password-stdin`. The token
  travels on stdin only — never argv, the environment, a file, the launcher's
  output or a log line.
- `MULTICA_PI_SBX_KEYCHAIN_SERVICE` and `MULTICA_PI_SBX_KEYCHAIN_ACCOUNT`
  override the service and the account. Without the account override the
  launcher uses the item's own account attribute, which is the Docker username.
- The token is a Docker Hub access token with read scope. It is a host
  credential: it lives only in the login keychain and is revoked with the
  account.

The sign-in lives in the launcher because the launcher is the host process the
daemon starts. The agent's tool sandbox cannot write the login keychain — a
login attempted there fails with `UNIX[Operation not permitted]` — while the
read works from anywhere. The launcher therefore reads the item and drives
`sbx login` on the host; a task command cannot.

A missing item, a wrong account or a refused login is a loud failure: the run
exits 1 before the sandbox is created and names both recoveries — sign in on the
host with `sbx login`, or add the item, for example
`security add-generic-password -s multica-pi-sbx -a <account> -w`. There is no
cached fallback and no retry loop; the renewal is attempted once per launch.
`sbx login` stays the one interactive host step; adding the item is the
scriptable second half.

### The image configuration

The image carries `pi-web-access` in its pinned package set beside
`pi-subagents`. Both are installed at build time from a pinned URL and sha256,
recorded in the image manifest, and loaded by the baseline settings by path;
no Pi package is installed at run time. The build asserts the installed
versions and the image's package label names both.

The baseline settings tune compaction for the 1M-window models. For
`deepseek/deepseek-flash` and `deepseek/deepseek-v4-pro`, `reserveTokens` is
200000 and `keepRecentTokens` is 100000, so a 1M-window run compacts at 800k
and keeps 100k of recent context. The 16384/20000 defaults were tuned for a
smaller window: on a 1M model they would summarise about 963k tokens and keep
about 2%, which makes the summary late, large and almost the whole run — the
opposite of what the bigger window is for. Reserving 200k leaves room for the
next turn and compaction's own output; keeping 100k preserves 10% as working
context.

The baseline seeds an agent dir once: the image entrypoint copies it into
`$SBX_AGENT_DIR` only when `.sbx-seed` is absent. An agent dir that already
exists therefore keeps its old settings across an image change; a release that
changes the baseline re-seeds a stale dir (the role overlay is reapplied on
every run and the session history stays), and a fresh dir seeds from the new
image. A run never edits the image's baseline.

### The cutover runbook

The cutover runs after the release merge, from a run still on Dsh. `just sync`
flips the five seats to the Pi runtime, so every host step precedes it.

1. Rebuild the image from `main` and pin it as `1.6.0-13`; keep `1.6.0-11`
   recorded as the rollback pin.
2. Confirm the installed `~/bin/multica-pi-sbx` matches the release commit; the
   host must run the reviewed launcher, not the branch install left ahead of
   `main`.
3. `just sync`.
4. Verify all five agents report the Pi runtime with `deepseek/deepseek-flash`
   and thinking `high`.
5. Start one run through the launcher and confirm it reaches `completed`.
6. Re-enable the Daily catalog sync autopilot.

The order is the contract: a host step after `just sync` would have to run from
a seat that is already on Pi, and the run that flips the seats must not be cut
in half.

### The rollback boundary

The DSH profile and `~/bin/dsh` stay installed. The cutover does not remove
them; the MIR-332 step that removed the DSH host install is superseded and
cited here. MIR-357 kept them as the rollback pair until the first green
delivery ticket; that ticket was MIR-366, which settles the host seat —
`general` runs the Dsh harness on the host permanently — so the pair is a
standing harness, not a rollback that expires. MIR-363 narrows the retirement
this amendment left open to this correction: no ticket removes the pair.
Rollback of a delivery seat is one
`multica agent update <id> --runtime-id <dsh>` plus re-pinning `1.6.0-11` from
the record at `$XDG_CONFIG_HOME/sbx/rollback/`, which stays as the image
rollback for the four Pi seats. The retired `sbx-run` is not a rollback path.

### Proposed breakdown (MIR-357)

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 2 | [MIR-359](https://multica.ai/miran248/issues/MIR-359) | — | `pi-web-access` in the pinned package set and the 1M compaction overrides for `deepseek/deepseek-flash` and `deepseek/deepseek-v4-pro`; `image check` and `tests/image.sh`. |
| 2 | [MIR-360](https://multica.ai/miran248/issues/MIR-360) | — | The launcher's keychain renewal: read the Docker token, sign in with `--password-stdin` once, name both recoveries on failure; `shellcheck` and `tests/run.sh`. |
| 3 | [MIR-361](https://multica.ai/miran248/issues/MIR-361) | — | The release: the integration branch into `main`, the host cutover and the Planner's readback. |

The merge of this amendment's pull request approves this set. Every child is
published `backlog` before that pull request leaves `spec_progress`; the release
child is last and final-stage. The two stage-2 children are independent — image
versus launcher — and the release waits for both. The stage barrier is the
platform's; there is no cross-slice blocker in this slice.

## Amendment — a run installs the toolchains its repository declares

integration: MIR-409; integration branch MIR-409. Approved when this
amendment's pull request merges into MIR-409. Epic:
[MIR-409](https://multica.ai/miran248/issues/MIR-409); the contract it records is
[spec 0005](0005-declared-toolchains.md).

This amendment changes the mount set, the image's contents and the one invariant
about installing at run time. It keeps the approved direction: one sandbox per
run, the overlay merge and its order, the preflight and its place in the run, the
probes, the digest pin, the credential delivery, the egress rule and the orphan
sweep are unchanged, and no argument changes meaning. It is a real change after
the freeze the MIR-332 slice latched, so a new epic owns it; the two sentences it
replaces — "No runtime install" and "a project's toolchain comes from the image" —
are superseded and quoted in spec 0005's problem statement.

### The cache

The mount set gains one read-write path, and it is the only entry that is not at
its host path: the toolchain cache, host
`${XDG_CACHE_HOME:-$HOME/.cache}/sbx/asdf`, mounted at `/var/lib/sbx/asdf`, shared
by every run on that host.

Fixed rather than mirrored because a toolchain records absolute paths inside its
own tree — rustup's settings and the symlinks under a cargo home — so an install
made under a mirrored path would be valid only on the host that made it. Shared
because the point is a second run starting without a download: a declared Rust
version is about 1.5 GB, a declared Node version about 230 MB, and the cache is
one directory that `rm -rf` reclaims. The cost is stated, not hidden: a run can
write a toolchain another run later executes, and the version assertion catches a
wrong version, not a tampered binary.

The image, not the launcher, carries the two constants that reach the cache:
`PATH` begins with `/var/lib/sbx/asdf/shims` and `ASDF_DATA_DIR` is that path.
Neither the launcher nor a preflight exports them, and an empty cache contributes
nothing, so the image behaves as it did before until a run installs something.

### The image's contents

The image carries the manager and `just`, and no toolchain it owns:

- asdf, pinned, its sha256 in the manifest and a build assertion on
  `asdf --version`. No plugin code is vendored: the launcher adds a plugin from
  the asdf plugin index on first use, into the cache.
- `just`, pinned the same way. It is a tool, not a toolchain: no repository pins
  it, and one that later does gets the plugin path.
- `/home/agent/.tool-versions`, naming `nodejs`, `golang` and `python` as
  `system` and carrying no version digit — the fallback that makes a shim left by
  an earlier run delegate to the base template's binary.
- No Rust stage, no `rustup component add`, no pnpm, and no Node, Rust or pnpm
  toolchain version pinned in the manifest. The Node, Go and Python versions stay
  asserted and labelled because they are what the base template carries.

### The run's install

After the sandbox exists and before the preflight and before Pi, the launcher
reads `<workdir>/.tool-versions` on the host and, per `tool version` pair, adds
the plugin (idempotent), installs under `flock` on a lock file inside the cache,
and asserts with `asdf where`. A failure uninstalls the pair, removes the sandbox
and exits naming the tool and the version, so asdf's silent "declared but no
plugin ⇒ exit 0" is unreachable. A workdir with no `.tool-versions` costs one
file test; `--probe` and `--list-models` create no sandbox and run none of it.

The preflight keeps its place in the run and loses a responsibility: installing a
toolchain is the launcher's step, never the preflight's, so a preflight that needs
a declared toolchain finds it installed and a repository gains no second install
path. There are still exactly two ways a toolchain arrives in a sandbox — with
the base template the image extends, and with the run's install.

### Testing this amendment

The seams are the ones the repository already has, and spec 0005's Testing
Decisions are the list: the build's assertions on `asdf --version`,
`just --version` and the fallback file; `tests/image.sh` for the manifest, the
shims entry of `PATH`, the absence of Rust, pnpm and the retired version keys, and
the versionless fallback; the launcher suite against the fake sandbox for the
plugin-add → install → assert order, the lock, the skip when the file is absent
and the failure path that removes the sandbox; and one real sandbox from the
pinned image, where a declared version is the one that runs. No new seam is
introduced, and none of these is a suite this repository did not already run.

### Proposed breakdown (MIR-409)

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 1 | [MIR-410](https://multica.ai/miran248/issues/MIR-410) | — | [spec 0005](0005-declared-toolchains.md), the contract this amendment records; approved by its pull request merging into MIR-409. |
| 2 | [MIR-411](https://multica.ai/miran248/issues/MIR-411) | — | The image side: asdf and `just` pinned, the shims entry and `ASDF_DATA_DIR`, the versionless fallback file, and Rust, pnpm and the retired versions gone. |
| 3 | [MIR-412](https://multica.ai/miran248/issues/MIR-412) | — | The launcher side: the cache created and mounted, each declared pair installed and asserted under the lock, and a failure that removes the sandbox and names the pair. |
| 4 | [MIR-413](https://multica.ai/miran248/issues/MIR-413) | — | This record: the ADR, this amendment, the image README's inventory, and this repository's own `.tool-versions` (`shellcheck 0.10.0`). |
| 5 | [MIR-414](https://multica.ai/miran248/issues/MIR-414) | — | The release: the three slices to `main`, the image rebuilt and pinned from the result. |

The stage barrier is the platform's and no child carries a manual blocker. The
merge of this amendment's pull request approves this set.

## Amendment — the checkout a run is handed is task-local over a read-only cache

integration: MIR-470; integration branch MIR-470. Approved when this amendment's
pull request merges into MIR-470. Epic:
[MIR-470](https://multica.ai/miran248/issues/MIR-470). Decision:
[ADR 0007](../adr/0007-the-task-local-checkout.md).

> **Amended by the fifth amendment below.** The usual checkout is created on
> demand by the run's own `multica repo checkout`, after the sandbox exists; the
> launcher selects the daemon's isolated mode for it. The host-side conversion
> this amendment describes applies to a checkout that already exists at launch
> (a reused workdir, or a `local_directory` worktree).

This amendment changes what a run is handed: the checkout's Git directory moves
inside the task workdir and borrows the daemon's shared cache through one
read-only mount, so a lane can stage, commit, fetch and set its worktree identity
without the cache becoming writable. It keeps the approved direction — one
sandbox per run, the overlay merge and its order, a closed mount set judged by
`validate_layer`, the preflight and its place in the run, the probes, the digest
pin, the credential delivery, the egress rule and the orphan sweep are unchanged,
and no argument changes meaning. It is a real change after the freeze the MIR-409
slice latched, so a new epic owns it. The sentence it replaces — "There is no
`$HOME`, `~/.ssh`, `~/.config`, Docker socket or ambient checkout in the
sandbox" — is edited above together with the mount-set table, so neither reads
against the other, and the table gains exactly one row.

### What a run is handed

The daemon creates the workdir as a linked worktree: `<workdir>/.git` is a file
whose one line points into the shared cache
(`<workspaces-root>/.repos/<workspace>/<repo>-<hash>.git/worktrees/<name>`), and
the run's mount set is closed around the workdir. The cache is therefore outside
the workdir, outside the mount set, and — because nothing mounts it — invisible
to the run. Reads fail as `fatal: not a git repository: <path>`; where a cache
were mounted writable, writes would fail as `Operation not permitted`. Both are
the same boundary: the run's Git metadata does not resolve inside its own
workdir.

After this amendment the launcher hands over a checkout whose Git directory
resolves inside the task workdir:

- `<workdir>/.git` is a **directory**, not a pointer. Nothing else about the
  checkout changes: the same files, at the same paths, with the same modes, at
  the daemon's branch tip.
- `HEAD` is the daemon's: a symbolic `refs/heads/<branch>` at the cache's tip, or
  the sha it was detached at.
- The index reads clean, so `git status --short --branch` prints
  `## <branch>...origin/<branch>` with no ahead or behind segment, and the
  daemon's tip is what both ends of that line name. The tracking segment is the
  one difference from the line the daemon's own linked worktree printed
  (`## <branch>`): the branch's upstream is carried, so `push` and `pull`
  address the same remote without an argument, and the line stays the clean
  tracking form until the run commits.
- The branch's `origin` is the cache's own: `remote.origin.url` and
  `remote.origin.fetch` are carried from the cache's `config`, and nothing else
  from it.
- The object database is the run's own directory plus the cache's objects, read
  through the alternates mechanism.

What the run may **write**, all of it under the workdir: its index, the objects
it makes, its refs, `FETCH_HEAD`, `.git/config`, and `config.worktree` — the file
`git config --worktree` writes. What it may only **read**: the cache's objects,
its refs and its `config`. No lock is taken in the cache, no ref in it is
rewritten, no object is added to it, and a run cannot see another run's objects,
stash or refs beyond the cache the daemon itself maintains.

So `add`, `commit`, `fetch` and `config --worktree` behave as they do in any
repository, and the harness's warning about the shared stash list becomes
unreachable rather than dangerous: the stash lives in the cache, and the cache is
read-only.

### The host-side preparation

The launcher prepares the checkout, not the daemon, and it does so on the host
before the sandbox exists — it already resolves the workdir's branch and `origin`
on the host, and it already owns the mount set. The preparation runs immediately
after the workdir is validated and before any other read of that workdir, before
the run overlay is written, and long before `sbx env create` and the preflight.

1. **Read the pointer.** If `<workdir>/.git` is a directory, the checkout is
   already task-local and step 3 decides the row; steps 2 and 4 are skipped and
   nothing is converted. If it is a file, its `gitdir: <path>` must resolve to a
   directory that exists on this host — otherwise the launch fails (§The failure
   that must not reach a run). A pointer that resolves inside the workdir is
   already task-local and is left alone.
2. **Resolve the cache.** The pointer names the worktree's admin directory; that
   directory's `commondir` file names the cache root — the bare repository the
   daemon maintains — or, in a shape with no `commondir`, the named directory is
   the cache itself. The cache is the directory that holds `objects/` and
   `refs/`. Its path is what the mount row carries, so the launcher derives it
   from the checkout it was handed and hard-codes no workspaces layout.
3. **Decide the mount row.** When there is no pointer to convert — a plain
   checkout, or one already prepared by an earlier launch —
   `<workdir>/.git/objects/info/alternates` is read instead: its first entry is
   the cache, and its absence means the run borrows no cache and the mount set
   gains no row. The launcher never guesses a cache path, and the workdir's own
   Git directory is what records that it borrows one.
4. **Build the task-local Git directory beside the pointer**, complete, before
   the pointer is replaced, in this order — the object store is wired before any
   ref is written, because Git refuses to write a ref whose object it cannot
   resolve (`trying to write ref '<ref>' with nonexistent object <sha>`):
   - `objects/info/alternates` holding the cache's `objects/` directory as one
     absolute host path — absolute because the workdir and the cache are mounted
     at their host paths inside the sandbox, so the same line resolves on both
     sides;
   - `HEAD` carried verbatim from the admin directory's `HEAD`;
   - `refs/heads/<branch>` at the cache's tip for that branch, written with
     `git update-ref`, and `refs/remotes/origin/<branch>` at the same sha, so
     the first status reads `## <branch>...origin/<branch>` and a later one
     reads `[ahead N]` after the run's first commit;
   - `config` written fresh, not copied: `core.repositoryformatversion = 1`,
     `core.bare = false`, `core.filemode` from the cache's own value,
     `extensions.worktreeConfig = true`, `remote.origin.url` and
     `remote.origin.fetch` copied from the cache's `config`, and
     `branch.<branch>.remote = origin` with
     `branch.<branch>.merge = refs/heads/<branch>`. The cache's `core.*` is not
     inherited, because the cache is bare and the checkout is not;
   - `config.worktree`, created empty unless the admin directory already carries
     one — an identity the checkout path told the lane to set — in which case its
     contents are carried over. `extensions.worktreeConfig` is what makes
     `git config --worktree` writable into that file and nothing else the run
     writes;
   - the index, rebuilt from the tip's tree with a plumbing command that writes
     the index and no worktree file (`git read-tree`): the daemon's checkout
     already holds the content, so the first status refreshes stat information
     and reports nothing changed.
5. **Replace the pointer with the directory**, only once every piece is in place,
   and leave the rest of the worktree untouched. The admin directory in the cache
   is not edited, moved, pruned or removed: the cache is read-only in this
   contract, and the daemon's `worktrees/<name>` record stays exactly as the
   daemon wrote it.

**Git features and the version floor.** The preparation relies on
`objects/info/alternates`, `git read-tree`, `git update-ref`, the `commondir`
record of a linked worktree, and `extensions.worktreeConfig` with
`git config --worktree`. The last of those is the newest feature used and it
arrives in Git 2.20, so **2.20 is this contract's floor for the host Git that
runs the launcher**. The pinned image carries Git 2.53.0
(`image/manifest.json`, asserted by the build), which satisfies it inside the
run, and this host's Git 2.53.0 satisfies it on the launcher side. The
preparation therefore needs no tool the image or the host lacks, and this
amendment asks for no image change. A host Git below the floor, or none at all,
fails the launch with the boundary message naming the version it found: an
unprepared checkout must never be handed over.

### Continuity

The preparation is idempotent and self-describing. A second launch on the same
workdir finds `<workdir>/.git` a directory, so it converts nothing, rewrites
nothing and re-prepares nothing: the branch, the index and the commits the
earlier run made are exactly what the earlier run left. Only the mount row is
derived again, from the alternates entry — the workdir's Git directory is what
records that it borrows a cache, so the launcher needs no marker file and no
record outside the checkout.

A half-built directory left by an interrupted preparation is discarded by the
next launch, before it builds its own, so a crash cannot leave two candidates
beside one another; the pointer is unreplaced until the new directory is
complete, so the conversion either happened or did not.

What the daemon sees, and what the confirming read must show:

- The daemon's `repo checkout` bookkeeping is untouched — the task context marker,
  the recorded branch and the cache's `worktrees/<name>` record are as the daemon
  wrote them. Because `<workdir>/.git` is now a Git directory where the record
  says its worktree is, Git still agrees with the daemon: on the pinned Git
  2.53.0, listing worktrees in the cache still shows the path at its tip and
  `git worktree prune` finds nothing to prune. The launcher neither prunes nor
  rewrites that record.
- A second `multica repo checkout` on the same path must report the checkout
  **kept**, not restarted, and the run's own commit must still be reachable
  through `git log` in the workdir afterwards. That is the confirming read, and
  the delivery and the release record its output. A restart instead of "kept" is
  a daemon-side behaviour this slice cannot change: it is recorded as a finding
  against the contract at the release readback, never patched from here.

### The failure that must not reach a run

The launcher refuses a checkout it cannot make task-local, before Pi starts, and
the refusal is the point of the amendment rather than an edge case. It fires when

- the pointer names a directory that does not exist on this host (the reproduced
  boundary: the checkout came from another host, the cache was removed, or a
  copied workdir carries a foreign path);
- the pointer resolves but is not a workable Git directory — no `objects/`, no
  `commondir` target, unreadable;
- the cache is unreadable, or the branch's tip cannot be read from it with a
  `git cat-file`-level read — the host-side proxy for "cannot be mounted
  read-only";
- the host Git is missing or below the floor; or
- writing the new Git directory under the workdir fails.

The message names the boundary once — the workdir, the path the pointer names,
the cache root it resolved — and names the two presentations a run would
otherwise meet: `Operation not permitted` on the first write and
`fatal: not a git repository: <path>` on the first read. It exits 1 before
`sbx env create`, so no sandbox is created and no run overlay is left behind, and
it neither deletes nor converts the worktree it could not convert: the worktree
is left exactly as found, minus a half-built directory the launcher itself made.

This gate sits immediately after the workdir validation, before the ticket and
`origin` reads of that workdir, before the overlay is written, and before the
sandbox exists. The preflight runs inside the sandbox and never sees an
unprepared checkout. `--probe` and `--list-models` create no sandbox and prepare
nothing.

### What stays closed

- The cache is never writable: no `readOnly: false` row for it anywhere, no
  per-repository exception, no `validate_layer` allowance for a writable cache.
  `validate_layer` accepts exactly the resolved cache read-only and refuses that
  path mounted read-write, and it refuses every path outside the set as it does
  today.
- The mount set gains this one path and nothing else; the toolchain cache, the
  four task paths and the credential directories are what they were.
- No daemon change is made or assumed: `repo checkout`'s worktree preparation and
  its bookkeeping stay as upstream `multica-ai/multica` has them, and the
  daemon-side variant of this contract — task-local metadata prepared inside
  `repo checkout` itself — is the upstream change this slice removes the need to
  wait for.
- No image change: Git 2.53.0 is already pinned and carries every feature used,
  so no manifest key and no digest moves.
- No repository or GitHub setting is touched.
- The preparation rewrites no tracked file and changes no mode in the worktree,
  so a run's working tree is still the daemon's checkout, and `git status`
  cannot report a change the launcher introduced.

### Testing this amendment

The seams are the ones the repository already has and no new one is introduced:
the launcher's process boundary (the fake `sbx` and fake `multica` on `PATH`),
the filesystem layout of the overlays and run records, and a repository fixture.
The fixture becomes the shape the daemon produces: a bare cache repository with a
branch, plus a linked worktree created with `git worktree add`, handed to the
launcher as a workdir. Git runs for real against it, so the assertions are about
Git's own answers, not about a stub.

The repository's own check — `shellcheck` over the file list in
`.github/workflows/ci.yml`, `tests/run.sh` and `tests/image.sh` — covers the
launcher and needs no Docker, `sbx` or sandbox. `tests/run.sh` asserts:

- after a launch, `<workdir>/.git` is a directory and `git -C <workdir>
  rev-parse --git-dir` answers `.git`; `git status --short --branch` prints
  `## <branch>...origin/<branch>` with no ahead or behind segment and a clean
  tree, and `HEAD` is the cache's tip; after a commit in the fixture the same
  command prints `## <branch>...origin/<branch> [ahead 1]`;
- `objects/info/alternates` names the cache's `objects`, `remote.origin.url` is
  the cache's, and `git config --worktree user.name <name>` succeeds and is read
  back from `config.worktree`;
- `git add -A` and `git commit` succeed in the fixture workdir, and the fixture
  cache's `git show-ref` and `git count-objects -v` are identical before and
  after while the new objects are under the workdir;
- the run overlay carries exactly one added row — the cache at its host path with
  `readOnly: true` — beside the credential rows, and no `readOnly: false` row for
  it appears anywhere;
- `validate_layer` refuses a credential layer that mounts the cache read-write
  and any layer that mounts a path outside the set, before `sbx env create`;
- a second launch writes nothing under the workdir (a `find .git -newer` marker
  finds nothing), the commit made between the two launches is still `HEAD`, and
  the fixture cache's `worktrees/<name>` record is byte-identical;
- a pointer naming an absent path exits 1 with a message naming the boundary and
  both presentations, and the fake `sbx` log holds no `env create`;
- a workdir with no `.git`, or with a plain `.git` directory and no alternates,
  gains no cache row and has its Git directory left untouched.

What only a host can confirm is the epic's `host: general` step, reported on the
delivery ticket and re-read at the release: the four commands inside a real
sandbox (`git add`, `git commit`, `git fetch origin <ref>`,
`git config --worktree user.name`) with their output; the cache's `refs` and
`git count-objects -v` unchanged on the host before and after that run; a second
`multica repo checkout` on the same path reporting the checkout kept; and the
cache's `worktrees/<name>` record still listed. A sandboxed lane can create no
nested sandbox, so none of that is a lane's acceptance and none of it is claimed
from the fixture.

### Proposed breakdown (MIR-470)

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 1 | [MIR-471](https://multica.ai/miran248/issues/MIR-471) | — | This amendment, the mount-set edit it goes with, the failure-mode row, [ADR 0007](../adr/0007-the-task-local-checkout.md) and the `AGENTS.md` facts; approved by its pull request merging into MIR-470. |
| 2 | [MIR-472](https://multica.ai/miran248/issues/MIR-472) | — | The launcher: the pointer read and the conversion, the read-only cache row, the closed set's one new path, the fail-fast gate, and the `tests/run.sh` cases over a cache-and-worktree fixture. |
| 3 | [MIR-473](https://multica.ai/miran248/issues/MIR-473) | — | The release: the slice squashed to `main`, `MIR-470` deleted, and the confirming read — four commands in a real sandbox, the cache unchanged on the host, a second `repo checkout` kept — recorded from the released launcher. |

The stage barrier is the platform's and no child carries a manual blocker. The
merge of this amendment's pull request approves this set.

## Amendment — the run selects the daemon's isolated mode

follow-up: MIR-474; integration branch MIR-474. Approved when this amendment's
pull request merges into `main`. Epic:
[MIR-470](https://multica.ai/miran248/issues/MIR-470). Decision:
[ADR 0007](../adr/0007-the-task-local-checkout.md); upstream request:
[multica-ai/multica#12124](https://github.com/multica-ai/multica/issues/12124).

The fourth amendment above assumes the daemon has already created the workdir's
linked worktree when the launcher starts, and converts it. That is one shape, not
the usual one. A lane obtains its checkout by calling `multica repo checkout`
itself, after the sandbox exists; the workdir holds no `.git` at launch, so
`prepare_checkout` correctly converts nothing and the call creates the linked
worktree the fourth amendment was meant to remove. The conversion is still
correct for a checkout that already exists — a reused workdir, or a
`local_directory` worktree — but it cannot reach one created later.

This amendment keeps the contract and adds the shape a run actually meets.

### The selected mode

The launcher emits `MULTICA_REPO_CHECKOUT_MODE=isolated` in every run's
environment. The CLI forwards it as `checkout_mode`; the daemon's
`/repo/checkout` handler accepts it for any provider and creates a **standalone
clone** whose `.git` is inside the workdir (`WorktreeParams.IsolatedGitMetadata`,
the path Linux and Windows Codex already use — upstream #5575, #6565). `origin`
is the real remote, so fetch and push address the same remote; the clone reuses
the cache's objects where it can, and every object the run writes is under the
workdir. No cache row is added for this shape: the checkout is self-contained.

The daemon selects the mode from the provider and platform, and documents the
variable as daemon-set. The transport is platform-agnostic, so a wrapped runtime
can select it without a daemon change; upstream issue #12124 asks for this to
become a supported runtime input (or for `repo checkout --isolated`). When that
lands, the launcher switches to the documented form and this contract does not
change.

The launcher owns the value: it skips any inherited `MULTICA_REPO_CHECKOUT_MODE`
and emits exactly one row, so a parent environment or a nested run cannot unset
or redirect the mode.

### The converted shape stays

A checkout that exists when the launcher starts is still converted as the fourth
amendment describes, cache row included. The conversion now also writes
`multica.checkout-mode = isolated` into the new Git directory — the daemon's own
record of an isolated checkout — so a later `multica repo checkout` on that path
is kept rather than refused as "checkout path already exists and is not a
Multica isolated checkout". Without that key the daemon recognizes only its own
isolated clones, and a converted checkout is not one of them.

The two shapes are one contract: `git -C <checkout> rev-parse --git-dir`
resolves inside the workdir, `git add`, `git commit`, `git fetch origin <ref>`
and `git config --worktree user.name` succeed, and the cache is never written.
The difference is the row: a converted checkout mounts the cache read-only and
borrows its objects through alternates; a selected-mode checkout mounts nothing
beyond the closed set and writes its own objects.

### What stays closed

- The cache is never writable: no `readOnly: false` row, no `validate_layer`
  allowance, no per-repository exception. The cache row exists only for a
  converted checkout.
- The mount set gains nothing for the selected shape; `validate_layer` is
  unchanged and still refuses the cache read-write and any path outside the task
  paths, the converted checkout's cache and the credential directories.
- No daemon change is made or assumed; no image change; no repository or GitHub
  setting.
- A daemon that ignores `checkout_mode` is not detected by the launcher: the
  call returns the linked worktree and the boundary is back. Upstream #12124 is
  the durable fix; until then the host readback is what proves the selected mode,
  and it is never claimed from the fixture.

### Testing and the confirming read

`tests/run.sh` asserts that every run's environment carries exactly one
`MULTICA_REPO_CHECKOUT_MODE=isolated` row — including a run whose parent exported
another value — and that a converted checkout records
`multica.checkout-mode=isolated` and keeps it on a second launch. The fixture
does not create the selected-mode checkout: that clone is the daemon's, so the
four commands for it and the second `repo checkout` reporting kept are the host
readback: one real sandbox whose workdir had no checkout at launch, `multica repo
checkout` inside it, the four commands with their output, and the cache's `refs`
and `git count-objects -v` unchanged on the host before and after.

