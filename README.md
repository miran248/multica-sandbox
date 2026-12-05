# multica-sandbox

One Docker Sandbox per run, with Pi inside, on the machine that runs the agent.
The `multica-pi-sbx` launcher creates the sandbox, mounts the run's paths, runs
the project's preflight, execs Pi, streams the task and removes the sandbox. The
project's services run in the sandbox's own Docker Engine; a stateful database
stays outside. The host keeps Docker, `sbx`, the launcher and the image — no
`msbx` box or its host-side state.

The contract is [spec 0003](docs/specs/0003-docker-sandboxes-harness.md); the
decision and the rejected alternatives are
[ADR 0003](docs/adr/0003-docker-sandboxes-harness.md). [Spec
0004](docs/specs/0004-project-memory.md) adds project memory — see
[Project memory](#project-memory) — and [ADR
0004](docs/adr/0004-project-memory.md) records that decision.

## Status

Spec 0003 is approved and released to `main` as `95c9fc9`. The first amendment,
[MIR-340](https://multica.ai/miran248/issues/MIR-340), renamed the launcher to
`multica-pi-sbx` and is released to `main` as `f1cb3d6`
([MIR-343](https://multica.ai/miran248/issues/MIR-343)). The current slice,
[MIR-357](https://multica.ai/miran248/issues/MIR-357), amends the spec for
keychain sign-in, the image configuration and the cutover runbook: the spec
amendment and these documents into `MIR-357` first, then the image and launcher
children, then the release to `main` and the host cutover. The previous slice
(MIR-332) delivered the launcher, the image, the host bootstrap and the
cutover; the `msbx` engine is gone.

Both slices of [spec 0004](docs/specs/0004-project-memory.md) are released to
`main`. Slice A, [MIR-368](https://multica.ai/miran248/issues/MIR-368), is the
store: an extension in the image injects the repository's curated facts and
lessons into every seat's prompt at run start, and the write discipline, the
size readback, the revision stamp and its audit keep it honest; it went out with
[MIR-376](https://multica.ai/miran248/issues/MIR-376). Slice B,
[MIR-383](https://multica.ai/miran248/issues/MIR-383), is the root graph: a run
records its evidence under its root — a chat session, a ticket or an epic —
as the evidence lands, and a sweep classifies a run torn down mid-step as
orphaned rather than failed; it went out with
[MIR-385](https://multica.ai/miran248/issues/MIR-385).
[ADR 0004](docs/adr/0004-project-memory.md) records the decision and supersedes
two clauses of ADR 0003 without editing it. The graph reads and writes no
memory content, so a consumer that needs only the store is served by slice A
alone.

## Project memory

Each repository has a curated memory, one facts document and one lessons
document in Multica docs, keyed by the repository's normalized `origin` slug.
The extension in the image resolves the checkout under the run's working
directory — or, before that checkout exists, the repository the project its
ticket is filed against names — reads both documents and adds one
`project-memory` section stating the revisions it read; a missing repository, a
missing document or any read failure means no section and one line in the run
log, never a failed run.

- **Entry** — one attributed unit: a fact carries a claim, the command that
  verified it and its source ticket; a lesson carries trigger → rule →
  predicted → observed and its source ticket. Both carry a verification status
  and a date, and an entry without a source ticket is not an entry.
- **Write discipline** — an implementer appends a fact only after a command
  proved it; a reviewer appends a lesson only when it writes a blocking
  finding; the other seats append nothing. `bin/memory` is the only writer and
  `bin/memory check` enforces the shape.
- **No byte cap** — facts and lessons are read whole rather than retrieved, and
  every readback prints how many bytes and entries each holds, so growth is
  visible. An append is never refused for size and injection never clips one;
  two entries fold into one before anything is evicted, and an entry evicted
  twice is tombstoned and never re-added.
- **Revision** — the pair of document revisions and a short hash of the
  injected text, stamped on the ticket as `memory-revision`. `bin/memory audit`
  joins the stamp to the timeline's send-backs and the ticket's usage, so
  keep-or-drop is a readback rather than an experiment per cycle.
- **Root and artifact** — a run's root is the ticket, the chat session or the
  epic it belongs to, and the root's document lists one row per run and the
  artifacts that run produced. Evidence is appended to a per-run file at fetch
  time, so a crash keeps everything up to the moment it happened.
- **Orphan** — a run whose parent ends mid-step is torn down, so no run writes
  its own final status. A run-status sweep classifies it from the transcripts
  and marks it orphaned rather than failed; it is not the sandbox orphan sweep
  (`multica-pi-sbx gc`), which removes a stale sandbox.
- **Kill switch** — `MULTICA_MEMORY_DISABLE=1` suppresses injection and changes
  nothing else, which is what makes a memory-off arm comparable.

## A run

```
daemon → multica-pi-sbx (host)
       → renew an expired sbx session from the keychain
       → resolve project + ticket + run
       → merge global → per-repository → run overlays
       → sbx env create --name sbx-<project>-<ticket>-<run8> --force <global> <repo> <run>
       → [custom proxy secrets, sandbox-scoped]
       → .multica/preflight, inside
       → sbx env exec -i --name <name> <global> <repo> <run> -- pi "$@"
       → sbx rm --force <name>
```

Pi, the in-image Multica CLI and the project's services run inside the
sandbox. The launcher propagates Pi's exit status, removes the sandbox on a
signal, and leaves no host process behind.

## Mounts

The mount set is closed, and every path keeps its identical absolute path
inside the sandbox:

| Path | Mode |
| --- | --- |
| the task workdir | rw |
| `MULTICA_TASK_CONFIG_ROOT` | rw |
| the session dir (`dirname(--session)`) | rw |
| the agent dir (`$XDG_STATE_HOME/sbx/agents/<agent-name>`) | rw |
| the credential group's `kube/`, `aws/`, `gcloud/` | ro |

There is no host `$HOME`, no SSH key, no `~/.config`, no host Docker socket and
no ambient checkout. The sandbox has its own Docker daemon.

## Overlays

Three `sbxenv.yaml` layers, merged in order (later overrides earlier):

1. `~/.config/sbx/global.yaml` — shared host defaults.
2. `~/.config/sbx/credentials/<owner>/<repo>.yaml` — the repository's layer,
   keyed by the normalized `origin`.
3. `$XDG_STATE_HOME/sbx/runs/<run8>/sbxenv.yaml` — generated per run.

The run layer wins on the sandbox name, the workdir, the mount set and the
image pin; a repository layer cannot redirect them. The run layer carries
`agent: shell` (the image is `sandboxOptions.template`), `pullPolicy: never`,
the `MULTICA_*` allowlist, the proxy services and bindings, and the read-only
credential directories. It publishes no port and declares no host lifecycle
command.

## Credentials

| Delivery | For | How |
| --- | --- | --- |
| proxy | GitHub, Terraform Cloud, Cloudflare, wrangler | `sbx secret`/`set-custom` plus the overlay's `secrets:` and `bindings:`; the sandbox sees a sentinel |
| read-only directory | kubectl, AWS, gcloud — tools that sign or run an exec plugin | `kube/`, `aws/`, `gcloud/` mounted read-only at their host paths, pointed at by `KUBECONFIG`, `AWS_*` and `CLOUDSDK_CONFIG` |
| environment | the model provider key, and any other non-proxied value | the explicit `env:` of the run overlay |

The group lives outside every checkout and is created by
`multica-pi-sbx bootstrap`:

| Path | Mode |
| --- | --- |
| `~/.config/sbx/global.yaml` | 0600 |
| `~/.config/sbx/credentials/<owner>/<repo>.yaml` | 0600 |
| `~/.config/sbx/credentials/<owner>/<repo>/kube/`, `aws/`, `gcloud/` | 0700 |

The per-repository file bootstrap creates declares the built-in `github` proxy
source — `command: gh auth token`, approved for `api.github.com` and
`github.com` — so the source needs `gh` authenticated on the host. The operator
adds a custom host (Terraform Cloud, Cloudflare, wrangler) with
`sbx secret set-custom` and an environment value in the run overlay. `bootstrap`
never overwrites an existing layer; it only enforces the mode, so the operator's
credential group is preserved. No credential value is written to these files.
The per-repository layer wins over the global one. A value never enters a
checkout or the sandbox for a proxied credential; `docker inspect` inside the
sandbox still exposes a service's environment, which is a stated limit.

## Services and databases

- **Inside** — the sandbox's private Docker Engine and Compose start the
  project's services. The app runs in the sandbox; nothing is published to the
  host.
- **Throwaway** — a database inside the sandbox, seeded from a tiny fixture and
  removed with the run. There is no dump store, no `seed.dump` and no promotion.
- **Stateful** — a cluster service reached with `kubectl port-forward`, or a
  host Compose service reached at `host.docker.internal:<port>`. Its data
  survives the run.

## Egress

One global allow: `sbx policy allow network --protocol tcp '**'`. UDP and ICMP
stay off. The host-side proxy still applies credential injection, and an
organization policy can narrow the rule. A curated allowlist is a later,
case-by-case change. Ingress is opt-in: a human runs `sbx port publish`; the
launcher never does.

## Image

One locally built image for every repository: Pi, the in-image `multica` CLI,
git/gh, terraform, wrangler, hcloud, scw, kubectl, Docker CLI and Compose,
`sudo`, jq, ripgrep and the language toolchains. `multica-pi-sbx image build`
builds it, saves it, loads it with `sbx template load`, resolves the digest and
records `pi --version`, `pi --list-models` and Pi's model catalog in
`$XDG_STATE_HOME/sbx/image.json`. Every run names the digest with
`pullPolicy: never`; a moved tag is refused. A rebuild allocates a new tag and a
new digest, so on a host whose pin already names a digest a rebuild needs
`--force`: the pin is replaced and the previous image and digest are recorded in
`$XDG_CONFIG_HOME/sbx/rollback/image.json`. There is no registry and no
per-repository image.

## Preflight

`.multica/preflight` is optional. When present, it runs inside the sandbox after
create and before Pi, from the task workdir, as the sandbox user. It may start
Compose services, seed a throwaway database, start a `kubectl port-forward` or
run any image tool. A non-zero exit fails the run before Pi starts. It runs no
host command. When it is absent, the agent takes over.

## Probes

`multica-pi-sbx --version`, `--probe` and `--list-models` answer from the
image pin with no project, no sandbox and no checkout. A missing pin exits 1
with the build/load instruction. Any other argv is a task run.

The platform's model discovery is the one argv that answers from the pin
without being a probe: `--mode rpc` with `--no-session` and no run context
replays the pin's recorded catalog (`rpc_state`, `rpc_models`) instead of
creating a sandbox. It is what tells the platform which thinking levels the
image advertises, so a declared `high` reaches `pi --thinking high` instead of
being refused.

## Commands

```sh
multica-pi-sbx [harness args...]          # create, preflight, exec Pi, remove
multica-pi-sbx --version | --probe | --list-models
multica-pi-sbx --mode rpc --no-session ...  # model discovery, answered from the pin
multica-pi-sbx image build|load|pin|show  # build, load, pin, print the pin
multica-pi-sbx bootstrap [--check] [--repo <owner>/<repo>]...
                                          # host setup and the credential layout
multica-pi-sbx gc [--dry-run]             # sweep orphaned sandboxes
```

## Host setup

On a fresh host:

1. `multica-pi-sbx bootstrap` — install `sbx` when it is missing (the one
   privileged host step), create the credential layout and report the image
   pin. When its installer or the privilege it needs is unavailable, bootstrap
   prints the platform command and exits 1 instead of prompting:
   - macOS: `brew trust docker/tap && brew install docker/tap/sbx`
   - Ubuntu: `curl -fsSL https://get.docker.com | sudo SBX=1 sh`
2. `sbx login` — the one interactive host step; it stores the Docker account
   credential in the host keychain. Add a read-scoped access token as the
   keychain item so the launcher renews the session (see
   [Session renewal](#session-renewal)).
3. `multica-pi-sbx bootstrap` again — verify the login and add the one global
   `**` TCP egress rule. A repeat run reads the existing active rule and adds no
   duplicate. `--check` reports the same host state without changing anything.
   Without `--repo` it lays out the checkout it runs from; pass `--repo
   <owner>/<repo>` (repeatable) for another repository.
4. `multica-pi-sbx image build` — build, load and pin the image.
5. Register the profile:
   `multica runtime profile create --display-name Pi --runtime-type pi
   --command-name "$HOME/bin/multica-pi-sbx"`. The value is the per-machine
   absolute path: the daemon resolves the command against its own `PATH` and
   does not carry `~/bin`. On a host whose Pi profile already exists, the same
   move is one call, `multica runtime profile update <profile-id>` with
   `--command-name "$HOME/bin/multica-pi-sbx"`; the id, type, enabled state and
   the agent bindings are unchanged, so the seats stay online.

`bootstrap` performs the `sbx` install non-interactively (`brew` on macOS,
`sudo -n` for the Ubuntu script); it prints the command only when that is not
available. `sbx login` is the only interactive step; every other host step is
scriptable and idempotent.

`~/bin/multica-pi-sbx` is the install. The previous launcher is kept at its old
path as the rollback half until the release readback, so the rollback is one
`--command-name` call back to it; the release records the path.

## Session renewal

A run does not stop for a host prompt. When `sbx` reports no session, the
launcher reads a Docker access token from a macOS generic-password item and
signs in again before it creates the sandbox:

```sh
security add-generic-password -s multica-pi-sbx -a <docker-user> -w
```

The service defaults to `multica-pi-sbx` and the account to the item's own
account attribute, which must be the Docker login;
`MULTICA_PI_SBX_KEYCHAIN_SERVICE` and `MULTICA_PI_SBX_KEYCHAIN_ACCOUNT` override
them. The token needs Docker Hub read scope and reaches
`sbx login --username <account> --password-stdin` on stdin only — never argv,
the environment, a file or the launcher's output. Without the item the run
stops with both recoveries named: `sbx login` on the host, or add the item.

The item is read by the launcher, the host process the daemon starts — not by
the agent's tool sandbox, whose file policy cannot write the login keychain
(`UNIX[Operation not permitted]`). Renewing the session from the host is
therefore the scriptable second half of the one interactive step.

## Cutover and rollback

Cutover builds and pins the image, registers the Pi profile, binds the agents,
proves one real ticket end to end, and merges MIR-332 into `main`. What it did
is history: it bound all five seats to Pi and kept the DSH profile and
`~/bin/dsh` as the rollback pair until the first green delivery ticket, which
was [MIR-366](https://multica.ai/miran248/issues/MIR-366).

The standing shape has two harnesses on the host: `general` runs Dsh
permanently, the four delivery seats — `planner`, `implementer`, `reviewer`,
`release` — run Pi, and MIR-366's per-role `provider` pin makes `just sync`
hold that split. The DSH profile and `~/bin/dsh` are therefore kept, not held
as a temporary rollback; rollback of a delivery seat is one
`multica agent update <id> --runtime-id <dsh>` plus re-pinning `1.6.0-11` from
the record at `$XDG_CONFIG_HOME/sbx/rollback/`, which stays as the image
rollback for those four seats. The retired `sbx-run` is not a rollback path.
The ordered cutover and readback are in the spec; MIR-366 settles the host
seat, and MIR-363 narrows the retirement the MIR-357 amendment left open to
this prose.

## Repository

`bin/multica-pi-sbx` is the launcher, `image/` the pinned image, `tests/` the
shell tests, and `docs/` the decisions and the contracts. There is no build step
and no binary to distribute: the `msbx` Cargo workspace, cargo-dist and the
Homebrew formula are retired with the box.

```sh
shellcheck bin/multica-pi-sbx
tests/run.sh
bin/multica-pi-sbx --probe
```
