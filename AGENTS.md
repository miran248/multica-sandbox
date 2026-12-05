# multica-sandbox

This file is the repository's memory of executable facts, traps and routes; agent behavior comes from the workspace agent contract.

- Knowledge index: [docs/README.md](docs/README.md)
- Vocabulary: [GLOSSARY.md](GLOSSARY.md); decisions: [docs/adr/](docs/adr/); approved specs: [docs/specs/](docs/specs/)
- Contract: [spec 0003](docs/specs/0003-docker-sandboxes-harness.md); decision: [ADR 0003](docs/adr/0003-docker-sandboxes-harness.md)
- Memory: [ADR 0005](docs/adr/0005-repository-docs-as-memory.md) — these
  documents are the only memory: this file for executable facts, traps and
  routes; `docs/adr/` for decisions; `docs/specs/` for contracts. Nothing is
  injected into a run's prompt from outside its repository.
- This repository owns the launcher, the image and the spec. A project's stack is declared in its own repository and started by its `.multica/preflight` inside the sandbox.

## How to check a change

The check is `shellcheck` over the file list in `.github/workflows/ci.yml` plus
`tests/run.sh` and `tests/image.sh`. None of the three needs Docker, `sbx` or a
sandbox, so a change is verifiable wherever it is written. A new shell file is
unlinted until that list names it. `shellcheck` is this repository's own
declaration: it is `.tool-versions`' `shellcheck 0.10.0`, and a run installs it
before the agent starts, so there is no other install step.
`bin/multica-pi-sbx --probe` and a real sandbox from the pinned image are the
delivery and release steps, not the check.

## Supported platform

`linux/arm64` is the supported platform for now. The pin is an arm64 image,
and an `image build` for `linux/amd64` on this host cannot finish: it fails
inside the pinned base image's GNU tar under amd64 emulation (`Function not
implemented`), while the same archive extracts there with Python's `tarfile`
and with an older `tar` — so the wall is the host's emulation, not the manifest
or the Dockerfile. Decision:
[MIR-455](https://multica.ai/miran248/issues/MIR-455), 2026-12-05.

- An image or ops ticket on this host needs one arm64 build and pin. It does
  not need a two-platform build, and must not claim one.
- A ticket that wants an amd64 build names the host or CI that can build it,
  and does not assume this host can.
- `image/manifest.json` keeps its amd64 pins and the Dockerfile its per-arch
  args; `validate_manifest` and `tests/image.sh` keep asserting them. Those
  entries are retained for a future x86_64 host or CI and are not
  build-verified here — they are an option, not a promise. Removing them is its
  own decision and ticket.

## Traps

- Every version, image and checksum the build uses lives in
  `image/manifest.json`. The Dockerfile takes them as build args and asserts
  each one at the end of the build, so a missing or moved tool fails the build
  rather than a run. Change a version there, never in the Dockerfile.
- The run overlay passes `SBX_AGENT_DIR`. `image/entrypoint.sh` seeds that
  directory from `/opt/sbx/agent/baseline` whenever the image digest changes,
  clears the image's `agent/extensions` and `agent/bin` trees before copying,
  applies `roles/<role>/` over it, and symlinks `~/.pi` at it. Those two trees
  are the image's, not the seat's: a digest change replaces them whole, so an
  extension a seat adds there is gone at the next image change — keep durable
  state (sessions, credentials, project state) outside them. Pi's global
  directory is therefore `$SBX_AGENT_DIR/agent`, so a global extension is
  `$SBX_AGENT_DIR/agent/extensions/<name>/`.
- Only `MULTICA_*` host variables reach the run overlay, plus `MULTICA_CLI_PATH`
  pointing at the in-image CLI. A host variable named anything else is absent
  inside the sandbox, so a value that has to cross is a launcher change.

## Review classes

- Never create a real workspace object to learn an output shape: agents have no
  document or folder delete, so the object outlives the experiment. Carry the
  shape as a fixture instead.
- Gate a seed on the image digest, not on a marker's presence: a marker records
  that a seed happened, never which image produced it, so a corrected file
  never reaches the seats that have run longest.
- Check extension code against the pinned package's own types, not a stub: a
  stub accepts a field or a hook the API never sends, and the defect passes CI.
- Name every consumer of a value a change retires: survey the whole
  repository, not only the files the change edits, and prove the removal on the
  real check — a retired manifest key stayed required by the launcher's own
  validation (MIR-410).
