# 0004 — Project memory: one curated store per repository, injected at run start

Status: approved; merged into [MIR-368](https://multica.ai/miran248/issues/MIR-368)
and released to `main` by [MIR-376](https://multica.ai/miran248/issues/MIR-376).
Both slices are released: slice A by
[MIR-376](https://multica.ai/miran248/issues/MIR-376), slice B by
[MIR-383](https://multica.ai/miran248/issues/MIR-383)'s release
[MIR-385](https://multica.ai/miran248/issues/MIR-385) at `b6a2da4`, on the image
pin [MIR-391](https://multica.ai/miran248/issues/MIR-391) records:
`sbx-pi:1.6.0-18`,
`sha256:e8c1d2c57754079d3c6e7ecd1801a2a7d94bce8b4ab513357e45504ab930819f`,
built `2026-12-03T19:30:44Z`.
Epic: [MIR-368](https://multica.ai/miran248/issues/MIR-368) — slice A, the
store and the readbacks.
Slice: [MIR-383](https://multica.ai/miran248/issues/MIR-383) — slice B, the
root graph, released by
[MIR-385](https://multica.ai/miran248/issues/MIR-385) at `b6a2da4`.
`integration: MIR-368` — the spec pull request targets slice A's branch; slice
B's integration is `MIR-383`.
Decision: [ADR 0004](../adr/0004-project-memory.md).

## Problem Statement

Every run rediscovers the repository it works in. Which commands are the check,
which paths the touch may cover, that a suite runs in three feature
configurations, that a documented number went stale after a rename — all of it
is re-derived, at full price, in every run. Nothing carries it forward: a run's
context dies with the sandbox, and what survives is a transcript nobody can
address.

The measured cost is the review loop. On one consumer repository, 13 of 40
delivered tickets needed at least one review send-back — 22 send-backs in all,
0.55 per ticket — and the rejections repeat in a small number of classes: a
change outside the declared touch, a claim the check does not back, a document
left stale by a rename, an acceptance criterion asserted without evidence. Those
are not new problems each time. They are the same lesson, unavailable.

Three things are missing.

1. **A store every seat can read.** Pi-native memory packages exist and their
   mechanics are right, but every one of them stores under the agent directory,
   and the agent directory is mounted per role. What the implementer learns, the
   reviewer cannot see; what either learns, the human lane never sees.
2. **A write path that survives a crash.** A run that registers nothing before
   it dies leaves no artifact anyone can find. A run that registers at the end
   loses everything to one crash, because the end is exactly what does not
   happen.
3. **A reason to trust the content.** Any store that accepts whatever an agent
   appends fills with entries nobody can attribute, contradict or remove.
   Memory that cannot be blamed cannot be corrected, and a corrected memory is
   the entire point.

## Solution

One curated memory store per repository, injected into every seat's prompt at
run start, written only where a run proved something, and revised with its own
size reported so curation is a decision rather than a refusal.

- **The store is two Multica documents per repository** — facts and lessons — in
  one folder. Multica docs give revision-checked partial edits, per-edit
  history, restore and blame, for free, and they are readable and fixable from
  the app.
- **Injection is one prompt section, added by an extension in the image.** Every
  seat runs the same harness; a small extension reads the repository's two
  documents at run start and adds one section to the system prompt. It is
  diffed like any other prompt section, so an unchanged memory is not a cache
  miss.
- **The kill switch is `MULTICA_MEMORY_DISABLE=1`.** The launcher already
  forwards every `MULTICA_*` variable into the run overlay, so the switch needs
  no plumbing and the off arm runs the identical image and the identical
  extension.
- **Writes are gated by proof.** An implementer appends a fact only after it
  verified it by running something. A reviewer appends a lesson only when it
  writes a blocking finding. Every entry names its source ticket and how it was
  verified; an entry without both is rejected by the check, not by good
  intentions.
- **The store is read whole and its size is reported, with no byte cap.** Facts
  and lessons are injected whole into the prompt with no retrieval, because
  retrieval cannot beat a full read at that size; every readback states how
  many bytes and entries each document carries, so growth is visible to the
  curator before it costs. Nothing is refused, failed or clipped for size.
  Before anything is evicted, two entries must be folded into one; an entry
  evicted twice is tombstoned and never re-added.
- **Every run records the revision it read.** The stamp is issue metadata,
  joined against the outcome the platform already records — usage, timeline
  send-backs, the reviewer's verdict — so keep-or-drop is a query, not a new
  experiment per cycle.
- **A run's artifacts live under a root.** The root is the chat session, the
  ticket or the epic the run belongs to. Evidence is appended to a per-run file
  at fetch time, folded into the root document when the run finishes, and — when
  the run does not finish — reconstructed from the transcript by a sweep that
  marks the run orphaned. A dying run cannot write its own epitaph.

## User Stories

1. As an implementer, I want the repository's verified facts in my prompt before
   I start, so that I do not re-derive the check commands, the layout or a known
   trap.
2. As an implementer, I want a lesson from a previous review at the moment I
   design the change, so that I avoid the rejection instead of fixing it after a
   verdict.
3. As an implementer, I want the injected memory to be small enough to read in
   full, so that I do not spend the run deciding what to fetch.
4. As an implementer, I want to append a fact the moment I proved it by running
   something, so that the next run benefits even if mine ends badly.
5. As an implementer, I want the append to be a single revision-checked edit, so
   that a concurrent sibling's entry is not overwritten.
6. As a reviewer, I want to append a lesson when I write a blocking finding, so
   that the class of defect gets harder to repeat.
7. As a reviewer, I want every memory entry to name its source ticket and its
   verification, so that I can judge whether to trust it before I rely on it.
8. As a reviewer, I want to see which revision the implementer read, so that I
   can tell a missing lesson from an ignored one.
9. As the planner, I want the injected text's size printed by every readback,
   so that the run's prompt does not grow silently and the number that would
   matter is visible rather than assumed.
10. As the planner, I want a check that fails an unattributed entry, so that
    the discipline does not depend on the model remembering it.
11. As the planner, I want fold-before-evict and a tombstone, so that the store
    does not churn by re-deriving and re-dropping the same lesson.
12. As the planner, I want the revision joined to the review outcome, so that
    keep-or-drop is a query over records the platform already has.
13. As the planner, I want the kill switch to change nothing but injection, so
    that a memory-off control arm measures memory and not plumbing.
14. As the planner, I want a run torn down mid-flight to still be reachable from
    its root, so that a crash costs the synthesis and not the evidence.
15. As the planner, I want a run's status reconstructed by a sweep, so that the
    ledger does not depend on the run that is dying.
16. As the planner, I want the same section to reach all five seats, so that one
    seat's lesson is available to the others.
17. As the human seat, I want to read and edit the memory in the app, so that I
    can correct a wrong entry without a code change.
18. As the human seat, I want every entry to cite a ticket, so that a bad entry
    can be traced to the run that introduced it.
19. As a maintainer, I want memory content outside the image, so that correcting
    a fact does not require an image release.
20. As a maintainer, I want the code inside the image, so that the injection
    cannot drift per run.
21. As a maintainer, I want an image change to reach an agent directory that
    already exists, so that a fixed extension is not silently pinned to an old
    seed.
22. As a maintainer, I want an ADR that supersedes the two ADR 0003 clauses this
    reverses, so that a reviewer does not read the spec as a silent reversal.

## Implementation Decisions

**D1 — The store is Multica docs, keyed by repository.** Two documents per
repository: `memory — <owner>/<repo> (facts)` and
`memory — <owner>/<repo> (lessons)`, in a `memory` folder. The key is the
normalized `origin` slug — the same normalization the credential group already
uses — resolved inside the run by scanning the checkouts under the run's working
directory for a remote. A run that has no checkout yet — an agent workspace run
is launched into an empty directory and makes its checkout afterwards — resolves
the repository the project its ticket is filed against names, when that project
names exactly one repository; two or more leave the repository unresolved rather
than guessed, because two repositories have two stores. No repository and no
matching document means no injection; that is a normal, silent outcome, never a
failure.

**D2 — Injection is one `before_agent_start` section, and it is the preferred
mutation.** The extension adds a `project-memory` entry to
`systemPromptOptions.sections` rather than forcing a system prompt: Pi diffs
sections and patches only what changed, so an unchanged memory costs no cache
miss and a changed one patches in place. The section states both revisions and
each document's size in bytes. The extension has a hard timeout, and every
failure —
network, CLI, parse — degrades to no section plus one line in the run log.

**D3 — The kill switch is `MULTICA_MEMORY_DISABLE=1` and needs no launcher
change.** The launcher forwards every `MULTICA_*` variable from the host into
the run overlay already; the name is the plumbing. With it set the extension
returns without reading anything, so the off arm differs in exactly one
observable: no section.

**D4 — The extension ships in the baseline agent directory, and the seed rule
changes.** The extension lives in the image's baseline agent directory, not in a
pinned package: it is this repository's own code at the image's commit, so it
needs no version source of its own. The entrypoint currently seeds an agent
directory only when its marker file is absent, which means an image change never
reaches an agent directory that already exists — the extension would be
invisible to exactly the seats that have been running longest. The seed gate
becomes the image digest: absent or different digest re-seeds the baseline
(overwriting baseline files, leaving everything else in place), then records the
new digest.

**D5 — Entries are attributed, and the shape is the unit of memory.** A fact
entry is a claim, the command or check that verified it, and its source ticket.
A lesson entry is trigger → rule → predicted → observed → source ticket. Both
carry a verification status — `verified by execution` or `observed in review` —
and a date. Nothing enters the store without a source ticket and a status.

**D6 — Writes happen inside the run, at the moment of value.** The implementer
seat's overlay instructs an append immediately after a command proves something
the next run would otherwise have to rediscover — not a summary at the end. The
reviewer seat's overlay instructs an append only when it writes a blocking
finding, and the lesson is the finding's class, not its instance. The other
three seats append nothing; a spec or a release is not where repository facts
are learned.

**D7 — The store has no byte cap; folding and the tombstone are eviction
discipline.** `bin/memory check` fails on an entry without a source ticket or a
status and on a re-added tombstoned entry, and never on a document's size.
`bin/memory append` never refuses for size: it prints the document's new size
and entry count. `inject.sh` carries each document whole and states its size in
bytes in the section. Folding is the curator's act: two entries become one that
keeps both sources. An entry evicted twice is kept as a tombstone line with its
sources and a count, so it is never silently re-derived.

The cap this replaces — 2,560 bytes of facts and 1,536 of lessons, refused at
append and clipped at injection — was removed by
[MIR-407](https://multica.ai/miran248/issues/MIR-407). Its refusals pushed runs
into curation they were not allowed to perform, and one of those refusals cost
a blind judging seat a live entry. Size is a readback now; the pair passing
~8 kB stays the pre-registered retrieval trigger, observed and never enforced.

**D8 — The revision stamp is issue metadata, and the join is a readback.** The
launcher resolves the ticket already; it emits the resolved key as
`MULTICA_TICKET` so a run can name the ticket it serves without re-deriving it
from a branch or a marker file. A run launched by the daemon's local runtime — an
agent workspace run — is given no such variable, so the extension applies the
launcher's own rule itself (spec 0003, "the Ticket key"): the issue id in
`.multica/daemon_task_context.json`, then `multica issue get` for the identifier,
lowercased. The stamp is the same evidence whichever lane produced the run. At
injection the extension stamps
`memory-revision` on that ticket — both document revisions and a short hash of
the injected text. `bin/memory audit` reads a project's recently delivered
tickets, joins `memory-revision` to timeline send-backs and usage, and prints
pairs; that output is the evidence for keep-or-drop and for any later
evaluation.

**D9 — Roots, artifacts and the run ledger.** A root is a chat session, a ticket
or an epic. Its document — `root — <kind>:<id>` in a `roots` folder — holds one
row per run: seat, run id, status, revision read, artifact count; and the
artifacts themselves: URL or path, what it was, the run that produced it, the
timestamp. Evidence appends go to a per-run file beside the run's session file
at fetch time, never to the network, so the append cannot fail expensively and a
crash keeps it.

**D10 — Orphan status is swept, never claimed.** A run's own status is written
when it finishes. When it does not, the sweep classifies it from the
transcripts: a run whose last record is an error and whose child transcript ends
within a moment of its parent's last record was orphaned by teardown, not failed
by its own logic — the distinction is the whole value of the ledger. The sweep
writes the status and folds the pending evidence into the root, so a torn-down
run is still addressable from the root it belonged to. A run that produced
artifacts and registered none is a review finding against the run that produced
it.

**D11 — Content is outside the image; only code is inside.** Correcting a fact
is a document edit, effective at the next run, with no image release. Changing
the injection is an image release with a check. This split is what keeps a stale
entry cheap to fix and a mechanism change expensive to make by accident.

**D12 — The root graph is independent of the store.** Slice B reads and writes
no store content: the same roots, artifact rows and orphan classifications are
produced under `MULTICA_MEMORY_DISABLE=1`, and a test asserts that equivalence
rather than a reviewer assuming it. The only shared surface is the run ledger's
`memory-revision` column, which slice B reads and never writes. The consequence
is a rule, not a preference: a slice B change that needs the store is a change
to this contract, and a slice A change that emits root documents is a scope
violation. Without D12 the two releases would be a packaging convenience that
silently re-couples at the first convenient shortcut.

## Testing Decisions

Good tests here check external behaviour that a reader can reproduce: what the
prompt contains, what the store accepts, what the readback prints. Nothing
asserts on the extension's internals, the shape of a parsed document object, or
the order of internal calls.

- **Injection, positive and negative.** A probe run from the pinned image, in a
  directory with a checkout whose repository has a memory document, shows the
  `project-memory` section and both revisions. The same run with
  `MULTICA_MEMORY_DISABLE=1` shows no section and no other difference. A run in a
  directory with no checkout and no ticket shows no section and exits 0; a run
  in the empty directory a workspace run starts in, carrying the daemon's marker,
  shows the section and stamps the ticket the marker names.
- **The seed rule.** With a fake agent directory whose marker names a different
  digest, the entrypoint re-seeds and the extension file appears; with a
  matching digest it does not. Prior art: the launcher's external-behaviour
  tests against fake `sbx`, `multica` and `docker` binaries, which is how
  `tests/run.sh` already covers the overlay and the mount set.
- **The check.** `bin/memory check` against fixture documents: an entry with no
  source ticket, an entry with no status, a re-added tombstone. Each fails with
  the offending entry named. A well-formed store passes — including a document
  larger than the sizes the store used to cap at, which is a size, not a
  defect.
- **The append, and the absent cap.** An append lands whatever the document's
  size and the readback states the new size; a document past 2,560 / 1,536
  bytes is carried whole by injection with no clip and no budget named. Two
  concurrent appends do not lose either entry, because the edit is anchored to
  text rather than to a whole-document write.
- **The stamp and the join.** A run against a fake `multica` CLI stamps
  `memory-revision` on the resolved ticket with both revisions; `bin/memory
  audit` over fixture issues prints one pair per delivered ticket and counts the
  send-backs from the timeline.
- **The crash.** The reference case is a real one: a run whose sub-agent was
  torn down 261 ms after its parent's final record, with eighteen fetched
  sources in the transcript. The acceptance run replays it against a fake
  session directory and requires the root document to list the run as orphaned
  with its sources attached. This test fails today, which is what makes it worth
  having.

## Out of Scope

- **Any consumer repository, arena or evaluation.** This spec's subject is "a
  project"; measuring whether memory reduces send-backs is a separate epic that
  depends on this one — and on slice A alone.
- **Root-document code in slice A, and store content in slice B.** Each slice's
  release must be readable without the other's code path.
- **Retrieval and indexes.** No FTS5, no embeddings, no vector database, no MCP
  retrieval tool. The pre-registered trigger is the pair passing ~8 kB
  combined, or one document growing with entries that later matter; below that,
  a full read is cheaper than any retrieval and has no failure mode.
- **A stateful service as the store.** Ruled out: a blob you cannot read,
  curate, restore or blame cannot host the discipline this spec requires.
- **A new mount.** The store is reached over the network through the CLI; no new
  host path enters ADR 0003's closed mount set.
- **Memory for the harness itself in a special case.** The store is per
  repository, uniformly; there is no privileged document for this repository
  that behaves differently from any other.
- **Automatic deletion of a wrong entry without a tombstone**, and any curation
  that rewrites history rather than folding it.

## Proposed breakdown

One specification, two slices, two releases. Slice A is the store, its
injection, the write discipline, the reported size, the revision stamp and
their release. Slice B is the root graph: roots, artifacts, the run ledger and the
orphan sweep. They release separately because the graph has a narrower set of
readers than the store does — a consumer that needs only the store and the
stamp should not wait for the graph and a second image rebuild. Slice A bakes no
root-document code; slice B reads no store content, produces the same roots and
classifications under `MULTICA_MEMORY_DISABLE=1`, and touches the store only
through the run ledger's `memory-revision` column, which it reads and never
writes. That invariant is D12; this pull request approves both slices and the
boundary between them, and each slice has its own release because each must be
readable without the other's code path.

**Slice A — [MIR-368](https://multica.ai/miran248/issues/MIR-368)**,
`integration: MIR-368`:

| # | Ticket | Stage | Blocked by | Delivers |
|---|---|---|---|---|
| 1 | Spec: project memory — injection, write discipline, revision stamp and the root graph (MIR-371) | 1 | — | The spec, ADR 0004, the vocabulary, and the published set. |
| 2 | `feat(image): inject the project's memory at run start` (MIR-372) | 2 | — | The extension, the digest-seed fix, the kill switch and the injection tests. |
| 3 | `feat(image): gate memory writes on proof and the budget check` (MIR-373) | 3 | — | `bin/memory` (read, append, check) with fold-before-evict and the tombstone, the implementer and reviewer overlay discipline, and the fixtures. |
| 4 | `feat(image): stamp the memory revision and join it to the review outcome` (MIR-374) | 4 | — | The launcher's exported ticket variable, the `memory-revision` stamp, `bin/memory audit`, and the join demonstrated on a delivered ticket. |
| 5 | `Release: promote the project-memory slice to main` (MIR-376) | 5 | — | Image rebuilt and pinned, the release PR MIR-376 → `main`. |

**Slice B — [MIR-383](https://multica.ai/miran248/issues/MIR-383)**,
`integration: MIR-383`, forked from `main` at MIR-376's release commit. It has
no spec child: this document is its specification, approved here:

| # | Ticket | Stage | Blocked by | Delivers |
|---|---|---|---|---|
| 1 | `feat(image): make a run's artifacts reachable from its root` (MIR-375) | 1 | MIR-368 | Root documents, the fetch-time evidence append, the run ledger, the sweep that marks a torn-down run orphaned, and the D12 test — proven on the reference crash. |
| 2 | `Release: promote the roots-and-artifacts slice to main` (MIR-385) | 2 | — | Image rebuilt and pinned, the release PR MIR-385 → `main`. |

## Further Notes

**The ADR is an obligation, not a courtesy.** ADR 0003 records as accepted that
"the agent dir, not the sandbox, is what persists across runs", and rejects "the
per-run dump store" because "there is no state worth promoting between runs and
no consumer that wants a dump". ADR 0004 supersedes both clauses and says why
they were right for their question and wrong for this one: the agent directory
is per role, so it is precisely the mount that cannot hold a shared store — what
lives there is the extension's code, and the content it injects is a document.
It does not edit 0003.

**Why the store is not in the repository.** Committed memory is free to read and
wrong to write: every entry would ride a pull request, collide across concurrent
implementers, and need a review to correct a typo in a fact. The store is
content, not code; it does not belong in the diff.

**Why not the platform's own issue bodies.** A ticket is a record of one
decision, and its timeline is append-only history. Memory is a curated view over
many tickets; storing it in one of them would make that ticket special and its
history unreadable.

**What the sweep must not become.** The sweep classifies a run from its
transcript; it is not a second scheduler, it does not restart anything, and it
never writes a status a run already wrote. Its only write is to a root document
and to nothing else.
