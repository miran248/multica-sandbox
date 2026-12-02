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
  `multica`, and the seed rule driven through the real entrypoint; no Docker,
  no microVM and no network.
- Memory: [spec 0004](specs/0004-project-memory.md) — the two documents per
  repository, injected at run start by an extension in the image, written only
  where a run proved something, revised under a budget the check enforces.
  `bin/memory` is the only writer; `MULTICA_MEMORY_DISABLE=1` turns injection
  off.
- Injection: `image/agent/baseline/agent/extensions/project-memory/` — one
  `before_agent_start` section named `project-memory`, added to Pi's structured
  prompt sections rather than forced, so an unchanged memory is not a cache
  miss. `inject.sh` resolves the repository from the remote of a checkout under
  the run's working directory, using the same normalization
  `origin_slug`/`sanitize` in `bin/multica-pi-sbx` use — change one, change the
  other — then reads `memory — <owner>/<repo> (facts)` and `(lessons)` through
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
