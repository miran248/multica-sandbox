# Index

- Vocabulary: [GLOSSARY.md](../GLOSSARY.md)
- Decisions: [docs/adr/](adr/); approved specs: [docs/specs/](specs/)
- Contract: [specs/0003-docker-sandboxes-harness.md](specs/0003-docker-sandboxes-harness.md);
  decision: [adr/0003-docker-sandboxes-harness.md](adr/0003-docker-sandboxes-harness.md)
- Launcher: `bin/sbx-run` — the overlay merge, the mount set, the preflight, the
  probes and the orphan sweep. It is the runtime profile's command.
- Image: `image/` — the one locally built image, loaded with `sbx template load`
  and pinned by digest.
- Bootstrap: `sbx-run bootstrap` — the host setup and the credential groups.
- Tests: [tests/run.sh](../tests/run.sh) — the launcher's external behaviour
  against a fake `sbx` and a fake `multica`; no Docker and no microVM.
- Previous records: [adr/0001](adr/0001-per-epic-sandbox.md) and
  [specs/0001](specs/0001-per-epic-sandbox.md) are superseded by 0003. ADR 0002
  and spec 0002 live on the never-released `spec/mir-270` integration branch and
  are superseded wholesale; they are not on `main`.
