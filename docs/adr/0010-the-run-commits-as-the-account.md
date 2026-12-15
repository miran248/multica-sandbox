# 0010 — The run commits as the account, resolved host-side

- Status: Accepted, 2026-12-12 (directed by miran); amended in place by [spec
  0010](../specs/0010-the-run-identity-beats-config-overrides.md) on 2026-12-15
- Supersedes: nothing

## Context

A sandbox has no git identity and the harness sets none. `sbx` hands a run a
writable, task-local `.git`, so `git config` *can* be written and nothing writes
it; the daemon's own default does not reach a sandboxed run. Every seat that
committed therefore chose an identity, and the history carries all the choices:

- `planner <planner@local>` and `planner <planner@multica.local>`;
- `Multica Release <release@multica.ai>`, a co-author trailer GitHub renders as
  an unknown user, on `main` in `miran248/multica-workspace`;
- a seat's own name with an invented local address, on branches of a private
  repository this decision does not name;
- `planner <agent@sbx-workdir-mir-478-….docker.internal>`, the address git
  derives from the sandbox hostname when `user.email` is unset;
- and, in `MIR-633`, no identity at all: `fatal: empty ident name (for
  <agent@sbx-workdir-mir-633-3204ae74….docker.internal>) not allowed`, which
  refused the release's merge until the seat invented one.

The identity is a property of the account the run acts for. Leaving it to the
run makes it a property of the run instead, which is the randomness miran
reported: the same seat produced `Miran`, `planner@local`, `planner@multica.local`
and a hard failure in one afternoon.

## Decision

- **The launcher resolves the identity, the entrypoint writes it.** The
  precedence is `SBX_GIT_NAME`/`SBX_GIT_EMAIL`, then the profile's
  `git_name`/`git_email`, then the host's global git config, then the profile's
  `name`/`email`. The launcher emits `SBX_GIT_NAME`/`SBX_GIT_EMAIL` into the run
  overlay; `image/entrypoint.sh` writes `git config --global user.name` and
  `user.email` in the sandbox before Pi starts, and exports `GIT_AUTHOR_NAME`,
  `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and `GIT_COMMITTER_EMAIL` from the
  same pair before it execs Pi, so the environment outranks a per-command config
  override while the config remains the fallback for tools that read it.
- **Absence starts the run.** No identity resolved emits nothing and the
  entrypoint says so on stderr; the launcher takes no run offline over a field a
  project may not have set.
- **A run never sets one.** No `git config user.*` in any scope, no
  `git -c user.*`, no `git commit --author`. A `--worktree` value would override
  the global one this decision writes, and that is how the defect returns.

## Alternatives rejected

- **Baking an identity into the image.** The image is shared by every workspace
  on every host, so a baked name is wrong for everyone but its author.
- **Letting the daemon's `Multica Agent <agent@multica.local>` default cover it.**
  It should own the field, not a fallback: a run with no identity is a defect to
  report, and a per-agent identity is still not the account that authors the
  commit.
- **A rule in the seats' instructions.** The catalogue is the other repository's
  memory, and an instruction is a habit — the same seat ignored it in `MIR-633`
  and patched the config instead. A value written before the agent starts needs
  no compliance.
- **Refusing the run when no identity resolves.** It makes the harness the
  owner of a field a project may legitimately leave unset, and it would have
  stopped the run that reported this defect.

## Consequences

- A run's commits carry the account's name and address without the run doing
  anything; the entrypoint's config write and its four exported variables are
  the only writes, and the exports outrank a `git -c user.*` override.
- The host's global git config now reaches a sandbox as data. It was already
  the account's own value, and nothing else from `$HOME` is mounted.
- `AGENTS.md` carries the trap and the check is `case_git_identity` in
  `tests/run.sh` plus the entrypoint cases in `tests/image.sh`.
- Commits that already carry a made-up author stay as they are: a co-author
  trailer is not authorship, and rewriting a released branch is worse than the
  record.

## Amendment — the exported identity beats a per-command config override

Amended in place by [spec
0010](../specs/0010-the-run-identity-beats-config-overrides.md)
([MIR-860](https://multica.ai/miran248/issues/MIR-860)). The entrypoint still
writes the global config, and before it execs Pi it also exports
`GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and
`GIT_COMMITTER_EMAIL` from `SBX_GIT_NAME`/`SBX_GIT_EMAIL`. Git reads the
environment before every config scope, so a run's `git -c user.*` can no longer
replace the account's pair. An absent identity exports none of the four and
keeps its stderr line. No wrapper, hook, alias or `--author` blocker is added,
and the resolver, the precedence and the `SBX_GIT_*` names stand as written.
