# multica-sandbox

Routing only — agent behavior comes from the workspace agent contract.

- Knowledge index: [docs/README.md](docs/README.md)
- Vocabulary: [GLOSSARY.md](GLOSSARY.md); decisions: [docs/adr/](docs/adr/); approved specs: [docs/specs/](docs/specs/)
- Contract: [spec 0003](docs/specs/0003-docker-sandboxes-harness.md); decision: [ADR 0003](docs/adr/0003-docker-sandboxes-harness.md)
- Memory: [ADR 0005](docs/adr/0005-repository-docs-as-memory.md) — these
  documents are the only memory: this file for executable facts, traps and
  routes; `docs/adr/` for decisions; `docs/specs/` for contracts. Nothing is
  injected into a run's prompt from outside its repository.
- Verification: `shellcheck bin/multica-pi-sbx`, `tests/run.sh`,
  `bin/multica-pi-sbx --probe`, and a real sandbox from the pinned image on
  macOS 15 or Linux
- This repository owns the launcher, the image and the spec. A project's stack is declared in its own repository and started by its `.multica/preflight` inside the sandbox.
