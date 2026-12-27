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
  the workspace, the project, the ticket and the run, merges the global →
  workspace → project → repo → run overlays, creates the sandbox, registers the
  custom proxy services the run's sidecars declare on that one sandbox, runs
  the preflight, execs Pi, streams the run and removes the sandbox.
- **Host wrapper** — `~/bin/multica-dsh`, installed from `bin/multica-dsh` by
  `bootstrap` and named as the Dsh profile's command. It resolves the same scope
  the launcher resolves, exports the layer `env:` values and the four tool
  configuration paths into the child environment, exports no proxied name, and
  execs `~/bin/dsh`, so the harness's exit status and signals are its own. It
  prints nothing and writes nothing. Not the same thing as the launcher, which
  creates a sandbox; the wrapper delegates the merge and creates none.
- **env readback** — `multica-pi-sbx env --print`: the credential group resolved
  for one scope — the global → workspace → project → repository merge, the four
  tool configuration paths, and a proxied credential reported rather than
  resolved — a sidecar name with its declared placeholder, a built-in service by
  its service name — printed with no sandbox and no `sbx` call, so it answers with
  the daemon stopped. A
  missing scope is silent on stdout, named on stderr, and exits 0. `--json`
  carries the supplying scope beside each name; `--export` omits proxied names
  and services, and `--print` names the default rendering rather than a mode.
- **Run overlay** — the `sbxenv.yaml` the launcher generates for one run,
  outside every checkout: the sandbox name, the mount set, the image pin and
  the run's environment. It is the last layer of the global → workspace →
  project → repo → run merge.
- **Credential group** — the credentials for one credential scope, rooted at
  `${XDG_CONFIG_HOME:-$HOME/.config}/multica-sbx` (never `~/.config/sbx`): a
  workspace file keyed by `MULTICA_WORKSPACE_ID`, a project file keyed by the run's
  project, a per-repository file keyed by the normalized `origin`, and `kube/`,
  `aws/` and `gcloud/` directories at each of those three levels. The three
  groups carry the same surfaces — they differ in specificity, not capability.
  The global layer is `sbx`'s own host layer, with its built-in services and no
  custom service; the run overlay is generated. A custom proxy service is
  declared in a mode-0600 sidecar beside the layer whose scope it belongs to. A
  group delivers a credential by the sbx proxy, a read-only directory mount or
  an environment variable.
- **Custom-secret sidecar** — the `<layer>.secrets.yaml` file beside a scoped
  credential layer, mode 0600, read only by the launcher and never handed to
  `sbx`: one entry per custom proxy service, with its host, environment name,
  placeholder and one source. The launcher writes each placeholder into the run
  overlay and registers the entry on the run's sandbox alone.
- **Preflight** — the optional `.multica/preflight` at a repository root. It
  runs inside the sandbox after create and before Pi, from the run root, and a
  non-zero exit fails the run.
- **Image pin** — the digest of the one locally built image, recorded in
  `image.json` and named by every run with `pullPolicy: never`. A tag is never
  the pin.
- **Task workdir** — the directory the runtime hands a run, mounted at its
  identical absolute host path. It must be under `$HOME`, anywhere including
  `~/projects/<owner>/<repo>` for an in-place `local_directory` checkout. It
  holds the run's checkouts rather than being one, so it is not always the
  repository: the **run root** — where the shell, the preflight and the
  toolchain install are placed — is the workdir when it is a checkout, the
  single checkout it holds, else the workdir.
- **Agent dir** — the persistent per-agent Pi home under
  `$XDG_STATE_HOME/sbx/agents/<agent-name>`, mounted at its identical host path
  and the only run data that survives a sandbox removal.
- **Session dir** — the directory of the run's `--session` file, mounted at its
  identical host path so a resumed run resolves.
- **Project** — the Multica project a run belongs to, and the credential scope
  between the workspace and the repository. It is keyed by
  `MULTICA_PROJECT_ID`, else by the project of the issue the daemon's task
  marker names; a ticket resolved from the branch or `SBX_TICKET` names no
  issue and therefore no project. With neither the run has no project scope and
  nothing is said about it. A project holds many repositories. Not the same
  thing as **Repo key**.
- **Repo key** — the repository key the credentials and the sandbox name are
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

The words *scope*, *lease*, *ticket box*, *block*, *zone*, *store*, *envelope*,
*tunnels* and *driver* are retired with `msbx` and do not describe the current
repository. The memory vocabulary is retired with [ADR
0005](docs/adr/0005-repository-docs-as-memory.md): a repository's documents are
its memory.
