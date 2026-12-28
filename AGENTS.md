# multica-sandbox

This file is the repository's memory of executable facts, traps and routes; agent behavior comes from the workspace agent contract.

- Knowledge index: [docs/README.md](docs/README.md)
- Vocabulary: [GLOSSARY.md](GLOSSARY.md); decisions: [docs/adr/](docs/adr/); approved specs: [docs/specs/](docs/specs/)
- Contract: [spec 0003](docs/specs/0003-docker-sandboxes-harness.md); decision: [ADR 0003](docs/adr/0003-docker-sandboxes-harness.md)
- Memory: [ADR 0005](docs/adr/0005-repository-docs-as-memory.md) — these
  documents are the only memory: this file for executable facts, traps and
  routes; `docs/adr/` for decisions; `docs/specs/` for contracts. Nothing is
  injected into a run's prompt from outside its repository.
- This repository owns the launcher, the image and the spec. A project's stack is declared in its own repository and started by its `.multica/preflight` inside the sandbox.
- Code discovery: `codegraph` is in the image — run `codegraph init -y` once in a checkout, then use `codegraph explore`, `query` or `context` against the index under `.codegraph/`.

## How to check a change

The check is `shellcheck` over the shell files this repository owns —
`bin/multica-pi-sbx`, `bin/multica-dsh`, `image/entrypoint.sh`, `tests/run.sh`,
`tests/image.sh`, `tests/fake-sbx`, `tests/fake-multica` and `tests/fake-docker`
— plus `tests/run.sh` and `tests/image.sh`. None of the three needs Docker, `sbx`
or a sandbox, so a change is verifiable wherever it is written. A new shell file
is unlinted until this list names it. `shellcheck` is this repository's own
declaration: it is `.tool-versions`' `shellcheck 0.10.0`, and a run installs it
before the agent starts, so a local check installs nothing. `tests/image.sh`
also parses the baseline agent settings with `jq`, which the base image
provides rather than this repository declaring it; a host outside the image
needs `jq` on PATH. There is no CI workflow to repeat the run
([ADR 0009](docs/adr/0009-the-repository-runs-no-ci.md)): the local run, on
the pin, is the check.
`bin/multica-pi-sbx --probe` and a real sandbox from the pinned image are the
delivery and release steps, not the check.

## Supported platform

