# 0008 — The credential group is readable outside a sandbox

- Status: Accepted, 2026-12-10 (approved by the merge of the
  [MIR-524](https://multica.ai/miran248/issues/MIR-524) spec pull request into
  `MIR-523`)
- Supersedes: nothing; adds a read surface over the group
  [ADR 0003](0003-docker-sandboxes-harness.md)'s scope revision and
  [ADR 0007](0007-the-task-local-checkout.md) leave closed
- Contract: the ninth amendment to
  [spec 0003](../specs/0003-docker-sandboxes-harness.md#amendment--the-credential-group-is-readable-outside-a-sandbox)

## Context

`general` is the only seat that runs outside a sandbox. It runs Dsh on the host
permanently, while the four delivery seats run Pi inside a per-run Docker
Sandbox. Every sandboxed run's environment is composed from the credential group
— a global, a workspace, a project and a per-repository layer, plus the
read-only `kube/`, `aws/` and `gcloud/` directories — and the launcher writes the
resulting names into the run overlay. Nothing exports that merge to a host
process. The launcher's other verbs answer from the image pin or the host layout,
and every other argv is a full sandbox run.

The group therefore exists on the host, is mode 0600, and is reachable only by
finding it. That is the cost this decision weighs: the host seat begins its work
by searching for state the launcher resolved ten seconds earlier for every other
seat.

Two observations are the evidence. [MIR-509](https://multica.ai/miran248/issues/MIR-509)'s
readback spent several calls locating `sbx`'s own state under
`~/Library/Application Support/com.docker.sandboxes` before it could answer the
ticket. Run `01a25cc7` spent a long detour on Terraform Cloud — `dig`, `ping`,
traceroute, a Little Snitch hypothesis, "no proxy" — before abandoning it for the
GitHub API. That route exists inside a sandbox only because the egress proxy
substitutes `TF_TOKEN_APP_TERRAFORM_IO`; from the host there is no proxy, which
is why the third rejection below matters more than the token.

The direction is bounded by what [ADR 0003](0003-docker-sandboxes-harness.md)
already chose. The mount set is closed: "There is no host `$HOME`, no SSH key, no
`~/.config`, no host Docker socket and no ambient checkout" in a sandbox
(README, *Mounts*). The proxy is the only path a proxied credential takes into a
run, and the keychain and the daemon stay host concerns. A decision that widened
any of those would be a different product, not a read surface.

## Decision

The credential group is **readable outside a sandbox through two surfaces of the
launcher**, and through no third:

- a readback verb, `multica-pi-sbx env`, which resolves the same global →
  workspace → project → repository merge a run resolves and prints it without
  creating a sandbox and without calling any `sbx` verb; and
- a host wrapper, `bin/multica-dsh`, which is the Dsh runtime profile's command:
  it resolves the same scope, exports the layer `env:` values and the four tool
  configuration paths into the child environment, and `exec`s the harness, so the
  harness's exit status and signals are the wrapper's.

`bootstrap` installs the wrapper and `--check` reports it, because it is host
state by this repository's own rule. Switching the runtime profile is the human
lane's `host: human` step, because a profile is Multica state and the platform
refuses the agent principal that owns the runtime; the seat records the
readback. One resolver, not two: the wrapper and the verb call the launcher's
own scope functions, so a verb and a run cannot answer differently about the
same host.

Two rules make the read safe rather than merely useful. A proxied credential is
reported, never resolved: the readback prints a sidecar name's declared
placeholder or a built-in service's name, each with `"proxied": true`, and the
wrapper exports neither, because a placeholder in a host shell is a value that
fails at the far end. And the readback extracts the entry's `host:`, its `env:`
name and its `placeholder:` — it selects no other key — so a `value:` or
`command:` scalar never reaches its output and cannot be printed on any flag or
any error path; the host is selected only so an entry that declares no `env:`
still marks its service seen, because a broader sidecar's repeat of that name is
not a variable the sandbox holds.

The destination is "no more searching", not sandbox parity. Parity would include
the sealed network and the proxy-substituted credentials, which a host process
cannot have without becoming a sandbox.

## Rejected alternatives

### Multica's per-agent `custom_env`

The platform can carry a per-agent environment: `multica agent env set general`
exists, is audited, and would make every name available to the host seat without
a launcher change at all.

It is rejected because it is a second copy of the same secrets, keyed by an agent
record instead of the credential group, and it drifts on the first rotation: a
value rotated in `~/.config/multica-sbx/**` leaves the platform's copy stale with nothing
to reconcile them, and a value rotated in the platform leaves every sandbox
holding the old one. The copy also outlives the file it was taken from — a
credential removed from the host is still readable from the agent record, which is
the leak the group's 0600 layout exists to prevent.

The evidence is the current state: `general` reports `has_custom_env: false` and
`custom_env_key_count: 0`, no seat in the workspace uses `custom_env`, and the
only host-read path today is reading the files. Every seat stays at zero.

### A sandbox with explicit host access

A sandbox that mounts the host's `~/.config/multica-sbx` would need no resolver at all,
and would give the host seat exact parity with the other four.

It is rejected because it inverts the product. The closed mount set and the
absence of a host `$HOME`, a host Docker socket and an ambient checkout is what
[ADR 0003](0003-docker-sandboxes-harness.md) chose and what
[ADR 0007](0007-the-task-local-checkout.md) then worked around for Git alone; a
sandbox that mounts the credential root mounts every scope of every workspace and
project on the host, gives the run write access to the file the proxy reads, and
makes the general seat's isolation indistinguishable from no isolation. A seat
that must read host state is a host seat, which is what `general` already is —
and the group is the only thing it was missing.

### Proxied credentials on the host

The group could be exported in full, proxied names included, on the argument that
the host seat already holds the same user's credentials.

It is rejected because there is nothing to substitute. Inside a sandbox the
substitution is a property of the connection: the run holds a placeholder, the
egress proxy sees the request, and it writes the real header on the way out. A
host process has no such proxy, so exporting the placeholder hands over a token
that authenticates nothing — and exporting the value instead is the opposite
failure: a real credential in a shell, a comment or a commit, with no route and no
guard.

The evidence is run `01a25cc7`, which spent a long detour on Terraform Cloud — a
DNS `dig`, a `ping`, a traceroute, a Little Snitch hypothesis, a "no proxy"
conclusion — before abandoning the route for the GitHub API. The route existed
inside a sandbox only because the proxy substitutes `TF_TOKEN_APP_TERRAFORM_IO`.
From the host the honest answer is the name and the scope, and the readback gives
exactly that.

## Consequences

- **The host seat stops searching.** One command answers "which credential does
  this scope carry", and one wrapper puts the values and the four paths into the
  seat's environment at run start.
- **The credential group stays the only source of truth.** No secret is copied
  into the platform, into a checkout or into a second file, so a rotation is one
  edit in one place.
- **Two files move with the launcher.** `~/bin/multica-dsh` is installed by
  `bootstrap` and reported by `--check`; `bin/multica-dsh` joins `shellcheck`'s
  file list, which is the only new linted shell file.
- **A proxied name is a report, not a value.** No consumer outside a sandbox
  gains a proxied credential's value, and the readback's placeholder rule is
  asserted as a negative in the suite rather than promised in prose.
- **The profile switch stays the operator's.** `~/bin/dsh` remains the harness the
  wrapper execs and the one-call rollback.
- **Nothing about a sandbox changes.** The mount set, the five scopes, the merge
  order, the proxy registration, the image pin and the `sbx` lifecycle are
  untouched; the image is not rebuilt, because neither file is in it.
