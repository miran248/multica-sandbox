# 0006 — The operator state record lives in the repository

- Status: Accepted, 2026-12-05 (approved by the merge of the MIR-461 spec
  pull request into `MIR-459`)
- Supersedes: nothing

## Context

The workspace's apply guide states the operator state a Factory repository owes:
**Allow auto-merge** off, **Automatically delete head branches** on, **Require
branches to be up to date** on `main`, and the repository bound to its project as
a resource. It says as plainly that the catalog cannot set any of it and verifies
none of it, so the four facts are a person's to apply and a person's to read, and
a missing one is an operator delta rather than a gap a run fills.

What the repository had was no record at all. The read that found this
repository's missing requirement lived in a ticket's body and journal, and
nothing in the repository said which facts it owes, what the last read found, or
how to read them again. Two readers paid for that: the next operator re-derived
the expectation from the guide, and the next iteration re-derived the last
observation by finding the ticket first.

Three constraints bound where a record can go. This repository's memory is its own
documents and nothing is injected into a run from outside it ([ADR
0005](0005-repository-docs-as-memory.md)): `AGENTS.md` for executable facts,
traps and routes, `docs/adr/` for decisions, `docs/specs/` for contracts. A
specification is approved once and executed later, so a dated value inside it is
stale before the work runs — the rule the catalogue states as ADR 0021, and the
reason the sibling repository of the same programme keeps its read on the epic
that owns the repository rather than in its guide. And a verifier is unavailable
by contract: a settings check in `ci` would need an administrative credential in
a workflow, a sync-time read would need one in a script, and a simulated
protection rule in a test double would assert a fiction.

## Decision

A repository's operator state is recorded in **`AGENTS.md`, in one section**, and
nothing verifies it.

- The section carries **five parts in one order**: the expected state as a table
  in which every row cites the guide's section and no line number; the step as a
  person performs it, with its carrier, its required check, its switch, its scope
  and its lane `host: human`; the route as the reads that answer the four rows;
  the last read as one dated snapshot; and the never-list.
- The step is **scoped to `main` alone**, and its required check is **the check
  run GitHub reports** for this repository's own workflow — the job, not the
  workflow's name — because a rule requiring a context no check run reports
  blocks every pull request into `main` rather than enforcing anything.
- The confirming read names **both carriers**: a branch protection rule and a
  branch ruleset satisfy the requirement equally, and a ruleset-governed branch
  answers `404 Branch not protected` while the requirement is fully in force. The
  record says which carrier answered.
- The last read is **one dated snapshot, replaced in place** by the next read.
  The ticket that took the read records the same read, and the commit that
  replaced the line is the history. The record grows no register: this file is
  loaded by every run, and the operator state changes a handful of times a year.
- The record's home is **per repository** — each repository records its own
  operator state in its own memory — so two slices about two repositories never
  edit one register and neither borrows the other's anonymity rule or its
  absence.
- A read that finds a fact absent is an **operator delta**: the setting is named,
  the lane is `host: human`, and it is reported with the read. It is never a park,
  never a hold on a green merge, and never a write from a run.
- The epic's **close-time readback** is a read in the same shape, and either
  outcome accepts the epic: the requirement on, through either carrier, or a
  recorded delta. Neither needs a commit, so the freeze on the slice still holds.
- `AGENTS.md` still **cites the guide and does not carry it**: the expected state
  is stated once, in the guide's tables, and this section points at it, so a
  change to the expectation is one edit in one file.

## Consequences

- A run that opens this repository's memory learns which GitHub settings it owes,
  what the last read found, who read it and when, and how to answer the question
  again — without a ticket lookup and without opening the guide.
- The next operator applies the requirement from the repository alone: both
  carriers, the reported check, the switch and the scope are written down, and
  the read that confirms it is named.
- The rule that no run writes a setting is carried by the same file that would
  otherwise tempt a run to add a checker, which is the cheapest place to refuse
  it again.
- A requirement still absent at the epic's close is visible as a dated delta
  rather than invisible, and it neither parks the programme nor holds a merge.
- Replacing the snapshot rather than appending keeps the memory file's size flat,
  and moves the audit to `git log -p AGENTS.md` — the mechanism this repository
  already uses for every retired fact.
- Two sibling repositories of one programme can differ here: the workspace
  repository's guide is anonymous by contract and keeps live state out of its
  documents, while this repository's memory is the only place a run learns
  anything about it. The divergence is recorded here so a later reader finds a
  decision and not a drift.
