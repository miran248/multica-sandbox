# 0004 — Project memory: one curated store per repository, injected at run start

Status: accepted; approved with [MIR-368](https://multica.ai/miran248/issues/MIR-368)
and released to `main` by [MIR-376](https://multica.ai/miran248/issues/MIR-376).
Epic: [MIR-368](https://multica.ai/miran248/issues/MIR-368).
Supersedes two clauses of [ADR 0003](0003-docker-sandboxes-harness.md) without
editing it: the accepted statement that "the agent dir, not the sandbox, is what
persists across runs", and the rejection of "the per-run dump store" on the
grounds that "there is no state worth promoting between runs and no consumer
that wants a dump".
Contract: [spec 0004](../specs/0004-project-memory.md).

## Context

ADR 0003 answered one question: where does the harness run, and what survives a
sandbox. Its answer — the agent directory is the only thing that persists, so
there is no dump store — is correct for the question it asked. It assumes a
single agent whose state is the agent's own.

This workspace runs five seats. Each gets its own agent directory, mounted per
role. So the one persistent thing ADR 0003 identified is exactly the thing that
cannot hold knowledge shared between seats: what the implementer learns, the
reviewer cannot read, and the human lane never sees either. The set of things
that persist is therefore not closed, and "no consumer" has stopped being true —
every seat is a consumer of what the other four learned.

The cost is measurable on a consumer repository: 13 of 40 delivered tickets
needed at least one review send-back, and the rejections repeat in a handful of
classes. Each class is rediscovered by a fresh run that had no way to know it
was a class.

## Decision

**A curated memory store per repository, injected into every run, written only
where a run proved something, and read back with its own size.**

1. **The store is content in Multica documents**, two per repository — facts and
   lessons — keyed by the repository's normalized `origin` slug. Documents, not
   files, because the write path is the hard part and documents give a
   revision-checked anchored edit, a per-edit history, restore and blame.
2. **Injection is one prompt section added by an extension in the image**, at
   run start, for every seat. The extension's code lives in the image because it
   must not drift per run; the content it injects lives outside the image
   because a wrong fact must be fixable without a release.
3. **Writes are gated on proof.** A fact is appended by the run that verified it
   by execution; a lesson is appended by the reviewer that wrote a blocking
   finding. Every entry names a source ticket and a verification status.
4. **The store is full-read with no byte cap.** Facts and lessons are injected
   whole and every readback reports how many bytes each carries; fold before
   evicting; a twice-evicted entry is tombstoned and never re-added. The split
   2,560 / 1,536-byte cap this clause carried was removed by
   [MIR-407](https://multica.ai/miran248/issues/MIR-407) after its refusals
   pushed runs into curation they were not allowed to perform; size is a
   readback, and the ~8 kB pair remains the retrieval trigger.
5. **Every run stamps the revision it read** as issue metadata, and one readback
   joins it to the review outcome the platform already records.
6. **A run's artifacts live under a root** — a chat session, a ticket or an
   epic — and a run that is torn down is classified from its transcript by a
   sweep, because a dying run cannot write its own epitaph.
7. **`MULTICA_MEMORY_DISABLE=1` turns injection off and nothing else.**

## Rejected alternatives

- **A pi-native store under the agent directory** (a sqlite extension store, a
  package's own directory, a context-mode database). The mechanics of these
  packages are the ones adopted here — read before reasoning, learn after the
  turn, scoped recall — but every one of them stores under `~/.pi`, which is a
  per-role mount. They cannot satisfy "write once, benefit in five seats", and
  moving them out of `~/.pi` means writing the store anyway.
- **A stateful service as the canonical store** (mem0, Zep, Graphiti, pgvector,
  a shared daemon). It needs a host service and a mount or a network path, which
  is a second variable in the same question, and a store that is a blob cannot
  be read, folded, restored or blamed by the people who have to correct it.
- **Committed files in the repository as the store.** Every entry would ride a
  pull request and collide across concurrent implementers; correcting a fact
  would need a review. Memory is content, not code, and does not belong in the
  diff.
- **A skill the agent chooses to invoke, or an `AGENTS.md` pointer.** Both hand
  the benefit to the model's discretion at the exact moment it is least likely
  to spend a turn on it. The measured failure mode is a run that could have
  known and did not look.
- **A new shared mount for the store.** ADR 0003's mount set is closed for a
  reason; the store is reachable through the CLI the run already has, and the
  read is a few kilobytes.
- **Retrieval in front of the store.** A full read is cheaper than an index at
  this size and has no failure mode. Retrieval is pre-registered behind a
  trigger — the pair passing ~8 kB, or full-read eviction dropping entries that
  later matter — not built now.
- **Passive capture.** An append-anything store fills with unattributed
  entries; volume is not knowledge, and a store nobody can audit is a store
  nobody will correct.

## Consequences

- A run's prompt now depends on a document outside the sandbox. Injection
  failures degrade to no section and never fail a run, so the dependency is
  soft by construction.
- The agent directory stops being the only persistent thing, and it acquires a
  second job: it carries code. The entrypoint must therefore re-seed when the
  image digest changes, or an extension fix would never reach the seats that
  have been running longest.
- Correcting a fact is a document edit with a history entry, not a release. That
  is deliberate: factual churn is cheap, mechanical churn is not.
- The store is a new shared surface between seats and therefore a new source of
  contamination: a wrong lesson reaches everyone. The source-ticket and
  verification-status requirement, the tombstone, and the revision join are the
  mitigations, and they are checkable rather than aspirational.
- Memory can be measured against its own absence for the first time, because the
  kill switch changes exactly one observable.