`linux/arm64` is the supported platform for now. The pin is an arm64 image,
and an `image build` for `linux/amd64` on this host cannot finish: it fails
inside the pinned base image's GNU tar under amd64 emulation (`Function not
implemented`), while the same archive extracts there with Python's `tarfile`
and with an older `tar` — so the wall is the host's emulation, not the manifest
or the Dockerfile. Decision:
[MIR-455](https://multica.ai/miran248/issues/MIR-455), 2026-12-05.

- An image or ops ticket on this host needs one arm64 build and pin. It does
  not need a two-platform build, and must not claim one.
- A ticket that wants an amd64 build names the host or CI that can build it,
  and does not assume this host can.
- `image/manifest.json` keeps its amd64 pins and the Dockerfile its per-arch
  args; `validate_manifest` and `tests/image.sh` keep asserting them. Those
  entries are retained for a future x86_64 host or CI and are not
  build-verified here — they are an option, not a promise. Removing them is its
  own decision and ticket.

## The workdir a run is given

The launcher accepts a workdir anywhere under `$HOME`, including an in-place
`local_directory` checkout under `~/projects/<owner>/<repo>`; a path outside
`$HOME` is refused before any sandbox is created. The workdir stays bound
read-write at its identical absolute path (spec 0003's Workdir rule).

## The checkout a run is handed

The workdir's Git directory is inside the workdir: `<workdir>/.git` is a
directory, at the daemon's branch tip, with an index that reads clean. The usual
checkout does not exist when the sandbox starts — the lane's own
`multica repo checkout` creates it — so the launcher selects the daemon's
isolated mode for the run (`MULTICA_REPO_CHECKOUT_MODE=isolated`) and the daemon
creates a standalone clone with its Git directory inside the workdir. A checkout
that already exists at launch (a reused workdir, or a `local_directory` worktree)
is converted on the host and borrows the shared cache through one read-only
mount; the conversion records `multica.checkout-mode=isolated` so a later
`repo checkout` keeps it. Contract:
[spec 0003's fourth and fifth amendments](docs/specs/0003-docker-sandboxes-harness.md#amendment--the-run-selects-the-daemons-isolated-mode);
decision: [ADR 0007](docs/adr/0007-the-task-local-checkout.md).

- **Writable, all under the workdir**: the index, the objects a run makes, its
  refs, `FETCH_HEAD`, `.git/config`, and `.git/config.worktree` — the file
  `git config --worktree user.name` writes.
- **Readable only**: the cache's objects, its refs and its `config`, and only
  for a converted checkout; a selected-mode checkout mounts no cache. Nothing in
  this repository or a session may add a `readOnly: false` row for the cache, a
  `validate_layer` allowance, or a per-repository exception; that is the
  isolation this harness keeps.
- **Selected, never inherited**: the launcher skips any inherited
  `MULTICA_REPO_CHECKOUT_MODE` and emits exactly one `isolated` row. A run must
  not unset it: it is what makes `repo checkout` create a task-local checkout
  instead of a pointer into the cache. If it is missing, the boundary is back —
  report it on the ticket, do not clone around it.
- The preparation refuses a checkout it cannot make task-local and exits 1
  before any sandbox exists, naming the workdir, the path its `.git` points at
  and the cache root it resolved. The fix is on the host or the daemon's
  checkout, never a clone around the contract: report it on the ticket instead,
  with the message.
- A `.git` that is still a `gitdir:` pointer means the preparation did not run
  or refused. Do not delete the pointer, do not edit the cache, and do not run
  `git worktree prune` or `repair` against it.
- Git 2.20 is the floor for the host Git that converts a checkout
  (`extensions.worktreeConfig`); the pinned image carries 2.53.0 and this host's
  Git satisfies both, so no image or manifest change is involved in the
  contract.

## The git identity a run commits with

The launcher resolves it and the entrypoint writes it into git config and exports
it to the environment; a run never sets one (spec 0003's eleventh amendment,
[ADR 0010](docs/adr/0010-the-run-commits-as-the-account.md)).

- **Precedence**: `SBX_GIT_NAME`/`SBX_GIT_EMAIL` (a run by hand, and the tests),
  else `multica user profile get`'s `git_name`/`git_email`, else the host's
  global `git config user.name`/`user.email`, else the profile's `name`/`email`.
  `resolve_git_identity` in `bin/multica-pi-sbx` is the only resolver.
- **One writer**: the overlay carries `SBX_GIT_NAME`/`SBX_GIT_EMAIL`, and
  `image/entrypoint.sh` writes `git config --global user.name`/`user.email` in
  the sandbox and exports `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`,
  `GIT_COMMITTER_NAME` and `GIT_COMMITTER_EMAIL` from the same pair before Pi
  starts. No other file writes a git identity.
- **Absence starts the run**: no identity resolved emits nothing and the
  entrypoint says so on stderr. The launcher must not refuse over it.
- **Trap — a run that sets one reintroduces the defect.** `git config user.*` in
  any scope, `git -c user.*` and `git commit --author` are all forbidden: a
  `--worktree` or `-c` value overrides the global one, and that is how the
  history gained `planner <planner@local>`, `Multica Release
  <release@multica.ai>` and `agent@sbx-workdir-…` authors, and how `MIR-633`'s
  merge failed with `Committer identity unknown`.
- **The check**: `tests/run.sh`'s `case_git_identity` pins the four precedence
  steps and the absent case; `tests/image.sh` drives the real entrypoint and
  asserts the written rows, the four exported values, the absent case's stderr
  line, and its regression commits through `git -c user.*` asserting the
  resolved author and committer.

## The shell a run gets

Pi's built-in `bash` tool takes `command` and `timeout` — through 1.12.0 — and
starts a fresh shell at the session's working directory, so before this image a
run could only name a directory with a `cd` prefix: 87% of the sandboxed bash
calls recorded on this host start with one, and 33–37% cd to the directory the
shell was already in. The image ships one extension,
`image/agent/baseline/agent/extensions/bash-workdir/index.ts`, that registers
`bash` under the built-in name and adds one input, `workdir` — absolute, or
relative to the session working directory, defaulting to it. It delegates to
`createBashTool` with that directory, so the built-in result shape, renderers,
`PI_*` session environment and truncation are the built-in's: it reimplements no
renderer and no output handling, and it keeps `createBashToolDefinition`'s
description, output schema and constrained-sampling declaration.

- **`workdir` is per call, not session state.** A later call without it runs at
  the session working directory again, and a missing directory is the built-in's
  "Working directory does not exist" error, never a silent fall back.
- **No prompt text, by rule.** This extension does not set `promptGuidelines`
  and adds nothing to a run's system prompt. A rule there costs every run that
  context, and the one that was tried did not break the habit (154 of 187 calls
  before it, 8 of 13 after) while its per-call note ran on 7 of those 8. The
  built-in bash rules are exactly Pi's again; `tests/image.sh` asserts the
  override is absent, so a rule cannot creep back in without a failing check.
- **The rewrite is free; the one note is bounded.** A call that opens with
  `cd <plain-token> && <rest>` runs `<rest>` in that token's directory, resolved
  against the requested `workdir` or the session directory. The first such call
  in a process — once, then never again that run — gains one line naming the
  directory and the input: ~26 tokens in a run that showed the habit, nothing in
  a run that did not. Only that shape is rewritten: one unquoted, unexpanded
  token that resolves to an existing directory. A quote, a `$`, a glob, a `;` or
  a missing directory goes to the shell untouched, so bash's own error stands.
- **The seed owns the tree.** A digest change clears `agent/extensions` and
  re-copies the baseline, so a seat cannot keep an extension the image stopped
  shipping, and a second extension is a spec change plus a Dockerfile
  assertion — not a file dropped into an agent dir. `tests/image.sh` names the
  baseline file list whole; a change that adds, moves or retires a file there
  edits that list or fails `tests/image.sh`.
- **The host seat differs.** `dsh`'s bash tool takes `workdir` itself; this
  extension is what gives the sandboxed lanes the same lever.

## The credentials a run borrows

Five scopes, merged `global → workspace → project → repo → run`, all outside
every checkout: `~/.config/multica-sbx/global.yaml`, then
`~/.config/multica-sbx/workspaces/<MULTICA_WORKSPACE_ID>.yaml`, then
`~/.config/multica-sbx/projects/<MULTICA_PROJECT_ID>.yaml`, then the repository's file
keyed by the normalized `origin`, then the run's generated overlay. The three
scoped credential groups — workspace, project, repository — carry the same
surfaces: `env:`, a `.secrets.yaml` sidecar and `kube/`, `aws/`, `gcloud/`
directories, and they differ in specificity, not capability. The global layer
is `sbx`'s own host layer with its built-in services and no custom service; the
run overlay is generated. Every scoped layer declares `env:` only: no mount,
port, lifecycle, image or workdir redirect, all of which `validate_layer`
refuses before a sandbox exists. Contract:
[spec 0003's seventh amendment](docs/specs/0003-docker-sandboxes-harness.md#amendment--the-config-surface-is-five-scopes-with-one-surface-set);
decision: [ADR 0003](docs/adr/0003-docker-sandboxes-harness.md), revision 5.

- **The credential root is `${XDG_CONFIG_HOME:-$HOME/.config}/multica-sbx`, never
  `~/.config/sbx`.** Docker Sandboxes 0.57.0's sensitive-state mount guard
  rejects a mount source under `~/.config/sbx` with 403 unless
  `mounts.allowSensitiveState` is enabled; this harness keeps that setting at
  its secure default `false` and resolves every layer, sidecar, credential
  directory and rollback record under the new root. Never add a fallback to the
  old path.
- **A run without `MULTICA_WORKSPACE_ID` fails**, naming the variable, before
  the pin is read. A by-hand run passes `--workspace <uuid>`; no verb falls back
  to the host-global layer. Do not add a fallback to make one run start.
- **A run with no project does not fail.** The project layer is optional: no id,
  no layer, no directory, and the run starts carrying nothing and saying
  nothing. The two differ because the workspace is the axis the credential root
  is keyed by, and a missing one could merge another's layer; a project is an
  optional layer beneath an identity that is already mandatory. Never make a
  missing project a preflight failure.
- **The resolved paths are recorded, not inferred**: the run record names the
  workspace id, the resolved project id and the absolute layer paths it
  resolved, present or absent, and `bootstrap --check` reports every scope path
  it resolved. Read the record instead of guessing at a mistyped id.
- **A custom proxy service is declared in a sidecar**, `<layer>.secrets.yaml` at
  mode 0600 beside the layer whose scope owns it, and registered on one sandbox
  for the life of one run. It never goes into a layer file — `sbx` rejects an
  unknown key — and `placeholder:` is mandatory whenever `env:` is set. The
  launcher writes the placeholder into the overlay before create and removes the
  entry with the sandbox.
- **A host-wide `sbx secret set-custom` is the retired defect.** An entry with
  no `--sandbox` is usable by any sandbox on the host, which is the leak this
  layout removes. Report a missing workspace value; do not widen a repository or
  global layer to make one run see it.
- **A broader fact in a more specific layer shadows it.** Specificity decides —
  repo over project over workspace over global — so a value duplicated into a
  more specific layer quietly replaces the broader one. Delete the duplicate;
  never copy a missing value down a layer.
- **Exactly one credential directory per role is mounted**, at the most specific
  scope that carries one, and `KUBECONFIG` names one file. A project `kube/`
  beneath a repository `kube/` is neither mounted nor named. Do not merge two
  scopes' directories to "get both clusters"; put both contexts in one
  `kube/config` at the scope that needs them.
- **The credential-layer host steps belong to the human lane**: creating a layer
  that names a credential source, and removing the global entry, are secrets
  work (`host: human`), sequenced after the released launcher proves per-run
  registration. The `general` seat takes the readback; no delivery lane writes a
  credential layer.

## Operator state

`main`'s GitHub state, and this repository's place in its Factory project, are
operator state: a person applies them, the lane is `host: human`, and no run
writes them. The expectation is the workspace apply guide's, not this file's —
every row below cites the guide section that states it, and a change to the
expectation is an edit there, never here. The guide is
[`miran248/multica-workspace`](https://github.com/miran248/multica-workspace):
`docs/apply.md` (*Repository prerequisites*, *Requiring an up-to-date head on
`main`*, *The operator read and its record*) and `docs/factory.md` (*Release
order*, *Edge cases*, *Live acceptance*, *Promotion and the exit rule*).

### The expected state

The four rows this repository records, against the expected value and the guide
section that fixes it:

| Fact | Expected here | The guide's section |
| --- | --- | --- |
| **Allow auto-merge** | off | *Repository prerequisites*; *Edge cases* — "Auto-merge stays off" |
| **Automatically delete head branches** | on | *Repository prerequisites*; *Edge cases* — "Branch cleanup" |
| **Require branches to be up to date** on `main` | on, inside a carrier that also selects the check — this repository ships no workflow to select one from since [ADR 0009](docs/adr/0009-the-repository-runs-no-ci.md) | *Repository prerequisites*; *Requiring an up-to-date head on `main`*; *Release order*; *Live acceptance* — "no serialization" |
| this repository bound to its Factory project | a `github_repo` resource whose URL is this repository | *Promotion and the exit rule* — a ticket's `Repo:` resolves against the project's resource repository; *Live acceptance* — a project with a repository resource |

The guide's other prerequisite is the integration branch, and it is
**unprotected**, which is not a gap: that branch deploys nothing, it is the base
of the spec approval and every delivery pull request, and the Planner deletes it
on acceptance (*Repository prerequisites*).

### The step a person performs

On `main` alone, with the operator's own credentials:

- **Carrier** — a branch protection rule on `main`, or a branch ruleset
targeting `main` with its enforcement active. Either satisfies the requirement;
use the one the repository already carries rather than converting it.
- **Required check** — none. This repository ships no workflow ([ADR
0009](docs/adr/0009-the-repository-runs-no-ci.md)); the check is the local run,
and GitHub has no check run to select. A carrier that requires a context no
check run reports leaves every pull request into `main` waiting for a status
that never arrives.
- **Retire the carrier that names one** — ruleset `28832674`
(`main-required-checks`) still requires the `launcher` context the deleted
workflow reported, so it blocks every pull request into `main`. The same person
removes it: `gh api -X DELETE
repos/miran248/multica-sandbox/rulesets/28832674`.
- **Switch** — *Require branches to be up to date before merging* lives inside
*Require status checks to pass*: `required_status_checks.strict` on a protection
rule, `strict_required_status_checks_policy` on a ruleset. A carrier with no
check selected enforces nothing, so with no check to select the switch cannot be
set, and *Release order* has no carrier for "behind". The last read records that
as an operator delta, not as a step waiting to be applied.
- **Scope and lane** — `main` alone, as above; lane `host: human`.

The step is account-level, so no run writes a repository or organization setting
and no ticket's acceptance is the write.

### The route that answers it again

Four reads answer the four rows. All four are reads and work with a read-scoped
token; none of them becomes a check or a script.

| Row | Read |
| --- | --- |
| auto-merge, head-branch deletion | `GET /repos/miran248/multica-sandbox` → `allow_auto_merge`, `delete_branch_on_merge` |
| up-to-date requirement on `main` | `GET /repos/miran248/multica-sandbox/branches/main/protection` → `required_status_checks.strict` and `.contexts`; `GET /repos/miran248/multica-sandbox/rules/branches/main` → `strict_required_status_checks_policy` and the required checks |
| the project binding | `multica project resource list 5ac35b9d-4489-4ef9-8304-394e735244d0` → the `github_repo` resource whose URL is this repository |

Read both carriers together. A ruleset-governed branch answers `404 Branch not
protected` on the protection endpoint while the requirement is fully in force, so
**a protection 404 alone is not absence**, and the record says which carrier
answered. Read the required contexts as well as the switch: the context must be
the check run GitHub reports, and a context no check run reports is a finding —
not a silently blocked `main`.

### The last read

One dated snapshot, replaced in place by the next read — the ticket that took a
read records the same read, and `git log -p AGENTS.md` is the history the
replacement keeps. This file holds one read, not a register. `Applied by` names
who set the carrier and the read that confirmed it, and is `—` while the
requirement is absent.

| Read at (UTC) | Repository | Allow auto-merge | Delete head branches | Up-to-date on `main` | Applied by | Project binding | Read by |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `2026-12-10T19:49:20Z` | `miran248/multica-sandbox` | off | on | present — protection `404 Branch not protected`; `rules/branches/main` carries ruleset `28832674` requiring `launcher` with `strict_required_status_checks_policy: true`; retired by [ADR 0009](docs/adr/0009-the-repository-runs-no-ci.md), and the next read is taken after its removal | not recorded — ruleset created `2026-12-05T21:43:31+01:00`, after `MIR-464`'s read; the API names no setter | present — `91e0e1f6-ae63-49b8-be57-0f93e45bfa07`, labelled `multica-sandbox` | `general`, `MIR-569` |

The read above still finds the carrier the deleted workflow needed; the step
above removes it, and the read that replaces this row is taken after that
removal. That next read reports the up-to-date requirement **absent**, so it is
an **operator delta**: the setting is named, both endpoints were read, the lane
is `host: human`, and it is reported with the read. It is never a park, never a
hold on a green merge, and never a write a run attempts.

### What this repository never does about it

- **No settings check in a workflow** — a workflow reading repository or
organization settings needs an administrative credential, and the guide
verifies nothing.
- **No read at sync or launch time** — nothing in `bin/`, `tests/` or `image/`
reads a repository setting, and the check stays offline.
- **No simulated branch protection in a test or a test double** — it would assert
a fiction rather than the setting.
- **No launcher subcommand that answers the question** — not a `state` verb, not
a probe variant.

## Traps

- A checkout's `.git` is a directory inside the workdir. On a converted
  checkout, `git config --worktree` writes into the workdir only because the
  prepared `config` sets `extensions.worktreeConfig`; setting that by hand on a
  checkout the launcher did not prepare creates a writable `config.worktree`
  over a Git directory that still lives in the cache — the two presentations come
  back, not a fix.
- A run's checkout is selected by the environment, not by the working directory:
  without `MULTICA_REPO_CHECKOUT_MODE=isolated`, `multica repo checkout` returns
  the daemon's linked worktree again, with its gitdir in the unmounted cache. Do
  not clone around it; report the missing mode with the ticket.
- Every pinned version, image and checksum the build uses lives in
  `image/manifest.json`. The Dockerfile takes them as build args and asserts
  each one at the end of the build, so a missing or moved tool fails the build
  rather than a run. Change a pinned version there, never in the Dockerfile.
  Unversioned distro build prerequisites (CPython's apt packages) live in
  `image/Dockerfile` as package names — not manifest pins or toolchain
  versions — and the build asserts them by command, header and library probes.
- `pi-subagents` 0.91.0 removed the `advertise` agent field and the prompt
  catalog, replaced the single `subagent` tool with nine small tools, and
  refuses settings that still carry `advertise`. The baseline disables only
  the six external-CLI adapters with `disabled: true`; the seven native agents
  stay enabled and `subagent_agents` lists every enabled agent. Never add an
  `advertise` entry back.
- The run overlay passes `SBX_AGENT_DIR`. `image/entrypoint.sh` seeds that
  directory from `/opt/sbx/agent/baseline` whenever the image digest changes,
  clears the image's `agent/extensions` and `agent/bin` trees before copying,
  applies `roles/<role>/` over it, and symlinks `~/.pi` at it. Those two trees
  are the image's, not the seat's: a digest change replaces them whole, so an
  extension a seat adds there is gone at the next image change — keep durable
  state (sessions, credentials, project state) outside them. Pi's global
  directory is therefore `$SBX_AGENT_DIR/agent`, so a global extension is
  `$SBX_AGENT_DIR/agent/extensions/<name>/`.
- Only `MULTICA_*` host variables reach the run overlay, plus `MULTICA_CLI_PATH`
  pointing at the in-image CLI. A host variable named anything else is absent
  inside the sandbox, so a value that has to cross is a launcher change.
- The host seat's shell is filled by `~/bin/multica-dsh`, not by a search: a
  resolved credential value never enters a comment, a file or a commit — report
  the name and the scope that supplied it — and a name missing from the shell is
  answered by `multica-pi-sbx env --print`, not by opening
  `~/.config/multica-sbx`. The
  readback prints a proxied name's declared placeholder and never a sidecar's
  value, and the wrapper exports no proxied name at all: there is no proxy on the
  host to substitute one. Raw `sbx` state reads stay allowed for
  `sbx`-lifecycle diagnosis, which is a different question.
- **The shared `sbx` daemon is ensured outside the run's lineage, and a running
  daemon is never stopped or restarted.** Before its first `sbx` call — a
  normal run, `gc`, `image build/load/verify` and write-mode `bootstrap` — the
  launcher runs one ensure: `sbx daemon status --json` is the only liveness and
  readiness probe (`sbx ls` stays only for the login check and sandbox listing
  after a verified running daemon), a stopped daemon is started through
  `setsid env -i` with only the host `HOME`, durable `TMPDIR`, `XDG_*` when set
  and `PATH` on Linux (no `MULTICA_*`, so a run's credentials never enter the
  shared daemon) or by kickstarting the bootstrap-owned LaunchAgent
  `com.miran.multica-pi-sbx.sandboxd`
  (`~/Library/LaunchAgents/com.miran.multica-pi-sbx.sandboxd.plist`, foreground
  `env -u MULTICA_RUN_SCOPE sbx daemon start`, `RunAtLoad` and `KeepAlive` off,
  `EnvironmentVariables` carrying `HOME`, the durable `TMPDIR`, `XDG_*` when
  set and `PATH`, with no `MULTICA_*`) on macOS, then waits (bounded to 15 s at
  a 0.5 s poll) for status to report `running` and verifies the daemon's
  process group differs from the launcher's and it carries no
  `MULTICA_RUN_SCOPE` token of this run. `bootstrap` installs and loads the
  job; `bootstrap --check` is read-only, reports daemon and LaunchAgent state,
  skips policy and settings reads when the daemon is stopped, and fails on a
  missing, differing or unloaded plist/job or a stopped daemon. An unreadable
  status, a failed or unavailable start, or a running daemon in this run's
  process group or carrying this run's token exits 1 with a clear error before
  a sandbox is created, without stopping or restarting a running daemon. Never
  stop or restart `sbx daemon` — a restart kills every live sandbox on the
  host. Three of the four declared settings (`model.server.enabled`,
  `ssh.agentForwardingEnabled`, `telemetry.disabled`) take effect only at the
  next daemon start, so `bootstrap` reports the pending restart as the
  operator's step instead of taking it; only `browser.enabled` applies
  immediately. `--check`'s green is the stored state, not the running daemon's:
  `sbx settings get` reads what the config directory holds, so a green check on
  a host that has not restarted yet is correct and must stay green — do not
  turn a pending restart into a check failure.
- Every `sbx` call the launcher makes runs under one durable temp root,
  `$XDG_STATE_HOME/sbx/tmp`, exported as `TMPDIR` before the first call and
  created by `bootstrap` alone. Never point it back at `/tmp` or at a per-task
  directory, and never create it from a run: `sbx` derives a `command:`
  credential's workdir from the resolving process's `$TMPDIR` and stats it
  without creating it, so a daemon started with a per-task directory fails
  every `github` resolve once that directory is deleted. A run with no root
  stops and names `bootstrap` rather than falling back. The ensure's status
  probe and OS-supervised start run under this exported `TMPDIR`, so the shared
  daemon inherits the durable root. A restart you take by hand inherits your
  shell's `TMPDIR`, so export the root in that shell first; the launcher never
  runs `sbx daemon stop` or `sbx daemon restart`.

## Review classes

- Never create a real workspace object to learn an output shape: agents have no
  document or folder delete, so the object outlives the experiment. Carry the
  shape as a fixture instead.
- Gate a seed on the image digest, not on a marker's presence: a marker records
  that a seed happened, never which image produced it, so a corrected file
  never reaches the seats that have run longest.
- Check extension code against the pinned package's own types, not a stub: a
  stub accepts a field or a hook the API never sends, and the defect passes the
  check.
- Name every consumer of a value a change retires: survey the whole
  repository, not only the files the change edits, and prove the removal on the
  real check — a retired manifest key stayed required by the launcher's own
  validation (MIR-410).
