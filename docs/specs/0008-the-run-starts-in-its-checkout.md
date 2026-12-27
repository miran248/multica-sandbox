# 0008 — A run starts in its checkout, and the declaration that answers is its own

Status: proposed by [MIR-650](https://multica.ai/miran248/issues/MIR-650); approved
when this specification's pull request merges into `MIR-649`. Epic:
[MIR-649](https://multica.ai/miran248/issues/MIR-649). `integration: MIR-649`.
Decision: [ADR 0003](../adr/0003-docker-sandboxes-harness.md), revision 8. It
amends spec [0005](0005-declared-toolchains.md)'s D4 and D6 in place, and adds
the cwd note to spec [0003](0003-docker-sandboxes-harness.md)'s preflight.

## Problem Statement

A Multica run's shell, preflight and agent all start in the task workdir, which
is the parent of every checkout — including the checkout the run is about to
edit. Nothing under the workdir declares a toolchain, so the answer a bare probe
gets there comes from the image, and it arrives with the authority of a
declaration. Measured in a live sandbox of this shape on 2026-12-12:

| what | measurement |
| --- | --- |
| `node --version` in the workdir | `v22.22.1`, exit 0 — the base template's |
| `node --version` in the checkout beside it | `v26.12.0`, the version that checkout declares |
| the checkout's `.tool-versions` | `nodejs 26.12.0` |
| `asdf current nodejs` in the workdir | names `/home/agent/.tool-versions` as the source, `system` as the version |
| the run's install reads | `<workdir>/.tool-versions`, which does not exist |

Five facts compose it, and every one of them is the harness's own:

- the preflight and the toolchain install are placed with `-w <workdir>`
  (`bin/multica-pi-sbx:1996`, `run_in_sandbox`), so each reads the workdir's
  file and looks for the workdir's `.multica/preflight`;
- the session is placed nowhere: `exec_pi` runs `env exec -i --name <name>` with
  no `-w` (`bin/multica-pi-sbx:1982`), so the shell opens at the run overlay's
  `workspace:` (`bin/multica-pi-sbx:1805`), which is the workdir;
- the install reads `<workdir>/.tool-versions` (`bin/multica-pi-sbx:2012`), so a
  checkout's declaration is never installed — whether the run resolves at all
  depends on an earlier run's hand-install into the shared host cache;
- the preflight is looked for at `<workdir>/.multica/preflight`
  (`bin/multica-pi-sbx:2238`), so a repository's preflight is silently skipped
  in this shape although spec 0003 calls it "the repository's";
- the image writes `nodejs system`, `golang system` and `python system` into
  `/home/agent/.tool-versions` (`image/Dockerfile:161`), and `system` is a
  versionless delegation: it answers with the image's binary, names no
  repository, and exits 0.

The wrong answer is silent and looks authoritative. Two consecutive deliveries
in `miran248/multica-workspace` spent tool calls on it and landed on two
incompatible workarounds (`asdf set nodejs 26.12.0`; `ASDF_NODEJS_VERSION=…`),
and a `just test` that passed 281/281 on the image's Node as well as on the
declared one cannot tell the two apart. The launcher's own suite is blind by
construction: every toolchain case makes the workdir the repository itself, so
no case has ever exercised the shape every Multica run has.

## Solution

The launcher resolves one **run root** and places the session, the preflight and
the toolchain install there. The run root is the workdir's own checkout when the
workdir is one, the single checkout it holds when it holds exactly one, and the
workdir otherwise. The mount set does not move: the sandbox's workspace stays the
workdir, because a checkout appears inside it after the sandbox exists.

The toolchain install reads **every declaration the run can see** — the run
root's own `.tool-versions` and each checkout's under the workdir — installs each
`tool version` pair once into the host cache, and then asserts, in the declaring
directory, that the version which would run is one the file names. A resolution
that is not the file's — `system`, or another version — stops the run before the
preflight and the agent, naming the file, the pinned version and the version that
answered.

The image bakes no fallback. After create the launcher writes
`/home/agent/.tool-versions` itself: the three `system` lines when the run
declares nothing anywhere, and nothing when it declares anything. So `system`
survives as the answer for a repository that declares no toolchain — spec 0005's
fourth user story — and is unreachable from a run that has a declaration to be
mistaken for.

Which file answers, in each shape this specification's A2 names:

| where the probe runs | what answers | how the run learns it |
| --- | --- | --- |
| inside a checkout — the run root itself whenever the root is the checkout | that checkout's own `.tool-versions`, which D2 installed | `asdf current` names that file; a version this run could not install is asdf's own refusal naming the tool and the file |
| the workdir, when it is the run root and it declares | the workdir's own `.tool-versions` | the same; `asdf current` names it |
| the workdir, when it is the run root, declares nothing and holds no checkout — a task's first run | `/home/agent/.tool-versions`, written by the launcher: `system` for `nodejs`, `golang` and `python` | the start line says no declaration was found, and `asdf current` names that file |
| the workdir, when it is the run root, declares nothing and holds checkouts | inside a declaring checkout, that checkout's own `.tool-versions`; at the workdir, nothing of its own — the launcher's `$HOME` file when no checkout declares | the start line names each checkout's file, or says no declaration was found |
| a directory that is neither | the run's `$HOME` file, exactly as the rows above leave it | the same file, or asdf's refusal naming the tool and `.tool-versions` when there is none |

The image's fallback may name nothing in any of these, because the image ships
none. `$HOME` holds a declaration in exactly one case — a run whose declaration
set is empty, where it is the launcher's `system` file — and for every other run
that file is absent, so a directory outside every declaration is asdf's refusal
naming the tool and `.tool-versions`, and the base template's binary only where
no shim exists at all (D7).

The image and the launcher are host state, so the released change reaches a live
sandbox only through the release's host step: rebuild and load the image, and
reinstall `~/bin/multica-pi-sbx` from the released checkout. The closing
verification measures a live sandbox in both shapes.

## Non-goals

- **Creating the run's checkout.** The harness never runs `multica repo
  checkout`; the run's first act in a task is the agent's, inside the sandbox,
  after the sandbox exists. So a task's first run has no checkout to start in,
  and the run root is the workdir there.
- **Writing a `.tool-versions` into the workdir**, or into any directory the
  runtime owns. The workdir is the runtime's; the harness reads what it holds
  and writes nothing there.
- **Any version pin or image removal.** No pin moves, no version literal enters
  the image or the launcher, and Node, Go and Python stay in the base template.
- **The other half of the fix.** The check that refuses a green run produced by
  the wrong toolchain is [MIR-648](https://multica.ai/miran248/issues/MIR-648),
  under [MIR-636](https://multica.ai/miran248/issues/MIR-636); this spec
  references it and restates nothing it owns.
- **A second install path.** No preflight install, no environment variable, no
  wrapper script, and no run-time instruction to a seat.
- **The cache's layout, the asdf plugin set, the `asdf_version` pin, and any new
  launcher verb.** The cache stays one directory at one fixed guest path.
- **The runtime's workdir layout and the daemon's checkout mode.** Both are the
  platform's; this spec reads the shape they produce.

## Design

The seam is one resolver and one reader, both inside the launcher, both pure
functions of the host filesystem before the sandbox exists:

- `run_root(workdir)` — the directory the session, the preflight and the install
  are placed in;
- `declarations(workdir, run_root)` — the `(file, tool, version)` triples the run
  installs and asserts.

The deletion test: delete the resolver and the workdir is the cwd again; delete
the reader and the install reads one file at the workdir again; in both cases the
Multica-shape case in the launcher suite fails, and every other case still
passes — the new behaviour is the shape, not the mechanism.

Existing pattern: `resolve_git_identity` (one resolver, one writer, spec 0003's
eleventh amendment) and `install_toolchains`' host-side file read and per-pair
loop, which this spec widens rather than replaces. The launcher keeps one
responsibility per step: the resolver names a directory, the reader names the
files, the install writes the cache, the assertion refuses, and the preflight and
Pi are placed by the same resolver.

Deliberately not built: a watcher for a checkout created mid-run (there is no
hook, and it would install a toolchain the agent already ran); a copy or symlink
of a checkout's declaration into `$HOME` (a second carrier that goes stale the
moment the file is edited); a root selected from the runtime's
`.multica/project/resources.json` (a runtime-private file, not a contract, and
one that names a project's repositories rather than the ticket's).

## User Stories

1. As an implementer, I want my shell to open in the checkout I am about to
   edit, so that my first command runs where my repository is.
2. As an implementer, I want `node --version` inside that checkout to print the
   version its `.tool-versions` declares, so that a green test run means
   something.
3. As an implementer, I want a probe outside a checkout to name the file that
   answered or refuse, so that I do not carry the image's version into a ticket
   as if it were my pin.
4. As an implementer in a repository that declares no toolchain, I want the
   image's Node, Go and Python to keep working, so that an undeclared repository
   is not a broken one.
5. As an implementer, I want a declared toolchain that cannot run to stop the
   run before the agent starts, naming the file, the pinned version and the
   version that answered, so that I learn it from the launch and not from a
   wrong test result.
6. As an implementer, I want my repository's `.multica/preflight` to run, so
   that the setup it declares is what my run gets.
7. As an implementer in a task whose workdir holds two checkouts, I want both
   declarations installed, so that neither repository's tools are missing.
8. As a reviewer, I want the run's root and the files it installed to be one
   line in the run's own output, so that I can attribute a run without opening
   the sandbox.
9. As a reviewer, I want the launcher suite to carry the Multica shape, so that
   a change that only works when the workdir is the repository cannot merge.
10. As a reviewer, I want the image to ship no toolchain fallback, so that the
    file that answers is written per run and not by a build.
11. As an owner, I want a second run of the same task to start in the checkout,
    so that the drift does not come back the first time a lane caches.
12. As an owner, I want the release's host step stated, so that a released
    launcher and image reach a live sandbox on purpose rather than by accident.

## Implementation Decisions

**D1 — one run root, resolved on the host, used by three steps.** The run root
is, in order: the workdir itself when it is a Git work tree; the single
directory directly under the workdir that is one (a `.git` entry, directory or
file, excluding dot-directories); the workdir otherwise. The preflight and the
install are placed in it — `run_in_sandbox` takes the run root where it takes
`<workdir>` today — and so is the session: `exec_pi` gains `-w <run_root>`,
which it carries nowhere today, so that the shell stops opening at the overlay's
`workspace:` just because that field names the workdir. The overlay's `workspace:` stays the
workdir and the mount set is unchanged: the parent is the mount because the
checkout lands inside it after `env create`, and `-w` names a path inside that
mount, which the sandbox already carries at its identical absolute path.

**D2 — the declaration set, not one file.** The set is the run root's
`.tool-versions` and every checkout's, each read on the host, deduplicated by
path, the run root's first. Each `tool version` pair is installed once, in file
order, and a line with several versions is several pairs — the reader spec 0005
D6 already has. The install stays where it is: after `env create` and the custom
secrets, before the preflight and the agent. `--probe` and `--list-models`
create no sandbox and take no part in it.

**D3 — the assertion names the version that would run.** After a pair's
install, in the directory that declares it: `asdf current <tool>` must name that
file, with a version the file declares. A resolution outside the declared set —
`system`, another version, no version at all — fails the run: the pair is
uninstalled, the sandbox removed, and the message names the declaration file,
the pinned version and the version that answered. `asdf where` stays the install
assertion (spec 0005 D6); this is the resolution assertion beside it, and it is
what makes `system` unable to pass as a pin.

> **Amended in place by [MIR-670](https://multica.ai/miran248/issues/MIR-670).**
> The assertion's first draft put `asdf which <tool>` beside `asdf current`,
> resolving inside the tree `asdf where <tool> <version>` names. That leg is
> withdrawn: `asdf which` takes a *command*, never a tool, and asdf 0.20.3 — the
> image's pin — answers `unknown command: nodejs` to it for every tool this
> harness installs, because a plugin's shims are `node`, `cargo`, `go`,
> `python` and never the plugin's own name. Measured on the shared cache on
> asdf 0.20.2: it refused a correct `nodejs 26.12.0` install, so it would have
> failed every run in a repository that declares one rather than proving the
> pin. Restoring it would need a plugin-to-command table in the harness — a
> second carrier of knowledge that the next plugin invalidates — and what it
> could still prove where a command has no shim is D7's limit, not this
> decision's. `asdf current`'s file and version, beside `asdf where`'s tree,
> are the assertion.

**D4 — the fallback is the launcher's, per run, and absence for a declaring
run.** The image ships no `/home/agent/.tool-versions`. After `env create` and
before the install, the launcher clears it and writes it only when the
declaration set is empty: `nodejs system`, `golang system`, `python system`, no
version digit, exactly the file spec 0005 D4 described. A run that declares
anything has no such file, so `system` is reachable only where no declaration
exists to be mistaken for it; inside a checkout the checkout's file is nearer
anyway and wins.

> **Amended in place by [MIR-677](https://multica.ai/miran248/issues/MIR-677),
> whose contract is
> [spec 0009](0009-the-run-keeps-its-input.md).** The file this decision writes
> is read back in the same sandbox and compared with what the run intended —
> the three versionless lines, or nothing at all. A file that does not read back
> as written removes the sandbox and stops the run before the preflight and the
> agent, naming `/home/agent/.tool-versions`, the content it meant to write and
> the content it read (spec 0009 D2). The write, the shapes it answers and the
> declaration set it is derived from stand as written above.

**D5 — the run is told, once, and the record carries it.** Before the preflight
the launcher prints one line: `run root: <path>; declarations: <file>
(nodejs 26.12.0), <file> (shellcheck 0.10.0)`, or `declarations: none — the
image's nodejs, golang and python answer as system`. The same two facts —
`run_root` and `declarations` — go into the run's record beside the fields it
already carries, so a later reader attributes the run without a sandbox. There
is no new verb: the in-sandbox readback is `asdf current <tool>`, which prints
the version and the file that supplied it.

**D6 — the shape the harness cannot move, stated.** A task's first run has no
checkout: `multica repo checkout` runs inside the run, and the sandbox's
workspace must be the parent for that to be possible. So that run's root is the
workdir, its declaration set is empty, and D4 writes the fallback. That run is
the one shape where MIR-649's A1 cannot hold literally; it is recorded here
rather than worked around, and the platform lane that could close it — the
runtime creating the run's checkout before the harness starts — is named as the
owner of the gap. From the task's next run on, the checkout exists and the root
is it.

**D7 — what the assertion cannot reach.** A tool that no declaration names and
the host's cache never installed has no shim, so PATH falls through to the base
template's binary. That is not a declaration's answer and nothing claims it is,
but it is the one probe the harness cannot intercept; the start line D5 prints
names what the run declared, and MIR-648's check is what refuses a green run
produced on the wrong toolchain.

**D8 — the declarations reach no other carrier.** The launcher exports no
`ASDF_*_VERSION`, writes no file into the workdir, and passes no version
literal; the repository's file is the only carrier of a version, and the
generated home file is derived from the set D2 read, never typed. `bootstrap`
gains nothing: it installs the launcher and declares host state, and the run
root is a fact of a run.

## Testing Decisions

External behaviour only, at the two seams the repository already has: the
launcher suite against the fake sandbox and the image test against the tree.

- **The Multica shape, in the launcher suite.** A case whose workdir holds one
  checkout: the install reads the checkout's `.tool-versions` (and not a
  workdir file), the `asdf` calls, the preflight and the Pi exec are all placed
  with `-w` at the checkout, the preflight is the repository's
  `.multica/preflight`, and no `system` line is written. Run against the
  pre-fix launcher this case fails — no install at all, the Pi exec at the
  workdir — and the delivery records both runs. This is the case the suite has
  never had, and it is the one MIR-649's A3 names.
- **Two checkouts.** The run root is the workdir, both declarations are
  installed, and the start line names both files.
- **The fallback.** A run whose declaration set is empty writes the three
  `system` lines; a run with any declaration clears the file and writes none.
- **The resolution assertion.** An install that succeeds while `asdf current`
  names another file or another version stops the run before the preflight and
  the agent, names the file, the pin and what answered, and leaves no sandbox
  behind — the shape of the three failure cases spec 0005 already has.
- **The image.** `tests/image.sh` asserts the image ships no
  `/home/agent/.tool-versions`, and that the shims directory and
  `ASDF_DATA_DIR` are unchanged.
- **One real sandbox, in the closing verification.** The first run of a fresh
  task and the second run of the same task, in
  `miran248/multica-workspace`'s shape: what `pwd`, `node --version` and
  `asdf current nodejs` print in each, and what the start line says.

No new seam: the fixture, the fake `sbx` log and the image test are the ones
this repository runs on every delivery.

## Out of Scope

- Creating the run's checkout, and the runtime's workdir layout.
- Any toolchain version, any new pin, and the image's base template.
- The workspace half of the fix ([MIR-648](https://multica.ai/miran248/issues/MIR-648)).
- A second install path, a shim wrapper, a launcher verb or a `.tool-versions`
  written into any directory the runtime owns.
- Garbage collection of the cache, its layout, and the asdf plugin set.
- `miran248/multica-workspace`, and any change to `main` outside this epic's
  closing release.

## Proposed breakdown

| Stage | Ticket | Behaviour |
| --- | --- | --- |
| 1 | [MIR-650](https://multica.ai/miran248/issues/MIR-650) | This specification and its pull request, approving the set. |
| 2 | [MIR-670](https://multica.ai/miran248/issues/MIR-670) | The launcher resolves the run root, reads every declaration, places session, preflight and install in it, writes the per-run fallback, asserts the resolved version, and carries the Multica-shape case. |
| 2 | [MIR-671](https://multica.ai/miran248/issues/MIR-671) | The image stops baking `/home/agent/.tool-versions` and its build stops asserting it; the shims and `ASDF_DATA_DIR` are unchanged. |
| 3 | [MIR-672](https://multica.ai/miran248/issues/MIR-672) | The suite's matrix over the fake sandbox: two checkouts, both fallback shapes and the resolution failure, each red against the pre-fix launcher with both runs recorded. |
| 4 | [MIR-673](https://multica.ai/miran248/issues/MIR-673) | The release: the three slices to `main`, one commit, and the artifact identity the host step needs. |
| 5 | [MIR-674](https://multica.ai/miran248/issues/MIR-674) | The verification: rebuild and load the image, reinstall the launcher on the host, and measure a live sandbox in both shapes. |

The stage barrier is the platform's and no child carries a manual blocker. The
merge of this specification's pull request approves this set.

## Further Notes

Rejected while deciding, each with the reason it lost:

- **A copy or symlink of the checkout's declaration at `/home/agent`.** It makes
  the workdir print the repository's version, which is tempting, and it is a
  second carrier: edit the checkout's file mid-run and the copy is stale, and a
  readback then names a file the repository never wrote.
- **Removing `system` outright.** It closes the silent answer and breaks a
  repository that declares nothing, which is a regression against spec 0005's
  fourth user story; D4 keeps the answer and moves its authorship.
- **Selecting the root from `.multica/project/resources.json`.** The file is the
  runtime's, it lists a project's repositories rather than the ticket's, and a
  run whose task names one of two checkouts would be told the other is its own.
- **Installing a checkout created mid-run.** There is no hook between the
  agent's `multica repo checkout` and its first command, and installing after
  the fact would install a toolchain the agent already ran without.
- **`ASDF_<plugin>_VERSION` or any exported version.** It is the workaround the
  epic was filed from, it wins over the file silently, and it makes the
  environment a second carrier of the version.

Evidence, all of it already in this tree or in spec 0005: the three facts the
resolver turns on are the launcher's own `-w`, file read and preflight condition;
the `system` shim's behaviour and the install order are spec 0005's Further
Notes, measured on asdf 0.20.2; and the preflight's absence from the Multica
shape is read from the condition that looks for it at the workdir, not inferred
from a running host — neither repository this contract names keeps a
`.multica/preflight`.
