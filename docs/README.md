# Index

- Vocabulary: [GLOSSARY.md](../GLOSSARY.md)
- Knowledge: [adr/0005-repository-docs-as-memory.md](adr/0005-repository-docs-as-memory.md)
  — what this repository keeps and where: `AGENTS.md` for executable facts,
  traps and routes; `docs/adr/` for decisions; `docs/specs/` for contracts.
  Nothing is injected into a run's prompt from outside the repository.
- Decisions: [docs/adr/](adr/); approved specs: [docs/specs/](specs/)
- Contract: [specs/0003-docker-sandboxes-harness.md](specs/0003-docker-sandboxes-harness.md);
  decision: [adr/0003-docker-sandboxes-harness.md](adr/0003-docker-sandboxes-harness.md).
  The image's version story — the three classes of pin, the base template's
  values, and the tag as the repository version release-please owns — is
  [spec 0007](specs/0007-the-image-version-story.md).
- Launcher: `bin/multica-pi-sbx` — the overlay merge, the mount set, the
  preflight, the probes and the orphan sweep. It is the runtime profile's
  command. The overlay exports the ticket it resolved as `MULTICA_TICKET`, in
  the same lowercase form the sandbox name uses, so a run names the ticket it
  serves without re-deriving it from a branch or a marker file; a chat run
  resolves to a session key, not a ticket, and exports nothing. It also resolves
  the run's git identity — the profile's git fields, else the host's global git
  config, else the profile's name and address — and the entrypoint writes it
  into the sandbox's config and exports the four standard Git identity
  variables from it before Pi starts, so no run sets one (spec 0003's eleventh
  amendment, [ADR 0010](adr/0010-the-run-commits-as-the-account.md)).
- Image: [image/README.md](../image/README.md) — the one locally built image
  and `image/manifest.json`, its only version source.
  `multica-pi-sbx image build` builds, `sbx template load`s and pins it by
  digest; `image check` validates the manifest and `image verify` re-runs Pi
  from the pin. The tag is `sbx-pi:<version>` — the repository version
  [spec 0007](specs/0007-the-image-version-story.md) defines — and a tag is
  never the pin. The entrypoint seeds the mounted agent dir from the image's
  baseline whenever `SBX_IMAGE_DIGEST` differs from the digest recorded in
  `.sbx-seed`, so an image change reaches an agent dir that already exists. A
  re-seed replaces the two trees the image owns: it clears `agent/extensions`
  and `agent/bin` before copying, so the baseline decides what they hold and
  neither a file an earlier image seeded nor an extension a seat added there
  survives. Everything else is left alone — sessions, credentials and project
  state.
  `SBX_PI_BIN`, `SBX_BASELINE_DIR` and `SBX_ROLES_DIR` override the image's
  paths and exist only so the checks can drive the entrypoint against a
  fixture tree.
- Bootstrap: `multica-pi-sbx bootstrap [--check] [--workspace <uuid>]
  [--project <uuid>] [--repo <owner>/<repo>]...` — installs `sbx` when it is
  missing, verifies `sbx login` (the one interactive host step), adds the one
  global `**` TCP egress rule, declares the four `sbx` settings a run never uses
  — `model.server.enabled=false`, `browser.enabled=false`,
  `ssh.agentForwardingEnabled=false` and `telemetry.disabled=true`, written only
  when they differ and reported by `--check`, with their restart classes in
  [README.md](../README.md#host-setup); creates the durable temp root
  `$XDG_STATE_HOME/sbx/tmp` (0700) that every `sbx` call runs under, on the same
  terms and reported by the same `--check`; and creates the credential layout:
  the global layer, the per-repository layers with their `kube/`, `aws/` and
  `gcloud/`
  directories and the built-in `github` proxy source, and `workspaces/` and
  `projects/` beside them. Given a workspace id — from `--workspace` or
  `MULTICA_WORKSPACE_ID` — it also scaffolds that workspace's layer and its
  `.secrets.yaml` sidecar and three directories at 0600 and 0700 respectively;
  given a project id — from `--project` or `MULTICA_PROJECT_ID` — the same for
  that project's layer, sidecar and three directories, from commented
  skeletons, never overwriting one that exists. The launcher renews an expired
  or absent session from the keychain token when the item exists, so a run does
  not stop for a login. `--check` reports the same host state without
  changing it, and reports every scope path it resolved for the ids it was
  given; with no id it reports the directory alone and names the input it
  lacks.
- Tests: [tests/run.sh](../tests/run.sh) — the launcher's external behaviour
  against a fake `sbx`, `multica` and `docker`; [tests/image.sh](../tests/image.sh)
  — the manifest and Dockerfile checks and the seed rule driven through the real
  entrypoint; no Docker, no microVM and no network.
- Previous records: [adr/0001](adr/0001-per-epic-sandbox.md) is superseded by
  0003 and stays as the decision it was; the `msbx` contract it decided for is
  retired with that machinery, as [ADR 0005](adr/0005-repository-docs-as-memory.md)
  provides. ADR 0002 and spec 0002 live on the never-released MIR-270
  integration branch and are superseded wholesale; they are not on `main`.
