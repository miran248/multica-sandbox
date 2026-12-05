# 0007 — The checkout a run is handed is task-local over a read-only cache

- Status: Accepted, 2026-12-05 (approved by the merge of the
  [MIR-471](https://multica.ai/miran248/issues/MIR-471) spec pull request into
  `MIR-470`); amended 2026-12-05 by
  [MIR-474](https://multica.ai/miran248/issues/MIR-474) — the run selects the
  daemon's isolated mode
- Supersedes: nothing; amends [ADR 0003](0003-docker-sandboxes-harness.md)'s
  mount set, which gains one read-only row
- Contract: the fourth amendment to
  [spec 0003](../specs/0003-docker-sandboxes-harness.md#amendment--the-checkout-a-run-is-handed-is-task-local-over-a-read-only-cache)

## Context

The daemon prepares a task workdir as a linked worktree of its shared bare cache:
`.git` is a file naming `<cache>/worktrees/<name>`, and the run's mount set is
closed around the workdir. So the checkout a lane is handed has its Git metadata
outside the workdir and outside everything it can reach. `multica repo checkout`
reports a branch and a path; every write to that path's Git metadata is then
refused — staging, commit, fetch, and the `git config --worktree` identity the
harness's own brief tells a lane to set. Inside this harness the cache is not
even mounted, so the first read fails as `fatal: not a git repository: <path>`;
were it mounted, the first write would fail as `Operation not permitted`.

Two lanes delivered around the boundary by cloning the repository over the
network instead, and one recorded it as an "environment gap" because it presents
as an unusable worktree pointer rather than as a boundary. That is the cost the
decision has to remove: the documented, platform-advertised checkout path is a
trap, and the workaround voids the daemon's branch identity, its `--fresh` and
its "kept as is" continuity, which all describe a path no lane can use.

The daemon documents that Linux and Windows Codex avoid exactly this by using
task-local Git metadata so a task can stage and commit without making the shared
cache writable. This profile does not use that path. Three constraints bound the
fix: the launcher owns what a run may touch (it resolves the workdir's branch and
`origin` on the host and validates the mount set as closed), the daemon is
upstream `multica-ai/multica` and not ours to change, and the shared cache is
what makes a run cheap — one bare copy of a repository, fetched by the daemon,
shared by every task on the host.

## Decision

A checkout a run receives is a **self-contained repository whose Git directory
resolves inside the task workdir**, at the daemon's branch tip, with an index that
reads clean, the branch's `origin` carried from the cache's own config, and its
object database borrowing the cache's objects through **one read-only mount at the
cache's host path**. Every object the run writes lands under the workdir.

The launcher prepares it, on the host, before the sandbox exists:

- a pointer file is **converted into a Git directory** inside the workdir — the
  directory shape, not a second pointer file — with the object store wired first
  (`objects/info/alternates` naming the cache's `objects/` absolutely, so the
  same line resolves on the host and inside the sandbox) and only then the
  branch ref at the cache's tip, because Git refuses a ref whose object it
  cannot resolve;
- `config` is written fresh rather than copied: `repositoryformatversion = 1`,
  `extensions.worktreeConfig = true`, `remote.origin.url` and
  `remote.origin.fetch` from the cache, and the branch's upstream;
- the index is rebuilt from the tip's tree with plumbing, writing no worktree
  file, because the daemon's checkout already holds the content;
- the cache is never edited: no ref, no object, no lock, and no prune of its
  `worktrees/<name>` record.

- **The conversion is chosen over a second pointer file** because `<workdir>/.git`
  staying a Git directory is what keeps the daemon's record coherent: on the
  pinned Git 2.53.0 the cache still lists that worktree at its tip and
  `git worktree prune` finds nothing to prune, while a second pointer file would
  add a path to maintain and a directory the worktree would have to exclude from
  its own status.
- **The gate is a refusal, not a degradation.** A pointer whose target is absent
  on this host, an unreadable cache, a host Git below the 2.20 floor or a failed
  write fails the launch before Pi starts, naming the boundary and the two
  presentations a lane otherwise meets, and leaving the worktree as it was found.
  An unprepared checkout must never be handed over.
- **Preparation is idempotent and self-describing.** The workdir's Git directory
  is what records that it borrows a cache, so a second launch converts nothing,
  rewrites nothing, and keeps the commits the first run made; no marker and no
  side record is needed.
- **The mount set gains exactly this row.** The cache is the one new path, it is
  mounted read-only at its host path, `validate_layer` refuses it read-write and
  refuses everything outside the set as before, and no per-repository exception
  exists.
- **Nothing else moves**: no daemon change, no image change (Git 2.53.0 is
  already pinned), no repository or GitHub setting, and the worktree's files and
  modes are untouched.

## Rejected

**A widened writable set** — mount the cache `readOnly: false` and let the run
write into it. It is the smallest diff in the launcher, and it buys the same four
commands. Its costs are the reason the kit exists: one task can rewrite another
task's refs and objects, every run shares one stash list (the trap the harness
brief warns about), and a sandbox contends with the daemon's own fetch on the
cache's locks. It deletes the isolation guarantee to obtain what a local object
database obtains for free, and it makes the cache a shared mutable surface no
spec can bound.

**A clone-first contract** — keep the cache read-only by design and document that
a lane clones. It is honest about the boundary and needs no launcher change. But
it leaves the documented and platform-advertised `repo checkout` as a trap,
re-downloads a large repository on every run, and voids the daemon's branch
identity, its `--fresh` and its "kept as is" continuity, which all describe a path
no lane would use. Two predecessor lanes already paid that cost; codifying it
makes the payment permanent.

**Waiting for the daemon** — the upstream variant of this contract, task-local
metadata prepared inside `repo checkout` itself, is the right long-term home and
is not available to this project. This slice does not wait for it and does not
fork it: the launcher-side contract removes the need, and the upstream change
becomes a simplification rather than a prerequisite.

## Consequences

- A run is handed a checkout it can stage, commit, fetch and configure, and a
  lane no longer has to leave the checkout contract to deliver. The clone
  workaround becomes unnecessary rather than forbidden.
- The shared cache stays immutable from every sandbox: a run can neither corrupt
  another run's objects nor take a lock the daemon wants, and the harness's
  shared-stash warning describes an unreachable path.
- The boundary is visible where it was silent: a checkout that cannot be made
  task-local fails the launch with a message naming it, instead of handing over a
  worktree whose first write fails minutes later and looks like an unmounted
  worktree.
- Continuity holds inside the workdir, where the run's commits already are, and
  the daemon's bookkeeping is undisturbed — which is what makes a second
  `repo checkout` report the checkout kept rather than restarted.
- The cost is one launcher responsibility that did not exist before: a host-side
  preparation step whose failures are launch failures. It is bounded by one
  pointer shape, one cache path derived from that pointer, and a refusal instead
  of a fallback.
- `AGENTS.md` carries the executable facts and the trap — which row exists, what
  a lane may write, and what to do when the preparation refuses — so a lane reads
  the contract before it meets the boundary.

## Amendment — the run selects the mode (2026-12-05)

The release exposed a timing assumption in the decision above: the conversion
runs on the host before the sandbox, but the checkout is created by the lane's
own `multica repo checkout` after the sandbox exists. A fresh workdir therefore
has no `.git` to convert, the boundary returns on the first run, and the epic
recorded the host readback pending rather than claiming it.

The decision is now two shapes under one contract.

**Selected mode — the usual path.** The launcher exports
`MULTICA_REPO_CHECKOUT_MODE=isolated`; the daemon's `repo checkout` creates a
standalone clone with `.git` inside the workdir (the Linux/Windows Codex path).
The cache is read through the clone, not mounted; the run's objects are local and
the cache stays immutable.

**Converted checkout — what already exists at launch.** Unchanged, plus
`multica.checkout-mode=isolated` so the daemon recognizes the converted
repository as an isolated checkout and reports a later checkout kept, rather than
refusing it as "checkout path already exists and is not a Multica isolated
checkout".

The cost. The selected mode trades the zero-copy read-only mount for a local
clone: the clone hardlinks the cache's objects where the filesystem allows, so a
sandbox with write access to its checkout can reach a cache object inode through
it — the one isolation weakening this slice accepts, and part of why the upstream
contract is preferred. It also depends on an input the daemon documents as
daemon-set; the launcher pins the value and the host readback proves it, and
[multica-ai/multica#12124](https://github.com/multica-ai/multica/issues/12124)
asks for a supported runtime input so the dependency becomes a contract instead
of undocumented behavior.

The rejected options stand: a writable cache, and a clone-first contract. The
fourth amendment's "prepared before the sandbox" premise is superseded; its mount
row applies only to the converted shape.

