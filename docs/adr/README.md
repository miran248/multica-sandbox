# Decisions

One decision per file, dated, immutable once accepted. Supersede rather than
edit.

- [0010 — The run commits as the account, resolved
  host-side](0010-the-run-commits-as-the-account.md) — accepted; directed by
  miran on 2026-12-12 and amended in place by
  [MIR-860](https://multica.ai/miran248/issues/MIR-860). The launcher resolves
  the identity and the entrypoint writes it and exports the four standard Git
  identity variables, so no run chooses one, and the history stops gaining
  authors who do not exist.

- [0009 — The repository runs no CI workflow](0009-the-repository-runs-no-ci.md)
  ([MIR-569](https://multica.ai/miran248/issues/MIR-569)) — accepted; directed by
  miran on 2026-12-10. The check is the local run, its shellcheck file list moves
  to `AGENTS.md`, and the ruleset that required `launcher` is removed by the
  human lane, taking the strict up-to-date switch with it.

- [0008 — The credential group is readable outside a sandbox](0008-the-credential-group-is-readable-outside-a-sandbox.md)
  ([MIR-523](https://multica.ai/miran248/issues/MIR-523)) — accepted; approved
  by the merge of its specification's pull request into `MIR-523`, the epic that
  owns it. It gives the host seat the group a sandbox already receives: one
  readback verb over the launcher's own resolver, one `multica-dsh` wrapper the
  bootstrap installs, and no second copy of any secret.

- [0007 — The checkout a run is handed is task-local over a read-only
  cache](0007-the-task-local-checkout.md)
  ([MIR-470](https://multica.ai/miran248/issues/MIR-470)) — accepted; approved
  by the merge of its specification's pull request into `MIR-470`, the epic that
  owns it. It amends 0003's mount set with one read-only row, and the launcher
  prepares the checkout before the sandbox exists.

- [0006 — The operator state record lives in the repository](0006-the-operator-state-record-lives-in-the-repository.md)
  ([MIR-461](https://multica.ai/miran248/issues/MIR-461)) — accepted; approved
  by the merge of its specification's pull request into `MIR-459`, which is the
  epic that owns this read, and released to `main` by
  [MIR-465](https://multica.ai/miran248/issues/MIR-465). `AGENTS.md` carries the
  expected state, the step, the read and the last read's snapshot; nothing
  verifies it.
- [0005 — Repository docs are the only memory: AGENTS.md, ADRs and
  specs](0005-repository-docs-as-memory.md)
  ([MIR-415](https://multica.ai/miran248/issues/MIR-415),
  [MIR-416](https://multica.ai/miran248/issues/MIR-416)) — accepted;
  supersedes 0004, which stays in this directory as the decision it was.
  `AGENTS.md` carries the executable facts, `docs/adr/` the decisions,
  `docs/specs/` the contracts; nothing is injected into a run's prompt from
  outside its repository.
- 0004 — one curated store per repository, injected at run start
  ([MIR-368](https://multica.ai/miran248/issues/MIR-368)) — accepted; released
  to `main` by [MIR-376](https://multica.ai/miran248/issues/MIR-376) and
  [MIR-385](https://multica.ai/miran248/issues/MIR-385). Superseded by
  [0005](0005-repository-docs-as-memory.md), which records the reversal; its
  file stays here, and 0005 links it.
- [0003 — One Docker Sandbox per run, Pi inside, and the `msbx` box
  retired](0003-docker-sandboxes-harness.md)
  ([MIR-332](https://multica.ai/miran248/issues/MIR-332)) — accepted; released
  to `main` as `95c9fc9` and amended by
  [MIR-340](https://multica.ai/miran248/issues/MIR-340),
  [MIR-409](https://multica.ai/miran248/issues/MIR-409),
  [MIR-477](https://multica.ai/miran248/issues/MIR-477),
  [MIR-483](https://multica.ai/miran248/issues/MIR-483),
  [MIR-504](https://multica.ai/miran248/issues/MIR-504),
  [MIR-511](https://multica.ai/miran248/issues/MIR-511),
  [MIR-650](https://multica.ai/miran248/issues/MIR-650),
  [MIR-677](https://multica.ai/miran248/issues/MIR-677) and
  [MIR-982](https://multica.ai/miran248/issues/MIR-982) — revisions 2–10, the
  ones its own status line records. Revision 10 keeps the shared `sandboxd`
  outside run cleanup: one ensure before the first `sbx` call, `sbx daemon
  status --json` as the only probe, a stopped daemon started only through the
  bootstrap-owned macOS LaunchAgent or Linux `setsid` with the run environment
  scrubbed, and a running daemon never stopped, restarted, booted out or
  force-kickstarted. Supersedes ADR 0001 and ADR 0002; the
  contract is [spec 0003](../specs/0003-docker-sandboxes-harness.md), the
  toolchain revision's is [spec 0005](../specs/0005-declared-toolchains.md), the
  version revision's is
  [spec 0007](../specs/0007-the-image-version-story.md), the run-root
  revision's is
  [spec 0008](../specs/0008-the-run-starts-in-its-checkout.md), and the
  run-input revision's is
  [spec 0009](../specs/0009-the-run-keeps-its-input.md).
- [0001 — One sandbox namespace per epic on Docker
  Compose](0001-per-epic-sandbox.md)
  ([MIR-178](https://multica.ai/miran248/issues/MIR-178)) — accepted; superseded
  by 0003.
- 0002 — recorded on the never-released MIR-270 integration branch and
  superseded wholesale by 0003; it is not on `main`.
