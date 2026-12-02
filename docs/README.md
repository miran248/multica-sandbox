# Index

- Vocabulary: [GLOSSARY.md](../GLOSSARY.md)
- Decisions: [docs/adr/](adr/); approved specs: [docs/specs/](specs/)
- Contract: [specs/0003-docker-sandboxes-harness.md](specs/0003-docker-sandboxes-harness.md);
  decision: [adr/0003-docker-sandboxes-harness.md](adr/0003-docker-sandboxes-harness.md)
- Launcher: `bin/multica-pi-sbx` — the overlay merge, the mount set, the
  preflight, the probes and the orphan sweep. It is the runtime profile's
  command.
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
  — the manifest and Dockerfile checks, the injection driven against a fake
  `multica`, and the seed rule driven through the real entrypoint;
  [tests/memory.sh](../tests/memory.sh) — the memory writer against a fake
  `multica` whose edit keeps the real CLI's anchored semantics; no Docker, no
  microVM and no network.
- Memory: [spec 0004](specs/0004-project-memory.md) — the two documents per
  repository, injected at run start by an extension in the image, written only
  where a run proved something, revised under a budget the check enforces.
  `MULTICA_MEMORY_DISABLE=1` turns injection off.
- Memory writer: `image/agent/baseline/agent/bin/memory` — the only supported
  writer, seeded into every seat's agent dir as `~/.pi/agent/bin/memory` and
  documented by `memory --help`. `append-fact` and `append-lesson` write one
  attributed entry; `check` validates the pair; `read` prints it as injection
  carries it. An entry is a `## F<n> — <title>` (or `## L<n> — <title>`) heading
  and one field per line — facts carry `claim`, `verified by`, `source`,
  `status`, `date`; lessons carry `trigger`, `rule`, `predicted`, `observed`,
  `source`, `status`, `date`. `status` is `verified by execution` or `observed
  in review`, and every entry names at least one ticket, because an entry
  without a source or a status is not an entry. `check` fails on either, on a
  document over its budget (2560 bytes of facts, 1536 of lessons), on a
  heading, field or date the shape has no room for, and on an entry whose
  title a tombstone names. An append replaces the document's `end of memory`
  line and nothing else, so two runs appending at the same moment keep
  both entries; an append that would cross the budget refuses, names the fold
  requirement and writes nothing, so nothing is evicted silently. Folding two
  entries into one that keeps both source tickets is the curator's act, and an
  entry evicted twice stays as a tombstone — the title, not the number, is the
  entry's identity. The command never creates the document pair: a repository's
  curator does, and `check` and the appends name the document that is missing.
  The budgets are the same numbers `inject.sh` injects under, and
  `tests/memory.sh` asserts that. The end marker is a plain line on purpose:
  the document store escapes markdown's bracket characters and drops HTML
  comments, so `[memory:end]` and `<!-- memory:end -->` do not survive a write
  and cannot anchor an edit.
- Injection: `image/agent/baseline/agent/extensions/project-memory/` — one
  `before_agent_start` section named `project-memory`, added to Pi's structured
  prompt sections rather than forced, so an unchanged memory is not a cache
  miss. `inject.sh` resolves the repository from the remote of a checkout under
  the run's working directory, using the same normalization
  `origin_slug`/`sanitize` in `bin/multica-pi-sbx` use — change one, change the
  two others (`bin/memory` resolves the repository the same way) — then reads `memory — <owner>/<repo> (facts)` and `(lessons)` through
  the Multica CLI. Facts are capped at 2560 bytes and lessons at 1536; a
  document over its budget is clipped to it with a line that says so. No
  checkout, no pair, a missing CLI or `jq`, a refused connection or a malformed
  document means no section and exactly one line in the run log, and the run
  completes. `MULTICA_MEMORY_DISABLE=1` returns before anything is read, so it
  logs nothing and changes nothing else — the memory-off arm of a comparison.
  The store's text is content, not code: it lives in Multica docs, never in this
  repository or the image.
- Previous records: [adr/0001](adr/0001-per-epic-sandbox.md) and
  [specs/0001](specs/0001-per-epic-sandbox.md) are superseded by 0003. ADR 0002
  and spec 0002 live on the never-released MIR-270 integration branch and
  are superseded wholesale; they are not on `main`.
