# Index

- Vocabulary: [GLOSSARY.md](../GLOSSARY.md)
- Decisions: [docs/adr/](adr/); approved specs: [docs/specs/](specs/)
- Contract: [specs/0003-docker-sandboxes-harness.md](specs/0003-docker-sandboxes-harness.md);
  decision: [adr/0003-docker-sandboxes-harness.md](adr/0003-docker-sandboxes-harness.md)
- Launcher: `bin/multica-pi-sbx` — the overlay merge, the mount set, the
  preflight, the probes and the orphan sweep. It is the runtime profile's
  command. The overlay exports the ticket it resolved as `MULTICA_TICKET`, in
  the same lowercase form the sandbox name uses, so a run names the ticket it
  serves without re-deriving it from a branch or a marker file; a chat run
  resolves to a session key, not a ticket, and exports nothing.
- Image: [image/README.md](../image/README.md) — the one locally built image
  and `image/manifest.json`, its only version source.
  `multica-pi-sbx image build` builds, `sbx template load`s and pins it by
  digest; `image check` validates the manifest and `image verify` re-runs Pi
  from the pin. The entrypoint seeds the mounted agent dir from the image's
  baseline whenever `SBX_IMAGE_DIGEST` differs from the digest recorded in
  `.sbx-seed`, so an image change reaches an agent dir that already exists; it
  overwrites the baseline files and leaves the rest of the dir alone.
  `SBX_PI_BIN`, `SBX_BASELINE_DIR` and `SBX_ROLES_DIR` override the image's
  paths and exist only so the checks can drive the entrypoint against a
  fixture tree.
- Bootstrap: `multica-pi-sbx bootstrap [--check] [--repo <owner>/<repo>]...` —
  installs `sbx` when it is missing, verifies `sbx login` (the one interactive
  host step), adds the one global `**` TCP egress rule, and creates the global
  and per-repository credential layout with the `kube/`, `aws/` and `gcloud/`
  directories and the built-in `github` proxy source. The launcher renews an
  expired or absent session from the keychain token when the item exists, so a
  run does not stop for a login. `--check` reports the same host state without
  changing it.
- Tests: [tests/run.sh](../tests/run.sh) — the launcher's external behaviour
  against a fake `sbx`, `multica` and `docker`; [tests/image.sh](../tests/image.sh)
  — the manifest and Dockerfile checks, the injection and its revision stamp
  driven against a fake `multica`, and the seed rule driven through the real
  entrypoint; [tests/memory.sh](../tests/memory.sh) — the memory writer, the
  root graph and the audit against a fake `multica` whose edit keeps the real
  CLI's anchored semantics, including the reference crash replayed from a
  transcript pair; no Docker, no microVM and no network.
