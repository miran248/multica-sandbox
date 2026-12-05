# Specs

Approved specs only. One file per result, cited by the Multica issue that
approved it at a commit.

- [0005 — Sandboxes install the toolchains a repository declares, cached on the
  host](0005-declared-toolchains.md) (MIR-409) — proposed; the merge of its pull
  request on MIR-409 approves it. Three delivery slices follow it, MIR-411 the
  image, MIR-412 the launcher, MIR-413 the record, released by MIR-414. It amends
  [ADR 0003](../adr/0003-docker-sandboxes-harness.md).
- [0004 — Project memory: one curated store per repository, injected at run
  start](0004-project-memory.md) ([MIR-368](https://multica.ai/miran248/issues/MIR-368))
  — approved on MIR-368 and released to `main` in two slices:
  [MIR-376](https://multica.ai/miran248/issues/MIR-376) released the store and
  its injection, [MIR-385](https://multica.ai/miran248/issues/MIR-385) released
  the root graph from [MIR-383](https://multica.ai/miran248/issues/MIR-383)
  under the same contract. The decision is
  [ADR 0004](../adr/0004-project-memory.md).
- [0003 — Sandbox-native harness: Pi per run in Docker Sandboxes](0003-docker-sandboxes-harness.md)
  ([MIR-333](https://multica.ai/miran248/issues/MIR-333)) — approved on MIR-332,
  released to `main` as `95c9fc9`; amended by
  [MIR-340](https://multica.ai/miran248/issues/MIR-340) — the launcher is
  `multica-pi-sbx` — released to `main` as `f1cb3d6`
  ([MIR-343](https://multica.ai/miran248/issues/MIR-343)); amended again by
  [MIR-357](https://multica.ai/miran248/issues/MIR-357) for keychain sign-in,
  the image configuration and the cutover runbook.
- [0001 — Per-epic sandbox on Docker Compose](0001-per-epic-sandbox.md)
  ([MIR-178](https://multica.ai/miran248/issues/MIR-178)) — approved; superseded
  by 0003.
- 0002 — Container harness and per-scope sandbox was approved on the
  never-released MIR-270 integration branch. It is superseded by 0003
  and kept there as history; it is not on `main`.
