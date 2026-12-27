# 0005 — Sandboxes install the toolchains a repository declares, cached on the host

Status: approved by the merge of this specification's pull request as
`64d3a86` on `MIR-409`, and released to `main` by
[MIR-414](https://multica.ai/miran248/issues/MIR-414). Epic: `MIR-409`.
`integration: MIR-409` — this specification's pull request targeted that branch,
and the three delivery slices landed there before the release.
Decision: [ADR 0003](../adr/0003-docker-sandboxes-harness.md), amended.

## Problem Statement

A sandbox runs whichever toolchains the harness image happens to carry, not the
ones the repository asks for. Three pinned repositories declare one Node version
and the image runs another; two declare a Rust version and the image runs a
third. Both mismatches are silent: nothing in the run compares a declaration with
the tool that executes. `just` is missing although two repositories have a
`justfile`, and `pnpm` is carried although no repository uses it.

The image's contract caused this. The contract spec says "No runtime install.
The sandbox installs nothing for the harness: every package, extension and
toolchain version is in the image manifest. A missing runtime is an image
change, not a project change", and the image README repeats it as "a missing
runtime is an image change for every project, never a run-time install." That
makes the image the owner of every toolchain version, so it must hold a second
copy of a version another repository owns — a copy that can only drift, and that
changes for every project at once when one project's pin moves.

## Solution

The image carries the mechanism, not the toolchains.

asdf, pinned, sits in front of the image's own tools. A run reads the
`tool version` pairs its workdir's `.tool-versions` declares, installs each one
into a cache mounted from the host, and asserts each one before the agent starts;
a declaration that cannot be satisfied fails the run, naming the tool and the
version. A repository that declares nothing keeps the image's own tools,
unchanged. The image stops tracking Node, Rust and pnpm versions and carries
`just`, which no repository pins.

A moved pin becomes a one-line change in one repository, and a second run in the
same repository starts without downloading anything.

## User Stories

1. As an implementer in a repository that declares a Rust version, I want that
   version to be the toolchain that runs, so that a green test run means
   something.
2. As an implementer, I want `rustfmt` and `clippy` at the declared version, so
   that the repository's format and lint checks run.
3. As an implementer in a repository that declares a Node version, I want it
   installed because the repository declares it, so that moving the pin needs no
   image change.
4. As an implementer in a repository that declares no toolchain, I want the
   image's own Node, Go and Python to keep working, so that an undeclared
   repository is not a broken one.
5. As an implementer, I want a declared tool that cannot be installed to stop the
   run with the tool and version named, so that I learn it before the agent
   starts rather than debugging a shim inside the sandbox.
6. As an implementer, I want a toolchain this host already installed to be
   reused, so that a second run in the same repository starts in seconds.
7. As an implementer in a repository with a `justfile`, I want `just` available,
   so that the recipes run.
8. As an implementer, I want `pnpm` gone from the image, so that PATH offers one
   package manager, not two.
9. As an implementer of this repository, I want `shellcheck` available where I
   work, so that the verification line can be run inside a sandbox and not only
   in CI.
10. As a reviewer, I want the build to assert the manager and `just` only, so
    that "every version is asserted" still holds for what the image owns.
11. As a reviewer, I want the run's toolchain set readable, so that I can see
    what the repository declared was installed.
12. As a reviewer, I want a failed install to leave no half-built tree in the
    cache, so that a later run does not inherit a broken toolchain.
13. As an owner, I want the image to stop copying version numbers another
    repository owns, so that a pin move costs one repository.
14. As an owner, I want the ADR and the README to say toolchains are installed
    per run, so that the next reader does not read it as drift.
15. As an owner, I want the cache to be one removable directory, so that
    reclaiming the space is `rm -rf` and not a migration.

## Implementation Decisions

**D1 — the image pins asdf, and no plugin.** asdf at the manifest's pin, the
published `linux-{amd64,arm64}` release artifact, its sha256 in the manifest
and a build assertion on `asdf --version`. No plugin code is vendored: the
launcher adds a plugin from the asdf plugin index on first use and the mounted
cache keeps it.
`rust_image`, `rust_version` and `pnpm_version` leave the manifest, and
`asdf_version` and `just_version` join it. `node_version` stays: Node is the base
template's, the image installs none and asserts and labels the version it carries
(D7).

**D2 — the cache is one host directory at a fixed guest path.** Host
`${XDG_CACHE_HOME:-$HOME/.cache}/sbx/asdf`, created by the launcher, mounted
read-write at `/var/lib/sbx/asdf`. Fixed rather than mirrored because a toolchain
records absolute paths inside its own tree — rustup's settings and the symlinks
under a cargo home — so a mirrored path would differ on every host. The ADR's
closed mount set gains this one entry, read-write and shared by every run on the
host.

**D3 — the shims lead PATH.** The image's PATH starts with the cache's `shims`
directory, and the image sets `ASDF_DATA_DIR` to the same constant path, so the
launcher exports neither. An empty shims directory contributes nothing, so the
image behaves as today until a run installs something.

**D4 — the fallback is a versionless file, not a default version.** The image
writes `/home/agent/.tool-versions` naming each tool it carries as `system`
(`nodejs`, `golang`, `python`). A repository's own file wins; for a repository
that declares nothing, a shim left behind by an earlier run delegates to the
image's binary. No version number goes into that file; the versions the image
does assert and label are the base template's own (D7).

> **Amended in place by [spec 0008](0008-the-run-starts-in-its-checkout.md).**
> The decision stands — `system` is still what a repository that declares
> nothing answers with, and the file still carries no version digit — and its
> author moves. The image ships no such file; the launcher writes it per run,
> and only for a run whose declaration set is empty. A run that declares
> anything gets no fallback file at all, so `system` cannot answer where a
> declaration exists.

**D5 — rust comes from the index's `rust` plugin, run as it ships.** Its install
is rustup-init with `--default-toolchain $ASDF_INSTALL_VERSION --profile
default`, and its `exec-env` points `RUSTUP_HOME` and `CARGO_HOME` at the install
path, so the whole rustup tree lives in the cache and the default profile brings
`rustfmt` and `clippy`. Hence no Rust stage, no `rustup component add` and no
custom plugin. The unpinned `https://sh.rustup.rs` fetch inside the plugin is
accepted knowingly: it is what "no custom code" costs, and it runs once per
version per host into a directory that can be deleted.

**D6 — the launcher installs, then asserts, before anything else.** After the
sandbox is created, before the repository's preflight and before the agent, the
launcher reads `<workdir>/.tool-versions` on the host and, per pair:
`asdf plugin add <tool>` (idempotent), `asdf install <tool> <version>` under
`flock` on a lock file in the cache, then `asdf where <tool> <version>` as the
assertion. A failure removes the sandbox and exits naming the pair, so asdf's
silent "declared but no plugin ⇒ exit 0" is unreachable. `--probe` and
`--list-models` create no sandbox and take no part in it.

> **Amended in place by [spec 0008](0008-the-run-starts-in-its-checkout.md).**
> The file read is the run's declaration set, not one path: the run root's
> `.tool-versions` and each checkout's under the workdir, each pair installed
> once and each step run in the directory that declares it. Beside
> `asdf where`, the run asserts that the version which would run is one the file
> names — `asdf current` names the declaring file, with a version it declares —
> and anything else fails the run, naming the file, the pinned version and what
> answered. (`asdf which` is no part of it: it takes a command, not a tool; see
> that spec's D3 amendment.) The order — after create, before the preflight and
> the agent — is unchanged.

**D7 — what leaves the image, and what leaves the launcher with it.** The Rust
stage and its copies, `rustup component add`, pnpm in every form, the manifest's
`rust_image`, `rust_version` and `pnpm_version`, the `RUST_IMAGE`, `RUST_VERSION`
and `PNPM_VERSION` build arguments with their assertions and labels, the README
rows, the contract spec's toolchain sentence and the ADR's contents list.

The launcher moves with the manifest it validates: `validate_manifest` in
`bin/multica-pi-sbx` names `rust_image`, `rust_version` and `pnpm_version` among
the keys it requires, and holds `rust_image` to the same digest-pin check as
`base`, so the image slice retires them from that required-key list and from the
digest check. `image check` must accept the manifest the image ships: the freed
manifest the validator still demands is refused (`pnpm_version is missing`, exit
1), and `tests/image.sh`'s "image check accepts the manifest" fails with it.
That is a validation list, not run-time behaviour: D6 owns the install, and the
launcher slice implements it.

The Node, Go and Python versions stay asserted and labelled as what the base
template carries.

**D8 — `just` ships in the image.** One pinned artifact with its sha256 and a
build assertion. It is a tool, not a toolchain: no repository pins it, and a
repository that later does gets the plugin path instead.

**D9 — this repository declares shellcheck instead of gaining a preflight.**
`shellcheck 0.10.0` goes into its own `.tool-versions`, the mechanism every
repository now uses, rather than an apt install inside `.multica/preflight`: one
install path, not two, and a version the repository states.

**D10 — the assertion contract flips.** The image test's "every tool is installed
by the build rather than at run time" loop loses the removed args and gains one
sentence: the build pins the manager, `just` and the fallback file; the run
installs exactly what the repository declares, or fails.

**D11 — the image carries CPython's build prerequisites (amended by MIR-945).**
The `python` plugin (`asdf-python`, backed by `python-build`) compiles CPython
from source; on the `ubuntu-26.04` template `asdf install python 3.15.0` failed
at `make install` with `ensurepip requires the standard library module 'zlib'`
because the build headers were absent. The image installs the core CPython
prerequisites as Ubuntu 26.04 packages in `image/Dockerfile` with
`apt-get install -y --no-install-recommends` and removes
`/var/lib/apt/lists/*`: `build-essential`, `zlib1g-dev`, `libssl-dev`,
`libbz2-dev`, `libreadline-dev`, `libsqlite3-dev`, `libffi-dev`, `liblzma-dev`,
`libncurses-dev` and `xz-utils`. The build asserts `cc`, `make` and `xz` run,
that each required header resolves by compiling a probe, and that each required
shared library resolves by linking the probe with `-Wl,--no-as-needed`.
`tests/image.sh` asserts the apt install command and every package name, the
probe lines, and the absence of the excluded GUI/XML/JIT extras (`tk-dev`,
`libxml2-dev`, `libxmlsec1-dev`, `libgdbm-dev`, `llvm`).

No manifest schema, pin class or validator change is made: the package names
live in the Dockerfile with no version pin, and the image still owns no Python
version. The per-run `asdf install` and its assertion are unchanged,
`image/manifest.json` and the launcher are untouched, and Node and Rust need no
equivalent because their plugins install prebuilt toolchains. A future declared
toolchain whose plugin builds from source gets its own prerequisites when one is
declared.

## Testing Decisions

External behaviour only: what a run has on PATH, what a run does when a
declaration cannot be satisfied, and what the build refuses to ship.

- **Build.** `asdf --version`, `just --version` and the three `system` entries are
  asserted at build time; the build fails if a removed argument survives.
- **Image test** (`tests/image.sh`): `image check` accepts the shipped manifest,
  the shims directory leads PATH, the fallback file exists with no digit in it,
  the image carries no `cargo`/`rustc`/`pnpm`, the manifest has no
  `rust_image`, `rust_version` or `pnpm_version` key, and the Dockerfile
  installs and probes the CPython build prerequisites without the excluded
  extras.
- **Launcher suite** (`tests/run.sh`, against `fake-sbx`): the step is skipped
  when no `.tool-versions` exists; plugin-add, install and assert are called in
  that order per pair; a failing assert removes the sandbox and exits before the
  preflight; the lock wraps the install; `--probe` runs none of it.
- **One real sandbox from the pinned image:** a run in a repository declaring
  `rust 1.99.0` prints `rustc 1.99.0` and passes `cargo fmt --check` and
  `cargo clippy`; a run declaring `nodejs 26.12.0` prints v26.12.0 and runs the
  repository's `just` recipes; a run in a repository with no `.tool-versions`
  prints the image's Node; a second run in the first repository installs nothing.

The two suites are the ones this repository already runs — `tests/image.sh` and
the launcher suite against the fake sandbox. No new seam is introduced: the real
sandbox run is checked against the pin the release records, not in a suite.

## Out of Scope

- Pinning plugin repositories by commit, or vendoring plugin code in the image.
- Garbage collection of the cache: it is `rm -rf`-able, and a Rust version with
  `rustfmt` and `clippy` is ~1.5 GB, a Node version ~230 MB.
- Per-epic, per-project or read-only caches, and verifying a cached toolchain's
  contents.
- Editing `.tool-versions` in any repository other than this one.
- mise, per-repository images, and a preflight-based `shellcheck` install.
- Removing Node, Go or Python from the base template.

## Proposed breakdown

| Ticket | Stage | Behaviour |
| --- | --- | --- |
| `MIR-410` Spec: sandboxes install the toolchains a repository declares | 1 | This specification and its pull request, approving the set. |
| `MIR-411` feat(image): carry asdf and just, drop the baked toolchains | 2 | The image pins the manager and `just`, leads PATH with the cache's shims, writes the versionless fallback file, and carries no Rust, pnpm or node/rust/pnpm version. |
| `MIR-412` feat(launcher): install a repository's declared toolchains into the host cache | 3 | A run creates and mounts the cache, installs each declared pair, asserts it, and fails before the agent naming the pair when it cannot. |
| `MIR-413` docs: record the run-time toolchain install and declare this repository's shellcheck | 4 | The ADR's mount set and contents, the contract spec and the README state the new behaviour; this repository declares `shellcheck 0.10.0`. |
| `MIR-414` Release: promote the declared-toolchain slice | 5 | The three slices reach `main`, and the image is rebuilt and pinned from the result. |

`Blocked by` is empty on every child: the order inside the epic is the stage
barrier, and no slice waits on another epic.

## Further Notes

Evidence gathered while deciding, all against this image's own asdf 0.20.2:

- `.tool-versions` = `nodejs 26.12.0` → `asdf install` installs v26.12.0 (~8 s
  warm network, 230 MB), shims created, `node --version` prints v26.12.0.
- `.tool-versions` = `rust 1.99.0` with the index's `rust` plugin → 1.99.0 in
  ~20 s (1.5 GB); `rustc`, `cargo`, `rustfmt 1.10.0-stable` and `clippy 0.1.99`
  all resolve through the shims.
- A declared tool with no plugin is skipped silently by `asdf install` (exit 0,
  absent from `asdf current`) — hence D6's plugin-add-then-assert order.
- `asdf where <tool> <version>` exits 1 (`No such plugin`, `Version not
  installed`) — the assertion D6 uses.
- A shim with no version set exits 126 even when the tool is on PATH — hence
  D4's `system` entries; with them the shim delegates to the image's Node
  (v22.22.1), and a repository's own declaration still wins.
- `asdf plugin add` on a present plugin prints `already added` and exits 0;
  `flock`, `git`, `curl`, `tar` and `xz` are already in the image.

The cache is shared read-write by every run on a host, so a run can write a
toolchain another run later executes. That is the cost of not downloading per
run; the assertion in D6 catches a wrong version but not a tampered binary.
