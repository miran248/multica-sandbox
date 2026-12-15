# 0010 — The exported Git identity beats a per-command config override

Status: proposed by [MIR-860](https://multica.ai/miran248/issues/MIR-860); approved
when this specification's pull request merges into `MIR-859`. Epic:
[MIR-859](https://multica.ai/miran248/issues/MIR-859). `integration: MIR-859` —
forked from `main` at `f3a098f`. `deployed-surface: none`: the artefact is the
entrypoint source on the candidate tree the verification reads; the host image
rebuild and launcher re-pin are a follow-up outside this iteration. Decision:
[ADR 0010](../adr/0010-the-run-commits-as-the-account.md), amended in place; it
amends spec [0003](0003-docker-sandboxes-harness.md)'s eleventh amendment in
place.

## Problem Statement

On 2026-12-15 the rework commit on
[MIR-837](https://multica.ai/miran248/issues/MIR-837) was recorded as
`planner <planner@multica.local>`. The run passed
`git -c user.name=planner -c user.email=planner@multica.local` to its commit, and
the override won. The harness already resolves the account's Git identity
host-side and `image/entrypoint.sh` writes it into the sandbox's global Git
config before Pi starts (spec 0003's eleventh amendment, ADR 0010). Git reads
`GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and
`GIT_COMMITTER_EMAIL` from the environment before any config scope, so a global
config write is outranked by a command-scope override: `git -c user.*` and
`git config --worktree user.*` both replace it. The environment is the one layer
a run's own `-c` cannot outrank, and the entrypoint exports nothing today.

The prose says the entrypoint writes the identity into the global config and
that its line is the only write. A reader has no reason to think the identity
can be overridden, so the defect is both in the entrypoint and in what the
repository says about it.

## Solution

Before it execs Pi, `image/entrypoint.sh` exports the four standard Git identity
variables from the same `SBX_GIT_NAME`/`SBX_GIT_EMAIL` pair it resolved from the
launcher: `GIT_AUTHOR_NAME` and `GIT_COMMITTER_NAME` take `SBX_GIT_NAME`;
`GIT_AUTHOR_EMAIL` and `GIT_COMMITTER_EMAIL` take `SBX_GIT_EMAIL`. Because Git
reads the environment before every config scope, the account identity is then
the identity of every commit, whatever `-c user.*` or a worktree config says.
The entrypoint keeps its `git config --global user.name`/`user.email` write as
the fallback for tools that read Git config, so the repository contract states
both mechanisms rather than replacing one with the other.

An absent identity behaves as it does today: no variables are exported, no config
rows are written, and the existing stderr warning stays byte-identical. `git
commit --author` can still override the author field; no wrapper, hook or alias
is added for it.

## Non-goals

- **Any Git wrapper, hook, alias or `--author` blocker; any receiver-side push
  gate.** The environment export beats the config override; a commit that
  passes `--author` is a deliberate invocation and is outside this contract.
- **Rebuilding or loading the harness image, installing the launcher or
  re-pinning the host digest.** A host ticket owns that follow-up; this
  iteration changes only the entrypoint source, its test and the repository
  prose.
- **Changing the identity resolution precedence, the `SBX_GIT_*` names or the
  workspace setting `co_authored_by_enabled`.** `resolve_git_identity` in
  `bin/multica-pi-sbx` stays the only resolver.
- **Rewriting history that already carries made-up authors or trailers.** The
  trailers and authors already in `main` stay as they are.
- **Daemon `local_directory` commits or other hosts and workspaces.** This is
  the sandbox entrypoint's contract.

## Design

### D1 — The entrypoint exports the four variables before it execs Pi, and keeps the config write

When both `SBX_GIT_NAME` and `SBX_GIT_EMAIL` are non-empty, `image/entrypoint.sh`
exports, before `exec "$PI_BIN"`:

- `GIT_AUTHOR_NAME` and `GIT_COMMITTER_NAME` from `SBX_GIT_NAME`;
- `GIT_AUTHOR_EMAIL` and `GIT_COMMITTER_EMAIL` from `SBX_GIT_EMAIL`.

The exports live in the process environment the entrypoint hands to Pi, so Pi
and every child shell it starts inherit them. Assigning them only around the
`git config` commands would not reach Pi or its shell tool and is the trap this
decision closes.

The existing `git config --global user.name` and `user.email` writes stay exactly
as they are, with the same values. They remain the fallback for tools that read
Git config directly, and they are what `tests/image.sh` already asserts. Git's
precedence does the rest: the environment outranks the command scope
(`git -c user.*`), the worktree scope and the global scope, so the account's
pair is the author and committer of any commit a run makes.

### D2 — An absent identity exports nothing and keeps its warning byte-identical

In the existing absent-identity branch — either `SBX_GIT_NAME` or
`SBX_GIT_EMAIL` empty — the entrypoint exports none of the four variables and
writes no config rows. The four variables must be unset in Pi's environment, not
exported empty: an empty `GIT_AUTHOR_NAME` is still an environment value and
would produce an invalid identity rather than falling back to config. The
existing warning stays byte-identical:

```text
sbx-entrypoint: the launcher resolved no git identity; a run must not set its own
```

No new branch, no new text and no refusal: absence still starts the run.

### D3 — The regression test commits through the `-c` override, at the real entrypoint seam

`tests/image.sh` already drives the real `image/entrypoint.sh` with a fixture Pi.
That seam is the proof:

- The fixture Pi records the four identity variables it received, and the check
  asserts all four equal the resolved `SBX_GIT_NAME`/`SBX_GIT_EMAIL` pair.
- A regression case creates a fixture Git repository, runs the entrypoint with
  `HOME` pointing at the home whose global config the entrypoint wrote, and has
  the fixture Pi commit with
  `git -c user.name=planner -c user.email=planner@multica.local commit`. The
  check asserts that both the author (`%an <%ae>`) and the committer
  (`%cn <%ce>`) of that commit are the resolved pair.
- The regression must fail when the four exports are removed while the config
  write remains: without the exports the `-c` override wins and the commit
  records `planner <planner@multica.local>`.
- In the absent-identity case the fixture Pi's environment carries none of the
  four variables (unset, not empty), the global config is untouched, and the
  stderr line is byte-identical to the warning above.

A check that only reads `git config user.name` would pass without the exports;
it is not the regression and does not satisfy D3.

### D4 — The repository prose names both mechanisms, and no document claims config is the only one

The contract documents this specification amends — spec
[0003](0003-docker-sandboxes-harness.md)'s eleventh amendment and
[ADR 0010](../adr/0010-the-run-commits-as-the-account.md) — are corrected in
this specification's pull request, so the approved contract states both
mechanisms: the `One writer, the entrypoint` and `The check` bullets in spec
0003, and the `Decision` and `Consequences` bullets in ADR 0010, name the four
environment exports beside the global config write; ADR 0010's claim that the
entrypoint's line is the only write becomes both writes.

The repository's operational prose is delivered by
[MIR-870](https://multica.ai/miran248/issues/MIR-870) in the same iteration, so
every remaining statement names the two mechanisms together:

- `AGENTS.md`, section `The git identity a run commits with`: the `One writer`
  bullet and `The check` bullet name both the four exported variables and the
  global config write, and the check names the override-commit regression.
- `image/README.md`, the entrypoint list's step 5: the entrypoint writes the
  global config **and** exports the four variables from
  `SBX_GIT_NAME`/`SBX_GIT_EMAIL` before it execs Pi.
- `README.md`, the paragraph beginning `The run's git identity is the account's`:
  names both mechanisms.
- `docs/README.md`, the `Launcher` bullet's statement of what the entrypoint
  writes: names both mechanisms.

### D5 — The footprint is the entrypoint, its test and its prose

Only these change: `image/entrypoint.sh`, `tests/image.sh`, and the prose listed
in D4. The launcher's `resolve_git_identity`, the overlay's `SBX_GIT_*` names
and their precedence, the global config rows, the absent-identity warning, and
every other entrypoint step (agent-dir seeding, the daemon forwarder,
`gh auth setup-git`, `exec "$PI_BIN"`) stay as they are. The check is the
repository's own: `tests/image.sh`, `tests/run.sh` and `shellcheck 0.10.0` over
the repository's shell files. No image build, load, digest re-pin or launcher
install happens here.

## Testing Decisions

External behaviour only, at the seam `tests/image.sh` already owns: the real
entrypoint driven with a fixture Pi in a fixture `HOME` and fixture repository.
No new seam and no unit-level grep for an `export` line.

- **The four values as Pi sees them.** The fixture Pi reports its environment;
  `tests/image.sh` asserts `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`,
  `GIT_COMMITTER_NAME` and `GIT_COMMITTER_EMAIL` equal the resolved pair.
- **The `-c` override commit.** A fixture repository commit created under
  `git -c user.name=planner -c user.email=planner@multica.local` records author
  and committer as the resolved pair. With the exports removed and the config
  write kept, the same case fails and the commit records the override.
- **The absent identity.** The fixture Pi's environment has none of the four
  variables exported, the global config has no identity rows, and stderr is the
  existing warning byte for byte.
- **The existing suites.** Every existing assertion in `tests/image.sh` and
  `tests/run.sh` stays green, and `shellcheck` is clean.

## Proposed breakdown

| Stage | Ticket | Behaviour |
| --- | --- | --- |
| 2 | [MIR-870](https://multica.ai/miran248/issues/MIR-870) | `image/entrypoint.sh` exports the four standard Git identity variables from `SBX_GIT_NAME`/`SBX_GIT_EMAIL` before `exec "$PI_BIN"`, keeps the global config write, and exports nothing on an absent identity; `tests/image.sh` asserts the four values and the `git -c user.*` regression commit, and the prose named in D4 states both mechanisms. |
| 3 | [MIR-871](https://multica.ai/miran248/issues/MIR-871) | Candidate verification: the MIR-859 integration branch head is read as a tree, `tests/image.sh`, `tests/run.sh` and shellcheck run green at it, the override-commit case is proven red when the exports are removed, and the evidence is recorded through `just evidence`. |
| 4 | [MIR-872](https://multica.ai/miran248/issues/MIR-872) | The release: the verified candidate tree reaches `main` in one squash, the check runs green at the exact head, and the host image rebuild and launcher re-pin are named as the follow-up they do not take. |

The stage barrier is the platform's and no child carries a manual blocker. The
merge of this specification's pull request approves this set; the set is final
before this pull request leaves the spec position.

## Further Notes

Rejected while deciding, each with the reason it lost:

- **A wrapper, hook or alias around `git`.** It would make the identity a
  compliance problem again, and a wrapper is the same second writer the MIR-633
  defect was. The environment export lives in the one process every run inherits.
- **Blocking `--author` or parse-checking commits.** `git commit --author` is an
  explicit per-command choice by a run, not the accidental config override that
  produced the MIR-837 commit; a hook or commit parser is a second mechanism
  outside the entrypoint's contract.
- **Changing `resolve_git_identity`'s precedence or the `SBX_GIT_*` names.** The
  resolver already produces the account's pair; the defect is downstream of it,
  where the pair is delivered to Git.
- **Only documenting the trap.** A habit in the seats' instructions did not stop
  MIR-633 and would not stop a `-c` override; the value reaches every commit
  before any agent starts.
- **Setting the identity only in the global config and accepting `-c` as out of
  scope.** That is exactly the state that produced the defect; the config write
  remains, but it is the fallback, not the primary mechanism.

Evidence at the head this specification was written against (`f3a098f`): the
entrypoint's identity block writes global config only; `tests/image.sh` asserts
the written rows and the absent warning; and Git's precedence above was checked
on the same host Git with a commit carrying
`GIT_AUTHOR_NAME`/`GIT_COMMITTER_NAME` beside `git -c user.name`, which recorded
the environment pair.
