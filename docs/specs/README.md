# Specs

Approved specs only. One file per result, cited by the Multica issue that
approved it at a commit.

- [0007 — The image's version story: every declared pin is asserted, and the
  tag is the repository's version](0007-the-image-version-story.md)
  ([MIR-511](https://multica.ai/miran248/issues/MIR-511)) — approved by the merge
  of its pull request as `0e0b2c1` on `MIR-511`, and released to `main` by
  [MIR-517](https://multica.ai/miran248/issues/MIR-517). Three classes of pin in
  `image/manifest.json`, each with the assertion the build owes it;
  `base_os` asserted against the base the digest names; the base template's
  values re-read from the template when the digest moves; the image tag the
  repository version release-please owns, with `next_image_tag`'s counter
  deleted; the build, the load and the pin a stated host step with its readback
  recorded in ADR 0006's shape; and `docs/specs/0001-per-epic-sandbox.md`
  deleted with its routes. Decision:
  [ADR 0003](../adr/0003-docker-sandboxes-harness.md), revision 7.
- [0006 — The repository records the operator state `main`
  owes](0006-operator-state.md)
  ([MIR-461](https://multica.ai/miran248/issues/MIR-461)) — approved by the merge
  of its pull request as `ae1b031` on `MIR-459`, and released to `main` by
  [MIR-465](https://multica.ai/miran248/issues/MIR-465). The `Operator state`
  section of [AGENTS.md](../AGENTS.md) records the expected state, the step, the
  read and the last snapshot; nothing verifies it. Decision:
  [ADR 0006](../adr/0006-the-operator-state-record-lives-in-the-repository.md).
- [0005 — Sandboxes install the toolchains a repository declares, cached on the
  host](0005-declared-toolchains.md)
  ([MIR-409](https://multica.ai/miran248/issues/MIR-409)) — approved by the merge
  of its pull request as `64d3a86` on `MIR-409`, and released to `main` by
  [MIR-414](https://multica.ai/miran248/issues/MIR-414). Three delivery slices
  followed the approval: [MIR-411](https://multica.ai/miran248/issues/MIR-411)
  the image, [MIR-412](https://multica.ai/miran248/issues/MIR-412) the launcher,
  [MIR-413](https://multica.ai/miran248/issues/MIR-413) the record. It amends
  [ADR 0003](../adr/0003-docker-sandboxes-harness.md).
- [0003 — Sandbox-native harness: Pi per run in Docker Sandboxes](0003-docker-sandboxes-harness.md)
  ([MIR-333](https://multica.ai/miran248/issues/MIR-333)) — approved on MIR-332,
  released to `main` as `95c9fc9`; amended by
  [MIR-340](https://multica.ai/miran248/issues/MIR-340) — the launcher is
  `multica-pi-sbx` — released to `main` as `f1cb3d6`
  ([MIR-343](https://multica.ai/miran248/issues/MIR-343)); amended again by
  [MIR-357](https://multica.ai/miran248/issues/MIR-357) for keychain sign-in,
  the image configuration and the cutover runbook.
- 0002 — Container harness and per-scope sandbox was approved on the
  never-released MIR-270 integration branch. It is superseded by 0003
  and kept there as history; it is not on `main`.

Spec 0001's contract for the `msbx` box is retired with that machinery, as
[spec 0007](0007-the-image-version-story.md) records; the decision it served
stays in [ADR 0001](../adr/0001-per-epic-sandbox.md).
