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
The fifth amendment ([MIR-474](https://multica.ai/miran248/issues/MIR-474))
selects the daemon's isolated checkout mode for every run — see
[Amendment](#amendment--the-run-selects-the-daemons-isolated-mode). The sixth
([MIR-477](https://multica.ai/miran248/issues/MIR-477)) scopes credentials by
workspace and registers custom proxy secrets per run — see
[Amendment](#amendment--a-workspace-credential-layer-and-per-run-custom-secrets).
The seventh amendment ([MIR-483](https://multica.ai/miran248/issues/MIR-483))
makes the config surface five scopes with one surface set and adds the project
level — see
[Amendment](#amendment--the-config-surface-is-five-scopes-with-one-surface-set).
The eighth amendment ([MIR-504](https://multica.ai/miran248/issues/MIR-504))
makes the sbx settings a run never uses host state `bootstrap` declares — see
[Amendment](#amendment--bootstrap-declares-the-sbx-settings-a-run-never-uses).
The ninth amendment ([MIR-523](https://multica.ai/miran248/issues/MIR-523)) makes
the credential group readable outside a sandbox: the launcher's `env` readback
verb, the `multica-dsh` host wrapper `bootstrap` installs, and the seat text that
answers a missing name — see
[Amendment](#amendment--the-credential-group-is-readable-outside-a-sandbox).
The tenth amendment ([MIR-509](https://multica.ai/miran248/issues/MIR-509)) gives
the launcher's `sbx` invocations one durable temporary root, so a daemon
auto-started from a run cannot inherit a directory that dies with the task that
started it — see
[Amendment](#amendment--the-launchers-sbx-calls-carry-a-durable-temp-root).
The twelfth amendment ([MIR-982](https://multica.ai/miran248/issues/MIR-982))
keeps the shared `sandboxd` outside run cleanup: every launcher command that
calls `sbx` runs one ensure before its first `sbx` call, `sbx daemon status
--json` is the only liveness/readiness probe, a stopped daemon is started only
through an OS-supervised path outside the run's lineage (a bootstrap-owned
macOS LaunchAgent or Linux `setsid` with the run environment scrubbed), and a
running daemon is never stopped, restarted, booted out or force-kickstarted —
see
[Amendment](#amendment--the-shared-sandboxd-outlives-every-run).
Epic: [MIR-332](https://multica.ai/miran248/issues/MIR-332); the first
amendment's epic is [MIR-340](https://multica.ai/miran248/issues/MIR-340); the
second amendment's epic is [MIR-357](https://multica.ai/miran248/issues/MIR-357);
the third amendment's epic is
[MIR-409](https://multica.ai/miran248/issues/MIR-409); the fourth amendment's
epic is [MIR-470](https://multica.ai/miran248/issues/MIR-470); the fifth and
sixth amendments' epics are [MIR-470](https://multica.ai/miran248/issues/MIR-470)
and [MIR-477](https://multica.ai/miran248/issues/MIR-477); the seventh
amendment's epic is [MIR-483](https://multica.ai/miran248/issues/MIR-483); the
eighth amendment's epic is [MIR-504](https://multica.ai/miran248/issues/MIR-504);
the ninth amendment's epic is [MIR-523](https://multica.ai/miran248/issues/MIR-523);
the tenth amendment's epic is [MIR-509](https://multica.ai/miran248/issues/MIR-509);
the twelfth amendment's epic is [MIR-982](https://multica.ai/miran248/issues/MIR-982).
integration: MIR-332. Integration branch: MIR-332. First amendment integration:
MIR-340; branch MIR-340. Second amendment integration: MIR-357; branch MIR-357.
Third amendment integration: MIR-409; branch MIR-409. Fourth amendment
integration: MIR-470; branch MIR-470. Fifth amendment integration: MIR-474;
branch MIR-474. Sixth amendment integration: MIR-477; branch MIR-477. Seventh
amendment integration: MIR-483; branch MIR-483. Eighth amendment integration:
MIR-504; branch MIR-504. Ninth amendment integration: MIR-523; branch MIR-523. Tenth
amendment integration: MIR-509; branch MIR-509.
Supersedes [ADR 0001](../adr/0001-per-epic-sandbox.md) and ADR 0002 (recorded on
the never-released MIR-270 integration branch). Spec 0001's contract for the
`msbx` box is retired with that machinery, as
[spec 0007](0007-the-image-version-story.md) records.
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
workspace, a project, a per-repository and a generated run overlay; creates one
Docker Sandbox from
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
come from a global file, a workspace file keyed by `MULTICA_WORKSPACE_ID`, a
project file keyed by the run's project, a per-repository file keyed by
`origin`, and the credential directories of the workspace, project and
repository scopes — with the custom proxy services of a scope declared in a
mode-0600 sidecar beside its layer — and reach the run only through the proxy, a
read-only directory mount, or an explicit environment variable. One locally
built image serves every repository and is loaded with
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
`sbxenv.yaml` generated for one run. A **credential group** is one scoped
credential set — the workspace's, the project's or the repository's file, its
sidecar and its three directories — while the global layer is `sbx`'s own host
layer and the run overlay is generated. A **preflight** is
the repository's `.multica/preflight`. An **image pin** is the digest the run
names. The words *scope* as a unit of sandbox lifetime, *lease*, *ticket box*,
*block*, *zone*, *store*, *envelope*, *tunnels* and *driver* are retired: they
name the removed engine and do not describe the current contract. *Scope*
itself is current only as **credential scope**: one level of the configuration
chain (the seventh amendment).

The keys:

- **Repo key** — `SBX_PROJECT` when set; else the repository name from the
  checkout's normalized `origin`; else the checkout basename. `[a-z0-9][a-z0-9-]{0,31}`.
  It groups the credential directories and the sandbox name; it is not the run's
  **project**, which is a credential scope keyed by `MULTICA_PROJECT_ID` or the
  marker's issue.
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
- **Workdir** — the launcher's current directory, anywhere under `$HOME`,
  including `~/projects/<owner>/<repo>` for an in-place `local_directory`
  checkout. It is bind-mounted rw at its identical absolute path, and a path
  outside `$HOME` is refused before any sandbox is created.
- **Name** — `sbx-<repo-key>-<ticket>-<run8>`, lowercased, dots and hyphens
  allowed, 2–63 characters. A long name is shortened by truncating the repo-key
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
| a credential group's `kube/`, `aws/`, `gcloud/` | `additionalWorkspaces` | ro |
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

`<overlays>` below is the five paths in merge order. `sbx` merges environment
files in the order given, with Compose `-f` semantics:
later scalars override earlier ones, nested mappings merge by key, and most
lists append. The launcher passes five files in this order:

1. `~/.config/multica-sbx/global.yaml` — the shared host defaults.
2. `~/.config/multica-sbx/workspaces/<MULTICA_WORKSPACE_ID>.yaml` — the workspace
   layer, keyed by the daemon's workspace id (the sixth amendment). Optional: an
   absent file merges nothing.
3. `~/.config/multica-sbx/projects/<MULTICA_PROJECT_ID>.yaml` — the project layer,
   keyed by the run's project (the seventh amendment). Optional: an absent file
   merges nothing.
4. `~/.config/multica-sbx/credentials/<owner>/<repo>.yaml` — the per-repository layer,
   keyed by the normalized `origin` (`github.com/miran248/multica-sandbox` →
   `<owner>/<repo>` lowercased, `.git` stripped, non-alphanumerics `-`).
5. `$XDG_STATE_HOME/sbx/runs/<name>/sbxenv.yaml` — the generated run overlay.

The run overlay is written mode 0600 outside every checkout and removed with
the run. It is the only layer the launcher generates. It carries:

```yaml
schemaVersion: "1"
name: sbx-<repo-key>-<ticket>-<run8>
agent: shell
workspace: <absolute task workdir>
additionalWorkspaces: [<config root>, <session dir>, <agent dir>, <checkout cache readOnly>, <credential dirs readOnly>]
sandboxOptions:
  template: <pinned digest>
  pullPolicy: never
  skills: off
env: { <MULTICA_* allowlist>, <model provider key>, <credential dir pointers>, <declared custom-secret placeholders> }
secrets: { <built-in proxy services with command: sources> }
bindings: { <service>: { apiKey: { domains: [...] } } }
ports: []
```

`agent: shell` is the passthrough workload: the image is `sandboxOptions.template`,
and the launcher runs Pi with `sbx env exec`, not with the environment file's
`entrypoint`/`cmd`. The run overlay never publishes a port and declares no
`lifecycle` command: the preflight runs inside the sandbox, not on the host.

The run layer wins on `name`, `workspace`, `additionalWorkspaces` targets,
`sandboxOptions.template`, `pullPolicy` and the mount set: a global, workspace,
project or per-repository layer cannot redirect the workdir or the image. The
scoped layers may add environment names, and the launcher materializes the
credential directory of each credential role into the run layer's mount set.
The global layer is the shared host defaults. A layer that tries to add a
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

Five layers, all outside every checkout, rooted at
`${XDG_CONFIG_HOME:-$HOME/.config}/multica-sbx` — never `~/.config/sbx`, which
Docker Sandboxes 0.57.0's sensitive-state mount guard rejects as a mount source
with 403 unless `mounts.allowSensitiveState` is enabled; that setting stays at
its secure default `false`. The credential files, the sidecars and the run
overlay are mode 0600; the scoped credential directories are 0700, the only
traversable mode that keeps them private:

| Layer | Path | Reaches |
| --- | --- | --- |
| global | `~/.config/multica-sbx/global.yaml` | every repository of every workspace |
| workspace | `~/.config/multica-sbx/workspaces/<MULTICA_WORKSPACE_ID>.yaml` | every project of one workspace |
| project | `~/.config/multica-sbx/projects/<MULTICA_PROJECT_ID>.yaml` | every repository of one project |
| per-repository | `~/.config/multica-sbx/credentials/<owner>/<repo>.yaml` | one repository |
| scoped directories | `workspaces/<id>/`, `projects/<id>/` and `credentials/<owner>/<repo>/`, each with `kube/`, `aws/`, `gcloud/` | read-only mounts, at the most specific scope that carries one |

Precedence follows specificity: a repository's layer wins over the project one,
the project one over the workspace one, the workspace layer over the global one,
and the run layer wins over all four. The sixth amendment adds the workspace
layer and the sidecar that declares a scope's custom proxy services; the seventh
adds the project layer and states the parity rule — the scopes differ in
specificity, not capability. A group declares, for each repository:

- **Proxy services** — a service name, the exact host or wildcard, the
  environment name the sandbox sees, the header (default `Authorization`), the
  format (default `Bearer %s`), and the source (`command:` reading the value
  from the credential file, or `ref:`). Built-in services (`github`) are
  declared in the overlay's `secrets:` and `bindings:`;
  a custom service is declared in the sidecar beside its scoped layer and
  registered on one sandbox for the life of one run with
  `sbx secret set-custom --sandbox <name> --host <host> --env <name>
  --header <header> --format '<format>' --placeholder <value> --command <source>`
  after create and before the preflight (the sixth amendment carries the schema
  and the order). The sandbox sees the placeholder; the value stays on the
  host. Secrets are scoped to the sandbox and removed with it.
- **Read-only directories** — `kube/`, `aws/`, `gcloud/`, mounted at their
  identical host path with `readOnly: true`, and pointed at with `KUBECONFIG`,
  `AWS_CONFIG_FILE`/`AWS_SHARED_CREDENTIALS_FILE` and `CLOUDSDK_CONFIG`. The
  most specific scope that carries a role's directory mounts it and names it;
  no broader scope's directory is mounted in the same run (the seventh
  amendment). They are for tools that sign requests or run an exec plugin; the
  proxy cannot sign for them.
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
Its stdin is closed: the preflight is a step before the agent, so the run's input
is not its interface (spec 0009's D1 and D3).
When it is absent, the launcher starts Pi directly and the agent takes over.

> **Amended in place by [spec 0008](0008-the-run-starts-in-its-checkout.md).**
> `<workdir>` in the command above is the run root: the workdir's own checkout,
> the single checkout the workdir holds, or the workdir itself. The preflight is
> looked for at the run root, which is what makes it the repository's in a
> Multica shape, and the run's install reads the run root's and every checkout's
> `.tool-versions` for the same reason.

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
  baseline agent dir — the settings, the handoff prompt and the one extension
  the image ships — and the role overlays. It carries no toolchain of its own: Go,
  Node and Python are the base template's, asserted and labelled as the
  template's, and a repository that declares a version gets that one through
  asdf instead.
- **Baseline settings.** `image/agent/baseline/agent/settings.json` carries the
  compaction override for the 1M-window DeepSeek models: `reserveTokens`
  200000 and `keepRecentTokens` 100000 for `deepseek/deepseek-flash` and
  `deepseek/deepseek-v4-pro`. With a 1M window that compacts at 800k and keeps
  100k of recent context; the 16384/20000 defaults would summarise about 963k
  and keep about 2%, which is the opposite of what the bigger window is for.
  The settings also declare the subagent menu: the six external-CLI adapters
  (`claude-code`, `claude-code-writer`, `codex-exec`, `codex-exec-writer`,
  `cursor-agent`, `cursor-agent-writer`) are disabled because the image
  installs none of their commands, and the seven native agents (`delegate`,
  `evidence-auditor`, `oracle`, `researcher`, `reviewer`, `scout`, `worker`)
  stay enabled with no `advertise` field. `pi-subagents` 0.91.0 removed the
  agent `advertise` field and the prompt catalog, refuses a built-in override
  that still carries `advertise`, and lists every enabled agent in
  `subagent_agents`.
  The image entrypoint seeds an agent dir once (`.sbx-seed`), so an existing
  dir keeps its old settings across an image change; a release that changes the
  baseline re-seeds a stale dir (the role overlay is reapplied on every run and
  the session history stays), and a fresh dir seeds from the new image.
- **Bash workdir.** The shipped extension
  `image/agent/baseline/agent/extensions/bash-workdir/index.ts` registers `bash`
  under the built-in name — the replacement path Pi documents for a built-in
  tool — and adds one optional input: `workdir`, absolute or relative to the
  session's working directory and defaulting to it. It spreads
  `createBashToolDefinition(process.cwd())` for the description, output schema,
  constrained-sampling declaration and renderers, and delegates each call to
  `createBashTool(ctx.cwd, { spawnHook })` with Pi's context passed through, so
  the `PI_*` session environment, truncation, `details` and `structuredContent`
  are the built-in's. The directory is per call, not session state; a call
  without it runs at the session working directory again. Pi's built-in `bash`
  takes only `command` and `timeout` through 1.12.0, so without this input a run
  can only name a directory with a `cd` prefix — which 87% of the sandboxed bash
  calls recorded on this host did, 33–37% of them to the directory the shell
  already started in.
- **A leading `cd` is applied, at no prompt cost.** The input alone left the
  habit in place: on the first pin the model filled `workdir` with the run
  workdir — a no-op — and kept `cd`-ing into the checkout, in 154 of 187 calls.
  The extension adds no rule to the prompt: an added rule costs every run that
  context whether or not it leads with `cd`, and the rule that was tried did not
  break the habit (8 of 13 calls after the second pin) while its per-call note
  ran on 7 of those 8. Instead, a call that opens with `cd <plain-token> &&
  <rest>` runs `<rest>` in the token's directory — resolved against the
  requested `workdir`, or the session directory when none — and the first such
  call in a process, once, gains one line naming that directory and the input.
  The shape is the only thing rewritten: one unquoted, unexpanded token that
  resolves to an existing directory. A quote, a `$`, a glob, a `;` or a missing
  directory goes to the shell untouched, so bash's own error is what the model
  sees.
- **Build and load.** `bin/multica-pi-sbx image build` builds the image, tags
  `sbx-pi:<version>`, saves it as a tar, runs `sbx template load <tar>`, resolves
  the digest, records `pi --version`, `pi --list-models` and Pi's model catalog
  once in a throwaway sandbox at build time, and writes
  `$XDG_STATE_HOME/sbx/image.json` with `{image, digest, pi_version, models,
  rpc_state, rpc_models, built_at, platform}`. The catalog is the two RPC
  answers the platform's model discovery asks for; it is the only record that
  carries a per-model level map. The pin is the digest.

  > **Amended by [spec 0007](0007-the-image-version-story.md).** The tag is the
  > repository version, `sbx-pi:<version>`, read from the release-please
  > manifest; `next_image_tag`'s `sbx-pi:<pi>-<n>` counter is deleted. The pin
  > is still the digest, and this bullet's other behaviour is unchanged.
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
2. **Secrets.** Custom proxy services are registered with
   `sbx secret set-custom --sandbox <name> ...` after create and before the
   preflight, one call per entry the run's sidecars declared; the placeholder
   each one names is already in the run overlay's `env:`, written before
   create.
3. **Preflight.** The optional `.multica/preflight`, as above.
4. **Exec.** `sbx env exec -i --name <name> <overlays> -- pi "$@"`, with stdin,
   stdout and stderr attached. The shim exits with Pi's status; `sbx` reserves
   125 for "could not run the command" and 127 for a missing executable.

> **Amended in place by [spec 0009](0009-the-run-keeps-its-input.md).** The run's
> stdin and stdout in step 4 are Pi's alone. Steps 3 and every other pre-agent
> exec carry their own closed stdin and send their output to the launcher's
> stderr, because a daemon-started run hands Pi its work over stdin and reads the
> run's stdout — a step that shares either takes the run's input or writes into
> its stream. A pre-agent step that cannot do what it claims removes the sandbox
> and exits before Pi, naming the step, the file it read and what it read.
5. **Remove.** On normal exit, `INT`, `TERM` or `HUP`, the launcher removes the
   custom-secret entries the run registered, then runs `sbx rm --force <name>`,
   then removes the run record and the run overlay, and keeps the agent dir.
   `MULTICA_PI_SBX_KEEP=1` keeps the sandbox, its entries and the record, and
   prints the name for debugging; the orphan sweep is then responsible for all
   three.

> **Amended by the sixth amendment below.** The record carries three more
> fields and this sentence lists five: the workspace id the run resolved, the
> absolute path of that workspace's layer (recorded whether the file is present
> or absent) and the names of the custom proxy services the run registered.
> `gc`'s attribution reads them, and *The registration order* in that amendment
> carries the removal paths.

The run record is `$XDG_STATE_HOME/sbx/runs/<name>.json`: name, full task id,
host PID, start time and overlay path, written before create and removed after
`sbx rm`. A run record is stale when its PID is gone, it is older than 24 hours,
or it names another sandbox.

> **Amended in place by [spec 0008](0008-the-run-starts-in-its-checkout.md).**
> The record carries two more fields than this list names: `run_root`, the
> directory the session, the preflight and the install were placed in, and
> `declarations`, each declaring file with the pairs it produced. Both are
> written before create and removed with the record; neither is read by the
> stale check.

`bin/multica-pi-sbx gc [--dry-run]` is the sweep. It lists `sbx ls --json`,
selects names matching `sbx-<repo-key>-<ticket>-<run8>`, and removes a sandbox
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
| `sbx` missing | exit 1, name the install command, no fallback |
| `sbx` daemon stopped | one ensure starts it through the OS supervisor (launchd LaunchAgent on macOS, `setsid` in a scrubbed host environment on Linux), waits for `sbx daemon status --json` to report running and verifies ownership; an unavailable or failed start, unreadable status or an in-scope daemon exits 1 clear before create without stopping or restarting a running daemon |
| `sbx` daemon running | never stopped, restarted, booted out or force-kickstarted; verified outside this run's process group and carrying no `MULTICA_RUN_SCOPE` token of this run |
| `sbx login` missing or expired | renew once from the keychain token; absent item or refused login: exit 1 naming both recoveries |
| image pin or template missing | exit 1, name `multica-pi-sbx image build\|load\|pin` |
| workdir outside `$HOME` | exit 1 before create |
| checkout cannot be made task-local (pointer target absent, cache unreadable, host Git below the floor) | exit 1 before create, name the boundary and the two presentations, leave the worktree untouched |
| ticket unresolved | exit 1, name the marker, the branch and the fix |
| run id absent, short or invalid | exit 1 before `read_pin` and any `sbx` verb, print the observed `MULTICA_AGENT_NAME` and `MULTICA_TASK_CONFIG_ROOT`, name `SBX_RUN` |
| workspace identity absent or not a UUID | exit 1 before `read_pin` and any `sbx` verb, name `MULTICA_WORKSPACE_ID` and `--workspace <uuid>` |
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
   (`~/.config/multica-sbx/global.yaml`,
   `~/.config/multica-sbx/workspaces/<MULTICA_WORKSPACE_ID>.yaml`,
   `~/.config/multica-sbx/credentials/<owner>/<repo>.yaml`, the `kube/`, `aws/` and
   `gcloud/` directories) with the files mode 0600 and the directories 0700,
   and writes the built-in `github` proxy source (`command: gh auth token`)
   into the per-repository file. A custom proxy host is declared in the sidecar
   beside its scoped layer and registered per run (the sixth amendment); an
   environment value is supplied by the run overlay.
   `multica-pi-sbx bootstrap --check` reports without changing the host.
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
`1.6.0-11` from the record at `$XDG_CONFIG_HOME/multica-sbx/rollback/`, which stays as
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
errors; the failure-mode table; the daemon ensure (status probe first, Linux
`setsid` start with the run environment scrubbed and the durable `TMPDIR`, macOS
LaunchAgent plist shape/load/kickstart and missing-job failure, read-only
`bootstrap --check` on a stopped daemon, no lifecycle call on a running daemon,
in-scope process-group and token refusals before `env create` or `rm`, and
fail-closed status/start failures); the run key from a task id's tail and the run
record keyed by name; the orphan sweep's run record check. Fake `sbx`,
`multica`, `docker`, `launchctl`, `setsid`, `env`, `pgrep`, `ps` and `uname`
are on `PATH`; fixtures are tiny repositories with a `.multica/preflight` and
a manifest.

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
`sbx-<repo-key>-<ticket>-<run8>`, and the state and config under
`$XDG_STATE_HOME/sbx/` and `~/.config/multica-sbx/`. `sbx login` is unchanged and stays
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

The baseline settings also declare the subagent menu: the six external-CLI
adapters are disabled because the image installs none of their commands, and
the seven native agents stay enabled with no `advertise` field. `pi-subagents`
0.91.0 removed the agent `advertise` field and the prompt catalog, refuses a
built-in override that still carries `advertise`, and its `subagent_agents`
tool lists every enabled agent.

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
the record at `$XDG_CONFIG_HOME/multica-sbx/rollback/`, which stays as the image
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


## Amendment — a workspace credential layer and per-run custom secrets

integration: MIR-477; integration branch MIR-477. Approved when this
amendment's pull request merges into `MIR-477`. Epic:
[MIR-477](https://multica.ai/miran248/issues/MIR-477). Decision:
[ADR 0003](../adr/0003-docker-sandboxes-harness.md), revision 4.

`sbx`'s credential root is per OS user, and one host's Multica daemon serves
three workspaces. `sbx` offers a secret at two scopes — host-global, or one
exact sandbox name — so a workspace's token held as a *global* custom proxy
secret is reachable by a sandbox launched for any workspace on that host; and a
value pushed into a per-repository layer is keyed by the wrong axis, because an
account id is a workspace fact, not a repository one. The scope this harness was
missing is the workspace. This amendment adds it as a fourth credential layer,
with a declaration surface beside it and one registration per run.

### The fourth layer

`~/.config/multica-sbx/workspaces/<MULTICA_WORKSPACE_ID>.yaml` merges second:
`global → workspace → per-repository → run`. `MULTICA_WORKSPACE_ID` is already
in the run overlay's `MULTICA_*` allowlist, so the launcher keys the layer
without asking the daemon for anything.

Specificity decides, not closeness: a workspace fact beats `global` and loses to
a per-repository layer that names the same key. The order is the whole rule, and
it is deliberately not a warning system — a workspace fact duplicated into a
repository layer shadows the layer above it, and the fix is to delete the
duplicate, not to lean on the precedence. That is why the host migration removes
the repository layers carrying the account id instead of leaving them beneath
the new one.

The layer declares `env:` and nothing else, and `validate_layer`'s existing
refusals apply to it unchanged: a host lifecycle command, a published port, a
flow-style `additionalWorkspaces`, a workdir redirect, a mount outside the
closed set, or a layer file inside the checkout are refused before
`sbx env create`. The fourth layer can name values; it cannot widen the run.

It is optional. An absent file is the closed behaviour — the run merges the
global and per-repository layers as it does today — and it is not an error.
Absent *identity* is a different thing, and is not optional.

The environment it declares is written into the run overlay, so the run's own
environment carries the facts of its workspace instead of leaving them to a file
the sandbox only reads. Two names keep their own layer's value: one the
per-repository layer declares, which is more specific than the workspace layer,
and one a sidecar's `env:` names, where the placeholder is what the sandbox must
see. The copy therefore never inverts the merge order.

### Identity fails closed

A run with no `MULTICA_WORKSPACE_ID` exits 1 naming the variable, before the pin
is read and before `sbx` is asked anything; a value that is not a UUID is
refused the same way, never sanitized into a path. A verb used outside a Multica
run — `bootstrap`, and a task run started by hand — takes `--workspace <uuid>`,
and refuses when neither the variable nor the flag is present. No verb falls
back to the host-global layer alone: that fallback is the defect this amendment
removes, and a quiet one would hand one workspace's values to another's run.

The resolved layer path is recorded rather than re-derived at use. The run
record gains the workspace id and the absolute path of the layer it resolved,
present or absent, so a typo'd id is visible in the record instead of silently
merging nothing; `bootstrap --check` reports the same path for the id it was
given.

### The custom-secret sidecar

A custom proxy service cannot live in a layer file. `sbx` rejects an unknown key
in an environment file, so the alternative is a `customSecrets:` block in the
layer and a strip step before every `sbx` call — a step at each call site that a
call site added later can forget, in the one place a host command would sit
where `sbx` reads configuration. The declaration lives beside the layer
instead:

```
~/.config/multica-sbx/workspaces/<MULTICA_WORKSPACE_ID>.secrets.yaml
~/.config/multica-sbx/credentials/<owner>/<repo>.secrets.yaml
```

mode 0600 — refused at any other mode, wider or narrower, and refused inside a
checkout, read only by the launcher, never handed to `sbx`. `sbx` therefore
never receives a custom-secret block, and "no `sbx env plan` shows a custom
secret" holds by construction rather than by a strip step.

One sidecar per scoped layer, read in merge order — workspace first, the
per-repository sidecar winning a service name it repeats. The global layer keeps
`sbx`'s own `secrets:` and `bindings:` for the built-in services and declares no
custom service at all.

```yaml
schemaVersion: "1"
custom:
  cloudflare:
    host: api.cloudflare.com
    env: CLOUDFLARE_API_TOKEN
    placeholder: sbx-cs-example
    header: Authorization            # optional; the default
    format: "Bearer %s"              # optional; the default
    command: security find-generic-password -s sbx-example-cf -w
```

- `host` — the exact host or wildcard the proxy substitutes on. Required.
- `env` — the variable the sandbox sees. Optional: an entry with no `env:` is a
  host substitution only and puts nothing into the sandbox's environment.
- `header`, `format` — the header carrying the value and the value's shape; the
  defaults are `set-custom`'s own.
- Exactly one source, spelled as `sbx` spells its own: `command:` runs on the
  host, `ref:` names a value `sbx` already holds, `value:` writes the literal in
  the sidecar. The sidecar adds scope and a placeholder, not a source
  vocabulary.
- `placeholder` — the fixed value the sandbox sees in place of the credential.
  Required whenever `env:` is set, and refused when it is not.
- Comments — the `#` after whitespace is a comment and not part of a value, so
  the annotations this example carries are read as annotations.

The launcher writes the declared placeholder into the run overlay's `env:`
before `env create`, so the sandbox is created with the declaration complete,
and passes the same value to `set-custom --placeholder` when it registers the
entry. A declaration that sets `env:` and no `placeholder:` is refused before
the sandbox exists. The launcher takes no branch on whether this `sbx` injects
the variable itself: a version branch fails quietly in one direction, and the
placeholder makes both directions one contract.

### The registration order

`sbx secret set-custom --sandbox <name>` runs after `env create` and before the
preflight, once per sidecar entry the run resolved, with its host, variable,
header, format and placeholder. A failure removes the partial sandbox and fails
the launch. Registration is per run and named to that sandbox, never wider.

Removal lives in the removal paths:

- `remove_sandbox` removes each entry the run registered, then the sandbox, then
  the run record.
- `on_signal` for `INT`, `TERM` and `HUP` runs the same removal, because the
  sandbox is removed there too.
- `gc`'s orphan branch removes the entries a stale record names, and only when
  `sbx ls` does not list that record's sandbox; it does the same when it sweeps
  a record whose sandbox is gone. Everything it deletes is attributable to a
  sandbox the run recorded and the host no longer lists. It never deletes by
  pattern and never by host: another workspace's entry for the same host is not
  evidence that this one is dead.
- `MULTICA_PI_SBX_KEEP=1` keeps the sandbox, its entries and the record that
  names them; the sweep is what removes the three.

The record is what makes that attribution possible: it carries the workspace
id, the layer path and the service names registered, so removal re-derives
nothing and lists nothing. The selectors live beside it: the run writes each
entry's name and its placeholder — or its host, for an entry that declares no
`env:` — into its own directory, so a removal names exactly what was registered
even if the sidecar was edited or deleted while the run was live.

### The residue rule

A launcher killed with `SIGKILL` runs no trap and leaves two things: a
sandbox-scoped entry naming a sandbox that will never exist again, since a name
is used once, and a run record whose PID is gone. The residue is inert — the
entry names one sandbox, no run can address it, and the sweep that removes the
record's sandbox removes the entry in the same pass, within one sweep interval.
That is a stated limit, not a claim that removal cannot be missed.

### Bootstrap and the retired advice

`bootstrap` creates `~/.config/multica-sbx/workspaces/` (0700) beside the existing
layout and, given an id from `MULTICA_WORKSPACE_ID` or `--workspace`, scaffolds
that workspace's layer and sidecar at 0600 from commented skeletons, never
overwriting an existing file. `--check` reports the directory and the resolved
layer path for the id it was given; given no id, it reports the directory alone
and names the input it lacks rather than a path it did not resolve.

The host-wide advice goes with it, and the claim is narrower than "both
skeletons": at the head this amendment merged into, `global.yaml`'s skeleton
recommended `sbx secret set-custom` with no `--sandbox` in two places — the
custom-host sentence and the `DEEPSEEK_API_KEY` example — while the
per-repository skeleton already carried `set-custom --sandbox <name>` in its
custom-host sentence. The global skeleton's two instances are replaced by a
pointer to the sidecar and to `set-custom --sandbox`; the per-repository one is
repointed at its own sidecar so that following either skeleton cannot recreate
the defect. `bootstrap` rewrites no operator file: the live global entry is
removed by the migration ticket, last, after the released launcher has proved
per-run registration on the host.

### User stories

1. As a host operator serving several workspaces from one daemon, I want a
   credential layer keyed by the workspace, so that a value one workspace owns
   is never merged into another workspace's run.
2. As a workspace owner, I want a fact that belongs to my account rather than to
   a repository — an account id, a token — to be declared once for the
   workspace, so that I neither repeat it per repository nor leave it
   host-global.
3. As the agent in a run, I want my workspace's value in the sandbox
   environment because my workspace declared it, so that a command needing it
   works without my knowing where it came from.
4. As a run launched with no workspace identity, I want the launcher to stop and
   name the missing variable, so that I never execute with another workspace's
   credentials.
5. As an operator running the launcher by hand, I want to pass
   `--workspace <uuid>` and be refused without it, so that a by-hand run cannot
   fall back to the host-global layer.
6. As an operator chasing a typo'd id, I want the resolved layer path in the run
   record and in `bootstrap --check`, so that the mismatch is visible instead of
   silent.
7. As a workspace owning a custom proxy service, I want to declare its host,
   variable, header and source in a mode-0600 sidecar beside my layer, so that
   the declaration is scoped and never part of an `sbx` environment file.
8. As the sandbox, I want a fixed placeholder in place of a declared custom
   secret, so that neither the environment nor `docker inspect` reveals the
   value.
9. As the author of a declaration, I want one that sets `env:` without a
   `placeholder:` refused before the sandbox exists, so that a run cannot start
   with a real value in its environment.
10. As a host operator, I want a custom secret registered on exactly one sandbox
    for the life of one run and removed with it, so that a later run's sandbox
    cannot reach it.
11. As an operator whose launcher was killed, I want the leftover entry to name
    only the dead sandbox and to be swept within one interval, so that the
    residue is bounded and explainable.
12. As an operator, I want `bootstrap` to scaffold `workspaces/` and report the
    resolved layer under `--check`, so that host setup and diagnosis stay one
    command.
13. As an operator, I want no repository document to recommend `sbx secret
    set-custom` without `--sandbox`, so that following the documentation cannot
    recreate the defect.
14. As a maintainer, I want a workspace layer unable to widen the run — no
    mount, port, lifecycle, image or workdir redirect — so that a new layer
    cannot become a way around the isolation boundary.

### What this amendment does not change

- **The mount set.** The workspace layer adds no mount: it is a layer file the
  launcher reads on the host, and the sandbox's mount rows are the ones the
  fourth amendment closed.
- **The lifetime unit.** One sandbox per run, a name used once,
  `MULTICA_PI_SBX_KEEP` and the orphan sweep's own rules are unchanged; this
  amendment adds what a run registers and what its removal removes.
- **The global layer's vocabulary.** Built-in proxy services stay in
  `secrets:`/`bindings:` at whatever scope already declares them.
- **The egress rule, the image, the pin and the daemon.** Nothing here changes
  traffic, the image, the pin, or Multica's own behaviour.
- **`AGENTS.md`'s operator-state section.** No repository setting is read or
  written by this amendment.

`GLOSSARY.md` stays outside this ticket's `## Touch`. Its *Run overlay* entry
still words the merge as `global → per-repository → run` and its *Credential
group* entry still lists three members; the fourth belongs to the stage-2
delivery ticket, which names `GLOSSARY.md` in its own `## Touch`. This amendment
is the contract; the glossary is corrected with the code, not ahead of it.

### Testing this amendment

The seams are the ones this repository already has, and no new one is
introduced: the launcher's process boundary (the fake `sbx` and fake `multica`
on `PATH`), the filesystem layout of the layers, the sidecars, the run records
and the overlay, and a repository fixture. `tests/fake-sbx` already logs the
`secret` verb to `SBX_SECRET_LOG`, so registration and removal need no microVM;
the fixture gains a temporary `XDG_CONFIG_HOME` holding a workspace layer and
its sidecar.

`tests/run.sh` asserts, over that fixture:

- a run whose workspace layer names `CLOUDFLARE_ACCOUNT_ID` carries it in the
  generated overlay; a run with another workspace id merges no such value, and
  the layer read is the one named by the id;
- an absent `MULTICA_WORKSPACE_ID` exits 1 naming the variable, with no
  `env create` in the fake's log; `--workspace <uuid>` on a by-hand run
  proceeds; a non-UUID value is refused;
- the run record carries the workspace id and the resolved layer path, for a
  present layer and for an absent one;
- `SBX_SECRET_LOG` holds one `secret set-custom --sandbox <name>` per sidecar
  entry, after `env create` and before the preflight, carrying the placeholder
  the overlay's `env:` names;
- no invocation anywhere carries `set-custom` without `--sandbox`, and the
  overlay text matches `sbx`'s schema — no `customSecrets` key, no `custom:`
  block;
- a sidecar that sets `env:` and no `placeholder:` exits 1 before
  `env create`; a sidecar at mode 0644, or one inside the checkout, is refused;
- a normal exit and a signalled run each emit `secret rm --force` for exactly
  the entries registered; a `MULTICA_PI_SBX_KEEP=1` run emits none;
- `gc` removes the entries of a record whose sandbox `sbx ls` does not list, and
  leaves the entries of a listed sandbox alone; `--dry-run` prints and changes
  nothing;
- `validate_layer` refuses the workspace layer for a lifecycle command, a port,
  flow-style `additionalWorkspaces`, a workdir redirect, a mount outside the set
  and a layer file inside the checkout;
- `bootstrap --workspace <uuid>` creates `workspaces/` 0700 and the two 0600
  files, a repeat overwrites neither, `--check` reports the resolved path, and
  `--check` with no id reports the directory and no path;
- the global and per-repository skeletons contain no `set-custom` without
  `--sandbox`.

`shellcheck` over the CI file list and `tests/image.sh` are unchanged and stay
green.

### What only the host can confirm

A sandboxed lane can neither create a nested sandbox nor reach the host's `sbx`,
so these are the epic's two host tickets and never a lane's acceptance:

- **Stage 4, lane `host: general`** — the released launcher installed, one real
  run whose record names the resolved workspace layer, and a read of the run's
  `sbx` invocations showing `set-custom --sandbox` and no host-wide entry in
  use.
- **Stage 5, lane `host: human`** — the workspace layer and its sidecar created
  with the operator's own credential, the three repository layers deleted, a
  `wrangler whoami` readback from a run in the workspace that owns the token and
  a refusal from a run in another workspace, then the global entry removed last
  with `sbx secret rm --placeholder … --force`.

### Out of scope

- The token's host source: a plain host file any host-seat agent in any
  workspace can read. Per-run scoping closes the sandbox path only.
- Rotating any credential.
- Narrowing the `**` egress rule.
- A per-workspace sandbox lifetime. It would mount one workspace root into every
  concurrent run, so one run reads another's checkout, transcript and task
  token, and six runs share one daemon, one port space and one Git index.
- A per-workspace image or toolchain cache.
- The built-in `github` service's host-global scope.
- amd64 support and any Multica daemon change.

### Proposed breakdown (MIR-477)

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 1 | [MIR-478](https://multica.ai/miran248/issues/MIR-478) | — | This amendment, the credential-group and merge-order edits it goes with, [ADR 0003](../adr/0003-docker-sandboxes-harness.md)'s revision 4, the README's layer list and credential table and `AGENTS.md`'s authority facts; approved by its pull request merging into `MIR-477`. |
| 2 | [MIR-479](https://multica.ai/miran248/issues/MIR-479) | — | The launcher: one layer-path helper, the workspace layer with fail-closed identity, sidecar validation, the placeholder in the overlay, per-run `set-custom` and `secret rm` in every removal path, `gc`'s attribution, `bootstrap workspaces/` and the retired skeletons, the `tests/run.sh` cases, and `GLOSSARY.md`'s fourth layer. |
| 3 | [MIR-480](https://multica.ai/miran248/issues/MIR-480) | — | The release: the slice squashed to `main`, `MIR-477` deleted, the check green at the released head. |
| 4 | [MIR-481](https://multica.ai/miran248/issues/MIR-481) | — | Host lane `general`: the released launcher installed and one real run read back whose record names its workspace layer while no host-wide entry is in use. |
| 5 | [MIR-482](https://multica.ai/miran248/issues/MIR-482) | — | Host lane `human`: the workspace layer and sidecar created, the three repository layers deleted, the two readbacks taken, and the global entry removed last. |

The stage barrier is the platform's; no child carries a manual blocker. The
release is stage 3, not the final stage: the two host tickets follow it and
cannot precede it, because stage 4 installs what stage 3 released and stage 5
migrates only after stage 4 has proved per-run registration live. The published
set is final before this pull request leaves `spec_progress`; nothing is created
after the merge that approves it.

## Amendment — the config surface is five scopes with one surface set

integration: MIR-483; integration branch MIR-483. Approved when this
amendment's pull request merges into `MIR-483`. Epic:
[MIR-483](https://multica.ai/miran248/issues/MIR-483). Decision:
[ADR 0003](../adr/0003-docker-sandboxes-harness.md), revision 5.

The chain is `global → workspace → repo → run`, and the level the platform
actually groups work by is missing: a **project**. A workspace holds many
projects and a project holds many repositories, but the sixth amendment gave the
workspace a layer and a sidecar with no directories, so a cluster or an AWS
account that belongs to a workspace has nowhere to live. Only the
per-repository directory emits `KUBECONFIG`, and the credential directory is
keyed by the normalized `origin` alone: a run whose workdir carries no
`origin` still gets a repo key from the checkout basename, but that key names
no credential directory, so the run carries no `KUBECONFIG`. The run with no
checkout to key on is exactly the run most likely to need one.

The same gap exposes a second defect. The order is hand-written at four call
sites, so a level is added by editing the same lines four times, and missing one
of them is silent. This amendment inserts the project scope and, in the same
pass, replaces those enumerations with one ordered list.

### The five scopes

Least specific first. The most specific scope that declares a name wins it, and
exactly one directory per credential role is mounted.

| # | Scope | Layer | Sidecar | Directories | Key |
| --- | --- | --- | --- | --- | --- |
| 1 | global | `global.yaml` | — | — | the host |
| 2 | workspace | `workspaces/<id>.yaml` | `workspaces/<id>.secrets.yaml` | `workspaces/<id>/{kube,aws,gcloud}/` | `MULTICA_WORKSPACE_ID` |
| 3 | project | `projects/<id>.yaml` | `projects/<id>.secrets.yaml` | `projects/<id>/{kube,aws,gcloud}/` | `MULTICA_PROJECT_ID`, else the marker issue's project |
| 4 | repo | `credentials/<owner>/<repo>.yaml` | `credentials/<owner>/<repo>.secrets.yaml` | `credentials/<owner>/<repo>/{kube,aws,gcloud}/` | the run's normalized `origin` |
| 5 | run | the generated `sbxenv.yaml` | — | — | the run |

Three scopes carry a credential group — the workspace, the project and the
repository — and all three carry the same surfaces: a layer file that declares
`env:` and nothing else, a `.secrets.yaml` sidecar, and `kube/`, `aws/` and
`gcloud/`. The two ends of the chain are not groups, and are named as such
rather than left to inference: the global layer is `sbx`'s own host layer,
which carries `env:` and the built-in `secrets:`/`bindings:` and declares no
custom service at all — a host-wide custom entry is precisely the defect the
sixth amendment removed — and the run overlay is generated per run, carries the
run's own values, and mounts the directories the groups resolved.

The scoped levels differ in **specificity, not capability**. That sentence is
the invariant, and it is the reason a level is a level rather than a special
case: shipping the workspace as "the repository minus `aws/` and `gcloud/`"
would trade the invariant for a few lines of validation, and every level after
it would arrive with its own subset to explain. A host operator who knows the
repository's layout therefore knows every scoped layout, and a directory is
never refused for the level it sits at: `validate_layer`'s closed set admits
`workspaces/<id>/{kube,aws,gcloud}` and `projects/<id>/{kube,aws,gcloud}`
beside `credentials/<owner>/<repo>/{kube,aws,gcloud}`, and nothing else.

The chain is the tree, not a convenience ordering: a workspace holds many
projects, a project holds many repositories, and the global layer is the host
beneath all of them.

### The project layer

`~/.config/multica-sbx/projects/<MULTICA_PROJECT_ID>.yaml` merges third, between the
workspace and the repository, with its `.secrets.yaml` sidecar beside it and
`projects/<id>/{kube,aws,gcloud}/` beside the workspace directories.

It declares `env:` and nothing else, exactly as the workspace layer. Its three
credential directories join the closed set the parity rule above states, and
that set grows by no other path, so the sentence "a layer names values; it
cannot widen the run" stays true rather than being repealed for one level. A
host lifecycle command, a published port, a flow-style `additionalWorkspaces`, a
workdir redirect, a mount outside the set and a layer file inside the checkout
are refused at the project layer on the terms the run already refuses them at
the global, workspace and repository layers.

The project layer is optional. An absent file is the closed behaviour: the run
merges the layers it has and says nothing about the one it does not.

### Project identity and its derivation

The key is `MULTICA_PROJECT_ID` first; else the daemon's task marker, whose
`issue_id` reaches the issue through the `multica issue get` call the launcher
already makes to resolve the ticket, and that issue's project is the run's
project; else nothing. Only the marker reaches an issue: a ticket resolved from
the worktree branch or from `SBX_TICKET` supplies no project, and a by-hand run
passes `--project <uuid>` or sets `MULTICA_PROJECT_ID` if it wants one.

It cannot come from the checkout. `multica repo checkout` may fetch any
repository, including one outside the project the run serves, and one checkout
can be served by runs of more than one project — so a key derived from a
directory would name the repository's project, not the run's. The run's own
identity is the only thing that knows which project the run belongs to.

The project level is therefore complete for ticket runs and inert for chat runs.
A chat run has no issue, and the tracker exposes no chat metadata surface —
`multica chat` offers `history`, `thread` and `wakeup`, and nothing that names a
project. A chat run resolves no project today and gains a project scope only
when the platform supplies the id; until then it is D5's absence applied to a
missing identity, not a special case. The platform-side ask — the variable in
the task environment and `project_id` in the task context marker — is filed as
[#12215](https://github.com/multica-ai/multica/issues/12215).

The resolved id is the operator's to see. `bootstrap --check` reports the
project layer path it resolved, and the run record carries the resolved project
id and that path, present or absent, beside the workspace id — so "this run had
no project" and "this run had a project the resolver got wrong" are different
readings after the fact.

### One precedence rule, not two

The most specific scope that declares a name wins it — `run` over `repo` over
`project` over `workspace` over `global` — and the most specific scope that
carries a directory mounts it, and no broader scope does. That is one rule
applied to two kinds of surface, not two rules: a name is a scalar, a directory
is a tree, and each resolves to exactly one holder.

`KUBECONFIG` names one file. A workspace `kube/`, a project `kube/` and a
repository `kube/` mean the repository's directory is mounted and named, and the
other two are not mounted at all: a path `KUBECONFIG` does not name cannot be a
second context set. Merging several files into one context set was rejected, because it makes
"which credential does this run hold" unanswerable from the layout — and the
run that needs two clusters can put both contexts in its own `kube/config`.

The environment name follows the same shape. The overlay's `env:` is a mapping
and holds each name once, so a broader layer's value is copied only when no
more specific layer declares that name — decided in scope order, not by a
per-level special case.

### Absence is silent

No project identity, no layer, no directory: the run starts, carries nothing and
says nothing. No preflight failure, no warning, no readback. Most projects need
no cluster, and special-casing the absence of an optional surface is how a run
learns to emit noise nobody reads.

`MULTICA_WORKSPACE_ID` stays fail-closed, and the difference is the surface, not
the strictness. The workspace is the axis the credential root is keyed by: a run
with no workspace could merge a layer another workspace owns, which is the leak
the sixth amendment removed, so its absence must stop the run. The project is an
optional layer beneath an identity that is already mandatory: its absence hands
the run nothing it did not already have, and there is no broader project for it
to be mistaken for.

### One ordered list

The order is written by hand today in four places: the path set the launcher
resolves (`layer_paths`); the `sbx` argument build in both directions, which
appends the files in order for `env create` and prepends them in reverse for
`env exec`; the service and binding collection that decides which layer
declares a proxy service; and the workspace environment pre-emission that must
skip a name a more specific layer declares. The sidecar loop is the same shape
again. Each is a place a level is added, each is easy to miss, and the fourth
level needed four coordinated edits.

They become one scope list — ordered, each entry carrying its key, its layer,
its sidecar and its three directories — walked in order. Those call sites read
the list; none of them spells the chain. That is the difference between a slice
and a patch: a fifth level is an entry, not a fifth edit, and the merge order is
provable by reading one list instead of by finding every enumeration.

### Scaffolding and records

`bootstrap` creates `projects/` (0700) beside `workspaces/` and `credentials/`.
Given a workspace id — `--workspace <uuid>` or `MULTICA_WORKSPACE_ID` — it
scaffolds that workspace's layer and sidecar at 0600 and its three directories
at 0700; given a project id — `--project <uuid>` or `MULTICA_PROJECT_ID` — it
does the same for the project. Nothing that exists is overwritten, the same
rule the repository layout follows. `--check` reports every scope path it
resolved, so a mis-derived id is a line in the report rather than a run that
silently merged nothing.

The run record gains the resolved project id and the absolute path of the
project layer it resolved, present or absent.

### User stories

1. As the agent in a run whose checkout names no repository credential
   directory, I want the project's `KUBECONFIG` so that I can read my cluster
   without a checkout keying it.
2. As a project owner, I want the cluster, AWS config and gcloud config my
   project needs declared once for the project, so that I neither repeat them in
   every repository nor push them host-global.
3. As a workspace owner, I want my projects' facts to nest under the workspace,
   so that a fact common to two projects is declared at the level that holds
   both.
4. As the author of a credential layer, I want every scope to offer the same
   surfaces, so that moving a value from a repository to its project is moving
   a file, not relearning the layout.
5. As a host operator, I want a project layer that cannot mount, publish, run a
   host command or redirect the workdir, so that a new level never becomes a way
   around the isolation boundary.
6. As a run with both a project and a repository cluster, I want exactly the
   repository's mounted and named, so that "which credential does this run hold"
   is answered by the layout.
7. As a run in a project with no credential directory, I want to start normally
   and quietly, so that a project without a cluster is not a failure.
8. As a run of a project whose id the platform did not supply, I want the
   launcher to derive it from the ticket, so that the project scope works before
   the platform ships the variable.
9. As a chat run with no issue, I want to keep starting without a project scope,
   so that a missing chat metadata surface is a gap in coverage and not an
   outage.
10. As an operator diagnosing a typo'd project id, I want the resolved path in
    the run record and in `bootstrap --check`, so that the mismatch is visible
    instead of silent.
11. As an operator setting up a host, I want `bootstrap` to scaffold `projects/`
    and report every scope path it resolved, so that host setup and diagnosis
    stay one command.
12. As a maintainer adding a scope, I want one ordered list to extend, so that a
    new level is an entry rather than four edits I can half-finish.
13. As a maintainer, I want the merge order asserted at the process boundary, so
    that a wrong order fails a test instead of silently shadowing a value.
14. As a reader, I want `Project` to mean the platform's project and the
    repository key to be called `Repo key`, so that two different things are not
    spelled one way.

### What this amendment does not change

- **The mount kinds.** The workspace's and the project's directories join the
  read-only credential rows the run already has; no path outside the closed set
  is mounted, and the four task paths and the toolchain cache are untouched.
  One sentence of the sixth amendment changes with this: the workspace scope
  now carries its three directories, so "the workspace layer adds no mount" no
  longer holds for that amendment's workspace scope — the mount kinds and the
  two new sets of paths are all this amendment adds.
- **The lifetime unit.** One sandbox per run, a name used once,
  `MULTICA_PI_SBX_KEEP` and the orphan sweep's own rules are unchanged.
- **The sidecar schema.** A project sidecar is the same file with the same keys,
  read by the same launcher and registered on one sandbox for one run.
- **The global layer's vocabulary.** Built-in proxy services stay in
  `secrets:`/`bindings:` at whatever scope already declares them.
- **The egress rule, the image, the pin and the daemon.** Nothing here changes
  traffic, the image, the pin or Multica's own behaviour.
- **`AGENTS.md`'s operator-state section.** No repository setting is read or
  written by this amendment.

`GLOSSARY.md`, the README and `AGENTS.md`'s credential facts are inside this
ticket, unlike the sixth amendment, which left the glossary to its delivery
ticket. The rename has to land before the code speaks the new name: the
launcher's repository key has been called a project in three documents, and a
delivery ticket that adds a *real* project cannot be read against a glossary
that still calls the repository key one.

### Testing this amendment

The seams are the ones the repository already has and no new one is introduced:
the launcher's process boundary (the fake `sbx` and fake `multica` on `PATH`),
the filesystem layout of the layers, sidecars, run records and the overlay, and
a repository fixture. `tests/fake-sbx` already records every invocation, so the
merge order, the mount rows and the environment names are asserted without a
microVM; the fixture gains a temporary `XDG_CONFIG_HOME` holding a project layer
and its sidecar beside the workspace ones. `tests/fake-multica` answers
`issue get` with `identifier` alone today, so it gains the `project_id` the real
answer carries — without it the marker derivation cannot be asserted at all.

`tests/run.sh` asserts, over that fixture:

- a run whose project layer declares `CLOUDFLARE_ACCOUNT_ID` carries it in the
  generated overlay, and a run of another project id merges no such value;
- the files handed to `sbx` are the global, workspace, project and repository
  layers in that order followed by the overlay, for `env create` and for
  `env exec` alike; a scope whose file is absent is skipped without reordering
  the rest;
- the project identity resolves from `MULTICA_PROJECT_ID`, else from the marker
  issue's project through the `multica issue get` the launcher already makes,
  else not at all; a run with none exits 0, merges no project layer and records
  no project id, with no message on stderr;
- a run with a workspace `kube/` and nothing more specific carries that path in
  `KUBECONFIG` and mounts it read-only; a run whose workspace and project both
  carry one, and a run where all three carry one, carry and mount only the most
  specific; `AWS_CONFIG_FILE`, `AWS_SHARED_CREDENTIALS_FILE` and
  `CLOUDSDK_CONFIG` follow the same rule;
- `validate_layer` refuses the project layer for a lifecycle command, a port,
  flow-style `additionalWorkspaces`, a workdir redirect, a mount outside the
  closed set and a layer file inside the checkout, and admits the project's
  three credential directories read-only and nothing else;
- the sidecars are read in scope order and a repeated custom-service name
  resolves to the more specific scope; a project sidecar at any mode but 0600,
  or inside a checkout, is refused before the sandbox exists;
- the run record carries the resolved project id and the project layer path,
  present and absent;
- `bootstrap` creates `projects/` at 0700 and, for an id from `--project` or
  `MULTICA_PROJECT_ID`, the layer and sidecar at 0600 and the three directories
  at 0700; a repeat overwrites none of them; `--check` reports every resolved
  scope path, and with no id reports the directory and names the input it lacks.

No new seam is added: the four call sites the scope list replaces are exercised
through the same invocations that exercise them today, which is what makes the
refactor safe to land with the feature.

`shellcheck` over the CI file list and `tests/image.sh` are unchanged and stay
green.

### What only the host can confirm

A sandboxed lane can neither create a nested sandbox nor reach the host's `sbx`,
so this is the epic's one host ticket and never a lane's acceptance:

- **Stage 3, lane `host: general`** — `bootstrap` creating `workspaces/<id>/`
  and `projects/<id>/` and `--check` naming every resolved scope path; a real
  run on a project with `kube/` and no repository `kube/` holding a
  `KUBECONFIG` that `kubectl` reads; a run whose workspace carries the only
  `kube/` mounting and naming that one; a run with all three mounting and
  naming only the repository's; and a run with no project starting normally and
  recording none.

### Out of scope

- A project-scoped *sandbox lifetime*, or any scope below the run. Repositories
  stay one run, one microVM, one name used once.
- Multi-file credential merging, rejected above with its reason.
- A project level in the sandbox name or in the Docker labels.
- A chat metadata surface: the platform has none, so a chat run resolves no
  project until the upstream request lands.
- Any change to the proxy, to the sidecar schema, or to the closed set beyond
  the workspace's three directories and the project's three.
- Migrating a host's existing layers into the new project layout; nothing on
  this host is project-scoped today, so there is nothing to move.

### Upstream dependency

`MULTICA_PROJECT_ID` does not exist in the platform today: this epic records a
code search over `multica-ai/multica` with no hits, the variable is absent from
this run's environment, and the daemon's task marker carries `agent_id`,
`issue_id`, `chat_session_id` and `doc_id` — no project
(`server/internal/daemon/execenv/context.go`). The consequence stated above
follows: the project level is complete for ticket runs through derivation and
inert for chat runs until the platform supplies the id. The request is filed
from this epic's evidence as
[#12215](https://github.com/multica-ai/multica/issues/12215) — the variable in
the task environment, `project_id` in the marker, and the document entry for
each — and is cited beside the derivation rule above.

The platform issue is the only part of the slice this repository cannot close.
Nothing downstream waits on it: derivation from the marker covers every ticket
run today, so the launcher stage and its readbacks are complete without it, and
a chat run stays project-less until it lands — the documented consequence, not
a gap in this diff.

### Proposed breakdown (MIR-483)

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 1 | [MIR-484](https://multica.ai/miran248/issues/MIR-484) | — | This amendment, [ADR 0003](../adr/0003-docker-sandboxes-harness.md)'s revision 5, the glossary rename and credential-group edit, the README's layer list and credential table, and `AGENTS.md`'s credential facts; approved by its pull request merging into `MIR-483`. |
| 2 | [MIR-485](https://multica.ai/miran248/issues/MIR-485) | — | The launcher: one ordered scope list; the project layer, its sidecar and its three directories; the workspace's three directories; `MULTICA_PROJECT_ID` with marker derivation; the closed set's six paths; the sidecars in scope order; `bootstrap`'s workspace and project directories and `--check`'s scope report; the run record; the `tests/run.sh` cases over `tests/fake-sbx` and `tests/fake-multica`. |
| 3 | [MIR-486](https://multica.ai/miran248/issues/MIR-486) | — | Host lane `general`: the readbacks from real runs — `bootstrap` and `--check`, the project-only `KUBECONFIG` that `kubectl` reads, the workspace-only `kube/` that does the same, the repository winning when more than one scope carries one, and a project-less run starting normally. |
| 4 | [MIR-487](https://multica.ai/miran248/issues/MIR-487) | — | The release: the slice squashed to `main`, `MIR-483` deleted, the check green at the released head, and the host readbacks cited as observed. |

The stage barrier is the platform's; no child carries a manual blocker. The
release is the final stage and the host readback precedes it, because the
readback observes the slice at `MIR-483`'s head and the release then promotes
what was observed. The published set is final before this pull request leaves
`spec_progress`; nothing is created after the merge that approves it.

## Amendment — bootstrap declares the sbx settings a run never uses

integration: MIR-504; integration branch: MIR-504. Approved when this
amendment's pull request merges into `MIR-504`. Epic:
[MIR-504](https://multica.ai/miran248/issues/MIR-504). Decision:
[ADR 0003](../adr/0003-docker-sandboxes-harness.md), revision 6.

The host carries four `sbx` capabilities no Multica run reaches, and nothing
declares them off. Two of them are not idle capacity but working processes: the
model server is llmman — a 443 MB llama.cpp runtime under
`~/.local/share/llmman`, listening on `127.0.0.1` — and agent forwarding pushes
the host's SSH agent into every sandbox whether or not a run has a key to use.
A host browser and `sbx`'s own telemetry are the other two.

All four are config-directory state, so they are hand-applied and nothing
reports them. `sbx reset` deletes the config directory, which takes the four
values with it; a fresh host never had them. `bootstrap --check` calls that host
healthy — the egress rule is in place, the modes are right, the pin is set —
while `sbx` runs the model server and forwards the agent. That is the defect:
the host's state is the launcher's to declare, and it is currently the
operator's to remember.

### Declared host state, not advice

`bootstrap` asserts the four values and `--check` reports them; a mismatch is a
failed check, not a line an operator may read past. This is the stance the
egress rule and the file modes already take, and it is the reason the step
belongs in the launcher: `bootstrap` writes, `--check` reports, and a repeat run
writes nothing.

What makes the four worth declaring is that the evidence is not a preference but
the launcher's own surface. The `sbx` surface then was
`login`, `env create|exec`, `template load`, `secret`, `policy`, `ls`, `rm` and
`prune`; `sbx daemon start` appeared only inside an error hint and was never
invoked. (Amended in place by the twelfth amendment: the launcher now calls
`sbx daemon status --json` and starts a stopped daemon through the
OS-supervised path described there.) No `run` verb, no browser URL, no SSH verb and no
telemetry read appears anywhere in the launcher, and the `--model` in the test
suite is Pi's flag passed inside the sandbox, not `sbx run --model`. A run
reaches the model provider through the sandbox's egress proxy with a custom
secret, so llmman serves nothing a seat asks for. The four are therefore host
capacity that exists for a shape of use this workspace does not have — and
capacity nothing reaches is capacity nobody watches.

### The table

Four rows, one per setting. The declared value is what the host must carry; the
restart class is when the declared value becomes the daemon's behaviour.

| Setting | Declared value | Takes effect | Why a run does not need it |
| --- | --- | --- | --- |
| `model.server.enabled` | `false` | next daemon start | llmman serves `sbx run --model`; the launcher never calls `sbx run` |
| `browser.enabled` | `false` | immediately | no run opens a host browser URL; the seats are headless |
| `ssh.agentForwardingEnabled` | `false` | next daemon start | the mount set carries no SSH key and no agent socket |
| `telemetry.disabled` | `true` | next daemon start | no harness function reads sbx telemetry |

One table in the launcher, iterated: the key, its declared value and its restart
class are data, and the step walks the list. A fifth key is a row. Four
hand-written branches is how this becomes the second host entry point the owner
rejected — four chances to spell one key wrong, four places to edit when the
surface moves, and nothing a reader can consult to answer "what does this host
declare".

The one row whose cost is paid outside this repository is `telemetry.disabled`:
`sbx` stops sending its diagnostics to Docker, so an operator chasing a support
thread restores that row rather than discovering the change in a thread.

### The reader

The step reads each key with `sbx settings get <key>`, one call per key, and
compares that answer with the declared value. `sbx settings ls --json` is
rejected as the reader, with its reason: it is an array of every setting, and
the launcher's `json_string` helper answers with the first match in the file, so
an `ls`-based read answers all four keys with one setting's value. The check
would be green over a host running llmman and forwarding the agent — the defect
it exists to report, printed as `[ok]` four times.

One call per key is four invocations where one array read would do, and that is
the price of a reader whose answer is attributable to the key it was asked
about. A key the host cannot answer is a failure rather than a value: a `get`
that errors and a `get` that exits 0 with an empty answer both stop the step with
the key named, so a renamed setting fails here instead of being declared over
nothing, and no report line reads `is ;`.

### What enforcement means, and what it costs

Only a difference is written. The step compares the observed value with the
declared one and issues `sbx settings set` for that key alone, so the step is
idempotent: a repeat `bootstrap` writes nothing and never toggles a value back
and forth.

The cost is stated rather than hoped away. A deliberate re-enable is drift, and
the next `bootstrap` undoes it. An operator who wants a capability has two roads,
both ordinary: change the row in the launcher in a reviewed diff, which is how a
declaration moves; or run that sandbox on a host this bootstrap does not manage,
where the host's state is not this host's declaration. What is not available is
turning a capability on for one run and having `--check` accept it, because a
declaration a host may override is not a declaration.

The report-only alternative is rejected with the reason the enforcement is
chosen: a fresh host, and a host after `sbx reset`, would be debloated only until
someone remembers, and nothing remembers. That is the bug this closes. A step
whose output a person must act on is advice, and this report already asserts
every other host fact rather than printing it for a reader to act on.

### The restart rule

`model.server.enabled`, `ssh.agentForwardingEnabled` and `telemetry.disabled`
take effect at the next daemon start; `browser.enabled` immediately. No code path
runs `sbx daemon restart` — not the launcher's, not `bootstrap`'s, not a test's —
and the reason is the operation rather than the convenience: a restart kills
every live sandbox, and the host running `bootstrap` is the host running the
seats. Three sandboxes were live on this host when the slice was filed.

The step therefore reports the pending restart as a host step and the operator
picks the moment. One `[human]` line, printed when and only when this run wrote a
key of the restart class: which keys are waiting, that they apply at the next
daemon start, and that restarting kills every live sandbox. A repeat `bootstrap`
writes nothing and prints no line, because nothing is waiting on it. A `set` that
fails part-way through the table prints the line for the keys it had already
written before the step exits, so a failed run never hides the restart it
caused.

`--check` never fails on a pending restart, and the limit is written here because
it is the honest boundary of the check. `sbx settings get` reads the stored
state; the running daemon's values are not observable through it. A red check on
a host whose declared state is correct is exactly the signal `--check` exists to
keep — every other row of its report would become suspect — so a green `--check`
means the host's declared `sbx` state matches, and whether the running daemon has
picked it up is the operator's restart. The README says the same where the host
steps live, and `AGENTS.md` carries the trap.

### The report vocabulary

The four lines use tags `report` already emits, in table order, in the bootstrap
report beside the egress line:

- `[ok]` — the observed value already equals the declared one.
- `[added]` — this run wrote it.
- `[missing]` — under `--check`, the observed value differs: the line names the
  key, the observed value and `` `multica-pi-sbx bootstrap` ``, and sets the
  failing exit the other host checks share.

They print after the egress line and before the image-pin line, so the four sit
together under one grep next to every other host fact `bootstrap` owns: the
credential layout, the egress rule, the four settings, the pin. No line carries a
credential value — a declared value is `true` or `false`, and so is the observed
one.

### What stays closed

The four capabilities stay outside a run's surface. Nothing here adds `sbx run`
to the launcher, opens a host browser from a run, forwards an SSH agent or reads
`sbx` telemetry: the settings are declared off because nothing asks for them,
and declaring them is the alternative to growing a feature no seat uses.

No `justfile` and no second host entry point appears beside the launcher. A
recipe would sit outside `shellcheck` and outside `tests/run.sh`, where the fake
`sbx` is, so a renamed setting would pass the check and fail on a live host —
the opposite of what declaring host state buys. The fake `sbx` seam in
`tests/run.sh` is where a renamed key must fail, and a recipe outside it would
not.

### User stories

1. As a host operator, I want `bootstrap` to declare the `sbx` settings a run
   never uses, so that a fresh host is debloated without my remembering a
   hand-applied override.
2. As a host operator whose config directory `sbx reset` deleted, I want the next
   `bootstrap` to restore the declared state, so that a reset costs me no
   capability declaration I was not told about.
3. As an operator running `--check` before a run, I want a host running llmman or
   forwarding an agent to fail the check, so that the report answers "is this
   host as declared" rather than "has anyone touched anything".
4. As an operator who re-enabled the browser on purpose, I want the next
   `bootstrap` to undo it, so that the declaration cannot be silently overridden
   one host at a time.
5. As an operator who genuinely wants a capability, I want a reviewed row to be
   the way to get it, so that enabling it everywhere is a decision.
6. As an operator bootstrapping a busy host, I want the pending restart reported
   as my step, so that the launcher never kills the sandboxes my seats are using.
7. As an operator reading a green `--check`, I want its limit stated where I
   read it, so that I know the check answers for the stored state and the restart
   is mine.
8. As a maintainer, I want the four keys as one table, so that a fifth key is a
   row and not four branches.
9. As a maintainer, I want the fake `sbx` to record its `settings` calls, so that
   "a repeat run writes nothing" is an assertion rather than a reading of the
   source.
10. As a reader of the bootstrap report, I want the four lines beside the egress
    line under one grep, so that every host fact `bootstrap` owns is found in
    one place.

### What this amendment does not change

- **The egress rule.** One global `**` TCP allow, installed by the same
  `bootstrap` and reported by the same `--check`; the settings step sits beside
  it and changes nothing about it.
- **The mount set, the five scopes and the merge order.** No layer, sidecar or
  credential directory moves; no path is mounted or unmounted.
- **The image and the pin.** The image does not carry the launcher, so nothing
  is rebuilt or re-pinned.
- **The sandbox's lifetime and name.** One sandbox per run, a name used once,
  `MULTICA_PI_SBX_KEEP` and the orphan sweep's own rules are untouched.
- **The daemon's configuration beyond these four values.** This amendment
  declares four settings and reads them back; it changes no other `sbx`
  behaviour and observes no live daemon state.
- **`bootstrap`'s refusal to rewrite an operator file.** The settings are state
  `sbx` owns, reached through `sbx settings set`; no layer, sidecar or
  credential directory is written by this step.
- **`AGENTS.md`'s operator-state section.** Repository and project settings stay
  operator state a person applies and no run writes. The four here are host
  state the launcher's own `bootstrap` declares, which is the distinction the
  two sections exist to keep apart.

### Testing this amendment

The seams are the ones the repository already has: the launcher's process
boundary, where `tests/fake-sbx` answers every `sbx` invocation, and the
filesystem. No new seam is added — `tests/fake-sbx` gains a verb, not a level.

That verb is `settings`: `get <key>` answers with the value the fixture declares,
every `set` is appended to an invocation log, and the last set value is recorded,
so "wrote it once" and "wrote nothing" are different assertions over the same
files. The suite then asserts:

- a host whose four values already match prints four `ok` lines in table order
  and invokes no `settings set`;
- a host with one differing value prints `added` for that key alone, invokes
  exactly one `set`, and a second `bootstrap` invokes none;
- under `--check` a differing value prints `missing` naming the observed value
  and the bootstrap command, and the run exits 1; a matching host exits 0;
- the four lines sit between the egress line and the image-pin line, in table
  order;
- one `[human]` line follows a write to a restart-class key and names only the
  keys that were written; no line appears on a repeat run, and `--check` neither
  prints it nor fails on it;
- no bootstrap case hands `daemon restart` to `sbx`, proved from the fake's
  invocation log rather than by grepping the source.

`shellcheck` runs over the CI file list and no new shell file joins it: the
launcher stays the only linted shell that grows, and `tests/fake-sbx` was always
in the list. `tests/image.sh` is unchanged, because the image does not carry the
launcher.

### What only the host can confirm

A sandboxed lane can neither create a nested sandbox nor reach the host's `sbx`,
so this is the epic's host ticket and never a lane's acceptance:

- **Stage 3, lane `host: general`** — the four values read back with
  `sbx settings get` on this host; `bootstrap` and `bootstrap --check` at the
  head they ran against; the `[human]` pending-restart line observed on the run
  that writes a restart-class key, and the post-restart effect recorded if the
  operator has started the daemon by then; no listener for llmman on
  `127.0.0.1`; and a real run with forwarding off whose `origin` is an HTTPS URL
  and whose fetch and push both work — the observation the SSH row rests on,
  which is an argument from the mount set until it is read back.

### Out of scope

- Any `sbx` setting beyond the four. A fifth row is a decision with its own
  evidence, not this slice's.
- Observing the running daemon's live values. `settings get` reads the stored
  state; a live-value probe is not in this slice, and the restart rule states the
  limit instead of guessing at one.
- `sbx reset`'s behaviour. `bootstrap` restores the declared state after a reset;
  it does not prevent one.
- A `justfile`, a `host/` script or any second host entry point.
- Anything the launcher does with `sbx run`, a browser URL, an SSH socket or
  telemetry — none of them exist in a run, and this slice keeps it that way
  rather than growing a feature no seat uses.

### Proposed breakdown (MIR-504)

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 1 | [MIR-505](https://multica.ai/miran248/issues/MIR-505) | — | This amendment, [ADR 0003](../adr/0003-docker-sandboxes-harness.md)'s revision 6, the README's host-setup step and four-key table, `AGENTS.md`'s restart trap, and `docs/README.md`'s bootstrap entry; approved by its pull request merging into `MIR-504`. |
| 2 | [MIR-506](https://multica.ai/miran248/issues/MIR-506) | — | The launcher: the four settings as one table with their declared values and restart class, `sbx settings get` per key, `set` only on a difference, the `ok`/`added`/`missing` lines in table order, the single `[human]` pending-restart line, `--check`'s failing exit; `tests/fake-sbx`'s `settings` verb with its invocation log and last-set record, and the `tests/run.sh` cases. |
| 3 | [MIR-507](https://multica.ai/miran248/issues/MIR-507) | — | Host lane `general`: the four values read back on this host, `bootstrap` and `--check` output at the head they ran against, the pending-restart line observed, no llmman listener on `127.0.0.1`, and a real run with forwarding off that fetches and pushes over HTTPS. |
| 4 | [MIR-508](https://multica.ai/miran248/issues/MIR-508) | — | The release: `MIR-504` squashed to `main`, the integration branch deleted, the check green at the released head, and both delivery children cited with their merged pull requests. |

The stage barrier is the platform's; no child carries a manual blocker. The host
readback precedes the release because it observes the slice at `MIR-504`'s head
and the release then promotes what was observed.

There is no image child. The image does not carry the launcher, so a slice that
changes `bin/multica-pi-sbx` and its tests rebuilds and re-pins nothing; if the
readback finds the image must move, stage 3 records it and stage 4 carries it.
The published set is final before this pull request leaves `spec_progress`;
nothing is created after the merge that approves it.

## Amendment — the credential group is readable outside a sandbox

integration: MIR-523; integration branch: MIR-523. Approved when this
amendment's pull request merges into `MIR-523`. Epic:
[MIR-523](https://multica.ai/miran248/issues/MIR-523). Decision:
[ADR 0008](../adr/0008-the-credential-group-is-readable-outside-a-sandbox.md).

`general` is the only seat that runs outside a sandbox: it runs Dsh on the host
permanently, while `planner`, `implementer`, `reviewer` and `release` run Pi
inside a per-run Docker Sandbox. Every other seat's environment is composed from
the credential group — `global.yaml` → `workspaces/<MULTICA_WORKSPACE_ID>.yaml` →
`projects/<MULTICA_PROJECT_ID>.yaml` →
`credentials/<owner>/<repo>.yaml`, plus the read-only `kube/`, `aws/` and
`gcloud/` directories — and the launcher writes the resulting names into the run
overlay. Nothing exports that merge to a host process, and the launcher's verbs
(`image`, `bootstrap`, `gc`, the probes) all answer from the image pin or the host
layout; every other argv is a full sandbox run.

So the group exists on the host, is mode 0600, and is reachable only by finding
it. That is the defect this amendment closes: the host seat begins its work by
searching for state the launcher resolved ten seconds earlier for every other
seat. Two observations are the evidence. [MIR-509](https://multica.ai/miran248/issues/MIR-509)'s
readback spent several calls locating `sbx`'s own state under
`~/Library/Application Support/com.docker.sandboxes` before it could answer the
ticket. Run `01a25cc7` spent a long detour on Terraform Cloud — `dig`, `ping`,
traceroute, a Little Snitch hypothesis, "no proxy" — before abandoning it for the
GitHub API; that route exists inside a sandbox only because the egress proxy
substitutes `TF_TOKEN_APP_TERRAFORM_IO`, and from the host there is no such
proxy.

The destination is therefore "no more searching", not sandbox parity. Parity
would include the sealed network and the proxy-substituted credentials, which a
host process cannot have without becoming a sandbox. What the host seat gets is
the two surfaces the group already has — values and tool configuration paths —
through one resolver, with no second merge implementation and no second copy of
any secret.

### The readback verb

```
multica-pi-sbx env [--print] [--json|--export]
                   [--workspace <uuid>] [--project <uuid>] [--repo <owner>/<repo>]
                   [--role kube|aws|gcloud]
```

`env` prints the credential group resolved for one scope. It resolves that scope
with the launcher's own functions — `scope_reverse`, `scope_dirs`,
`credential_scope`, `origin_slug`'s normalization of `origin`, and
`normalize_repo_arg` for a `--repo` argument — not with a second merge beside
them, so the verb and a run cannot answer differently about the same host. It creates no
sandbox, reads no image pin and invokes no `sbx` verb, so it answers with the
daemon stopped and on a host that has never run a sandbox.

The scope it resolves is the scope a run of the same working directory would
resolve: `MULTICA_WORKSPACE_ID`, `MULTICA_PROJECT_ID` and the `origin` of the
current checkout, normalized by `origin_slug`. `--workspace`, `--project` and
`--repo` override the corresponding input, so a scope can be read from a
directory that is not the checkout it belongs to. The merge is the global layer's
`env:` block followed by the workspace, project and repository layers in that
order, most specific last, each name carried once at the most specific scope that
declares it; the run overlay is not part of the answer, because the verb asks
what a run would be given rather than what one run received.

**A missing scope is not a failure.** A workspace id, project id, checkout or
role directory that is absent contributes nothing to stdout, is named on stderr,
and exits 0. The verb is a reader, not a gate: a valid scope with no layer is an
ordinary answer, and a typo'd id stays `bootstrap --check`'s job, which reports
every scope path it resolved. A verb that refused would be run inside command
substitutions, where a refusal reads as "no names" and hides the typo anyway.

The three renderings are one resolution, and the grammar says which one applies:

- `--print` is the default rendering: one `NAME=VALUE` line per name,
  name-sorted, with a value as the layer declares it, and one
  `service <name> (proxied)` line per built-in service after them. It is what a
  person reads.
- `--json` is what the parity read compares: an object naming the resolved scope,
  one entry in `names` per name, each carrying its value and the credential scope
  that supplied it, and one entry in `services` per built-in service.
- `--export` prints `export NAME=<shell-quoted value>` for the names that carry a
  value, so `eval "$(multica-pi-sbx env --export)"` composes a shell without a
  second reader.

`--print` names the default and composes with a machine mode, so
`env --print --json` is `env --json`: the machine mode selects the rendering and
naming the default changes nothing. `--json` and `--export` are the two machine
modes and are mutually exclusive — one resolution, one rendering — so naming both
is refused with the usage line and a failing exit. Every read of the group, human
or machine, is therefore one invocation of one verb.

```json
{
  "scope": {
    "workspace": "<uuid>",
    "project": "<uuid or null>",
    "repo": "<owner>/<repo> or null"
  },
  "names": [
    { "name": "KUBECONFIG", "value": "<absolute path>", "scope": "repo", "proxied": false },
    { "name": "CLOUDFLARE_API_TOKEN", "value": "<declared placeholder>", "scope": "workspace", "proxied": true }
  ],
  "services": [
    { "service": "github", "scope": "repo", "proxied": true }
  ]
}
```

The four path names are the launcher's own: `KUBECONFIG`, `AWS_CONFIG_FILE`,
`AWS_SHARED_CREDENTIALS_FILE` and `CLOUDSDK_CONFIG`, each for the most specific
scope that carries its directory and for no other, exactly as the run overlay
emits them. `--role kube|aws|gcloud` narrows the answer to one role's names and
the scope that supplied its directory; it also suppresses the service list, which
belongs to no role. A role with no directory contributes nothing and is named on
stderr like any other absent scope.

**A proxied credential is reported, never resolved**, and it comes in two
classes because the host carries two different declarations.

- **A sidecar's name** appears in `names` with the `placeholder:` that entry
  declares and `"proxied": true`, because that placeholder is exactly what the
  sandbox holds. `--print` renders it `NAME=<placeholder>`.
- **A built-in service** appears in `services` by its service name, with the
  credential scope that declares it and `"proxied": true`. The layer `bootstrap`
  writes declares `secrets: github: command: …` and
  `bindings: github: apiKey: domains:` and no `env:`/`placeholder:` pair, and the
  sandbox's variable name and sentinel are the platform kit's; the readback
  invokes no `sbx` verb, so it cannot read them and does not invent them. It
  reports the service, which is what the layer does declare. `--print` writes one
  `service github (proxied)` line.

`--export` omits both classes, because a placeholder exported into a host shell is
a value that fails at the far end. The readback selects the entry's `host:`, its
`env:` name and its `placeholder:`: the extraction prints no other key, so a
`value:` or `command:` scalar never reaches its temporary and cannot be printed
on any flag or any error path. The host is selected only because every entry
carries one: an entry that declares no `env:` — host substitution only — must
still mark its service seen, or a broader sidecar's repeat of that name would be
reported as a variable the sandbox does not hold. That is a property of the code
rather than a promise in the document, and the suite asserts it, both as a
negative and over a more specific entry with no `env:`.

### The host wrapper

`bin/multica-dsh` is the Dsh runtime profile's command. `bootstrap` installs it
at `~/bin/multica-dsh`; the profile names that path, so the seat's harness is
reached through the wrapper and the wrapper is where the group is injected.

For each invocation the wrapper resolves the same scope as `env` — the shell's
`MULTICA_WORKSPACE_ID` and `MULTICA_PROJECT_ID`, and the `origin` of the working
directory, with no flags of its own — exports the `env:` values of the four
credential layers (global, workspace, project, repository) and the four path
names into the child environment, and `exec`s `~/bin/dsh` with every argument it
was given. `exec` is the whole of the propagation story: the wrapper
is replaced by the harness, so the harness's exit status and its signals are the
wrapper's, and a run started through it ends exactly as the harness ended. It
prints nothing and writes nothing — no record, no temp file, no log — because the
daemon's transcript is the harness's own.

Two rules bound what it exports:

- **A proxied credential is not exported**, not even as a placeholder, and a
  built-in service contributes nothing to the child environment. Inside a sandbox
  the placeholder is substituted by the proxy at the far end; on the host there is
  no proxy, so an exported placeholder is a token that authenticates nothing and
  is indistinguishable from a real one until the request fails. `env --print`
  reports the sidecar name or the service with `"proxied": true`, and the seat
  records the name and the scope that supplies it instead of carrying a value.
- **The four path names are exported for the roles that have a directory**, on
  the same most-specific-scope rule as the readback and the run overlay, so a
  repository `kube/` beneath a project `kube/` is neither exported nor reachable
  twice.

A missing scope does not stop the seat. Where `env` names it on stderr and exits
0, the wrapper names it on stderr and still execs the harness: the host seat
predates the credential layer, and a wrapper that refused to start would take the
workspace's triage and host lane offline over a layer it could not read. A
missing `~/bin/dsh` is the one refusal — one line on stderr naming the path and
the host's DSH install, which this amendment does not own, exit 1 — because a
harness that is not there must never look like a run that did nothing.

### `bootstrap` owns the install

`bootstrap` writes `~/bin/multica-dsh` from the directory the running launcher is
in, mode 0755, and only when the installed content differs. `--check` reports it
the way it reports every other layout fact: `[ok]` when the installed file
matches, `[missing]` naming the path and `` `multica-pi-sbx bootstrap` `` when it
is absent or stale, with the failing exit the other host checks share. A repeat
`bootstrap` writes nothing.

`bootstrap` owns it because the wrapper is host state by this repository's own
rule: `bootstrap` writes it, `--check` reports it, and a repeat run changes
nothing. It is also the half whose absence is silent — a profile naming a path
that does not exist fails to start a run, and nothing in a run's transcript says
which of the two files was missing.

The launcher's own install stays what it was, and the two differ for a reason
that is recorded rather than assumed. `~/bin/multica-pi-sbx` is the cutover step:
it is the file the profile names, replacing it changes every seat's harness, and
the operator keeps the previous path as the rollback half until the release
readback. A bootstrap that rewrote it would let a checkout on a branch become
every running seat's launcher. `~/bin/multica-dsh` is the other way round: it is
the profile's command for one seat, it is inert without a harness, and the version
of it that must be installed is the one that matches the launcher beside it — so
the launcher installs its own companion, and the operator's step is the profile
that names it.

Switching the runtime profile is therefore not bootstrap's, and it is not the
seat's either. It is the human lane's `host: human` step — `multica runtime
profile update <profile-id> --command-name "$HOME/bin/multica-dsh"` — because a
profile is Multica state, the same boundary the settings amendment drew between
the host layout and the platform, and the platform refuses the agent principal
that owns the runtime (exit 3, permission). The `general` seat records the
readback instead: `multica runtime profile list --output json` naming that path
on the Dsh profile, recorded on the ticket. `~/bin/dsh` stays where it is: it is
the harness the wrapper execs and the one-call rollback,
`--command-name "$HOME/bin/dsh"`.

### The seat text

The catalog's `general` role gains two lines, in the seat's own register, and they
are stated here because the catalog is a second repository and a second release:

> A resolved credential value never enters a comment, a file or a commit — report
> the name and the scope that supplied it.
> A name missing from your shell is answered by `multica-pi-sbx env --print`, not
> by opening `~/.config/multica-sbx`.

One prohibition and one pointer, because the wrapper already injects the values:
nothing needs explaining at run time, and a paragraph of explanation would be a
paragraph the seat has to re-read. Raw `sbx` state reads stay allowed for
`sbx`-lifecycle diagnosis — `sbx login` renewal, a daemon that will not answer, a
sandbox that will not go away — which is a different question from "which
credential does this scope carry".

### What this amendment does not change

- **A proxied credential's value never leaves its sidecar.** No consumer gains it:
  the readback prints a placeholder, the wrapper omits the name, and the run
  overlay still carries only the placeholder the proxy substitutes.
- **Every seat stays at `custom_env` zero.** The group on the host is the only
  source of truth for it; the platform's per-agent copy is rejected in
  [ADR 0008](../adr/0008-the-credential-group-is-readable-outside-a-sandbox.md),
  with the evidence.
- **The mount set, the five scopes, the merge order and the modes.** No layer,
  sidecar or credential directory moves, no path is mounted or unmounted, and no
  file the operator owns is rewritten.
- **The sandbox's isolation.** There is still no host `$HOME`, no SSH key, no
  `~/.config`, no host Docker socket and no ambient checkout inside a run.
- **The image and the pin.** The launcher and the wrapper are not in the image, so
  nothing is rebuilt or re-pinned.
- **`sbx`'s own lifecycle.** `sbx login` renewal, the daemon, the four declared
  settings and the keychain are untouched; the wrapper calls no `sbx` verb.
- **One implementation of the resolution.** The wrapper and the verb delegate the
  merge to the launcher's functions; there is no third resolver and no host entry
  point beside the two.

### User stories

1. As the host seat, I want the credential group a sandbox already receives, so
   that my work does not begin with a search for state the launcher resolved.
2. As the host seat, I want a name that is missing from my shell answered by one
   command, so that I report the gap instead of reading `~/.config/multica-sbx` by hand.
3. As the host seat, I want the four tool configuration paths exported, so that
   `kubectl`, `aws` and `gcloud` answer from the scope that owns them without
   flags.
4. As the host seat, I want a proxied credential marked rather than injected, so
   that I never spend a call on a placeholder that cannot authenticate.
5. As the host seat, I want the wrapper to be my profile's command and to end as
   my harness ends, so that the seat behaves as it always did, with the group.
6. As an operator, I want `bootstrap` to install the wrapper and `--check` to
   report it, so that the companion file is host state with a report rather than
   a step I remember.
7. As an operator, I want the profile switch left to me on the host, so that a
   bootstrap run never changes what harness a seat starts.
8. As an operator, I want `~/bin/dsh` kept as the one-call rollback, so that the
   wrapper is reversible without a rebuild.
9. As an operator, I want the readback to answer with the daemon stopped, so that
   a question about files does not depend on a service being up.
10. As a reviewer, I want one resolver behind two surfaces, so that the verb and
    the run cannot answer differently about the same host.
11. As a security owner, I want a sidecar's value unread rather than unprinted, so
    that no flag and no error path can leak it.
12. As a security owner, I want a missing scope to be silent on stdout, so that a
    script reading the verb cannot take a stderr note for a value.
13. As a reviewer, I want each name to carry the scope that supplied it, so that a
    surprising value is attributable before it is debugged.
14. As a maintainer, I want the wrapper to be the launcher's own companion, so
    that a profile path and its file cannot drift apart in different ways.
15. As a future maintainer, I want the three rejections recorded with their
    evidence, so that neither a second secret copy nor a host-attached sandbox is
    re-proposed from memory.

### Testing this amendment

The seams are the ones the repository already has: the launcher's process
boundary, where `tests/fake-sbx` answers every `sbx` invocation, and the
filesystem of a fixture `$HOME`. No new level is added; the suite gains cases
and, where the wrapper needs a harness, a fixture `~/bin/dsh` that records the
environment it received.

- The four path names appear for the most specific scope that carries a
  directory, and a scope with no directory contributes none of them.
- A value a fixture sidecar declares appears in no output: not in `--print`, not
  in `--json`, not in `--export`, and not in the stderr of a failing case. This
  is a negative assertion over a literal the fixture owns.
- A service the more specific sidecar declares with no `env:` is reported as no
  name, never as the variable a broader sidecar's repeat of the same name
  declares: the run registers the specific entry without `--env`, so the
  sandbox holds no such variable and the readback names none.
- `--json` names the credential scope that supplied each name, marks a sidecar
  name `"proxied": true` with its declared placeholder, and reports a built-in
  service in `services` by its service name; `--export` omits every proxied name
  and every service, and `--print --json` gives the same answer as `--json`.
- A missing workspace id, project id, checkout or role directory contributes
  nothing to stdout, is named on stderr and exits 0; `--role` narrows the answer
  to one role's names.
- `env` invokes no `sbx` verb at all — asserted from the fake's invocation log,
  not by reading the source — which is the same assertion that a stopped daemon
  is not the verb's problem.
- `multica-dsh` gives the child the layer names and the four path names, gives it
  no proxied credential of either class, and leaves the wrapper's status and
  signal equal to the child's: a harness exiting 3 and a harness killed by
  `SIGTERM` are two cases.
- `bootstrap` writes the wrapper when it is absent or differs, writes nothing on a
  repeat run, and `--check` reports `[ok]` for a match and `[missing]` for an
  absent or stale file with a failing exit.

`shellcheck` runs over the CI file list, which grows `bin/multica-dsh`: the second
shell file is the amendment's only new linted file. `tests/image.sh` is unchanged,
because the image does not carry the launcher.

### What only the host can confirm

A sandboxed lane cannot create a nested sandbox and cannot reach the host's `sbx`
or its `~/bin`, so this is the epic's host ticket and never a lane's acceptance:

- **Stage 7, lane `host: general`** — its first step is the install, because
  every check below observes the installed file: `~/bin/multica-pi-sbx` is
  replaced from the released head, the build it replaced is kept at its old path
  as the named rollback until the checks below pass, and the ticket records both
  paths. Then `bootstrap --check` reporting the wrapper at the released head;
  `env --print --json` against the names a sandboxed run of this epic recorded
  for the same scope — or, when no overlay of that run survives, against the
  run's record at `$XDG_STATE_HOME/sbx/runs/<sandbox>.json`, whose resolved
  `workspace_layer`, `project_layer` and `custom_services` are the baseline,
  recorded as a cross-check rather than as the parity claim; `env --print`
  answering with the daemon stopped; a general run started through the wrapper
  that exits as the harness exited, with one switch back to `~/bin/dsh` and
  forward again — both switches are the human lane's, and the seat records the
  readback — leaving the seat online; and one live call per credential role
  whose directory carries content at read time — `kubectl config
  current-context`, `aws sts get-caller-identity`, `gcloud config list` — with
  an empty directory recorded as "empty scope — no call, and none expected".

### Out of scope

- **Proxied credentials on the host.** A Terraform Cloud apply from the host seat
  is still not possible after this amendment, and the readback says so instead of
  handing over a token that cannot reach the service.
- **A sandbox with host access,** and any change to the closed mount set. The
  alternative is rejected in [ADR 0008](../adr/0008-the-credential-group-is-readable-outside-a-sandbox.md).
- **Multica's per-agent `custom_env`.** Every seat stays at zero.
- **`sbx`'s lifecycle.** `sbx login` renewal, daemon restarts and the four
  declared settings are unchanged and remain the host's and the human's.
- **The image.** The launcher is not in the image, so this slice rebuilds and
  re-pins nothing.
- **A third host entry point.** The wrapper is the Dsh profile's command and
  delegates the merge to the launcher; a `justfile`, a second script or a second
  resolver beside them is refused.

### Proposed breakdown (MIR-523)

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 1 | [MIR-524](https://multica.ai/miran248/issues/MIR-524) | — | This amendment, [ADR 0008](../adr/0008-the-credential-group-is-readable-outside-a-sandbox.md) and its index row, the two glossary terms, the README *Commands* and *Host setup* rows, `AGENTS.md`'s trap for the injected set, the catalog paragraph stated; approved by its pull request merging into `MIR-523`. |
| 2 | [MIR-525](https://multica.ai/miran248/issues/MIR-525) | — | The launcher's `env` verb: the three renderings and their grammar, the lenient scope rule, the two proxied classes (`names` and `services`), the four path names, and the suite's cases over `tests/fake-sbx`. |
| 3 | [MIR-526](https://multica.ai/miran248/issues/MIR-526) | — | `bin/multica-dsh`, `bootstrap`'s install and `--check` line, the CI `shellcheck` list, and the propagation and refusal cases. |
| 4 | [MIR-527](https://multica.ai/miran248/issues/MIR-527) | — | The two lines in the catalog's `general` role, and the catalog page that cites them. |
| 5 | [MIR-528](https://multica.ai/miran248/issues/MIR-528) | — | The sandbox release: `MIR-523` squashed to `main`, integration branch deleted, the check green at the released head, stages 2 and 3 cited. |
| 6 | [MIR-529](https://multica.ai/miran248/issues/MIR-529) | — | The catalog release: the catalog's `MIR-523` squashed to `main`, integration branch deleted, `just validate` green at the released head, stage 4 cited. |
| 7 | [MIR-530](https://multica.ai/miran248/issues/MIR-530) | — | The `host: general` drill: the wrapper reported by `--check`, the parity read, the daemon-stopped read, the run through the wrapper, the conditional live calls, archived on the ticket's timeline. |

The stage barrier is the platform's; no child carries a manual blocker. Stage 7
follows the releases because what it verifies is the installed wrapper, and the
install comes from the released head. It is a drill — platform evidence and no
diff — so it completes on its timeline, not on a merge. The published set is final
before this pull request leaves `spec_progress`; nothing is created after the
merge that approves it.

## Amendment — the launcher's `sbx` calls carry a durable temp root

integration: MIR-509; integration branch: MIR-509. Approved when this
amendment's pull request merges into `MIR-509`. Epic:
[MIR-509](https://multica.ai/miran248/issues/MIR-509), whose D1–D5 are the
decision this amendment states as the contract.

A `github` command credential stopped resolving on this host, so every `git push`
from every run failed with `could not read Username for 'https://github.com'`.
The token was not the fault. `sbx` builds the working directory it runs a
`command:` source in from the `$TMPDIR` of the process that resolves it, and
requires that directory to exist without ever creating it. On this host the
resolving process is the `sbx` daemon; the daemon was auto-started by an `sbx`
call made inside a Multica task, so it inherited that task's per-task `TMPDIR`;
the runtime deleted the directory when the task ended; and every resolve since
has failed on the missing path. Nothing in this repository writes that path —
the `github` source is the bare line `command: gh auth token` with no workdir,
and the launcher's only `sbx secret` write, `set-custom`, carries none either.
What the launcher owns is the environment it hands over with the call that can
start the daemon.

So the contract gains one host fact and one export: a durable temporary root
under the host's own state, created by `bootstrap`, reported by `--check`, and
exported as `TMPDIR` for every process the launcher runs `sbx` in. The half only
`sbx` can fix is recorded here as this repository's request upstream, and no
diff here attempts it.

### The durable temp root

One directory, `$XDG_STATE_HOME/sbx/tmp` (`~/.local/state/sbx/tmp` when
`XDG_STATE_HOME` is unset), mode 0700, existing across runs and removed by
nobody:

- **It is the launcher's own state root, one path below it.** `runs/`,
  `agents/` and `image.json` already live under `$XDG_STATE_HOME/sbx`; the root
  is `tmp/` beside them. That is host state this repository already owns, so the
  root inherits the state root's rules instead of adding a second host location.
- **It is outside every checkout and outside the mount set.** The mount set is
  closed and enumerates the agent dir, not `sbx/` whole, so `tmp/` reaches no
  sandbox and no sandbox can write it.
- **It is not the operating system's temporary directory.** `/tmp` is where a
  per-task `TMPDIR` lands and where an age-based cleaner prunes; the host's own
  state directory is neither. A directory a daemon must stat tomorrow cannot
  live in the one directory the platform rotates.
- **It is under `$HOME`, at the mode only its owner uses.** The `sbx` daemon is
  a host process running as the operator, so it must be able to enter the
  directory and read nothing else's: 0700 under the operator's own state is
  exactly that. A root outside `$HOME`, or one shared between users, would need
  a privilege the daemon does not have.

`bootstrap` creates it as part of the host layout and `--check` reports it, on
the terms the rest of the layout already uses: a repeat run writes nothing, and
`--check` reports `[ok]` for the directory at 0700, `[missing]` when it is
absent and `[fix]` with the observed mode when it is not 0700, with the failing
exit the layout's other checks share. A missing root is the same class of drift
as a missing credential file, not a run's accident.

A run does not create it. The launcher resolves the root and exports it as
`TMPDIR` for its own process before its first `sbx` call — the read-only
`sbx daemon status --json` probe the twelfth amendment records — and a run that
finds the root absent stops there, naming `multica-pi-sbx bootstrap`, before any
`sbx` verb runs. Exporting an absent directory, or falling back to the inherited
`TMPDIR`, would hand over the very path this amendment removes; a run that cannot name a durable root has nothing
better to hand a daemon. The export reaches no sandbox: the run overlay carries
the `MULTICA_*` allowlist and nothing else, so a sandbox's own temporary
directory stays the sandbox's.

The launcher's own scratch files stay run-scoped. `make_temp` creates them with
`mktemp "${TMPDIR:-/tmp}/multica-pi-sbx.XXXXXX"`, which after the export is the
durable root, and every exit path that already removes them still does — normal
exit, `INT`, `TERM` and `HUP`. The removal, not the location, is what keeps them
temporary, and a run killed outright leaves one behind exactly as it did under
`/tmp`. The `${TMPDIR:-/tmp}` fallback is dead once the export precedes the
first `mktemp`; a code path that reaches `mktemp` before the export is a defect,
and the suite asserts every scratch file lands under the root.

### What the trap was

`sbx`'s applied record for the failing sandbox declares the credential's
workdir as `fresh host temporary directory`, and a resolve failed with
`create credential command working directory: stat /tmp/multica-task-1200564979:
no such file or directory`. The daemon that resolved it had been started by an
`sbx` call from inside a Multica task and carried that task's `TMPDIR`; the
runtime deleted the task's directory when the task ended; the daemon kept the
path in its environment and stat'd it on every resolve from then on. The CLI
reproduces it outside any sandbox and any daemon — `TMPDIR=<missing directory>
sbx secret set-custom … --command 'printf probe'` fails at the identical step —
which is what makes it `sbx`'s mechanism rather than a state file this
repository can repair. The failure is immediate, not a refresh expiry: MIR-507's
sandbox was applied at `18:29:18Z` and its first resolve failed at
`18:29:18.748Z`. The full record is the epic's
([MIR-509](https://multica.ai/miran248/issues/MIR-509)).

### No daemon lifecycle in code

> **Superseded in part by the twelfth amendment.** The launcher now starts a
> stopped daemon through an OS-supervised path outside the run's lineage before
> its first `sbx` call (a macOS LaunchAgent or Linux `setsid` with the run
> environment scrubbed). A running daemon is still never stopped or
> restarted, and the reason stands unchanged.

No code path in this repository starts, stops or restarts the daemon — not the
launcher, not `bootstrap`, not a test — because a restart kills every live
sandbox on the host and the moment is the operator's. The consequence is stated
rather than left implicit: a daemon already running with a dead `$TMPDIR`, like
the v0.56.0 instance started from a task before this slice existed, keeps
failing every `github` resolve until the operator restarts it. This amendment
removes the trap for daemons started after it; it does not repair one already
carrying the dead path. `--check`'s green is the root's existence and mode, and
never a running daemon's environment.

The restart an operator takes by hand is taken with the root exported, because a
daemon started from a shell without it inherits that shell's `TMPDIR` — the same
trap by another door. The launch that follows the restart is then the launcher's
ordinary one; nothing else about the restart changes.

### The upstream request

Recorded as this repository's position, because the defect is `sbx`'s and no
diff here reaches it:

> `sbx` resolves a `command:` credential source in a working directory derived
> from the resolving process's `os.TempDir()`, and a `stat` of that path decides
> resolution. The credential command's working directory should not be the
> resolver's inherited temporary directory, and a directory it needs should be
> created rather than stat'd and failed. Until it is, a daemon that inherited a
> directory which has since been deleted fails every request for that service —
> permanently, until it is restarted or given a directory that outlives its
> task.

This repository does not implement it. `sbx`'s resolution lives in a published
image and a host binary, neither of which a diff here reaches, and a wrapper or
a second resolver around it is refused: the launcher's part is the environment
it hands over, and the rest is answered where the code is. The reproduction
that proves it outside a sandbox is the epic's, and so is the request's fuller
statement.

### The verification rule

The readback is against the released launcher, so it follows the release rather
than the delivery merge: the export lives in the binary the host installs, and
until that binary is installed the host has nothing new to observe. It is a
drill — platform evidence and no diff — on the `host: general` lane, because
only the host has `sbx`, the daemon and `~/bin`. It deletes every per-task
directory that predates the restart before it takes the push — the hand-made
`/tmp/multica-task-1200564979` included — because an empty directory standing in
for a deleted one proves nothing: the failure being read back is a path that
does not exist.

### What this amendment does not change

- **The four declared `sbx` settings.** `model.server.enabled`,
  `browser.enabled`, `ssh.agentForwardingEnabled` and `telemetry.disabled` keep
  their declared values, their report and their restart classes.
- **The credential-group contract.** The five layers, their sidecars, their
  modes, the built-in `github` source (`command: gh auth token`, no workdir),
  the per-run `set-custom` registration and the `env` readback are unchanged.
  This amendment writes no credential and moves no layer.
- **The mount set and the sandbox's isolation.** No path joins the closed set,
  and the root is reachable from neither direction.
- **A running daemon's lifecycle.** Its state directory, its daemon and its
  resolve path are untouched; the launcher never calls `daemon stop` or
  `daemon restart`. The twelfth amendment supersedes the no-start half: a
  stopped daemon is started through the OS-supervised path it records.
- **The image.** The launcher is not in the image, so nothing is rebuilt or
  re-pinned.
- **The launcher's install.** `~/bin/multica-pi-sbx` stays the operator's
  cutover step.

### User stories

1. As an operator, I want a run's push to keep working after the task that
   started the daemon is gone, so that a credential failure is never a mystery
   about a directory I never created.
2. As an operator, I want the root created and reported by `bootstrap`, so that
   host state I did not write is still host state I can see.
3. As an operator, I want a missing root to fail loudly with the command that
   fixes it, so that a run does not fall back to the directory that caused this.
4. As a reader of the contract, I want the trap written down once with its
   evidence, so that the next reader does not re-derive it from a daemon log.
5. As an `sbx` maintainer, I want the request recorded with a reproduction
   outside this harness, so that the fix is not attempted in a wrapper around
   it.
6. As a reviewer, I want no daemon lifecycle in the diff, so that a change that
   avoids one dead directory cannot kill every live sandbox.
7. As the verifier, I want the readback on the released head with the stand-ins
   deleted, so that a pass proves the trap is gone rather than hidden.
8. As a maintainer, I want the launcher's scratch files to keep disappearing, so
   that a durable root does not become a growing residue directory.

### Testing this amendment

The seam is the existing one: `tests/fake-sbx` on `PATH`, a fixture `$HOME` and
`$XDG_STATE_HOME`, and no Docker, no daemon and no sandbox. The suite gains
cases, not a level.

- Every `sbx` invocation the launcher makes carries the durable root as
  `TMPDIR` — the daemon status probe and any OS-supervised daemon start
  included — asserted from the fake's per-invocation environment record rather
  than from the source.
- A run with the root absent stops before any `sbx` verb runs, names
  `multica-pi-sbx bootstrap` and exits non-zero; the fake records no invocation.
- No run creates a per-task root and no run removes the durable root.
- `bootstrap` creates the root at 0700 once, a second run reports `[ok]` and
  writes nothing, and `--check` reports `[missing]` when it is gone and `[fix]`
  for another mode, with the failing exit the layout shares.
- The launcher's scratch files are created under the root and removed on normal
  exit and on `TERM`; the root itself survives both.
- The existing credential cases are unchanged, and the `github` layer line and
  the `set-custom` registration are byte-identical.

`shellcheck` runs over the CI file list, which this amendment does not grow: no
new shell file. `tests/image.sh` is unchanged, because the image does not carry
the launcher.

### What only the host can confirm

A sandboxed lane cannot restart the daemon, delete a host temp directory or
install the launcher, so this is the epic's host ticket and never a lane's
acceptance:

- **Stage 4, lane `host: general`** — the released launcher installed;
  `bootstrap --check` reporting the root `[ok]`; the daemon restarted by the
  operator under that root, with its cwd and environment recorded after the
  restart; every per-task directory predating the restart deleted, recorded;
  then one run started through the launcher and a `git push` taken from inside
  it, with the daemon log showing no `create credential command working
  directory` and no `failed to resolve dynamic credential … service=github`
  line between the restart and the push. A check that cannot run is recorded as
  a gap with its reason, never as a pass.

### Out of scope

- **How `sbx` resolves a credential.** Its workdir derivation, its state
  directory and its daemon are its own; the request above is the whole of this
  repository's part.
- **Daemon lifecycle for that amendment.** No stop or restart in the launcher,
  no scheduler or cron keeping one running, and no wrapper that restarts one on
  failure. The twelfth amendment supersedes the no-start half: a stopped daemon
  is ensured through the OS-supervised path it records, and a running one is
  still never stopped or restarted.
- **The proxied credential, the sidecars and the mount set.** The `github`
  source stays `command: gh auth token`; the closed mount set gains nothing; the
  per-run `set-custom` registration is unchanged.
- **The image.** The launcher is not in it, so this slice rebuilds and re-pins
  nothing.
- **A second resolver, or a sandbox with host access.** A run still reaches
  GitHub only through the proxy.

### Proposed breakdown (MIR-509)

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 1 | [MIR-532](https://multica.ai/miran248/issues/MIR-532) | — | This amendment and the sentence-level corrections it makes stale in `README.md`, `AGENTS.md` and `docs/README.md`; approved by its pull request merging into `MIR-509`. |
| 2 | [MIR-535](https://multica.ai/miran248/issues/MIR-535) | — | The launcher: the root resolved and exported before the first `sbx` call, the fail-closed run with no root, `bootstrap`'s creation and `--check`'s line, the scratch files under the root, and the suite's cases over `tests/fake-sbx`. |
| 3 | [MIR-533](https://multica.ai/miran248/issues/MIR-533) | — | The sandbox release: `MIR-509` squashed to `main`, the integration branch deleted, `tests/run.sh` and `shellcheck` green at the released head, stage 2 cited. |
| 4 | [MIR-534](https://multica.ai/miran248/issues/MIR-534) | — | The `host: general` drill: the released launcher installed, the daemon restarted under the root, the pre-restart per-task directories deleted, one push taken, the daemon log read, archived on the ticket's timeline. |

The stage barrier is the platform's; no child carries a manual blocker. Stage 4
follows the release because what it verifies is the installed launcher, and it
is a drill — platform evidence and no diff — so it completes on its timeline,
not on a merge. The published set is final before this pull request leaves
`spec_progress`; nothing is created after the merge that approves it.

## Amendment — the run's git identity is the account's

Directed by miran, 2026-12-12; approved when this amendment's pull request
merges. Decision: [ADR 0010](../adr/0010-the-run-commits-as-the-account.md).

On 2026-12-12 miran read the history of this repository and of the public
catalogue repository and found commits attributed to people who do not exist:
one squash on `main` carries `Co-authored-by: Multica Release
<release@multica.ai>` (a co-author GitHub renders as an unknown user), agent
branches carry a seat's name beside a made-up address, and `multica-sandbox`'s
carry `Planner <planner@multica.local>` and `planner
<agent@sbx-workdir-mir-478-…>`. A private repository's branches carried the seat
name and the sandbox hostname instead of the account, which is the same defect
in a repository this contract does not name. In `MIR-633` it failed a merge
outright:

```
Committer identity unknown
fatal: empty ident name (for <agent@sbx-workdir-mir-633-3204ae74….docker.internal>) not allowed
```

Nothing in the harness set a git identity. `sbx` guarantees a writable,
task-local `.git` — so `git config --worktree` *can* be written — and writes no
identity of its own; the daemon's own default is not applied in a sandbox. So
every run supplied one if it committed, and each run supplied whatever it
improvised: `Miran <miran@248.sh>`, `planner <planner@local>`,
`planner@multica.local`, the `agent@<sandbox hostname>` git falls back to, or
nothing, which refuses the commit. The identity is a property of the account,
not of the seat and not of the run, so it is resolved once, host-side, and
written before the agent starts.

### The contract

- **One resolver, the launcher.** `resolve_git_identity` sets `GIT_NAME` and
  `GIT_EMAIL` in this order: `SBX_GIT_NAME`/`SBX_GIT_EMAIL` (a run started by
  hand, and the tests), else the profile's `git_name`/`git_email`
  (`multica user profile get --output json`), else the host's global git config
  (`git config --global user.name` / `user.email`), else the profile's `name`
  and `email`, which always exist.
- **One writer, the entrypoint.** The launcher emits `SBX_GIT_NAME` and
  `SBX_GIT_EMAIL` into the run overlay; `image/entrypoint.sh` writes them with
  `git config --global user.name` / `user.email` in the sandbox and exports
  `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and
  `GIT_COMMITTER_EMAIL` from the same pair before it execs Pi (spec 0010). One
  place reads the account, one place writes both mechanisms, and a run reads
  neither.
- **Absence is not a refusal.** The run still starts with no identity emitted;
  the entrypoint says so on stderr. A launcher that refused here would take the
  whole harness offline over a field a project may not have set.
- **A run must not set an identity.** No `git config user.name`/`user.email`
  (global, local or `--worktree`), no `git -c user.*`, no `git commit
  --author`. A worktree value would override the global one this amendment
  writes, which is exactly how the defect returns. `AGENTS.md` states it as a
  trap; the entrypoint's value is the run's identity for every commit it makes.

### Non-goals

- **The daemon's own commits.** A `local_directory` run commits through the
  daemon, outside this launcher; this amendment does not reach it.
- **Rewriting history.** The trailers already on `main` are a co-author line,
  not authorship, and rewriting a released branch is worse than the record.
- **The workspace setting.** `co_authored_by_enabled` is the platform's; this
  resolver leaves it alone.

### The check

`tests/run.sh` (`case_git_identity`) pins the four precedence steps and the
absent case against a fixture host `~/.gitconfig` and a fake `multica user
profile get`; `tests/image.sh` drives the real entrypoint and asserts the
written `user.name`/`user.email`, the four exported values, and that an absent
identity writes neither and says so. Its regression commits through
`git -c user.*` and asserts the resolved author and committer, failing when the
exports are removed (spec 0010).

Amended in place by [spec 0010](0010-the-run-identity-beats-config-overrides.md)
([MIR-860](https://multica.ai/miran248/issues/MIR-860)): the entrypoint exports
the four standard Git identity variables before it execs Pi, so the account's
pair outranks a `git -c user.*` or worktree config override, and keeps the
global config write as the fallback. The resolver, the precedence and the
`SBX_GIT_*` names above are unchanged.

## Amendment — the shared sandboxd outlives every run

Twelfth amendment, from [MIR-982](https://multica.ai/miran248/issues/MIR-982),
where [ADR 0003](../adr/0003-docker-sandboxes-harness.md) revision 10 records
the decision and its rejected alternatives. Approved when this amendment's
pull request merges. It supersedes the tenth amendment's no-start clause.

`multica-pi-sbx` shares one host `sandboxd` across runs, but when `sandboxd` was
not already running, `sbx` auto-started it inside the current run's process
tree. Multica's daemon cleanup then SIGTERMs the run's leftover processes on
exit, killing the shared `sandboxd`, and every concurrent run fails with
`dial unix .../sandboxd/sandboxd.sock: connect: no such file or directory` and
`pi RPC exited before agent_settled`. On 2026-12-27 the long-running `sandboxd`
stopped at 20:32:25 local and every later run auto-started it under its own
tree; the runtime cleanup log matched `sandboxd`'s SIGTERM to the millisecond.

### The ensure

One ensure runs before the first `sbx` call of every launcher command that calls
`sbx` — a normal run, `gc`, `image build/load/verify` and write-mode
`bootstrap`. `bootstrap --check` is read-only and never starts, stops or
restarts the daemon.

- **The probe is `sbx daemon status --json` alone.** It parses the `status`
  field; any error, empty answer or other status is a fail-closed error, never
  a fallback to `sbx ls` or `sbx settings`, which can start a stopped daemon.
  `sbx ls` stays only for the login check and sandbox listing after a verified
  running daemon.
- **A stopped daemon is started only outside the run's lineage.** On Linux:
  `setsid env -i HOME=<home> TMPDIR=<durable root> PATH=<path> [XDG_*=<value>]
  sbx daemon start --detach </dev/null >/dev/null 2>&1`, carrying only the host
  allowlist `HOME`, the durable `TMPDIR` root, `XDG_*` when set and `PATH`, with
  no `MULTICA_*`, and failing closed when `setsid` is unavailable or the command
  fails. On macOS: kickstart the bootstrap-owned per-user LaunchAgent
  `com.miran.multica-pi-sbx.sandboxd` at
  `~/Library/LaunchAgents/com.miran.multica-pi-sbx.sandboxd.plist` (mode 0644,
  loaded in `gui/$(id -u)`), which runs `env -u MULTICA_RUN_SCOPE sbx daemon
  start` in the foreground with `WorkingDirectory` `HOME`, `RunAtLoad` and
  `KeepAlive` off, and `EnvironmentVariables` carrying `HOME`, the durable
  `TMPDIR` root, `XDG_*` when set and `PATH`, with no `MULTICA_*`. A transient
  per-start `launchctl submit` job is not used.
- **After a start it waits for running, bounded to 15 s at a 0.5 s poll.** Then
  it verifies ownership: resolve the `sandboxd` PID
  (`pgrep -u "$(id -u)" -x sandboxd`), compare `ps -o pgid= -p <pid>` with the
  launcher's own process group, and when `MULTICA_RUN_SCOPE` is set inspect
  `ps eww -p <pid>` for `MULTICA_RUN_SCOPE=<this run's value>`. An unreadable
  process or attribute fails closed.
- **A running daemon is never touched.** No ensuring command starts, stops,
  restarts, boots out or force-kickstarts a running out-of-scope daemon. A
  running daemon in this run's process group or carrying this run's
  `MULTICA_RUN_SCOPE` token, an unreadable status, or a failed or unavailable
  start exits 1 with a clear error before a sandbox is created, without stopping
  or restarting the daemon.
- **The durable `TMPDIR` reaches the probe and the start.** `require_tmp_root`
  runs before every `sbx` call, so the status probe and any OS-supervised start
  inherit the durable root rather than a per-task directory.

### What `bootstrap` owns

`bootstrap` installs and loads the macOS LaunchAgent: it writes the
deterministic plist only when its content differs, reports `ok`/`created`/
`fixed`, loads it with `launchctl bootstrap gui/$UID <plist>` only when
`launchctl print gui/$UID/<label>` shows it is not loaded, and never boots out or
reloads a loaded job. `bootstrap --check` reports the daemon and LaunchAgent
state read-only with `ok`/`missing`/`fix` and a failing exit for a missing,
differing or unloaded plist/job or a stopped daemon; it calls only the status
probe about the daemon, skips policy and settings reads when the daemon is
stopped, and keeps the layout, wrapper and pin reports. The macOS ensure fails
closed naming `multica-pi-sbx bootstrap` when the plist or loaded job is
missing, and never restarts a running daemon.

### What this amendment does not change

- **No `sbx daemon stop` or `restart`.** A running daemon is never stopped,
  restarted, booted out or force-kickstarted, and there is no `KeepAlive`
  supervision or transient `launchctl submit` job. The pending-restart rule for
  the three restart-class settings stands unchanged.
- **The tenth amendment's durable temp root.** The root, its creation by
  `bootstrap` and its export as `TMPDIR` for every `sbx` call are unchanged;
  the ensure's probe and start inherit it.
- **The mount set, credentials, overlay, image, pin, `env`, `--version`,
  `--probe`, `--list-models`, model discovery and Multica itself.** None of
  these changes; the `env` and pin-only probes still call no `sbx` verb.

### Testing this amendment

`tests/run.sh` covers the daemon lifecycle over `tests/fake-sbx` and inline
`launchctl`, `setsid`, `env`, `pgrep`, `ps` and `uname` fixtures, with no Docker
and no daemon:

- every ensuring path (`run`, `gc`, `image build/load/verify`, write-mode
  `bootstrap`) probes `sbx daemon status --json` first and starts a stopped
  daemon;
- Linux `setsid` start runs with a scrubbed host environment (host `HOME`,
  durable `TMPDIR`, `XDG_*` when set, `PATH`, no `MULTICA_*`), so a fake
  `MULTICA_TOKEN` is absent from the daemon-start environment;
- macOS LaunchAgent plist shape, load, kickstart, missing-job failure and
  `bootstrap --check` reporting;
- `bootstrap --check` with a stopped daemon calls only the status probe and
  skips policy/settings reads;
- a running out-of-scope daemon sees no start, stop, restart, bootout or
  force-kickstart;
- an in-scope process-group or token daemon is refused exit 1 before `sbx env
  create` or `sbx rm` and before `template load` or policy/settings reads;
- status probe failure, unavailable start and start failure exit 1 clear.

### Out of scope

- **Any daemon lifecycle beyond starting a stopped daemon.** No `stop`, no
  `restart`, no `KeepAlive`, no transient per-start job, no scheduler or wrapper
  restarting on failure.
- **`sbx`'s own resolution and state.** Its state directory, daemon socket and
  credential resolution are untouched.
- **The image, mount set, credentials and Multica.** No image rebuild or
  re-pin, no mount-set or credential change, and no change outside this
  repository.