- Memory: [spec 0004](specs/0004-project-memory.md) — the two documents per
  repository, injected at run start by an extension in the image, written only
  where a run proved something, and read back with their own size — no byte
  cap, no clip; released to `main` by
  [MIR-376](https://multica.ai/miran248/issues/MIR-376).
  `MULTICA_MEMORY_DISABLE=1` turns injection off.
- Memory writer: `image/agent/baseline/agent/bin/memory` — the only supported
  writer, seeded into every seat's agent dir as `~/.pi/agent/bin/memory` and
  documented by `memory --help`. `append-fact` and `append-lesson` write one
  attributed entry; `check` validates the pair; `read` prints it as injection
  carries it; `audit` is the readback described below; `roots` is the root
  graph described below, which writes no store content at all. An entry is a
  `## F<n> — <title>` (or `## L<n> — <title>`) heading
  and one field per line — facts carry `claim`, `verified by`, `source`,
  `status`, `date`; lessons carry `trigger`, `rule`, `predicted`, `observed`,
  `source`, `status`, `date`. `status` is `verified by execution` or `observed
  in review`, and every entry names at least one ticket, because an entry
  without a source or a status is not an entry. `check` fails on either, on a
  heading, field or date the shape has no room for, and on an entry whose
  title a tombstone names; never on a document's size. An append replaces the
  document's `end of memory` line and nothing else, so two runs appending at
  the same moment keep both entries; an append is never refused for size and
  reports the document's new size instead. Folding two
  entries into one that keeps both source tickets is the curator's act, and an
  entry evicted twice stays as a tombstone — the title, not the number, is the
  entry's identity. The command never creates the document pair: a repository's
  curator does, and `check` and the appends name the document that is missing.
  There is no byte cap: `inject.sh` carries each document whole and states the
  same sizes `bin/memory` prints, and `tests/memory.sh` and `tests/image.sh`
  assert both. The end marker is a plain line on purpose:
  the document store escapes markdown's bracket characters and drops HTML
  comments, so `[memory:end]` and `<!-- memory:end -->` do not survive a write
  and cannot anchor an edit.
- Memory audit: `bin/memory audit <project>` — the join that makes keep-or-drop
  a query over records the platform already keeps. It lists the project's
  delivered tickets one page at a time and prints one line per ticket: the
  `memory-revision` stamp injection wrote (or `unstamped`, never an omitted
  row), the number of review send-backs in its timeline, and the token counts
  from its usage. A send-back is a status change out of a review status and
  back into the matching progress status — `in_review` to `in_progress`,
  `spec_review` to `spec_progress` — so a workflow's own pair counts without
  the command naming any workflow's statuses. The last line is the summary, and
  the rate in it is send-backs over delivered tickets:

      summary: 39 delivered tickets, 13 with at least one send-back, 22 send-backs, 0.56 per ticket, 39 unstamped

  That line is the audit's reading against the records the epic's baseline was
  measured on, and it reconciles with the baseline rather than contradicting
  it. The recorded "13 of 40 delivered tickets ... 22 send-backs, 0.55 per
  ticket" counted 40 tickets where the delivered column holds 39: the 40 is the
  project's closed set, and one of its tickets was started and cancelled before
  it ever reached review. The audit counts the delivered (`done`) column, so the
  same records hold the same 13 tickets and the same 22 send-backs over 39
  tickets instead of 40. The numerator the analysis turns on is identical, and
  only the denominator moves, by exactly the ticket that was never delivered. A
  project whose delivered and closed sets coincide reads the same under either
  count.

  The audit writes nothing, works from records that predate the stamp, and
  prints `?` in a column whose read failed rather than stopping the readback;
  the summary then names how many rows were unreadable, so a join that never
  happened cannot read as a healthy zero.
- Injection: `image/agent/baseline/agent/extensions/project-memory/` — one
  `before_agent_start` section named `project-memory`, added to Pi's structured
  prompt sections rather than forced, so an unchanged memory is not a cache
  miss. `inject.sh` resolves the repository from the remote of a checkout under
  the run's working directory, using the same normalization
  `origin_slug`/`sanitize` in `bin/multica-pi-sbx` use — change one, change the
  two others (`bin/memory` resolves the repository the same way) — then reads `memory — <owner>/<repo> (facts)` and `(lessons)` through
  the Multica CLI. A run that has no checkout at injection — an agent workspace
  run starts in an empty directory and makes its checkout afterwards — resolves
  the repository the project its ticket is filed against names, when that
  project names exactly one; that is the only resolution `bin/memory` does not
  share, because a fact is proved in a checkout. There is no byte cap: the
  section carries each document whole and states its size in bytes, and a store
  that outgrows a full read is a curation matter rather than a clip. No
  repository, no pair, a missing CLI or `jq`, a refused
  connection or a malformed document means no section and exactly one line in
  the run log, and the run completes. On a successful read `inject.sh` stamps `memory-revision` on the
  ticket the launcher resolved, as `<facts-rev>/<lessons-rev>/<hash>` — the
  hash is 12 hex of the exact text the prompt carries — so a later audit can
  name the revision a delivery read. A chat run has no ticket and stamps
  nothing; a refused write is one line in the run log and the section still
  reaches the prompt, because no stamp can fail a run.
  `MULTICA_MEMORY_DISABLE=1` returns before anything is read, stamped or logged,
  so it changes nothing else — the memory-off arm of a comparison.
  The store's text is content, not code: it lives in Multica docs, never in this
  repository or the image. The extension has a second job it does with the
  switch on or off: the root graph below. `before_agent_start` opens the run's
  evidence file and records the revision injection read — the only store
  surface the graph touches — `tool_execution_end` appends what a fetch-shaped
  tool fetched, or the path a write produced, and `session_shutdown` writes
  the status the run claims and folds its evidence into its root. A settled
  turn with nothing new to publish folds nothing.
- Run roots: `bin/memory roots …` — the root graph, released to `main` by
  [MIR-385](https://multica.ai/miran248/issues/MIR-385) as the second slice of
  [spec 0004](specs/0004-project-memory.md), and not part of the store. A root
  is a chat session, a ticket or an epic, written `<kind>:<id>`;
  its document — `root — <kind>:<id>` in a `roots` folder — holds one row
  per run: the seat, the run id, the status, the `memory-revision` the run read
  and its artifact count; and the artifacts themselves, each with the URL or
  path, what it was and when. `roots begin` resolves the root from `--root`
  (`MULTICA_ROOT`), the launcher's `MULTICA_TICKET` as `ticket:<key>`, or the
  run's session as `chat:<session id>`. A run under a ticket is rooted at that
  ticket, the scope it serves; an epic-scoped run names its epic with `--root`.
  That is the limit of the epic kind: the launcher exports `MULTICA_TICKET` and
  no `MULTICA_ROOT`, so no run resolves to an epic root by itself — the epic's
  document is written by an explicit `memory roots begin --root epic:<key>`, and
  a launcher change that exports `MULTICA_ROOT` needs no change here. The
  document is created on first use and reused afterwards — a root has no
  curator, so nothing has to exist beforehand.

  `roots begin` opens the run's evidence file beside its session file
  (`<session>.evidence`) and prints the path; `roots artifact` appends one URL
  or path at the moment it lands, so the write is local, cheap, and survives a
  crash up to the line it reached — a torn final line is ignored, never fatal;
  `roots finish` records the status the run claims for itself. `roots fold`
  publishes one run's evidence into its root, and `roots sweep` folds every run
  under a directory and classifies the ones that never wrote a status.
  With no `--sessions` the sweep looks in the agent dir and in every directory a
  run has opened evidence in: a run's session file is not always under the agent
  dir — the launcher mounts the run's own session directory and hands Pi its
  file — so `begin` records where it wrote and the sweep reads that back. The
  record is a hint, not a ledger: the last 20 directories, missing ones skipped,
  and a run never fails because it could not be written.
  Classification reads the transcript: a run whose last record is an error and
  whose transcript ends within 2000 ms of its parent's last record — the session
  header's `parentSession` — was orphaned by teardown, not failed by its own
  logic, and the delta between the two records is kept on its row. A run that
  ends in an error, or on the `aborted` stop reason an interrupted run leaves, is
  not completed: alongside its parent's end it was orphaned, anywhere else it
  failed. The extension
  claims `completed` only when the session quit and the run was not aborted, so
  a replaced or interrupted session is classified rather than asserted. A
  status a run wrote itself is never overwritten, and the sweep never restarts
  anything. `--min-age` leaves a run younger than N seconds for a later sweep,
  for a sweep that must not classify a live run. A run that fetched sources and
  registered none is reported as a finding naming the run and its root.

  Folding the same evidence twice leaves the document unchanged, so a sweep can
  run as often as it likes. This is a run-status sweep over transcripts, not
  `multica-pi-sbx gc`'s removal of a stale sandbox: the two share no code and no
  name. The graph reads and writes no store content (spec 0004, D12): no command
  here opens a facts or lessons document, and `MULTICA_MEMORY_DISABLE=1` changes
  only the revision a run records, because injection is what the switch turns
  off. `tests/memory.sh` asserts that by producing the same root documents with
  the switch on.
- Previous records: [adr/0001](adr/0001-per-epic-sandbox.md) and
  [specs/0001](specs/0001-per-epic-sandbox.md) are superseded by 0003. ADR 0002
  and spec 0002 live on the never-released MIR-270 integration branch and
  are superseded wholesale; they are not on `main`.
