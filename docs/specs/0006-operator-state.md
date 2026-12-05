# 0006 — The repository records the operator state `main` owes

Status: approved by the merge of this specification's pull request as
`ae1b031` on `MIR-459` — [MIR-461](https://multica.ai/miran248/issues/MIR-461),
whose pull request
[#59](https://github.com/miran248/multica-sandbox/pull/59) was reviewed at
`3303ddd`. The release child
[MIR-465](https://multica.ai/miran248/issues/MIR-465) is the slice's only path to
`main`; nothing here is on `main` yet.
Epic: `MIR-459`. `integration: MIR-459` — forked from `main` at `e0ff7fe`.
Decision: [ADR 0006](../adr/0006-the-operator-state-record-lives-in-the-repository.md), new.

## Problem Statement

The workspace's apply guide states four facts a Factory repository's GitHub
settings owe, and says plainly that the catalog cannot set them and verifies
none of them. This repository carries three and misses the fourth: `main` has
neither branch protection nor a ruleset, so nothing requires an up-to-date head
and *Release order* has no carrier for "behind".

The read that found this lives in a ticket's body and journal. Nothing in this
repository states which operator facts it owes, what the last read found, or how
to read them again, so a run that opens `AGENTS.md` learns nothing about
`main`'s state and the next reader re-derives the expectation from the guide and
the last observation from a ticket they have to find first. A person who wants
to close the gap has the guide's *on* and no step in the repository: not which
carrier to use, not which check to require, and not how to confirm it took.

The obvious shortcut is refused by the guide itself: a settings check in `ci`, a
sync-time read or a simulated branch protection would each make the repository
claim a verification it cannot honestly run. So the gap is closed by a person,
and the repository owes only the step, the read and the memory of it.

## Solution

Record, in the repository's own memory, the operator state the guide requires of
this repository, the step a person performs, the read that confirms it, and the
last read's result — then leave the guide, the check and the graph where they
are.

- **A new `AGENTS.md` section, `Operator state`,** carries the five things a
  reader needs in one place: the expected state with each fact cited to the
  guide section that states it, the step an operator performs, the route that
  reads the state again, the last read as a dated snapshot, and the list of
  things this repository never does about it.
- **The step is a person's.** A branch protection rule on `main` or a branch
  ruleset targeting `main`, with this repository's own check required and
  *Require branches to be up to date before merging* on, scoped to `main` alone,
  lane `host: human`. No run writes it and no ticket's acceptance is the write.
- **The confirming read names both carriers.** A ruleset-governed branch answers
  `404 Branch not protected` while the requirement is fully in force, so the
  read checks the protection endpoint and the rules endpoint and records which
  one answered.
- **The read is a dated snapshot, replaced in place.** A later read replaces the
  snapshot, the ticket that read it records the same read, and the commit that
  replaced the line is the history — so the memory file does not grow a register
  and the audit stays where this repository already keeps it.
- **The close-time readback accepts either outcome.** A read after the release
  merge either reports the requirement on, through either carrier with the other
  three facts unchanged, or reports an operator delta with the setting named and
  `host: human`. Both accept the epic; neither parks it.

## User Stories

1. As an operator, I want the repository to state which GitHub settings it owes,
   so that I do not have to open the guide to learn what this repository should
   carry.
2. As an operator, I want each expected fact cited to the guide section that
   states it, so that I compare against the guide's wording and not against a
   paraphrase that can drift from it.
3. As an operator, I want the step written as a step a person performs, with its
   lane, so that I am not waiting for a run to do something no run may do.
4. As an operator, I want both carriers named, so that I apply the one that fits
   rather than converting a repository that already uses the other.
5. As an operator, I want the required check named as GitHub reports it, so that
   I do not switch the requirement on against a context no check reports and
   block every pull request into `main`.
6. As an operator, I want the read spelled out for both endpoints, so that a
   protection `404` under a ruleset does not read as absence.
7. As an operator, I want the readback written down, so that applying the
   setting is a five-minute step and not an afternoon of GitHub archaeology.
8. As the next operator, I want the last read in the file every run reads first,
   so that I compare against it instead of re-deriving what was true on its
   date.
9. As the next iteration of the programme, I want one dated snapshot and a rule
   for replacing it, so that a comparison is two dates and not a search.
10. As an implementer, I want the record to say that no run writes a setting and
    no ticket's acceptance is the write, so that a delivery run is never blocked
    on an account-level change.
11. As a reviewer, I want the guide's expected state cited and not restated, so
    that this slice cannot quietly become the authority the guide is.
12. As a reviewer, I want the never-list explicit, so that a settings check, a
    sync-time read or a simulated protection rule is refused by the repository's
    own memory rather than re-proposed by the next run.
13. As the epic's owner, I want a close-time read that accepts either outcome, so
    that an unapplied setting is reported as a delta instead of parking the
    programme.

## Implementation Decisions

**D1 — The record lives in `AGENTS.md`.** `AGENTS.md` is the repository's memory
of executable facts, traps and routes ([ADR
0005](../adr/0005-repository-docs-as-memory.md)), and operator state is all
three: a fact (`main` carries neither protection nor a ruleset), a trap (a rule
requiring a context no check run reports blocks every pull request into `main`,
and a protection `404` under a ruleset is not absence), and a route (the four
reads that answer it again). It is also the file every run reads first, which is
the requirement the record has to meet — the next operator and the next
iteration find it without following a link.

The other homes in this repository are refused for stated reasons. `README.md`
describes the harness a reader adopts, not this repository's GitHub settings.
`GLOSSARY.md` defines terms used in one specific sense, and this section adds no
second sense to a word already in use. `docs/` holds decisions (`adr/`) and
approved contracts (`specs/`) by its own index, so a third kind of document
there would be a fourth memory home against ADR 0005 — and a contract is
approved once and executed later, which is the wrong carrier for a value that
changes between reads.

**D2 — The section has five parts, in one order.** The expected state, as a
table whose every row cites the guide's section and not a line number — stage 3
of the programme edits that file and a line is not a citation. The step, as a
person performs it. The route, as the four reads that answer it. The last read,
as one dated snapshot. The never-list, as the things this repository does not
build. A reader who wants one answer reads one part; a reader who wants to
compare reads the table and the snapshot.

**D3 — The step is scoped to `main` and names the check GitHub reports.** The
carrier is a branch protection rule on `main` or a branch ruleset targeting
`main` with enforcement active, and it is scoped to `main` alone: the
integration branch deploys nothing and is deleted on acceptance, so a rule that
matched it would gate every ticket's pull request for no requirement. The
required check is the check run this repository's own workflow reports — the
job `launcher` of the workflow `ci`, which is what GitHub lists for a pull
request into `main`. A rule that requires the workflow's *name*, `ci`, matches
no check run and leaves every pull request into `main` waiting for a status that
never arrives; the record therefore states the check as GitHub reports it, and
the confirming read lists the required contexts so that a mismatch is a finding
and not a blocked branch. The switch is *Require branches to be up to date
before merging* — `required_status_checks.strict` on protection,
`strict_required_status_checks_policy` on a ruleset.

The lane is `host: human`. The step is account-level: it is applied with the
operator's own credentials, no run writes a repository or organization setting,
and no ticket's acceptance is the write.

**D4 — The confirming read names both carriers and both other facts.** Four
reads answer the four rows: the repository's settings, the branch protection
endpoint, the rules endpoint for `main`, and the project's resource list. The
protection endpoint and the rules endpoint are read together, because either
carrier satisfies the requirement and a protection `404` under a ruleset is not
absence; the record says which carrier answered. The read is a read: it is
performable with a read-scoped token, and its result is written down, never
turned into an assertion a check runs.

**D5 — The last read is one dated snapshot, replaced in place.** The snapshot
names the date it was read, who read it, and one value per row. A later read
replaces the block rather than appending to it: `AGENTS.md` is the memory file
every run loads, so an unbounded register there is a cost paid by every run and
not only by a reader; the same read is recorded on the ticket that took it, and
`git log -p AGENTS.md` is the history the replacement preserves. A read taken
outside a slice — the epic's close-time readback — is recorded on that epic in
the same shape, and reaches the file when the next slice touches the section.

**D6 — The close-time readback accepts either outcome.** After the release merge
the epic reads the repository once more. Requirement on, through either carrier,
with the required check and the other three facts unchanged: the epic is
accepted on that read. Requirement still absent: the epic records an operator
delta naming the setting, the endpoints read and `host: human`, and is accepted
with it. Neither outcome is a park, a new epic or a cancelled ticket, and
neither needs a post-release commit — the readback is a ticket record, so the
freeze leaves it untouched.

**D7 — What must not change is cited, not carried.** The guide's expected
operator state — *Repository prerequisites*, *Edge cases* "Auto-merge stays off"
and "Branch cleanup", *Release order*, and the *Live acceptance* row "no
serialization" — stands as written in the workspace repository. This slice adds
no copy of it: the record cites each section and owns no wording of its own, so
a change to the expectation is a change in the guide and not a second edit here.
Nothing in this slice adds a settings check to `ci`, a read at sync time, a
simulation of branch protection in the tests, or a launcher subcommand that
answers the question — the guide asserts the requirement and verifies nothing,
and this repository records and verifies nothing.

**D8 — The human's step is not a ticket.** A ticket for it would need the
human lane, whose delivery is a reviewable pull request, and a settings write
has none; inventing a lane that completes on a write is a graph change this
slice must not make, and the programme's own rule is that the step is recorded
with its lane and reported, never filed as work no run can start or verify. The
epic carries the step, its lane and the read that confirms it.

**D9 — ADR 0006 records the home and the never-list.** The decision to keep the
record in the repository rather than on the epic — and the refusal of a
verifier — outlives any one edit of `AGENTS.md`, and the sibling repository of
the same programme keeps its record on its epic for reasons that do not hold
here. The ADR states both, so the next reader sees a choice and not a drift.

**Not built.** No settings write, no settings read from a script, no sync-time
check, no simulated protection in a test double, no new document or register, no
new status, label or wake, and no change to the guide's expected state.

## Testing Decisions

The change is memory, so the evidence is a read and a comparison rather than a
suite — and the repository's own check is unchanged.

- **The check is the existing one.** `shellcheck` over the file list in
  `.github/workflows/ci.yml`, `tests/run.sh` and `tests/image.sh` — no file this
  slice touches is on that list, so a green `ci` says the slice changed nothing
  it executes. No test is added: a prose assertion over `AGENTS.md` would pin a
  sentence rather than a behaviour, and this repository has no document suite to
  extend, so the first seam of that kind is not worth inventing here.
- **The review is the assertion.** The reviewer reads the section at the exact
  head against the acceptance criteria: five parts in order, every row citing a
  guide section, the check named as GitHub reports it, both endpoints named, the
  step scoped to `main`, `host: human` present, the snapshot dated, and the
  never-list stating the three refused verifications.
- **The read is the live evidence.** The delivery runs the route it writes down
  and records the result as the snapshot, so the ticket's evidence and the file
  are the same read; a read that answers differently from the epic's is a delta
  the ticket reports, not a reason to re-derive the expected state.
- **A later read is a comparison, not a re-derivation.** The next slice to touch
  the section reads the four routes, compares against the table, and replaces
  the snapshot — the same three operations, which is what the section is shaped
  for.

## Live acceptance

Run after the release merge, by the Planner, as the epic's acceptance readback.

| Scenario | Shape | Expected evidence |
| --- | --- | --- |
| applied | the operator sets a protection rule or a ruleset on `main` requiring `launcher`, strict | the read shows `required_status_checks.strict` true or `strict_required_status_checks_policy` true with the check required; the other three facts unchanged; the epic is accepted on that read |
| not applied | the operator has not set it by the close | the read shows the requirement absent on both endpoints; the epic is accepted with an operator delta naming the setting, both endpoints read, and `host: human`; no park, no new epic, no ticket |
| the memory answers | a reader opening `AGENTS.md` on `main` | the section names the four rows with their guide citations, the step with its lane, the four reads, one dated snapshot and the never-list |
| the scope holds | a read of `MIR-459` | the integration branch carries no protection and no ruleset; the carrier is `main`-scoped |
| nothing verifies it | the released tree | `ci` runs `shellcheck` and the two suites only; no script reads a repository setting, and no test double simulates protection |
| the check is the reported one | the applied rule's required contexts | the context is the check run GitHub reports for this workflow, so a pull request into `main` can satisfy it |

## Out of Scope

- **Writing the setting.** Account-level operator state; the human lane applies
  it, and no ticket is filed to make a run try.
- **The sibling repository.** `miran248/multica-workspace` is
  [MIR-458](https://multica.ai/miran248/issues/MIR-458), a sibling epic of the
  same loop iteration; its step, its record's home and its guide change are that
  epic's own spec run's business. The record's home is per repository, so neither
  slice edits the other's.
- **This repository's `pull_request` trigger shape.** The guide's trigger table
  expects `branches: [main]`, and this repository's `ci` runs on every pull
  request, so a ticket pull request into the integration branch costs a run that
  the guide's shape says it should not. It is a file, not account-level state,
  and it is deliverable work rather than an operator step — so this slice reports
  it and does not fix it.
- **A verifier in any form** — a settings check in `ci`, a sync-time read, a
  protection simulation in a test double, or a launcher subcommand answering the
  question.
- **Protecting the integration branch**, or any rule that could gate a pull
  request into it.
- **New documents and registers**: no operator-state document under `docs/`, no
  appended read register, no schema or field for either.
- **The guide and the catalog.** No file of the workspace repository changes,
  and no expected state is reworded.
- **The programme's mechanism** — the loop container, its wakes, its park and
  the `drill` entry — which arrives only through an ordinary epic with a human
  spec merge.

## Proposed breakdown

The spec run publishes every child but stage 1 in `backlog`, under the epic, in
stage order; the final-stage release child was created last and is the only path
to `main`. Stage 2 lands the record; stage 3 promotes it and verifies it at the
merged head.

| Stage | Ticket | Assignee | Delivers |
| --- | --- | --- | --- |
| 1 | MIR-461 — Spec: operator state on `miran248/multica-sandbox` | Planner | This document, ADR 0006, the published set and the spec pull request into `MIR-459`; its merge approves the specification and the set. |
| 2 | MIR-464 — Record the operator state and the open step in `AGENTS.md` | Implementer | The `Operator state` section with its five parts, the specification's approval header and its index entry. `host: none`: the human's application is recorded, not delivered by this ticket. |
| 3 | MIR-465 — Release `MIR-459` to `main` | Release | The release pull request as one squash, the repository's check at the release head, and the merged record on `main`. |

## Further Notes

**The read performed while writing this specification.** Taken from a run with
the proxy's token, `2026-12-05T19:29:19Z`: `repos/miran248/multica-sandbox` →
`allow_auto_merge: false`, `delete_branch_on_merge: true`, default branch
`main`, squash-only; `branches/main/protection` → `404 Branch not protected`;
`rulesets` → `[]` and `rules/branches/main` → `[]`; project resource
`91e0e1f6-ae63-49b8-be57-0f93e45bfa07` binds the repository. The same values the
epic read at `2026-12-05T19:16:34Z` found, which is the expected snapshot this
specification states as an expectation and the delivery records as the
observation. The read is reachable from a run; the write is not, which is the
whole reason the step has a lane.

**The check's reported name, measured.** `repos/miran248/multica-sandbox/commits/main/check-runs`
answers one check run, `launcher`, and no check run named `ci` — the workflow's
`name:` and its single job's name are different strings, and the required-status
picker offers the reported one. Requiring `ci` therefore satisfies nothing, and
the record states `launcher` while the confirming read lists the contexts in
force.

**Why here and not on the epic.** The sibling repository records its read on the
epic that owns the repository ([ADR
0037](https://github.com/miran248/multica-workspace/blob/main/docs/adr/0037-the-operator-read-lives-on-the-epic.md))
because its catalogue is anonymous by contract and ADR 0021 keeps live state out
of an approved document. Neither reason binds here: this repository names
itself, its tickets and its dates in its own memory, and ADR 0005 makes these
documents the only place a run learns anything, of which `AGENTS.md` is the one
it opens first. The shared rule is
the one both records follow: a read is dated, it is comparable, and the ticket
that took it records the same read. A reader who finds the two homes different
finds the reason in ADR 0006 rather than inferring a drift.

**Why the snapshot is replaced rather than appended.** A register that only
grows is a register every run pays for and no run reads: `AGENTS.md` is loaded
before anything else in a session, and the operator state of a repository
changes a handful of times a year. Replacing one block keeps the file's cost
constant and keeps the comparison the only operation; the history moves to the
commit that replaced the line, which is where this repository already keeps
every retired fact.

**Reversibility.** Every judgement here is prose. The section can be reworded,
moved to another home, or given a different snapshot rule by an ordinary spec,
and nothing in the graph, the checks or the launcher moves. The one live fact —
`main` carrying neither protection nor a ruleset — is already recorded on the
epic that owns it, so a later reader can tell what this slice found and when.
