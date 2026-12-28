# 0003 — One Docker Sandbox per run, Pi inside, and the `msbx` box retired

Status: accepted. Revision 10 (2026-12-28) keeps the shared `sandboxd` outside
run cleanup: every launcher command that calls `sbx` runs one ensure before its
first `sbx` call, probes `sbx daemon status --json`, starts a stopped daemon
only through an OS-supervised path outside the run's lineage (a bootstrap-owned
macOS LaunchAgent or Linux `setsid` with the run environment scrubbed), and
never stops, restarts, boots out or force-kickstarts a running daemon, as
"Daemon-supervision revision" records. It rides
[MIR-982](https://multica.ai/miran248/issues/MIR-982) and the contract is spec
0003's twelfth amendment. Revision 9 (2026-12-13) makes the run's stdin and stdout the
agent's alone and requires a pre-agent step's effect to be read back, as
"Run-input revision" records. It rides
[MIR-677](https://multica.ai/miran248/issues/MIR-677) and the contract is
[spec 0009](../specs/0009-the-run-keeps-its-input.md). Revision 8 (2026-12-13)
places a run's session, preflight and toolchain install in its checkout, and
makes the toolchain fallback the launcher's per-run write rather than the
image's, as "Run-root revision" records. It rides
[MIR-650](https://multica.ai/miran248/issues/MIR-650) and the contract is
[spec 0008](../specs/0008-the-run-starts-in-its-checkout.md).
Revision 7 (2026-12-09) makes the image tag the repository
version release-please owns — `sbx-pi:<version>` read from a committed file, with
`next_image_tag`'s counter deleted — and requires every declared pin to be
asserted at build time, as "Version revision" records. It rides
[MIR-511](https://multica.ai/miran248/issues/MIR-511) and the contract is
[spec 0007](../specs/0007-the-image-version-story.md). Revision 6
(2026-12-09) makes the sbx settings a run never
uses host state `bootstrap` declares: four settings, each with a declared value
and a restart class, read one key at a time, written only on a difference — as
"Host state revision" records. It rides
[MIR-504](https://multica.ai/miran248/issues/MIR-504) and the contract is spec
0003's eighth amendment. Revision 5 (2026-12-07) makes the config surface five
scopes with one surface set: the project layer joins the chain, the workspace
and project scopes gain the credential directories the repository always had,
and the order becomes one list, as "Scope revision" records. It rides
[MIR-483](https://multica.ai/miran248/issues/MIR-483) and the contract is spec
0003's seventh amendment. Revision 4 (2026-12-07) scopes credentials by workspace: a
fourth overlay layer keyed by `MULTICA_WORKSPACE_ID`, a mode-0600 sidecar
beside a scoped layer that declares its custom proxy services, and one
registration per run removed with it, as "Credential revision" records. It
rides [MIR-477](https://multica.ai/miran248/issues/MIR-477) and the contract is
spec 0003's sixth amendment. Revision 3 (2026-12-05) moves the toolchains out
of the image into a per-run install from a host cache: decision 2 gains that
cache as the one added read-write mount and decision 8 stops claiming Rust and
pnpm, as "Toolchain revision" records. It rides [MIR-409](https://multica.ai/miran248/issues/MIR-409)
and the contract is [spec 0005](../specs/0005-declared-toolchains.md).
Revision 2 (2026-12-01) renamed the launcher's command to
`multica-pi-sbx` and moved the profile registration to the per-machine absolute
path; revision 1's launcher decision is recorded under "Launcher revision".
Epic: [MIR-332](https://multica.ai/miran248/issues/MIR-332); revision 2 rides
[MIR-340](https://multica.ai/miran248/issues/MIR-340) and is accepted when its
spec pull request merges into `spec/mir-340`.
Supersedes [ADR 0001](0001-per-epic-sandbox.md) and ADR 0002 wholesale.
MIR-270's acceptance is superseded; ADR 0002's record lives on the
`spec/mir-270` integration branch, which was never merged to `main`, and is
kept there as history. ADR 0002's surviving decisions — Pi as the harness, one
image for every repository, the persistent agent dir and the probe path — are
re-recorded here with **run** replacing **scope**.

## Context

Every task still executes its harness on the host: the harness and its runtime,
the host's filesystem, every agent config under one user, and every project's
values. The agent's prompt is ambient, a harness change is a host change, and
project separation is a convention, not a boundary.

[MIR-270](https://multica.ai/miran248/issues/MIR-270) moved the harness into a
per-run container but kept the `msbx` service box on the host: a block of 16
loopback ports per unit, an `msbx.test` resolver, per-scope Compose projects,
tunnels, leases, `gc`, a service env store and roughly ten thousand lines of
Rust around what is, for this workspace, a per-run isolation problem. Nothing
under `~/projects` or the daemon workspaces declares `.multica/compose.yaml`,
so the box half has no consumers, while `.multica/environments.toml` is already
the real way this workspace starts services.

Docker Sandboxes now provides what the move needs: a microVM per sandbox with a
private Docker daemon, a host-side credential-injecting proxy, an explicit
outbound network policy, host directories mounted at their identical absolute
paths, and a declarative `sbx env` path that automation can drive headlessly
(`sbx env create`, `sbx env exec`, `sbx rm`). One sandbox per run, with the
harness inside, is therefore the smallest unit that removes the host harness,
the host agent config, the host runtime and the shared project values without a
daemon change.

## Decision

**One Docker Sandbox per run, Pi inside, and a shell launcher as the runtime
profile's command.** The host keeps Docker, `sbx`, the launcher and the image;
it keeps no `msbx` box, resolver, port block, tunnel, lease, store or service
state.

1. **The harness is one sandbox per run.** The launcher runs
   `sbx env create`, then `sbx env exec -- pi "$@"`, then `sbx rm`. Pi and the
   in-image Multica CLI run inside; nothing runs the harness on the host. A
   sandbox belongs to a run, not to a ticket, a chat or an epic.
2. **The mount set is closed: four paths at their own absolute path, one at a
   fixed guest path.** The task workdir, `MULTICA_TASK_CONFIG_ROOT`, the session
   dir and the agent dir are mounted read-write at the same absolute path inside
   the sandbox; the credential groups' `kube/`, `aws/` and `gcloud/` directories
   are mounted read-only. The toolchain cache is the one added read-write path
   and the only entry whose guest path differs from its host path:
   `${XDG_CACHE_HOME:-$HOME/.cache}/sbx/asdf` on the host, mounted at
   `/var/lib/sbx/asdf`, shared by every run on that host. Fixed rather than
   mirrored because a toolchain records absolute paths inside its own tree —
   rustup's settings and the symlinks under a cargo home — so a mirrored path
   would differ on every host and an install would be reusable only on the host
   that made it. There is no host `$HOME`, no `~/.ssh`, no `~/.config`, no host
   Docker socket and no ambient checkout.
3. **The overlays merge global → workspace → project → repo → run.** Five
   `sbxenv.yaml` layers, passed in that order, with the later file overriding
   the earlier one (Compose `-f` semantics). The workspace layer is keyed by
   `MULTICA_WORKSPACE_ID`, the project layer by the run's project, and both are
   optional and may declare `env:` only. The run layer is generated per run,
   outside every checkout, and carries the sandbox name, the mount set, the
   image pin and the run's environment.
4. **Credentials are grouped per workspace, per project and per repository, and
   use the mechanism the protocol allows.** A global file, a workspace file
   keyed by `MULTICA_WORKSPACE_ID`, a project file keyed by the run's project, a
   per-repository file keyed by the normalized `origin`, and `kube/`, `aws/` and
   `gcloud/` directories at each of those three scopes. Every scoped group
   offers the same surfaces; the scoped levels differ in specificity, not
   capability.
   A custom proxy service is declared in a mode-0600 sidecar beside its scoped
   layer, which `sbx` never reads, and registered on one sandbox for the life of
   one run. Proxy injection for bearer-header APIs (GitHub, Terraform Cloud,
   Cloudflare, wrangler); read-only directory mounts for tools that
   sign requests or run exec plugins; environment variables for the rest. No
   value enters a checkout or the sandbox for a proxied credential.
5. **Egress is one global allow of `**` over TCP.** UDP and ICMP stay off.
   Curated allowlists are a later, case-by-case option; the host-side proxy and
   any organization policy still see and can narrow the traffic.
6. **Services and throwaway databases run inside the sandbox.** The sandbox's
   private Docker Engine and Compose start the project's services; a throwaway
   database is a service in the sandbox, seeded from a tiny fixture and dies
   with the run. A stateful database stays outside as a cluster or host
   Compose service, reached through `kubectl port-forward` or
   `host.docker.internal`. There is no dump store, no `seed.dump` and no
   promotion step.
7. **The optional `.multica/preflight` carries project setup.** When present,
   it runs inside the sandbox after create and before Pi, from the workdir;
   a non-zero exit fails the run before Pi starts. When it is absent the agent
   takes over. It runs no host command and gets the sandbox's own Docker,
   `sudo` and network.
8. **One image, built locally, loaded with `sbx template load`, pinned by
   digest.** The image extends the pinned
   `docker/sandbox-templates:shell-docker` template, because the non-root
   `agent` user with sudo and the in-sandbox Docker Engine exist only in the
   engine-enabled template variants; on top it carries Pi, the in-image
   `multica` CLI, terraform, wrangler, hcloud, scw, kubectl, jq, ripgrep, the
   pinned asdf manager and `just`. It carries no toolchain it owns: a run
   installs the `tool version` pairs its workdir's `.tool-versions` declares
   through asdf into the cache, and a repository that declares nothing keeps the
   base template's own Go, Node and Python. The run names the digest with
   `pullPolicy: never`; a moved tag is refused. There is no registry and no
   per-repository image.
9. **The launcher is `multica-pi-sbx`, a POSIX shell script.** It resolves the
   project, the ticket and the run, writes the run overlay, creates the
   sandbox, runs the preflight, execs Pi, removes the sandbox, propagates the
   exit status, answers `--probe`/`--list-models` without a project or a
   sandbox, and sweeps orphans. The runtime profile's `command_name` is the
   per-machine absolute path to it (`~/bin/multica-pi-sbx`), with
   `--runtime-type pi` and no fixed args.
10. **Probes answer from the image pin.** `--version`, `--probe` and
    `--list-models` read the pin and the build manifest; they create no
    project, no sandbox and no run record.
11. **The `msbx` box is deleted.** The Cargo workspace, cargo-dist, the
    Homebrew formula, the box, the resolver, the port block, tunnels, leases,
    `gc` and the service env store go. The release-automation epic has nothing
    left to ship.
12. **The cutover has one human host step.** `sbx login` is interactive; every
    other host step — installing `sbx`, allowing egress, storing credentials,
    building and loading the image, pinning it, registering the profile and
    binding the agents — is scriptable. The DSH profile and `~/bin/dsh` stay:
    [MIR-366](https://multica.ai/miran248/issues/MIR-366) pins `general` to the
    Dsh harness on the host permanently while the four delivery seats run Pi,
    so the pair is a standing harness, not a rollback that expires, and
    `1.6.0-11` stays recorded as the image rollback for those seats.

## Rejected alternatives

- **The host harness ([MIR-270](https://multica.ai/miran248/issues/MIR-270)
  D1).** Keeping Pi or DSH on the host keeps the ambient agent config, the host
  runtime and the shared project values. A wrapper can filter environment
  variables, but it cannot remove the host filesystem, the host agent config or
  the host install, and it does not isolate projects.
- **The `msbx` service box.** It allocates loopback ports, runs a resolver,
  generates Compose overrides, tunnels remote services, records leases and
  sweeps with `gc` for a manifest that no workspace repository declares. It
  protects against port collisions, not against model intent, and it is a
  second environment substrate beside `.multica/environments.toml`.
- **A run id from the task id's timestamp prefix.** `MULTICA_TASK_ID` is a
  UUIDv7, so its first eight hex are the millisecond it was minted: every task
  created in the same 65.536 s window would share a run key, and the second
  would refuse to start behind the first's live record. The run key is the
  id's random tail, the record and the overlay are keyed by the sandbox name,
  and an absent task id names a run only through `SBX_RUN` rather than a
  silent random suffix ([MIR-435](https://multica.ai/miran248/issues/MIR-435)).
- **Per-ticket sandboxes.** A sandbox is per run. A ticket's retries,
  follow-ups and stage moves are separate runs, and a sandbox that outlives its
  run keeps a microVM and its private daemon state alive between them. The
  agent dir, not the sandbox, is what persists across runs.
- **A Rust launcher and release pipeline.** A POSIX shell script is the whole
  launcher; cargo-dist and the Homebrew formula would ship a binary that has
  nothing left to do. The repository becomes a script, an image and a spec.
- **A host-global custom proxy secret.** `sbx` scopes a secret to the whole
  host or to one exact sandbox name, so an entry with no `--sandbox` is usable
  by a sandbox launched for any workspace on that host. That is the state this
  revision removes, not a scope to keep.
- **A `customSecrets:` block in the layer file, stripped before every `sbx`
  call.** `sbx` rejects an unknown key in an environment file, so the block
  would need a strip step at each call site — a step a later call site forgets —
  and it would put a host command where `sbx` reads configuration. The sidecar
  keeps the declaration out of every file `sbx` opens.
- **A workspace fact in each repository's layer.** Keying an account id by
  `origin` repeats a workspace fact per repository and shadows the workspace
  layer beneath it; specificity is not a substitute for scoping by the axis the
  fact belongs to.
- **A workspace-lifetime sandbox.** It would mount one workspace root into every
  concurrent run, so one run reads another's checkout, session transcript and
  task token, and six concurrent runs share one Docker daemon, one port space
  and one git index. The lifetime unit stays the run.
- **Per-repository images.** They multiply build, pin and rollback by
  repository and make the harness an image-per-repo concern. One image plus
  pinned toolchains is enough for v1; a toolbox catalog is deferred, not
  forgotten.
- **A plain Debian base.** It carries no in-sandbox Docker Engine, so the
  sandbox could run the harness but not the project's Compose services, and a
  project's preflight could not start its stack. The engine and the `agent`
  user with sudo come from the pinned engine-enabled template, whose digest is
  the base pin.
- **Proxy-only credentials.** Proxy injection works for a bearer header to a
  fixed host. It cannot sign an AWS SigV4 request, run a `gcloud` credential
  helper or answer a kubectl exec plugin. Those tools get a read-only directory
  mount; the model key and the remaining values are explicit environment.
- **A curated egress allowlist.** There is no list to curate from, and a
  per-repository allowlist is a new configuration surface with no consumer. The
  workspace allows `**` over TCP now and narrows case by case later; the proxy
  and organization policy still apply.
- **The per-run dump store.** There is no state worth promoting between runs
  and no consumer that wants a dump. Throwaway databases seed tiny fixtures per
  run; stateful databases live outside the sandbox; there is no `seed.dump`, no
  snapshot step and no promotion.

## Consequences

- A run needs `sbx` and a running local sandbox daemon. A stopped daemon or an
  expired `sbx login` fails the launch loudly; the launcher never falls back to
  a host harness.
- A microVM per run costs more than a container: boot time, disk and a private
  Docker daemon for every task. That is the price of the isolation boundary.
- Everything a sandbox installs or builds dies with it, except the five mounted
  paths and the read-only credential directories. A stateful database must be
  outside; a throwaway one must be seedable from a fixture.
- `**` egress is broad. The host proxy still applies credential injection and
  sees HTTP(S); non-HTTP TCP is forwarded transparently. An organization policy
  can narrow it, but this repository does not rely on that to be safe.
- The in-image Multica CLI still hard-codes `127.0.0.1` for the daemon, so the
  image entrypoint keeps a loopback forwarder to `host.docker.internal`. The
  identical workdir path is what makes the daemon's reply path resolve.
- A project's toolchain comes from the repository's own `.tool-versions`, not
  from the image and not from the host: a run installs the declared pairs into
  the cache before the agent starts, and a declaration it cannot satisfy fails
  the run naming the tool and the version. A moved pin is one repository's
  change. A shared cache means a run can write a toolchain another run later
  executes; the version assertion catches a wrong version, not a tampered
  binary.
- Mount ownership over virtiofs is a property to measure, not assume: the
  delivery records the host UID, the sandbox UID and the owner of a file
  written through the workdir on macOS and Linux before the release.
- The freeze latches once this spec merges and any child is in a started
  status. A real change after that is a new epic; the affected acceptance is
  recorded as superseded and cited.
- A run without `MULTICA_WORKSPACE_ID`, and a by-hand run without
  `--workspace`, fails loudly. That is the cost of removing the host-global
  fallback: a verb that used to answer with whatever the global layer held now
  refuses.
- A launcher killed with `SIGKILL` leaves a sandbox-scoped secret entry naming a
  sandbox that will never exist again. It is inert — the name is used once and
  nothing can address it — and the orphan sweep removes it with the record that
  names it, within one sweep interval.
- The host migration has an order: the workspace layer and its sidecar first,
  the global entry last, and only after the released launcher has proved per-run
  registration. Removing the global entry first breaks every run that still
  relies on it.

## Launcher revision

Revision 1 registered the launcher under its bare, unqualified command name.
That name read as a subcommand of Docker's `sbx` Sandboxes CLI, which the
launcher itself drives, and collided with any other `sbx-*` tool on the host.
The bare `command_name` also left the daemon resolving the command against its
own `PATH`, which does not carry `~/bin`. The rejected alternative and the
reasons are unchanged from revision 1; only the name moves.

Revision 2, from [MIR-340](https://multica.ai/miran248/issues/MIR-340):

- The command is `multica-pi-sbx`, the executable `bin/multica-pi-sbx`, and the
  host keeps one copy at `~/bin/multica-pi-sbx`.
- The profile's `command_name` is that absolute path. A fresh host uses the same
  value with `multica runtime profile create` and `--runtime-type pi`; an
  existing profile moves in one `multica runtime profile update <profile-id>
  --command-name "$HOME/bin/multica-pi-sbx"` call, keeping its id, type,
  enabled state, empty fixed args and the five agent bindings, so the seats
  stay online. `multica runtime profile set-path` is state of the CLI profile
  it runs against, not of the daemon's, so it is not the registration
  mechanism.
- The `sbx` name stays with the substrate: the `sbx` CLI and its subcommands,
  the `SBX_*` values that configure it, the sandbox name
  `sbx-<repo-key>-<ticket>-<run8>`, and the state and config paths. `sbx login`
  is unchanged and remains the one interactive host step. `SBX_PROJECT`,
  `SBX_TICKET` and `SBX_RUN` remain the launcher's contract inputs.
- The rollback is one `--command-name` call back to the previous launcher's
  path, which the release keeps in place as rollback material until the
  Planner's readback; after the readback the release is the rollback.

### Rejected alternative — keeping the bare `sbx-*` name

A bare `sbx-*` launcher name reads as part of Docker's `sbx` CLI, which is the
tool the launcher drives, and collides with any other `sbx-*` tool on the host.
Namespacing the command under `multica-pi-` says whose launcher it is and what
it drives, at the cost of one reinstall and one profile call.

## Toolchain revision

Revision 3, from [MIR-409](https://multica.ai/miran248/issues/MIR-409), where
[spec 0005](../specs/0005-declared-toolchains.md) carries the contract. It
changes decision 2's mount set and decision 8's contents list, and nothing else:
the overlay merge and its order, one sandbox per run, the preflight and its
place in the run, the probes, the digest pin, the credential delivery, the egress
rule and the orphan sweep are unchanged, and no argument changes meaning. It is a
real change after the freeze this ADR's own consequences latch, so a new epic
owns it.

**The cache.** The mount set gains one read-write path, and it is the one entry
not at its host path: `${XDG_CACHE_HOME:-$HOME/.cache}/sbx/asdf` on the host,
mounted at `/var/lib/sbx/asdf`, shared by every run on that host. Fixed rather
than mirrored because a toolchain records absolute paths inside its own tree —
rustup's settings and the symlinks under a cargo home — so an install made under
a mirrored path would be valid only on the host that made it. Shared because the
point is a second run starting without a download: a declared Rust version is
about 1.5 GB and a declared Node version about 230 MB, and one directory that
`rm -rf` reclaims. What that costs is stated rather than hidden: a run can write a
toolchain another run later executes.

**The image.** It carries the mechanism and no toolchain it owns: asdf pinned
with its sha256 in the manifest and a build assertion, `just` pinned the same
way, `PATH` beginning with the cache's `shims` directory, `ASDF_DATA_DIR` set to
the cache path, and a versionless `/home/agent/.tool-versions` naming `nodejs`,
`golang` and `python` as `system`. Rust, `rustup component add` and pnpm leave it
in every form, together with the Node, Rust and pnpm toolchain versions the
manifest used to pin. The Node, Go and Python versions stay asserted and labelled
because they are the base template's.

**The run.** After the sandbox exists and before the preflight and Pi, the
launcher reads `<workdir>/.tool-versions` on the host and, per `tool version`
pair, adds the plugin, installs under `flock` on a lock file inside the cache, and
asserts with `asdf where`. A failure uninstalls the pair, removes the sandbox and
exits naming the tool and the version, so asdf's silent "declared but no plugin ⇒
exit 0" is unreachable. A workdir with no `.tool-versions` costs one file test.
Installing a toolchain is the launcher's step, never the preflight's: a preflight
that needs a declared toolchain finds it already installed.

### Rejected alternative — a per-repository image or a toolbox catalog

Both multiply build, pin and rollback by repository to solve what one manager and
one shared cache solve once. The repository already rejected per-repository
images; a toolbox catalog would be the same multiplication with a registry in
front of it.

## Credential revision

Revision 4, from [MIR-477](https://multica.ai/miran248/issues/MIR-477), where
spec 0003's sixth amendment carries the contract. It changes decision 3's merge
order and decision 4's layer list, and adds the sidecar and the registration
handling; nothing else moves — one sandbox per run, the name and its single use,
the mount set, the preflight, the probes, the egress rule and the orphan sweep's
sandbox rules are unchanged.

**The axis.** A credential root belongs to an OS user, and one host's daemon
serves several workspaces. `sbx` scopes a secret to the host or to one exact
sandbox name, so a workspace's custom proxy secret held host-globally is
reachable from every sandbox on the machine. The layer a workspace fact belongs
in is a fourth one, keyed by `MULTICA_WORKSPACE_ID` and merged between the
global and the per-repository layers.

**The declaration.** A custom proxy service is declared in a mode-0600
`.secrets.yaml` sidecar beside its scoped layer: host, environment name,
optional header and format, one source (`command:`, `ref:` or `value:`), and a
placeholder mandatory whenever `env:` is set. The launcher alone reads it, and
writes the placeholder into the run overlay's `env:` before create.

**The registration.** One `set-custom --sandbox <name>` per declared entry,
after create and before the preflight; `secret rm --force` in the removal paths
the run already has — normal exit, a signal, and the sweep's orphan branch —
derived from the services the run record names. The sweep removes only what it
can attribute, never by pattern or by host.

**Identity.** A run without `MULTICA_WORKSPACE_ID`, or a by-hand verb without
`--workspace <uuid>`, is refused before the pin is read. The resolved layer path
is recorded in the run record and reported by `bootstrap --check`, so a
mistyped id is visible rather than silently merging nothing.

### Rejected alternative — one scope, chosen at launch

Keeping the host-global entry and narrowing it at launch was the obvious cheaper
move, and it is not available: the two scopes `sbx` offers are the whole host or
one sandbox name, and a launch-time narrowing would be a strip step at each call
site plus a host command in a file `sbx` opens. The sidecar and the workspace
layer put the scope where `sbx` already enforces it, at the cost of one more
file per scope and one more refusal path.

## Scope revision

Revision 5, from [MIR-483](https://multica.ai/miran248/issues/MIR-483), where
spec 0003's seventh amendment carries the contract. It changes decision 3's
merge order and decision 4's layer list, and states the parity rule; nothing
else moves — one sandbox per run, the name and its single use, the task mount set,
the preflight, the probes, the egress rule and the orphan sweep are unchanged.

**The missing axis.** The chain was global → workspace → repository, and the
level the platform groups work by — the project — was absent. A workspace holds
many projects and a project holds many repositories, but the workspace scope
shipped with a layer and a sidecar and no directories, so a workspace's cluster
config could not exist at all, and the credential directory was keyed by
`origin` alone, so a run with no `origin` had no `KUBECONFIG` at all. The project is a scope between the
workspace and the repository, keyed by `MULTICA_PROJECT_ID` and otherwise by the
marker issue's project.

**The parity rule.** The three scoped credential groups — workspace, project and
repository — carry the same surfaces: a layer file that declares `env:` only, a
`.secrets.yaml` sidecar and `kube/`, `aws/`, `gcloud/`. The scoped levels differ
in specificity, not capability — so a level is a level, and moving a value
between levels is moving a file, not relearning a layout. The workspace's and
the project's directories join the repository's in `validate_layer`'s closed
set, and `bootstrap` scaffolds both. The global layer and the generated run
overlay are not groups: the global layer is `sbx`'s own host layer with its
built-in `secrets:`/`bindings:` and no custom service, and the run overlay is
generated.

**One rule for precedence.** The most specific scope that declares a name wins
it; the most specific scope that carries a directory mounts it, and no broader
scope does. `KUBECONFIG` names one file, so merging several scopes' files into
one context set is rejected: it makes "which credential does this run hold"
unanswerable from the layout.

**Absence is silent; one identity still fails closed.** No project, no layer, no
directory: the run starts and says nothing. `MULTICA_WORKSPACE_ID` still stops a
run, because the workspace is the axis the credential root is keyed by and a
missing workspace could merge another's layer; the project is optional beneath
an identity that is already mandatory. The run record carries the resolved
project id beside the workspace id, so the two readings are distinguishable.

**The order becomes data.** The four hand-written enumerations become one
ordered scope list: the path set, the `sbx` argument build in both directions,
the service and binding collection, and the environment pre-emission. A further
scope is an entry.

### Rejected alternative — a project scope in the sandbox name

Naming the sandbox, or its Docker labels, by the platform project would put the
project in the identifier space and change the name's grammar for a fact the
record already carries. The name is `sbx-<repo-key>-<ticket>-<run8>`, and the
collision the glossary rename removes is exactly that placeholder: "project"
there has always meant the repository key, never the platform project. The run
record names the resolved platform project beside its workspace: one reader
wants it, one place to read it.

## Host state revision

Revision 6, from [MIR-504](https://multica.ai/miran248/issues/MIR-504), where
spec 0003's eighth amendment carries the contract. It adds one host-state step
and changes no decision's substance: one sandbox per run, the mount set, the
five scopes and their merge order, the egress rule, the image and the pin, the
preflight, the probes and the orphan sweep are unchanged.

**Four sbx capabilities no run reaches become declared state.** The model server
(llmman, serving `sbx run --model`), a host browser, SSH agent forwarding, and
`sbx`'s own telemetry. The launcher's whole `sbx` surface then was `login`,
`env create|exec`, `template load`, `secret`, `policy`, `ls`, `rm` and `prune`
— `sbx daemon start` appeared only in an error hint, never as an invocation
(revision 10 supersedes the no-start half: the launcher now calls `sbx daemon
status --json` and starts a stopped daemon through the OS-supervised path it
records) —
and no `run`, no browser URL, no SSH verb and no telemetry read exists in it.
Decision 12's list of host facts gains them: `bootstrap` now asserts four
settings and `--check` reports them, on the same terms as the egress rule and
the file modes — bootstrap writes, `--check` reports, a repeat run writes
nothing.

| Setting | Declared value | Takes effect |
| --- | --- | --- |
| `model.server.enabled` | `false` | next daemon start |
| `browser.enabled` | `false` | immediately |
| `ssh.agentForwardingEnabled` | `false` | next daemon start |
| `telemetry.disabled` | `true` | next daemon start |

**One table, one reader, one report.** The four keys, their values and their
restart class are data in the launcher, walked in order, so a fifth key is a row.
Each is read with `sbx settings get <key>` and compared with its declared value;
`set` is issued only for a difference, which is what makes the step idempotent.
The lines print in table order beside the egress line as `ok`, `added`, or —
under `--check` — `missing` with the observed value and the bootstrap command,
setting the failing exit the other host checks share.

**A restart is never a code path.** Three of the four take effect at the next
daemon start, and a restart kills every live sandbox on the host, so nothing in
the repository issues one. The step prints one `[human]` line when it wrote a
restart-class key and the operator picks the moment. `--check` stays green
through a pending restart, because `settings get` reads the stored state and the
running daemon is not observable through it: the check's promise is that the
host's declared state matches, and whether the daemon has picked it up is the
restart.

### Rejected alternative — a report-only step

Printing a drifted value for an operator to act on leaves a fresh host, and a
host after `sbx reset`, debloated only until someone remembers, which is the
defect the step exists to close. `sbx reset` deletes the config directory and
takes hand-applied values with it, so a report would be red exactly when nobody
is reading it. Enforcement is idempotent, so it never fights itself; a
deliberate re-enable is drift, undone at the next bootstrap, and an operator who
wants a capability changes the row in a reviewed diff or runs that sandbox on a
host this bootstrap does not manage.

### Rejected alternative — `sbx settings ls --json` as the reader

One call for four values is cheaper than four calls, and it is wrong:
`sbx settings ls --json` is an array of every setting, and the launcher's
`json_string` answers with the first match in the file. A reader built on it
would answer all four keys with one setting's value — a check that prints
`[ok]` four times over a host running the model server and forwarding the agent.
Four attributable answers are worth four invocations.

### Rejected alternative — a `justfile` step beside the launcher

A recipe would sit outside `shellcheck` and outside `tests/run.sh`, where the
fake `sbx` is, so a renamed setting would pass the check and fail on a live
host. The fake `sbx` seam is where a renamed key must fail, and it is the reason
the step lives in the launcher rather than beside it.

## Version revision

Revision 7, from [MIR-511](https://multica.ai/miran248/issues/MIR-511), where
[spec 0007](../specs/0007-the-image-version-story.md) carries the contract. It
changes what decision 8's image is *called* and what its manifest must prove,
and it changes nothing else: one sandbox per run, the mount set, the five
scopes, the egress rule, the preflight, the probes, the orphan sweep, the digest
pin and the engine-enabled base template all stand as written.

**The tag is the repository version.** Decision 8 keeps its pin — the run names
the digest, `pullPolicy: never`, no registry and no per-repository image — and
loses the tag that was a local count. `image build` reads
`.release-please-manifest.json` and tags `sbx-pi:<version>`, so the identity a
reader sees is one a checkout can regenerate: two hosts building the same commit
agree without comparing local docker state, a pin file or a previous build, and
the three inputs `next_image_tag` counted are gone with the function. The tag
names a commit, not a Pi version; the Pi version is the manifest's.

What the revision buys is a version the repository owns, and release-please
maintains it from the Conventional Commits `main` already carries: a release
pull request bumps `.release-please-manifest.json` and `CHANGELOG.md`, and its
merge writes the `v<version>` git tag and the GitHub release. The build reads the
committed file, never a ref, so a shallow or detached checkout tags the same as
the original. On this repository the promotion of an integration branch is one
squash, so that squash's type is the version's only lever — a harness-moving
promotion is `feat` or `fix`, and `chore(release)` ships nothing a user sees.

The cost is stated rather than hidden: a rebuild without a version bump reuses
the tag, and two digests can wear `sbx-pi:1.4.0`. Three things bound it and none
of them is discipline — the pin is a digest, so no run names the tag; a rebuild
that would change the pin is refused without `--force`, and a forced replacement
is written to the rollback file; and a tag now means a commit, which `git log`
answers.

**A declared pin is asserted, or it is not declared.** Decision 8's list of what
the image carries gains the rule that makes it checkable. Every key in
`image/manifest.json` falls in one of three classes, and each owes one thing: a
value the base template carries, pinned by the digest in `base` and asserted
against the base the build runs; an artifact the build downloads, pinned by an
https URL and a sha256 for each arch and asserted against the installed binary;
and a package a manager resolves, pinned by its registry tarball URL and sha256
and asserted against the installed package. `image check` refuses a key that is
incomplete for its class before Docker is involved, the Dockerfile's assertion
block proves each value, and `tests/image.sh` keeps one line per key so a key
added without its line fails the check. A key asserted by neither half is
deleted, not carried as a claim.

Two consequences are decisions, not details. `base_os` stops being a `LABEL` and
gains the comparison that makes it a claim about the base the digest names —
`/etc/os-release`'s `ID` and `VERSION_ID` joined against `$BASE_OS` — and if a
base reports a different value, the manifest is corrected to the base rather
than the base left unchecked. And a moved digest is re-asserted by *reading* the
new base: its engine, its Compose plugin, its OS and the toolchains it carries
are written into the manifest from what it reports, because a value copied
across a digest is a claim about a base nobody read. A template that cannot
carry what a sandbox needs is a finding on the ticket that moved it, not a
silent hold on the old digest.

**The build, the load and the pin stay a person's step.** Decision 12's
host-step list already says so; this revision adds only what that step owes. It
owes one readback — a live sandbox's toolchain table, diffed against the
manifest at the commit that was built — in the shape
[ADR 0006](0006-the-operator-state-record-lives-in-the-repository.md)
fixes, whose contract is [spec 0006](../specs/0006-operator-state.md): dated,
attributable, one record per read, and a record rather than a check. It lives on
the ticket that moved the pin, because that ticket survives the integration
branch, and it is not a file in the tree and not a row of `AGENTS.md`'s
operator-state table, which is `main`'s GitHub state.

**The contract for the retired box leaves the tree.** `docs/specs/0001-per-epic-sandbox.md`
contracts for `msbx up`, the loopback port block and `msbx dns` — machinery
decision 11 deleted. The decision to retire it is this ADR's and stays; the
contract goes, on ADR 0005's precedent on ADR 0004: a contract for machinery that
no longer exists is not a contract, and ADR 0001 stays in the directory as the
decision it was.

### Rejected alternative — a new ADR 0008 for the version

The decision changes decision 8's tag sentence and adds the assertion rule to
the image it describes. A second ADR would read well alone and would split one
authority in two: a reader asking what tag the build produces would have to
leave the image decision to find the answer, while decision 8 kept a sentence
the tree no longer obeys. Every harness revision since revision 3 sits in this
file for the same reason, and this one rides the same section shape.

### Rejected alternative — deriving the tag from a git ref

`git describe --tags` or `git tag --points-at HEAD` costs no new file and is the
obvious mechanism. It also makes the tag depend on how the checkout was made: a
shallow clone, a fork without tags, or a build from a tar has no tag to read, so
the same commit tags differently on different hosts — the defect the counter had,
in a different currency. A committed version file is the one input every
checkout carries identically.

### Rejected alternative — keeping the counter beside the version

`sbx-pi:<version>-<n>` would keep two builds of one version distinguishable and
would leave the derivation that cannot be reproduced. Two identities for one
image means every reader has to know which half to trust, and the half that is
reproducible is the version. A rebuild that deserves its own name is a commit
that says so, and release-please turns it into the next version.

## Run-root revision

Revision 8, from [MIR-650](https://multica.ai/miran248/issues/MIR-650), where
[spec 0008](../specs/0008-the-run-starts-in-its-checkout.md) carries the
contract. It changes where a run's steps are placed and who writes the toolchain
fallback, and nothing else: one sandbox per run, the closed mount set, the five
scopes, the egress rule, the preflight's place in the run, the probes, the
orphan sweep, the digest pin and the toolchain cache all stand as written.

**The steps are placed in the run root.** The run root is the workdir's own
checkout, the single checkout the workdir holds, or the workdir. The preflight
and the toolchain install are placed in it, and so is the session: decision 1's
`sbx env exec -- pi` gains `-w <run_root>`, because the shell opened at the run
overlay's `workspace:` and that field names the workdir. Decision 2's mount set
does not move — the workspace stays the workdir, because a checkout lands inside
it after `env create` and the overlay cannot name a path that does not exist yet
— so `-w` is the only carrier of the cwd, and it names a path inside a mount the
sandbox already carries at its identical absolute path.

**The declarations are the run's, and so is the fallback.** The install reads the
run root's `.tool-versions` and every checkout's under the workdir, and asserts
in each declaring directory that the version which would run is one the file
names. The image ships no `/home/agent/.tool-versions`: the launcher writes it
per run, and only for a run whose declaration set is empty, so `system` is the
answer where nothing is declared and is unreachable where a declaration exists.
The run record gains the two fields that make the result attributable, `run_root`
and `declarations`.

### Rejected alternative — a copy of the checkout's declaration at `$HOME`

Making the workdir print the repository's version is the tempting half of the
fix, and the copy is a second carrier: edit the checkout's file mid-run and the
copy is stale, and the readback then names a file the repository never wrote.
The launcher writes one declaration, the one it read, and nothing derived from it
survives the run.

### Rejected alternative — removing `system` outright

It closes the silent answer in one line and breaks a repository that declares
nothing, which spec 0005's fourth user story exists to keep working. The defect
is not that `system` exists; it is that a run that declares something could still
reach it. Moving the file's authorship to the launcher separates the two cases.

### Rejected alternative — selecting the root from the project's resources

`.multica/project/resources.json` names a project's repositories, is written by
the runtime, and is not a contract this repository can hold a change to. It also
answers the wrong question: it lists what the project holds, while the root is
which checkout this run already has. Counting the checkouts the workdir holds
reads the one fact the run owns.

## Run-input revision

Revision 9, from [MIR-677](https://multica.ai/miran248/issues/MIR-677), where
[spec 0009](../specs/0009-the-run-keeps-its-input.md) carries the contract. It
changes which step owns the run's streams, and what a preparation step owes when
it cannot do what it claims, and nothing else: one sandbox per run, the closed
mount set, the five scopes, the run root, the declaration set, the per-run
fallback's authorship, the egress rule, the probes, the orphan sweep, the digest
pin and the toolchain cache all stand as written.

**The run's streams belong to the agent.** Decision 2's exec is the only place
the run's stdin and stdout are opened. Every pre-agent step — the preflight, the
fallback's write, the toolchain install, its assertion — carries its own closed
stdin and sends its output to the launcher's stderr, because a daemon-started run
hands Pi its work over stdin and reads the run's stdout: a step that shares
either takes the run's first frame or writes into the stream the daemon parses.
The release that added the first such step in this shape stopped every
daemon-started run, so the rule is structural: the one function every pre-agent
step goes through owns it, and a step added later inherits it.

**A preparation step states its effect, or the run refuses.** The fallback file
is read back after it is written and compared with what the run intended; a step
that cannot do what it claims removes the sandbox and exits before Pi, naming the
step, the file it read and what it read. The idle watchdog is the daemon's last
resort, never the harness's diagnostic.

### Rejected alternative — a wrapper that buffers the run's stdin

Replaying the run's input from a buffer in front of Pi would make the run start
while hiding the defect: a second reader of the stream, a delay before the first
turn, and no step left to name when the next frame goes missing. The stream is
the agent's, and a step that needs one takes its own.

### Rejected alternative — a watchdog in the launcher

By the time Pi is waiting, the launcher has exec'd and holds no stream. The only
process that can see the silence is the daemon, whose idle watchdog is the
platform's; a harness that killed its own exec would be a second, disagreeing
timeout.

## Daemon-supervision revision

Revision 10, from [MIR-982](https://multica.ai/miran248/issues/MIR-982), where
spec 0003's twelfth amendment carries the contract. It supersedes the tenth
amendment's no-start clause and changes the launcher's shared-daemon lifecycle
and `bootstrap`'s LaunchAgent ownership; the mount set, credentials, overlay,
image, pin, probes, `env` readback and the running daemon's settings-restart
rule stand as written.

**One ensure before the first `sbx` call.** A normal run, `gc`, `image
build/load/verify` and write-mode `bootstrap` all ensure the shared `sandboxd`
is running outside the run's process tree before their first `sbx` call. A
`running` out-of-scope daemon is never stopped, restarted, booted out or
force-kickstarted. `sbx daemon status --json` is the only liveness and readiness
probe; `sbx ls` stays only for the login check and sandbox listing after a
verified running daemon. `bootstrap --check` is read-only: it probes status
only, reports daemon and LaunchAgent state, and skips policy and settings reads
when the daemon is stopped.

**A stopped daemon is started only through the OS supervisor.** On Linux the
ensure runs `setsid env -i HOME=<home> TMPDIR=<durable root> PATH=<path>
[XDG_*=<value>] sbx daemon start --detach`, carrying only the host allowlist
`HOME`, the durable `TMPDIR` root, `XDG_*` when set and `PATH`, with no
`MULTICA_*`, and fails closed when `setsid` is unavailable or the command
fails. On macOS `bootstrap` owns a per-user LaunchAgent at
`~/Library/LaunchAgents/com.miran.multica-pi-sbx.sandboxd.plist` (label
`com.miran.multica-pi-sbx.sandboxd`, mode 0644, loaded in `gui/$(id -u)`) that
runs `env -u MULTICA_RUN_SCOPE sbx daemon start` in the foreground with
`WorkingDirectory` `HOME`, `RunAtLoad` and `KeepAlive` off, and
`EnvironmentVariables` carrying `HOME`, the durable `TMPDIR` root, `XDG_*` when
set and `PATH`, with no `MULTICA_*`. `bootstrap` writes the deterministic plist
only when its content differs, loads it with `launchctl bootstrap gui/$UID
<plist>` only when `launchctl print gui/$UID/<label>` shows it is not loaded,
and never boots out or reloads a loaded job. The ensure kickstarts the loaded
job only when status reports stopped and fails closed naming
`multica-pi-sbx bootstrap` when the plist or job is missing.

**Ownership is verified, or the command refuses.** After a start the ensure waits
up to 15 s at a 0.5 s poll for status to report `running`, then resolves the
`sandboxd` PID with `pgrep -u "$(id -u)" -x sandboxd`, compares `ps -o pgid= -p
<pid>` with the launcher's own process group, and when `MULTICA_RUN_SCOPE` is
set checks `ps eww -p <pid>` for `MULTICA_RUN_SCOPE=<this run's value>`. An
unreadable status or process attribute, an unavailable or failed start, or a
running daemon in this run's process group or carrying this run's token exits 1
with a clear error before a sandbox is created, without touching the running
daemon. `require_tmp_root` runs before every `sbx` call, so the probe and start
inherit the durable `TMPDIR`.

### Rejected alternative — a direct `sbx daemon start --detach` inside the run

Clearing the token is not enough: the process still forks inside the run's
lineage, which macOS's kqueue lineage tracker claims, so the daemon can still
die with the run that started it. The start path has to leave the run's lineage,
which is why launchd on macOS and `setsid` on Linux are required.

### Rejected alternative — a transient `launchctl submit` job per start

A transient job needs its own label and cleanup on every start, carries
keep-alive behavior, and leaves the host with no declared job `bootstrap --check`
can report. A bootstrap-owned LaunchAgent with `RunAtLoad` and `KeepAlive` off
starts nothing at login, restarts nothing after a stop or crash, and gives
`--check` one deterministic host state to verify.

### Rejected alternative — probing with `sbx ls` or `sbx settings`

Both calls can auto-start a stopped daemon inside the calling run, which is the
defect this revision closes. `sbx daemon status --json` is read-only and returns
the `status` field the ensure parses; `sbx ls` remains only for login and
sandbox listing after a verified running daemon.

### Rejected alternative — trusting a running daemon without an ownership check

A daemon can report `running` while still belonging to this run's process group
or carrying this run's `MULTICA_RUN_SCOPE` token; the runtime would then kill it
when the run exits and concurrent runs would lose the socket. Failing closed
before creating a sandbox names the problem while the fix is still cheap.

### Rejected alternative — stopping or restarting a running daemon on ensure

A restart kills every live sandbox on the host, and the running daemon may be
serving concurrent runs. The ensure starts only a stopped daemon and leaves a
running one alone; an in-scope daemon exits 1 instead of being stopped or
restarted. Three of the four declared settings still take effect only at the
next daemon start, so `bootstrap` keeps reporting the pending restart as the
operator's step.

### Rejected alternative — a manual host `sbx daemon start`

The reduced manual-start scope (grilling Q5) was withdrawn by the human on
2026-12-28. It leaves the `sbx ls` auto-start trap unless the probe is swapped,
and the accepted design keeps the read-only probe and adds the OS-supervised
start so a stopped daemon starts before any sandbox is created.
