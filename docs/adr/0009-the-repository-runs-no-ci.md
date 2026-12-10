# 0009 — The repository runs no CI workflow

- Status: Accepted, 2026-12-10 (directed by miran)
- Supersedes: nothing

## Context

`ci` (`.github/workflows/ci.yml`) ran three steps on every push to `main` and
every pull request: `shellcheck` over a list of the repository's shell files,
`tests/run.sh`, and `tests/image.sh`. Every delivery already runs the same three
against its head before it opens a pull request, so the run repeated a check
that had just run and told the tree nothing it did not already know.

Its one distinct effect was the `launcher` check run. The `main-required-checks`
ruleset (`28832674`) required that context with
`strict_required_status_checks_policy: true`, and GitHub carries *Require
branches to be up to date before merging* inside *Require status checks to
pass*. The sibling workspace repository retired its own `validate` workflow for
the same reason ([MIR-567](https://multica.ai/miran248/issues/MIR-567)), and on
2026-12-10 miran directed the same here: delete the workflow. No personal access
token, no GitHub App, and no status poster chained off another workflow.

## Decision

- The repository has **no CI workflow**. The check is the local run:
  `shellcheck 0.10.0` over the shell files this repository owns, then
  `tests/run.sh` and `tests/image.sh`.
- The shellcheck file list lives in **`AGENTS.md`**, next to the rest of the
  executable facts ([ADR 0005](0005-repository-docs-as-memory.md)). It lived in
  the workflow, and the workflow is gone; without a new home the list would be
  the one rule deleted along with the file. A new shell file is unlinted until
  that list names it.
- The ruleset that requires `launcher` is **removed by the human lane** — the
  same account-level step the operator-state record already gives the person.
  Requiring a context no check run reports blocks every pull request into
  `main`, so leaving it is not an option. The command is recorded in `AGENTS.md`
  with the step.
- The up-to-date requirement **goes with the check**: a carrier with no check
  selected enforces nothing (the apply guide, *Requiring an up-to-date head on
  `main`*). The operator-state record keeps the guide's expectation as the
  expected value and records the absent value as an operator delta in the last
  read, as [ADR 0006](0006-the-operator-state-record-lives-in-the-repository.md)
  requires; nothing here edits the guide's expectation.
- Specs 0003, 0006 and 0007 name `.github/workflows/ci.yml` as the place the
  check's file list lives. Those are the dated testing decisions of slices
  already approved and executed; the route to the check is `AGENTS.md` and this
  decision, and no spec is rewritten to keep a moving route current.

## Consequences

- A delivery's only check is the one it runs. A pull request opened without it
  is unguarded, and a reviewer's run of the same three is a second pair of eyes,
  not a machine gate.
- `main` has no required check and no strict up-to-date requirement. A behind
  branch reports clean and merges, so the apply guide's *Release order* carrier
  for "behind" is absent until a workflow returns; reinstating one is its own
  decision.
- The shellcheck list is one edit, in the file every run already loads, instead
  of a workflow an agent may never open.
- The ruleset removal is a one-way step for the gate: with no workflow there is
  no check to re-require, and `main` stays unprotected by a status check until a
  later decision adds one.
