# Glossary

Terms this repository uses in one specific sense. The vocabulary changed with
[spec 0003](docs/specs/0003-docker-sandboxes-harness.md): the harness runs in a
per-run **sandbox**, and the `msbx` service box is retired.

- **Run** — one Multica daemon task. A ticket's retry, follow-up or stage move
  is a separate run. A chat message is a run with no ticket.
- **Sandbox** — the Docker Sandbox (`sbx` microVM) created for one run. It
  carries Pi, the in-image Multica CLI, the project's services and a private
  Docker daemon; it is removed when the run ends.
- **Launcher** — `multica-pi-sbx`, the runtime profile's command. It resolves
  the project, the ticket and the run, merges the global → per-repository →
  run overlays, creates the sandbox, runs the preflight, execs Pi, streams the
  run and removes the sandbox.
- **Run overlay** — the `sbxenv.yaml` the launcher generates for one run,
  outside every checkout: the sandbox name, the mount set, the image pin and
  the run's environment. It is the last layer of the global → per-repository →
  run merge.
- **Credential group** — the credentials for one repository: a global file, a
  per-repository file keyed by the normalized `origin`, and per-repository
  `kube/`, `aws/` and `gcloud/` directories. A group delivers a credential by
  the sbx proxy, a read-only directory mount or an environment variable.
- **Preflight** — the optional `.multica/preflight` at a repository root. It
  runs inside the sandbox after create and before Pi, from the task workdir,
  and a non-zero exit fails the run.
- **Image pin** — the digest of the one locally built image, recorded in
  `image.json` and named by every run with `pullPolicy: never`. A tag is never
  the pin.
- **Task workdir** — the checkout a run works in, mounted at its identical
  absolute host path. It must be under `$HOME` and never under `~/projects`.
- **Agent dir** — the persistent per-agent Pi home under
  `$XDG_STATE_HOME/sbx/agents/<agent-name>`, mounted at its identical host path
  and the only run data that survives a sandbox removal.
- **Session dir** — the directory of the run's `--session` file, mounted at its
  identical host path so a resumed run resolves.
- **Project** — the repository key the credentials and the sandbox name are
  grouped by. It comes from `SBX_PROJECT`, else the normalized `origin`, else
  the checkout basename.
- **Ticket** — the issue key a run belongs to (`mir-42`), resolved from the
  daemon's task-context marker, the worktree branch or `SBX_TICKET`.
- **Epic** — the parent issue that owns a slice. Its integration branch is the
  epic's key (`MIR-332`); its release is the final child.
- **Service** — a process the project runs inside the sandbox's Docker daemon,
  reached by its Compose name and container port.
- **Stateful database** — a database whose data must survive a run. It stays
  outside the sandbox as a cluster or host Compose service and is reached
  through a port-forward or `host.docker.internal`.
- **Throwaway database** — a database inside the sandbox, seeded from a tiny
  fixture and removed with the run. There is no dump store and no promotion.
- **Probe** — `multica-pi-sbx --version`, `--probe` or `--list-models`. A
  probe answers from the image pin with no project and no sandbox. Model
  discovery (`--mode rpc` with `--no-session` and no run context) answers from
  the same pin and is grouped with the probes: it creates no sandbox either.
- **Model catalog** — the two Pi RPC answers (`get_state`,
  `get_available_models`) recorded in the image pin as `rpc_state` and
  `rpc_models`. It carries the per-model thinking-level map the compatibility
  table lacks, and it is what the platform checks a run's declared thinking
  level against.
- **Orphan sweep** — `multica-pi-sbx gc`: it removes a sandbox whose run
  record is stale or whose run is gone, and never one with a live record.

- **Project memory** — the curated knowledge a repository accumulates: one
  facts document and one lessons document, in Multica docs, keyed by the
  repository's normalized `origin` slug. Injected into every seat's prompt at
  run start; [spec 0004](docs/specs/0004-project-memory.md).
- **Memory entry** — one attributed unit in a memory document: a fact carries a
  claim, the command that verified it and its source ticket; a lesson carries
  trigger → rule → predicted → observed and its source ticket. Both carry a
  verification status and a date. An entry with no source ticket is not an
  entry.
- **Memory revision** — the pair of document revisions a run read, plus a short
  hash of the injected text, stamped on the ticket as `memory-revision`. It is
  what the audit joins to a review outcome.
- **Root** — the ticket, chat session or epic a run belongs to, and the document
  that lists its runs and their artifacts. A root outlives every run under it.
- **Artifact** — something a run produced or fetched that a later reader may
  need: a URL, a path, a finding. It is recorded under the root, with the run
  that produced it.
- **Orphan run** — a run whose parent ends while it is still working, so it is
  torn down mid-step. It is classified from the transcripts by the run-status
  sweep, never claimed by the run itself; not to be confused with the sandbox
  orphan sweep (`multica-pi-sbx gc`).
- **Run-status sweep** — the pass that folds pending evidence into roots and
  marks a run completed, failed or orphaned from its transcript. It restarts
  nothing and never overwrites a status a run wrote.
- **Kill switch** — `MULTICA_MEMORY_DISABLE=1`. It suppresses injection and
  changes nothing else, which is what makes a memory-off arm comparable.

The words *scope*, *lease*, *ticket box*, *block*, *zone*, *store*, *envelope*,
*tunnels* and *driver* are retired with `msbx` and do not describe the current
repository.
