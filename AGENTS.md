# multica-sandbox

Routing only — agent behavior comes from the workspace agent contract.

- Knowledge index: [docs/README.md](docs/README.md)
- Vocabulary: [GLOSSARY.md](GLOSSARY.md); decisions: [docs/adr/](docs/adr/); approved specs: [docs/specs/](docs/specs/)
- Contract: [spec 0003](docs/specs/0003-docker-sandboxes-harness.md); decision: [ADR 0003](docs/adr/0003-docker-sandboxes-harness.md)
- Project memory: [spec 0004](docs/specs/0004-project-memory.md) — the two
  documents per repository, injected at run start, written only on proof and
  read back with their own size — no byte cap; decision:
  [ADR 0004](docs/adr/0004-project-memory.md)
- Verification: `shellcheck bin/multica-pi-sbx`, `tests/run.sh`,
  `bin/multica-pi-sbx --probe`, and a real sandbox from the pinned image on
  macOS 15 or Linux. `shellcheck` is this repository's own declaration: it is in
  `.tool-versions` as `shellcheck 0.10.0`, and a run installs it before the agent
  starts — there is no other install step.
- This repository owns the launcher, the image and the spec. A project's stack is declared in its own repository and started by its `.multica/preflight` inside the sandbox.
