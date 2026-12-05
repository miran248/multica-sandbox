# 0005 — Repository docs are the only memory: AGENTS.md, ADRs and specs

Status: accepted; approved with [MIR-415](https://multica.ai/miran248/issues/MIR-415)
by [MIR-416](https://multica.ai/miran248/issues/MIR-416).
Epic: [MIR-415](https://multica.ai/miran248/issues/MIR-415).
Supersedes [ADR 0004](0004-project-memory.md) without editing it: 0004 stays as
the decision it was, and the contract it named leaves the tree, because a
contract for machinery that no longer exists is not a contract.

## Context

ADR 0004 chose one curated store per repository: two Multica documents, facts
and lessons, keyed by the repository's normalized `origin`; an extension in the
image reading both at run start and adding one `project-memory` section to the
prompt of every seat; writes gated on proof, each entry naming its source
ticket and how it was verified; a readback stating each document's size with no
byte cap; a `memory-revision` stamp on the ticket joining what a run read to the
review outcome the platform records; a root graph recording each run's evidence
under the ticket, chat session or epic it served; and `MULTICA_MEMORY_DISABLE=1`
as the switch that turns injection off and changes nothing else. The store was
content outside every repository because the write path is the hard part, and
because a fact proved in one seat had to reach the other four.

## Decision

**The repository's own documents are its only memory.** `AGENTS.md` carries the
executable facts — the checks, the traps, and the route to the repository's
decisions and contracts; `docs/adr/` carries decisions and the alternatives
they rejected; `docs/specs/` carries contracts. Nothing is injected into a run's
prompt from outside its repository.

Every repository this epic may touch therefore carries an `AGENTS.md`, and both
— `multica-sandbox` and `multica-workspace` — do. A repository outside those two
is out of scope for this epic: its tree is not edited, and what the store held
about it leaves with the store instead of moving into a file the epic will not
open.

The store and the machinery built around it are retired: the document pair, the
extension and its injection, the writer, the kill switch, the revision stamp and
the audit that joined it, the root graph and the run-status sweep, and the
evaluation built to measure memory against its own absence. ADR 0004 is not
deleted — it records what was decided, and why.

## Why the reversal

Measured on the slice that shipped, not on the plan:

- **The root graph has no reader.** The `roots` folder holds 105 documents, one
  `run:` row each, and every run the old image still serves adds one. Nothing in
  the image reads a root document back: `inject.sh` reads the store pair only.
- **The store is twelve entries, and one is about the store.** Two repositories
  carry a pair: five facts and three lessons for this repository, four entries
  for a second one. Eleven of the twelve are facts and lessons about those two
  trees. The twelfth — how a document write escapes a bracketed marker — is
  about the machinery, and dies with it. The second repository is out of this
  epic's scope, so its four entries die with the store rather than moving into
  its `AGENTS.md`; this repository's seven move into this one's.
- **The machinery is not twelve entries.** The store's suite alone is 1,900
  lines. The document pair was folded three times
  ([MIR-400](https://multica.ai/miran248/issues/MIR-400),
  [MIR-402](https://multica.ai/miran248/issues/MIR-402),
  [MIR-406](https://multica.ai/miran248/issues/MIR-406)), a byte cap was added
  and then removed ([MIR-407](https://multica.ai/miran248/issues/MIR-407),
  [MIR-408](https://multica.ai/miran248/issues/MIR-408)), and
  [MIR-369](https://multica.ai/miran248/issues/MIR-369) was built to measure
  memory against its absence at a sample size the store will never reach.

## The alternative that now stands

ADR 0004 rejected *committed files in the repository as the store* on three
grounds: every entry would ride a pull request, entries would collide across
concurrent implementers, and correcting a fact would need a review. That
alternative is the one adopted here.

The first two objections failed to materialise at the size the store actually
reached. Twelve entries in five days is a handful of commits, and no two of them
collided across a concurrent implementer.

The third holds, and is accepted rather than refuted: memory is content, not
code, and a correction is a reviewable diff. Riding a review is the price of the
only memory every seat can read, and at this rate it is cheaper than the store,
its writers, its folds and the measurement built around them.

Two of 0004's other rejections still hold, and are answered rather than
reversed. A skill or an `AGENTS.md` pointer handed the benefit to the model's
discretion, so `AGENTS.md` here is not a pointer: it is repository content a run
reads as soon as it has a checkout, and it is reviewed like any other claim. And
a fact that must be known before there is a checkout — a sandbox trap — has no
injection point any more; it belongs in `AGENTS.md`, read with the repository.

## Consequences

- A fact proved in a run lands when a commit lands. That is the accepted cost,
  and it is why a fact must be written where the next run's checkout will show
  it.
- Nothing measures memory against its absence, because there is no separate
  mechanism to measure. The absence is the baseline: a run reads the repository
  it was given.
- The workspace stops keeping a second copy of what a repository knows. A
  document store cannot disagree with the tree it describes when it is not
  there.
- A repository's memory is auditable by the same diff, review and history as
  its code, and a claim that turns out wrong is corrected the way a wrong line
  of code is.
