# 0011 — The Multica DSH runtime on DSH 0.3.0-rc.2: bridge range, candidate profile and the parallel search gain

Status: proposed by [MIR-874](https://multica.ai/miran248/issues/MIR-874); approved
when this specification's pull request merges into `MIR-873`. Epic:
[MIR-873](https://multica.ai/miran248/issues/MIR-873). `integration: MIR-873` —
forked from `main` at `51d901f`. `deployed-surface: package`: the candidate is
the rebuilt `@multica-ai/dsh-runtime` bundle installed with the
`@deepseek-ai/*` 0.3.0-rc.2 package family in a candidate DSH profile beside the
default, exercised on the host before the release merges, and the default
profile is re-pinned to the verified candidate after it.

## Problem Statement

The `general` seat's DSH runtime lags the DSH line installed on the host. The
host app bundle is `@deepseek-ai/dsh-desktop-runtime` **0.3.0-rc.2** (installed
2026-12-14), while the default Multica profile `~/.dsh/profiles/multica` still
resolves its `@deepseek-ai/*` packages from the **0.2.1-rc.2** npx cache and
links the local `@multica-ai/dsh-runtime` checkout `571d7c0`
(`0.2.0-private.1`, `engines.dsh: >=0.2.1-rc.2 <0.3.0`). DSH refuses to load a
bundle whose declared range excludes the installed runtime, so the bump is not
a profile edit but three coordinated changes: the bridge's declared range, the
profile's resolved package family, and the rebuilt bridge bundle.

Upstream `multica-ai/dsh-multica-runtime` `main` (`b0e5075`,
`0.2.1-private.1`) declares `engines.dsh: >=0.2.2-rc.1 <0.3.0` and the same
range on its peer dependencies, and has no 0.3.0-compatible branch or release;
the local checkout `571d7c0` is older than `main`. Either branch has to lift
the range before a 0.3.0-rc.2 profile can load it, so the work is a host branch
cut from `main` rather than a fetch of a released bridge.

In DSH 0.3.0, `@deepseek-ai/dsh-tool-fs-search@0.3.0-rc.2` declares
`isConcurrencySafe: () => true` for `glob` and `grep`; `0.2.1-rc.2` declares
none. `read`, `read_image`, `web_search` and `web_fetch` were already safe in
0.2.1; `bash`, `write`, `edit` and jobs carry no concurrency-safe declaration
in either version, and the scheduler's default `maxParallelToolCalls` is 10.
The upgrade's concrete gain is concurrent search batches; the bash-heavy
batches keep serializing.

## Solution

The `general` seat's DSH runtime moves to the installed 0.3.0-rc.2 line without
touching the default profile before the release merges.

- **The bridge lifts its range once, toward the 0.3.0 line.** Cut a branch of
  `multica-ai/dsh-multica-runtime` from upstream `main` `b0e5075` in a checkout
  apart from the default profile's linked `571d7c0`, set `engines.dsh` and the
  peer ranges to `>=0.3.0-rc.2 <0.4.0`, move the `@deepseek-ai/*` dev
  dependencies to `0.3.0-rc.2`, align any changed API use, and prove the bridge
  with its own check (typecheck, tests, build) at a recorded commit and bundle
  digest.
- **A candidate profile is stood up beside the default.**
  `~/.dsh/profiles/multica-0.3.0-rc.2-candidate` carries the `@deepseek-ai/*`
  0.3.0-rc.2 package family and the rebuilt bridge, and
  `dsh --profile multica-0.3.0-rc.2-candidate --probe` passes. The default
  `~/.dsh/profiles/multica` is read back unchanged at 0.2.1-rc.2 with its
  `571d7c0` link; that state is the rollback target.
- **The candidate is exercised for the parallel path.** One multi-call turn on
  the candidate shows two `glob`/`grep` calls overlapping while a multi-call
  `bash` turn stays serialized, with commands, outputs, timestamps and package
  versions recorded.
- **Candidate verification runs before the release merges.** On the `MIR-873`
  integration branch head — the tree carrying this specification page — the
  `general` seat verifies the host candidate under the host candidate protocol
  and records the evidence through `just evidence`; a PASS permits the release.
- **The release merges the verified spec page into `main`; the default re-pin
  follows it.** After the merge the `general` seat re-pins the default profile
  to the verified candidate, restarts the host daemon, probes
  `dsh --profile multica` and reads one `general` run back against the candidate
  and the 0.2.1-rc.2 rollback target; the Planner's release readback records it
  and accepts the epic only on agreement.

## Decision record

The decision the repository records, so a later reader finds one record and not
a reconstruction from tickets:

- **Target — DSH 0.3.0-rc.2, not 0.2.2.** The host app bundle is already on the
  0.3.0-rc.2 line, so 0.2.2 lands behind the installed line with no new
  parallel-safe tool and the same three places would be touched again. The
  bridge range lifts once, to `>=0.3.0-rc.2 <0.4.0` on `engines.dsh` and the
  peer dependencies, and the profile pin follows the installed line. A dual
  range that also claims untested 0.2.2 support is refused.
- **`glob` and `grep` are the only new concurrency-safe tools.** DSH 0.3.0's
  `dsh-tool-fs-search` marks `glob` and `grep` concurrency-safe;
  `read`, `read_image`, `web_search` and `web_fetch` were already safe in
  0.2.1; `bash`, `write`, `edit` and jobs stay exclusive in both versions.
- **`bash` stays exclusive, and a concurrency-safe declaration for it is
  refused.** Marking `bash` (or `write`, `edit` or jobs) concurrency-safe
  without a guard lets parallel shell commands mutate the same workdir, git
  index and temporary files. No `isConcurrencySafe` declaration is added for
  them and `maxParallelToolCalls` is unchanged; a guarded bash parallelism is
  its own proposal with its own evidence, never smuggled into this bump.
- **Where the work lives — the host lane (`general`).** The bridge is upstream
  `multica-ai/dsh-multica-runtime`, outside this repository; the profile is host
  state at `~/.dsh/profiles`; the daemon restart and the post-merge readback are
  host acts. The slice's one repository change is this specification page.
- **Rollback target — the 0.2.1-rc.2 default profile state.** The default
  profile's `@deepseek-ai/*` 0.2.1-rc.2 packages and its linked `571d7c0` bridge
  are preserved untouched until after the release merge; any mismatch at the
  post-merge readback rolls back to that state.
- **Keep `general` on DSH.** DSH carries the computer-use capability Pi does
  not; the Pi direction is withdrawn and nothing is opened for it.

## Non-goals

- **No `isConcurrencySafe` declaration for `bash`, `write`, `edit` or jobs**,
  and no change to `maxParallelToolCalls`; a guarded bash parallelism is its
  own proposal.
- **No change to the Pi harness scheduler, agent assignments or model aliases**
  (`deepseek-flash` already serves 1214 on both); the four delivery seats' Pi
  runtime and profile stay as they are.
- **No switch of `general` to Pi**, no catalogue selector or profile-pin
  change; DSH stays the seat's harness (it carries the computer-use capability).
- **No repository other than `miran248/multica-sandbox`**; the bridge change in
  `multica-ai/dsh-multica-runtime` is a host act with evidence, not a pull
  request here.
- **No retirement of the DSH pair** (`~/bin/dsh`, `~/.dsh`, profile
  `c942cf5f`, runtime `cbbabe4f`) or change to the Multica profile's command
  path.

## Design

### D1 — The bridge branch lifts one range toward 0.3.0-rc.2 and is proved by its own check

The bridge branch is cut from upstream `multica-ai/dsh-multica-runtime` `main`
`b0e5075` in a worktree or checkout apart from the default profile's linked
`571d7c0`; that checkout stays exactly where the default profile points, so the
rollback target is never disturbed. `engines.dsh` and every peer dependency
range become `>=0.3.0-rc.2 <0.4.0`; the `@deepseek-ai/*` dev dependency family
moves to `0.3.0-rc.2`; any API the 0.3.0-rc.2 package family changed is aligned.
The proof is the bridge's own check — typecheck, tests and build — green at a
recorded commit, with the built bundle's digest recorded. The bridge's package
version is not part of this decision; its identity is the commit and the bundle
digest.

### D2 — A candidate profile beside the default carries 0.3.0-rc.2 and the rebuilt bridge

The candidate profile is `~/.dsh/profiles/multica-0.3.0-rc.2-candidate`, beside
the default `~/.dsh/profiles/multica`. It resolves the `@deepseek-ai/*`
0.3.0-rc.2 package family and links the rebuilt bridge from D1, and
`dsh --profile multica-0.3.0-rc.2-candidate --probe` passes with its output
recorded. The default profile's packages and link are read back before and
after: `@deepseek-ai/*` 0.2.1-rc.2 and `571d7c0`, unchanged. The default profile
is not edited, re-pinned or restarted here; it is the rollback target.

### D3 — The exercise shows the parallel search path and a serialized bash turn

On the candidate profile, one multi-call turn issues two `glob`/`grep` calls and
records them overlapping in time; one multi-call `bash` turn records its calls
serialized. The record names the commands, their outputs, timestamps and the
installed package versions, so the gain is observed rather than inferred from
the package declaration. The safe batch is a search batch and the serialized
batch is a bash batch; no `bash` concurrency-safe declaration is added to make
the second overlap.

### D4 — Candidate verification reads the integration branch head under the host candidate protocol

The candidate tree is the `MIR-873` integration branch head — the tree carrying
this specification page — read through `just verify` and recorded on the
verification ticket. Under the host candidate protocol the `general` seat
identifies the candidate (the rebuilt bridge commit and bundle digest, the
candidate profile) apart from the default pin, exercises it in isolation with
the default profile untouched, and records the evidence through
`just evidence` with its candidate line. The verification reads the decision
record on the candidate tree, the bridge check and digest, the candidate probe,
the unchanged default profile and the exercise record. A PASS permits the
release merge; a defect reworks the candidate in the same iteration; an
unverifiable verdict records the gap; a deployment verdict returns to the host
lane.

### D5 — The release merges the verified spec page, then the host lane re-pins the default and the Planner reads it back

The release branch carries exactly the verified candidate tree into `main` as
one squash; the release names the post-merge host follow-up and does not take
it. After the merge, the `general` seat re-pins `~/.dsh/profiles/multica` to
the verified candidate state, restarts the host daemon that serves the `general`
runtime, runs `dsh --profile multica --probe`, and reads one `general` run back
on the re-pinned profile. It reports the candidate digest, the installed digest
and the 0.2.1-rc.2 rollback target. The Planner's acceptance run reads that
report and renders `just readback <epic>` with those host fields, posts the
bytes unchanged, and applies `accepted` only on agreement; on a mismatch the
host lane rolls back to the 0.2.1-rc.2 state and the readback records both
digests. No second full test pass runs.

The record lands in three places and nowhere else: the decision in this
specification page; the verified candidate in the verification ticket's evidence
block and PASS; and the profile pin readback in the Planner's release readback
on the epic.

## Testing Decisions

The proof is the host's own surfaces, not a new test seam in this repository,
because the slice's only repository change is a prose specification page.

- **The bridge check.** Typecheck, tests and build at the recorded bridge commit
  and bundle digest on the 0.3.0-rc.2 package family.
- **The candidate probe and the unchanged default.** The candidate profile's
  `--probe` output, and the default profile's packages and link read back
  unchanged at 0.2.1-rc.2 and `571d7c0`.
- **The parallel-path exercise.** The overlapping `glob`/`grep` calls and the
  serialized `bash` calls, with commands, outputs, timestamps and versions.
- **The readback agreement rule.** An equal merge tree, a converged catalogue
  and an installed host digest equal to the candidate digest accept the epic; a
  mismatch records both values and applies no `accepted` row.

## Proposed breakdown

| Stage | Ticket | Behaviour |
| --- | --- | --- |
| 2 | [MIR-875](https://multica.ai/miran248/issues/MIR-875) | The bridge branch cut from upstream `main` `b0e5075` lifts `engines.dsh` and every peer range to `>=0.3.0-rc.2 <0.4.0`, moves `@deepseek-ai/*` dev dependencies to 0.3.0-rc.2, aligns changed API use, and passes its own check at a recorded commit and bundle digest; the default `571d7c0` checkout stays untouched. |
| 3 | [MIR-876](https://multica.ai/miran248/issues/MIR-876) | The candidate profile `~/.dsh/profiles/multica-0.3.0-rc.2-candidate` carries `@deepseek-ai/*` 0.3.0-rc.2 and the rebuilt bridge; its `--probe` passes while the default profile reads back at 0.2.1-rc.2 and `571d7c0`. |
| 4 | [MIR-877](https://multica.ai/miran248/issues/MIR-877) | Candidate verification on the `MIR-873` integration branch head: the decision record, bridge check and digest, candidate probe, unchanged default profile, and the exercise showing overlapping `glob`/`grep` with serialized `bash`, recorded through `just evidence`; a PASS permits the release. |
| 5 | [MIR-878](https://multica.ai/miran248/issues/MIR-878) | The release: the verified candidate tree — this specification page — reaches `main` in one squash with the repository check green at the exact head, and names the post-merge default re-pin as the host follow-up it does not take. |

The stage barrier is the platform's and no child carries a manual blocker. The
merge of this specification's pull request approves this set; the set is final
before this pull request leaves the spec position.

## Further Notes

Rejected while deciding, each with the reason it lost:

- **Targeting 0.2.2 instead of 0.3.0-rc.2.** The host app bundle is already on
  0.3.0-rc.2; 0.2.2 would land behind the installed line with no new
  parallel-safe tool and the same three places would move again.
- **A dual range admitting 0.2.2 and 0.3.0-rc.2.** It claims support the
  candidate never exercises. The range lifts once to the 0.3.0 line, and the
  0.2.1-rc.2 default profile stays the rollback target.
- **Marking `bash` concurrency-safe to gain parallel shell batches.** Without a
  guard, parallel shell commands mutate the same workdir, git index and temporary
  files; a guarded bash parallelism is its own proposal.
- **Rebuilding in the default profile's linked checkout `571d7c0`.** It would
  move the rollback target and break the default profile the moment the range
  lifted; the branch lives in a separate worktree and the candidate profile
  links it.
- **Switching `general` to Pi.** DSH carries the computer-use capability Pi does
  not; the direction was withdrawn before this epic opened.
