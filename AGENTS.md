# multica-sandbox

Routing only — agent behavior comes from the workspace agent contract.

- Knowledge index: [docs/README.md](docs/README.md)
- Vocabulary: [GLOSSARY.md](GLOSSARY.md); decisions: [docs/adr/](docs/adr/); approved specs: [docs/specs/](docs/specs/)
- Contract: [spec 0003](docs/specs/0003-docker-sandboxes-harness.md); decision: [ADR 0003](docs/adr/0003-docker-sandboxes-harness.md)
- Verification: `shellcheck bin/sbx-run tests/run.sh tests/image.sh tests/fake-sbx tests/fake-multica tests/fake-docker image/entrypoint.sh`, `tests/run.sh`, `tests/image.sh`, `bin/sbx-run --probe`, and a real sandbox from the pinned image on macOS 15 or Linux
- This repository owns the launcher, the image and the spec. A project's stack is declared in its own repository and started by its `.multica/preflight` inside the sandbox.
