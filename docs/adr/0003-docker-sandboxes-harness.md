# 0003 — One Docker Sandbox per run, Pi inside, and the `msbx` box retired

Status: accepted. Revision 2 (2026-12-01) renamed the launcher's command to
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
2. **The mount set is closed, at identical absolute paths.** The task workdir,
   `MULTICA_TASK_CONFIG_ROOT`, the session dir and the agent dir are mounted
   read-write at the same absolute path inside the sandbox; the credential
   groups' `kube/`, `aws/` and `gcloud/` directories are mounted read-only.
   There is no host `$HOME`, no `~/.ssh`, no `~/.config`, no host Docker socket
   and no ambient checkout.
3. **The overlays merge global → per-repo → run.** Three `sbxenv.yaml` layers,
   passed in that order, with the later file overriding the earlier one
   (Compose `-f` semantics). The run layer is generated per run, outside every
   checkout, and carries the sandbox name, the mount set, the image pin and the
   run's environment.
4. **Credentials are grouped per repository and use the mechanism the protocol
   allows.** A global file, a per-repository file keyed by the normalized
   `origin`, and per-repository `kube/`, `aws/` and `gcloud/` directories.
   Proxy injection for bearer-header APIs (GitHub, Terraform Cloud, Cloudflare,
   wrangler); read-only directory mounts for tools that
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
   `multica` CLI, terraform, wrangler, hcloud, scw, kubectl, jq, ripgrep, Rust
   and pnpm. The run names the digest with `pullPolicy: never`; a moved tag is
   refused. There is no registry and no per-repository image.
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
- Everything a sandbox installs or builds dies with it, except the four mounted
  paths and the read-only credential directories. A stateful database must be
  outside; a throwaway one must be seedable from a fixture.
- `**` egress is broad. The host proxy still applies credential injection and
  sees HTTP(S); non-HTTP TCP is forwarded transparently. An organization policy
  can narrow it, but this repository does not rely on that to be safe.
- The in-image Multica CLI still hard-codes `127.0.0.1` for the daemon, so the
  image entrypoint keeps a loopback forwarder to `host.docker.internal`. The
  identical workdir path is what makes the daemon's reply path resolve.
- A project's toolchain comes from the image, not the host. A missing runtime
  is an image change for every project.
- Mount ownership over virtiofs is a property to measure, not assume: the
  delivery records the host UID, the sandbox UID and the owner of a file
  written through the workdir on macOS and Linux before the release.
- The freeze latches once this spec merges and any child is in a started
  status. A real change after that is a new epic; the affected acceptance is
  recorded as superseded and cited.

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
  `sbx-<project>-<ticket>-<run8>`, and the state and config paths. `sbx login`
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
