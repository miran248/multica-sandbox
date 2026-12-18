# 0009 — The run's input reaches Pi, and a step that cannot read back says so

Status: proposed by [MIR-677](https://multica.ai/miran248/issues/MIR-677); approved
when this specification's pull request merges into `MIR-649`. Epic:
[MIR-649](https://multica.ai/miran248/issues/MIR-649). `integration: MIR-649`.
Decision: [ADR 0003](../adr/0003-docker-sandboxes-harness.md), revision 9. It
amends spec [0003](0003-docker-sandboxes-harness.md)'s lifecycle in place, and
spec [0008](0008-the-run-starts-in-its-checkout.md)'s D4 in place.

## Problem Statement

The run-root release reached the host at 18:50:10Z on 2026-12-13, and every
daemon-started run after it stopped starting. The sandbox is created, the exec
attaches, and the launcher's own steps run; what does not happen is Pi's first
turn. The daemon records no `first_output_received`, the idle watchdog waits, and
the run ends `cancelled` with `tools=0 output_bytes=0`. Two signatures, one
cause:

| signature | runs | what is on disk |
| --- | --- | --- |
| Pi never starts | [`01a270be-4da8`](https://multica.ai/miran248/issues/MIR-640) 18:50:49Z → cancelled 19:49:13Z, the first daemon-started run after the install | no Pi session file at all |
| Pi starts and waits | `01a270c2-4ef5` 18:55:12Z, `01a270fb-92d7` 19:57:45Z, `01a270fe-3eb5` 20:00:40Z, `01a270ff-d48b` 20:02:24Z, `01a27100-bb10` 20:03:23Z, `01a27103-f102` 20:06:53Z, `01a27105-6a74` 20:08:30Z, `01a27118-2d99` 20:28:59Z, `01a2712f-43a6` 20:54:12Z, `01a2714f-dcee` 21:29:49Z, and one loop dispatch at 21:41:23Z | a session holding `session`, `model_change`, `thinking_level_change` and nothing else |

The second signature is the diagnostic one. Two of those files, verbatim, in a
healthy session's shape:

```
20261213T185513.418639000.jsonl
{"type":"session","version":3,...,"timestamp":"2026-12-13T18:55:23.851Z","cwd":"/Users/miran/multica_workspaces/miran248-51002d77ab4e/mir-674-c0f14abe341c/workdir"}
{"type":"model_change",...,"timestamp":"2026-12-13T18:55:25.136Z","provider":"deepseek","modelId":"deepseek-flash"}
{"type":"thinking_level_change",...,"timestamp":"2026-12-13T18:55:25.136Z","thinkingLevel":"high"}
```

and the run that produced this specification, on the rolled-back pair:

```
20261213T220206.589008000.jsonl
session              2026-12-13T22:02:15.742Z
model_change         2026-12-13T22:02:16.865Z
thinking_level_change 2026-12-13T22:02:16.865Z
message(system)      2026-12-13T22:02:17.115Z
message(user)        2026-12-13T22:02:17.115Z
```

A healthy session writes the system and user messages in the same millisecond,
a quarter second after the third record. The failing sessions stop at the third
record: Pi is waiting for the run's first frame, and the frame is not there.

The artifacts are not the suspect. The same release artifacts — digest
`sha256:0809fa6e06a67c219b8dc2f3b6d9bcb129bfeaa055f9e2270381551763d91346` and
launcher `0e4c994a…` — produced two complete runs the hour they were installed,
recorded on [MIR-674](https://multica.ai/miran248/issues/MIR-674) by the host's
own run `01a270b7-ced0-7d2e-ab52-3e1799bd0a9f`:

- `sbx-workdir-mir-674-a1b2c3d4`, a task workdir with no checkout: start line
  `run root: …/task/workdir; declarations: none -- the image's nodejs, golang and
  python answer as system`, and Pi ran `pwd`, `node --version`, `asdf current`,
  `git clone`;
- `sbx-workdir-mir-674-e5f6a7b8`, the same workdir once it held a checkout: start
  line `run root: …/task/workdir/multica-workspace; declarations: …/.tool-versions
  (nodejs 26.12.0)`, the shell's `pwd` is the checkout, `node --version` printed
  `v26.12.0`, and `asdf current nodejs` named that file.

So the two candidates the epic named first are excluded by measurement, not by
reading:

- **The `-w` run root on the agent exec.** Every failing session's `cwd` is the
  workdir — `…/mir-674-c0f14abe341c/workdir`, `…/task-5a32fcc9a59a/workdir`, and
  the rest of the eleven — which is also the run overlay's `workspace:` and
  therefore what the exec placed Pi at before the release. In the shape that
  failed, `-w` moved nothing. And where it does move something, the second by-hand
  run above put the shell in a checkout and finished its turn.
- **The Pi binary in the image.** The release changed no Pi layer and no pin:
  `image/manifest.json` still names `pi_version 1.8.0` and
  `pi_sha256_amd64 acb943e33e71fe6f4db786f869724d3f43fa20dccac5d6b6b7e0d7461831a2f0`,
  and the Dockerfile's Pi layer is untouched by [MIR-673](https://multica.ai/miran248/issues/MIR-673).
  Both by-hand runs used that binary to a finished turn.

What remains is the third: **the pre-agent `sbx env exec` the release introduced.**
Before it, a run in this shape issued no exec between `env create` and Pi at all:
`install_toolchains` read `<workdir>/.tool-versions`, which a task workdir does
not have, and `if [ -f "$workdir/.multica/preflight" ]` never matched. The
release added two, both in `seed_home_fallback` (`bin/multica-pi-sbx:2140`,
`:2144`), and both run with **the launcher's own stdin and stdout** — the two
streams that carry the run. Every other pre-agent exec in the file is given a
private stdin (`:2199`, `:2202`, `:2205`, `:2242`, `:2295`, each `</dev/null`);
the seed's two are the first in the run's stream without one, and the preflight
(`:2130`) is the other.

The discriminator is exactly the stream. A daemon-started run hands Pi its work
over stdin — the live process is `pi --mode rpc --session …` with no prompt in
its argv — and the run's stdout is the channel the daemon reads. A by-hand run
passes its prompt as an argv and prints to a terminal. Every failing run is
daemon-started; every run that finished on the same artifacts was by hand. So the
one release change that can reach the run's input is the one pre-agent step that
shares it, and the run that never reached Pi at all (`01a270be-4da8`) is that
step, or one beside it, not completing.

What this specification does not claim to have measured is which byte the `sbx`
client takes — whether it drains the caller's stdin or closes the stream it
attached. That is the delivery's to pin with a case; what is measured is the
outcome the two signatures share: **the run's input does not survive the steps
that run before the agent.**

## Solution

The run's stdio belongs to the agent, and the launcher says so structurally:

- `run_in_sandbox` — the one function every pre-agent step goes through — gives
  each exec it issues a closed stdin and sends that exec's stdout to the
  launcher's stderr. So no step between `env create` and Pi can read the daemon's
  frames or write into the stream the daemon reads, whichever of the two `sbx`
  does today. `exec_pi` stays the only caller that carries the run's stdin (fd 3)
  and the run's stdout.
- The fallback the release added is asserted rather than assumed:
  `seed_home_fallback` writes or clears `/home/agent/.tool-versions` and then
  reads it back, and a file that does not read back as written removes the
  sandbox and stops the run **before the agent**, naming the file, what it read
  and what it meant to write.
- Nothing else moves. The `-w` placement, the run root, the declaration set, the
  image, the mount set and the record's `run_root`/`declarations` are what the
  previous release shipped, and a fix that touched them would be a different
  change than the one this iteration proves.

The host is where the proof lives. The image is rebuilt from the released commit
and pinned by the digest the build asserts, the launcher is reinstalled from the
same commit, and the re-pin is complete only when a **daemon-started** run
reaches `first_output_received` and finishes a turn. A by-hand `SBX_RUN` run is
not evidence for that: its prompt is an argv, so it never reads the stream this
release broke.

## Non-goals

- **Reverting or amending the MIR-673 diff.** The release stays. The run root,
  the declaration set, the per-run fallback, the start line and the record's two
  fields are the previous iteration's contract, and this specification changes
  none of them; it makes their first step stop taking the run's input.
- **`sbx` itself.** No version change, no daemon restart, no image-pull tuning.
  `sbx diagnose` passed 17 of 18 and a throwaway sandbox ran commands in
  0.1–1 s the same evening; this is the harness's use of the client, not the
  client.
- **A change to what the epic promised.** This iteration makes the promise true.
  New capability is a new epic, and no approved set is amended.
- **The stale sandbox `sbx-workdir-tl-271-959eea4c`** and the ~6.2k leftovers
  under the `sbx` env state dir.
- **The loop epic's retries.** [MIR-640](https://multica.ai/miran248/issues/MIR-640)'s
  planner runs are the same hang being re-armed; they settle when this closes.
- **An environment variable, a wrapper or a per-run instruction.** The harness
  fixes this, not a seat: no `ASDF_*_VERSION`, no `stdbuf`, no `--mode` change,
  no wrapper script in front of `pi`.

## Design

The seam is one function and one step, both already in the launcher:

- `run_in_sandbox(dir, command…)` owns the pre-agent stdio. It already owns the
  layers, the sandbox name and the `-w` placement; it gains the two stream
  decisions, so a step added tomorrow inherits them and cannot re-open the bug.
- `seed_home_fallback` owns the fallback file and, from now on, its readback.

The deletion test: take `run_in_sandbox`'s closed stdin away and the suite case
that pipes a first line into a run goes red, because the fake sandbox's own
`env exec` takes the line; take the readback away and its case goes red with the
run reaching the agent. Both are the behaviour, not a spelling: the case asserts
the line Pi saw, never that a redirect appears in the source.

Existing patterns, both the repository's: `toolchain_resolves` asserts the
effect of a step in the sandbox and refuses, naming the file, the pin and what
answered (spec 0008 D3); `exec_pi` remains one exec with one argv, the only place
the run's streams are opened.

Deliberately not built: a buffering wrapper in front of Pi that would replay
stdin (a second reader of the run's input, and one that hides which step took
it); a `sbx` flag change (the client's flags are not this repository's to
settle); a watchdog in the launcher that kills a Pi that has not written a
turn (the launcher has already exec'd by then and holds no stream — the idle
watchdog is the daemon's).

## User Stories

1. As an implementer, I want my run to start, so that the work I was dispatched
   for begins at all.
2. As an implementer, I want the steps that prepare my sandbox to be incapable
   of touching what the daemon says to me, so that a preparation step cannot
   silently eat my first instruction.
3. As an implementer, I want a sandbox whose fallback file did not read back as
   written to stop the run before the agent, so that I never begin work in a
   sandbox the harness could not set up.
4. As an implementer, I want that refusal to name the file it read and what it
   read, so that the next reader does not have to reconstruct it.
5. As a reviewer, I want the suite to fail when a pre-agent step takes the run's
   input, so that this cannot merge again on green tests.
6. As a reviewer, I want a case that does not reach the agent for a failed
   readback, so that "loud" is a proven behaviour and not an intention.
7. As a reviewer, I want the case that proves the line arrives to assert the line
   Pi saw, so that a source-level redirect cannot stand in for it.
8. As an owner, I want the run's own steps to keep their diagnostics, so that
   moving their stdout off the run's stream costs no visibility.
9. As an owner, I want the fixed pair installed the normal way and re-pinned only
   after a daemon-started run finishes a turn, so that the mitigation is retired
   by evidence and not by confidence.
10. As an owner, I want the rollback artifacts left where they are until that
    run, so that the fallback stays available while it is still the fallback.

## Implementation Decisions

**D1 — the run's stdin and stdout are the agent's alone.** `run_in_sandbox`
invokes every exec it issues with `</dev/null`, and its stdout goes to the
launcher's stderr, so a pre-agent step's output lands in the run's log beside
every other `note` and nothing can inject into the stream the daemon parses.
`exec_pi` is unchanged in what it passes to `sbx`, and it stays the only caller
that carries the run's stdin: `exec 3<&0` and `<&3` are the run's input reaching
Pi, and no other exec in the file may have them. The run root, the layers and
`-w` are unaffected, so the step a run is told about and the step it starts in
are the ones the previous release shipped.

**D2 — the fallback is read back, and a readback that differs stops the run.**
`seed_home_fallback` clears `/home/agent/.tool-versions`, writes the three
versionless lines when the declaration set is empty, and then reads the file
back in the same sandbox. The readback must equal what the run intended — the
three `system` lines, or nothing at all — and anything else removes the sandbox
and exits before the agent, naming `/home/agent/.tool-versions`, the content it
meant to write, and the content it read. This is spec 0008 D4's file with its
effect asserted, in spec 0008 D3's shape: the step that writes states what it
wrote, and the run refuses rather than hand an agent a sandbox whose setup it
could not confirm.

**D3 — the preflight is under the same rule.** The optional
`.multica/preflight` is placed through `run_in_sandbox`, so D1 gives it a closed
stdin and the launcher's stderr for its output; spec 0003's "its stdout and
stderr stream to the run's log" is satisfied by that, and a repository's
preflight can no longer read the run's input by inheriting it. A preflight that
needs input reads a file or a flag: the daemon's stream is not the preflight's
interface, and this specification fixes it so.

**D4 — a step that cannot do what it claims says so before the agent.** Every
pre-agent step that can fail owns its refusal: it removes the sandbox, and it
dies with a message naming the step, the file it read and what it read. The
idle watchdog is the daemon's and stays the last resort, not the diagnostic. The
class this closes is the release's: a run whose first step silently did something
else, or nothing, leaving Pi to wait with three startup records on disk.

**D5 — the fix's footprint is the stream and the readback.** The `-w` placement,
`run_root`, `declarations`, the start line, the record, the mount set, the image,
`image/manifest.json` and both suites' existing cases are the previous
iteration's and are not touched. A change that needs one of them is a different
ticket at a stage above this iteration's work, not an amendment of this
specification.

**D6 — the host adoption is ordered and one-way.** The image is rebuilt from the
released commit and pinned by the digest the build asserts — never by re-tagging
`sbx-pi:1.0.0` over an older one — and `~/bin/multica-pi-sbx` is installed from
the same commit. The pin is then read back: its `pi_version` must be what that
build wrote, not what the revert left. The rollback's own artifacts stay where
they are until a daemon-started run reaches `first_output_received` and finishes
a turn: the launcher it restored,
`~/bin/multica-pi-sbx.pre-mir674-8f67c59`; the kept 1.8.0 pair,
`~/bin/multica-pi-sbx.new-1.8.0-20261213-2255` and
`~/.local/state/sbx/image.json.new-1.8.0-20261213-2255`; and the record it came
from, `~/.config/multica-sbx/rollback/image.json`. The re-pin is the step after that
run, and it is taken from that record.

**D7 — what the harness cannot see.** The daemon's stream is the platform's: the
launcher passes it and never parses it, so a frame the daemon does not send, or
sends in a mode the harness was not told, is outside this contract. What the
harness owes is that it takes nothing from the stream, and the proof of a run
that can start is a run — never a readback the launcher performs on itself.

## Testing Decisions

External behaviour only, at the two seams the repository already has: the launcher
suite against `tests/fake-sbx`, and the host.

- **A fake `sbx` that can take the run's input.** `tests/fake-sbx` gains an
  opt-in mode where a pre-agent `env exec` consumes its caller's stdin, which is
  the behaviour the release met on the host. Its default stays non-consuming, so
  every existing case means what it meant.
- **The line arrives.** A case pipes a first line into a run whose declaration
  set is empty, and asserts the fake Pi received it. Run against the pre-fix
  launcher the case fails — the seed step takes the line — and the delivery
  records both runs. This is the case spec 0008's suite cannot have had: it had
  no step between create and Pi to place in the run's stream.
- **No exec before the agent holds the run's stdin.** The fake's log is asserted
  for it, so a later step that re-opens the stream fails a case instead of
  shipping.
- **A readback that differs.** A case in which the fallback does not read back as
  written: the run exits before the preflight and the agent, the message names
  `/home/agent/.tool-versions` and what it read, and no sandbox is left behind —
  the shape the three toolchain failure cases already have.
- **One real sandbox, in the closing verification.** A daemon-started run of a
  real task, twice, on the rebuilt image and the reinstalled launcher: the run id,
  the session's system and user messages, and the pin's `pi_version`, quoted from
  the host.

No new seam: the fixture, the fake `sbx` log, the image test and `tests/run.sh`
are the ones this repository runs on every delivery.

## Out of Scope

- The image, its build, its pins and the Pi layer.
- The run root, the declaration set, the per-run fallback's authorship, the start
  line and the record.
- The daemon, the RPC it speaks, its idle watchdog and its checkout mode.
- `sbx`'s own version, flags and health.
- The workspace repository's toolchain check
  ([MIR-648](https://multica.ai/miran248/issues/MIR-648)).
- `main` outside this epic's closing release.

## Proposed breakdown

| Stage | Ticket | Behaviour |
| --- | --- | --- |
| 7 | [MIR-678](https://multica.ai/miran248/issues/MIR-678) | The launcher gives every pre-agent exec its own stdio, and the fallback is read back and refused when it differs. |
| 8 | [MIR-679](https://multica.ai/miran248/issues/MIR-679) | The suite's fake sandbox takes the run's stdin in an opt-in mode, the first-line case is red against the pre-fix launcher, and the failed readback has its case. |
| 9 | [MIR-680](https://multica.ai/miran248/issues/MIR-680) | The release: both slices to `main`, one commit, and the artifact identity the host step needs. |
| 10 | [MIR-681](https://multica.ai/miran248/issues/MIR-681) | The verification: rebuild, reinstall, a daemon-started run that finishes a turn, and the one-way re-pin after it. |

The stage barrier is the platform's and no child carries a manual blocker. The
merge of this specification's pull request approves this set.

## Further Notes

Rejected while deciding, each with the reason it lost:

- **Dropping `-i` from the agent's exec.** It is the same stream read from the
  other end, and it would reproduce the hang deliberately: Pi would have no input
  at all, and the suite's long-standing stream case would fail.
- **A buffering or replay wrapper in front of Pi.** It would make the run start by
  hiding the defect: a second reader of the run's input, a delay before the first
  turn, and no step left to name when the next frame goes missing.
- **Ordering the seed step after the preflight, or into the install.** The stream
  is not safer later in the run: any pre-agent exec that holds it is the defect,
  and the seed step has to run before the preflight by spec 0008 D4's own order.
- **Detecting the hang in the launcher.** By the time Pi is waiting, the launcher
  has exec'd and holds nothing; the only process that can see the silence is the
  daemon, and its idle watchdog is the platform's.
- **Reproducing the failure by hand, with `SBX_RUN`.** A by-hand run passes its
  prompt as an argv, so it never reads the stream and never fails. It is why the
  host step's two runs at 18:46–18:54Z passed while every daemon-started run
  around them did not.
- **Re-pinning the rollback's own image to get a working host back.** It is what
  the rollback did, and it is why the pin's `pi_version` reads `1.8.0` today; the
  way out of a mitigation is a proven release, not a second hand edit.

Evidence, all of it in this tree or in the record: the two signatures are the
eleven session files under `~/.multica/pi-sessions` and the run record of
`01a270be-4da8`; the healthy shape is this specification's own run; the two
by-hand runs, their start lines and their `asdf current` reads are the host
step's comment on MIR-674; the code lines are `bin/multica-pi-sbx`'s at
`0e8513e`, the head this specification was written against.
