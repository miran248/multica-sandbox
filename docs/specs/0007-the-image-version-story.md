# 0007 — The image's version story: every declared pin is asserted, and the tag is the repository's version

Status: approved by the merge of this specification's pull request as
`0e0b2c1` on `MIR-511` — [MIR-512](https://multica.ai/miran248/issues/MIR-512),
whose pull request
[#78](https://github.com/miran248/multica-sandbox/pull/78) was merged there.
Released to `main` by [MIR-517](https://multica.ai/miran248/issues/MIR-517), the
slice's only path from `MIR-511`. Epic:
[MIR-511](https://multica.ai/miran248/issues/MIR-511). `integration: MIR-511` —
this specification's pull request targeted that branch, and the two delivery
slices landed there before the release.
Decision: [ADR 0003](../adr/0003-docker-sandboxes-harness.md), revision 7.
This specification amends [spec 0003](0003-docker-sandboxes-harness.md)'s
`Build and load` clause and nothing else in it.

## Problem Statement

The repository states a rule it does not keep, and the image has no name a
reader can regenerate.

`image/manifest.json` says of itself that "every version, image and checksum the
build uses lives here", and `image/Dockerfile` asserts them — most in the block
that closes the build, `multica --version` (`:196`) beside its install. Two
declarations still stand as claims. `base_os` is a `LABEL` —
`com.sbx.base_os="$BASE_OS"` — and no line compares it with the base the build
actually runs. And `wrangler_version`'s *pin* is bare: its version is asserted
(`:268`) while `image/Dockerfile:231` installs it as
`npm install -g "wrangler@${WRANGLER_VERSION}"` — a registry lookup with no URL
and no checksum, where the two Pi packages are downloaded by URL and verified
against a sha256 before they are installed (`:169-180`). So the manifest has
three kinds of key — a base the digest pins, an artifact the build downloads, a
package a manager resolves — and nothing in the file or the build says which key
is which kind, or what each kind must carry to count as pinned. That is the gap
a version can drift through: a key is added, the line that would have asserted
it is not, and the build stays green over a claim — or an artifact arrives with
no checksum while its version reads right.

The tag is a counter. `next_image_tag`
(`bin/multica-pi-sbx:2963-2999`) derives `sbx-pi:<pi>-<n>` from three local
facts: the docker tags on the machine, the digest in the pin file, and the last
build. Two hosts count differently, the number is not derivable from the
repository, and it says nothing about what changed — `1.6.0-11` and `1.6.0-12`
differ by a counter, not by a commit. The repository has no version of its own:
no tag-driven release, no changelog, `schema: 1` and this counter are the only
version-shaped fields in the tree.

Two consequences follow, and both are the reason this specification exists
rather than a one-line ticket. First, a tag that is a local count cannot say
which commit an image came from, so nothing in the repository can answer "what
is the image I am running, in the repository's own terms". Second, the build
proves the intent of the manifest against the artifacts it fetched; it cannot
prove what a built sandbox carries, because `tests/image.sh` runs no Docker by
design. Nobody says who reads that back, or where the read lives.

The repository also still carries a contract for machinery it retired.
`docs/specs/0001-per-epic-sandbox.md` specifies `msbx up`, a block of stable
`127.0.0.1` ports, `<role>.<epic>.<project>.msbx.test` names and `msbx dns`.
ADR 0003 retired all of it. `docs/specs/README.md` calls the file superseded and
lists it anyway; `docs/README.md`'s last bullet still routes a reader to it as a
previous record; and spec 0003's supersession paragraph links it. A reader who
follows any of those routes lands in a contract for a resolver that does not
exist.

## Solution

Give the manifest three named classes of pin, each with the one assertion that
makes it a pin, and refuse or delete anything that is only a claim. Move the
base template's digest with the pins and re-derive the template's values from
the template, so the manifest follows the base rather than the reverse. Make the
repository version the image tag, read out of a file release-please maintains,
and delete the counter. State the build, the load and the digest pin as the
host step they are, and name the readback the operator owes and the record it is
written into. Delete the superseded `msbx` contract, with both indexes and the
one link inside spec 0003 corrected in the same pull request.

What is not in this specification is as deliberate: it does not restate the
harness. The run, the mount set, the overlay merge, the credentials, the
preflight, the egress rule, the probes and the orphan sweep are spec 0003's and
are unchanged. The image's contents are spec 0005's. The platform floor is the
catalog epic's; this slice owns the runtime that reports a version, never the
number someone else's check compares it with.

## User Stories

1. As a maintainer adding a pin, I want the manifest to say what kind of pin it
   is, so that I know whether it owes a URL and a checksum or a version read
   from the base.
2. As a maintainer, I want the build to fail on a declared version it does not
   assert, so that the manifest cannot accumulate claims the build never checks.
3. As an operator, I want to know which of these values the pinned base carries,
   so that a moved `FROM` tells me which of them I must re-read.
4. As an operator rebuilding after a base digest move, I want the manifest to
   follow the template's own versions, so that I am not hand-maintaining a
   second copy of facts the base reports.
5. As a maintainer reading an image tag, I want it to be a version the repository
   can regenerate from a checkout, so that two hosts building the same commit
   agree without comparing notes.
6. As a reviewer, I want the tag's input to be one committed file, so that the
   tag is not derived from local docker state, a pin file or a previous build.
7. As an operator rebuilding without a version bump, I want the trade stated —
   the same tag, a different digest — so that I know why the pin, not the tag, is
   what a run names.
8. As an operator who has built, loaded and pinned the image, I want the readback
   I owe named, with its shape, so that the one thing the build cannot prove is
   recorded once and cited later.
9. As a reader of this repository, I want the decision for `msbx` to stay and the
   contract for it to go, so that the next agent reading `docs/` is not handed a
   port block and a resolver that no longer exist.

## Implementation Decisions

**D1 — The manifest has three classes of pin, and each class owes one thing.**
The class decides what the key must carry; the build decides what it must
report.

| Class | Keys | What pins it | What the build asserts |
| --- | --- | --- | --- |
| the pinned base template | `base`, `base_os`, `node_version`, `go_version`, `python_version`, `git_version`, `gh_version`, `jq_version`, `ripgrep_version`, `sudo_version`, `docker_version`, `compose_version` | the digest in `base` | the value the base reports, on the base the digest names |
| an artifact the build downloads | `asdf`, `just`, `pi`, `multica`, `terraform`, `hcloud`, `scw`, `kubectl` | `<_url_amd64>`, `<_url_arm64>` and their two sha256 checksums | the version the installed binary reports |
| a package a manager resolves | `pi_subagents`, `pi_web_access`, `wrangler` | the registry tarball URL and its sha256, downloaded before the install | the version the installed package reports |

The third class is where the exception lived. `wrangler_version` is a version
the build asserts and an artifact it does not verify; the two Pi packages beside
it already show the fix — `curl` the tarball, `sha256sum -c` it, install the
local file — so `wrangler` gains `wrangler_url` and `wrangler_sha256` and the
same three lines. A version that arrives through a registry lockfile the build
does not read is a claim; a tarball the build verifies is a pin.

**D2 — Assert or delete.** A key in `image/manifest.json` is either asserted by
the build or it is not in the file. The rule has two halves because the two
checks can see different things. `image check` (`validate_manifest`) is offline
and reads the manifest alone: it proves each key is complete for its class — a
digest for the base, an https URL and a sha256 for an artifact, an https tarball
URL and a sha256 for a package — and refuses an incomplete one before Docker is
involved. `image/Dockerfile` proves each *value* — the version
the base reports, the version the installed binary reports, the version the
installed package reports — in the block that closes the build and in the
assertions beside each install, `multica --version` among them. A key present in
neither half is deleted rather than left as a claim. `tests/image.sh` closes the
loop by keeping one assertion line per manifest key, so a key added without its
Dockerfile line is a failing check rather than a gap a reviewer has to notice.

The one gap this closes today is `base_os`: it gains the assertion it lacks,
`/etc/os-release`'s `ID` and `VERSION_ID` joined by `-` against `$BASE_OS`. If
the pinned base's `os-release` does not join that way, the manifest's value is
corrected to what the base reports — the build is the authority on the base it
runs — and it is never left unasserted. A `LABEL` is a statement about the
image; a `test` is a statement about the base.

`schema` stays `1`. Moving a key from one class to another, or adding the two
`wrangler` keys, changes what the validator requires and nothing a reader
branches on; a schema number that moves for a shape nobody versions is a second
version to keep true.

**D3 — What the rule does not cover, stated rather than simulated.**
`tests/image.sh` runs no Docker by design, so no check in this repository can
diff a built sandbox's toolchain against the manifest. The build proves the
manifest against the artifacts it fetched; the pin proves the digest it loaded;
`image verify` proves Pi's version and model catalog from that pin. The other
twenty-odd tools are proved by the build and read back by a person, and D7 says
where that read is written. The alternative — a suite that starts a sandbox — is
refused because it would make the repository's own check need Docker, `sbx` and
a pinned image, which is the property that lets every lane run the check
anywhere.

**D4 — The base template's digest moves with the pins, and re-assertion follows
the template.** The digest is the `FROM`, so moving it moves the in-sandbox
engine, the base OS and the Compose plugin with it, and with them the twelve
class-1 values. Re-assertion therefore means the opposite of carrying them
over: the pins child reads each class-1 value from the new base's own binaries
and `/etc/os-release`, and writes what the base reports. The manifest follows
the template, never the reverse, because a value copied across a digest is a
claim about a base nobody read — and the assertion added in D2 would then fail
the build on the very value the copy was meant to preserve.

Two boundaries. A toolchain a repository needs that the new base does not carry
is asdf's job, not the manifest's ([spec 0005](0005-declared-toolchains.md)): the
manifest declares no toolchain of its own, so a missing Node or Go version is not
a reason to hold the digest. And if the new template cannot carry something the
sandbox needs — `dockerd`, `tini`, `socat`, the Compose plugin, the non-root
`agent` user — the pins child records it as a finding with the read that showed
it, and does not hold the old digest silently: the digest it does not move is
the migration the ticket has to argue, and the argument is a comment on the
child, not a quiet edit of `base`.

The retained amd64 pins stay. `AGENTS.md`'s platform note is the reason — the
per-arch URLs and checksums for a host that cannot build amd64 here are an
option kept for a future x86_64 host, and both `validate_manifest` and
`tests/image.sh` assert them. Moving them with the rest is the refresh;
removing them is its own decision.

**D5 — The version is the repository's, and the tag is the version.**
`.release-please-manifest.json` carries the repository's version;
`image build` reads it and tags `sbx-pi:<version>`. Not `git describe`, not
`git tag`, not `docker image ls`, not the pin file, not the last build: the file
is the one input a checkout carries identically on every host, so two operators
building the same commit produce the same tag with nothing to compare. The count
heuristic is deleted whole — `next_image_tag` and its `docker image ls` read —
and with it the `<pi>-<n>` shape; the tag no longer names the Pi version, because
the Pi version is the manifest's and the tag is the repository's.

`image build` keeps its other behaviour: it validates the manifest, refuses an
unpinned reference, passes every value as a build arg, loads the tar with
`sbx template load`, resolves the digest, probes Pi, refuses to replace a pin
with a different digest unless `--force`, and prints the digest. The tag it
built is printed in the building line and recorded in
`$XDG_STATE_HOME/sbx/image.json` as it is today. The version file is read before
the build starts, and a missing or non-semver value stops it there rather than
after a fifteen-minute `buildx` run.

**D6 — The trade, stated.** A rebuild without a version bump reuses the tag:
two digests can wear `sbx-pi:1.4.0`. That is what an identity the repository can
regenerate costs — the alternative was a number three local facts agree on, and
it named nothing. Three things bound it, and none of them is discipline. The pin
is a digest, so a run names the digest and never the tag. `image build` refuses
to replace a pin with a different digest unless `--force`, and a replaced pin is
written to the rollback file, so a rebuild cannot silently become the image the
next run gets. And a tag now means "the commit the repository called 1.4.0",
which `git log` answers; a rebuild that deserves its own name is a commit that
says so, and release-please turns that commit into the next version.

**D7 — The build, the load and the pin are a stated host step, and the readback
has one home.** `docker buildx build --load`, `docker save`, `sbx template
load`, the digest pin: a person runs them on the host. No lane's acceptance is
that run — a sandboxed lane has no `sbx` and no Docker of the host's — and no
workflow gains a build. The offline half stays where it is: `image check` before
the build, `tests/image.sh` in `ci`.

What the slice owes instead is the readback, and it is one read in ADR 0006's
shape: the toolchain table a live sandbox prints, diffed against
`image/manifest.json` at the commit that was built, with the date, the manifest
it was compared with and who read it. It is recorded on the pins child, because
that is the ticket that can be cited after the integration branch is deleted, and
ADR 0006 already fixes that shape for a read a person takes and nothing verifies
— a dated snapshot, one per read, not a register and not a check. It does not
become a file in the tree and it does not become a fifth row of `AGENTS.md`'s
`Operator state` table: that table is `main`'s GitHub state and the guide's
wording, and a host fact in it would be a second authority for a different
question. A later slice that touches the operator-state section may carry the
read into the file as ADR 0006 provides; this one cites it.

**D8 — release-please owns the version, in the repository.** The mechanism is
four committed files: `.github/workflows/release-please.yml`,
`release-please-config.json`, `.release-please-manifest.json` and
`CHANGELOG.md`. Conventional Commits on `main` drive a release pull request that
bumps the manifest and the changelog; merging it writes the `v<version>` git tag
and the GitHub release. The repository already speaks Conventional Commits, so
the version is derivable from the history that produced the tree — which is the
whole point, and the reason the git tag is the release record while the manifest
file is the build's input. A build reads a committed file, not a ref, so a
shallow, detached or fork checkout tags the same as the original.

The manifest is seeded at `0.0.0`, release-please's marker that no release
exists yet. The first release is its initial version, `1.0.0`: derived, not
written by hand, and its changelog is the history that produced the tree. One
transient fact comes with the seed: between the seed landing and the first
release merge a build would tag `sbx-pi:0.0.0`, because the manifest is the
build's input (D5). The pinned image is untouched, and the release commit is the
tag.

`changelog-sections` hides no conventional type, so every promotion is
user-facing and opens a release pull request; the promotion commit's own type is
still the version's only lever, with `feat` a minor bump and every other type a
patch. Release-please's own release commit (`chore(main): release <version>`)
sits on the tag and never enters a later range, so it contributes to none of
them. The cost is accepted and stated: a slice that moved the image by a
one-line fix still reads as whatever its promotion says, because `main` sees one
commit per slice and release-please has nothing else to read.

One setting is outside the tree. The workflow uses the repository's own
`GITHUB_TOKEN`, so opening the release pull request needs *Allow GitHub Actions
to create and approve pull requests* — an account-level repository setting,
`host: human`. It is recorded as an operator delta on the release-please child.
If it stays off, release-please fails and the release pull request is opened by
hand against the same config, which costs a person a minute and changes no rule
here. Whether the setting joins the guide's *Repository prerequisites* is the
workspace repository's edit; this slice adds no row to `AGENTS.md`'s table. A
personal access token or an app secret is refused as the alternative: it is a
credential, and the repository's own state is what a release should need.

**D9 — The superseded contract leaves the tree.** `docs/specs/0001-per-epic-sandbox.md`
is deleted, and the precedent is ADR 0005's, on ADR 0004: a contract for
machinery that no longer exists is not a contract, and the decision that retired
it stays readable as the decision it was. So ADR 0001 is not touched, ADR 0003's
reasons are not restated, and the file that specifies `msbx dns`, the port block
and the `.msbx.test` names goes. Three routes are corrected in the same pull
request, because a deletion that leaves a link is the defect it was meant to
close: `docs/specs/README.md`'s 0001 bullet, `docs/README.md`'s last bullet, and
spec 0003's supersession paragraph, which links the file. A survey of the tree
finds no fourth reference — the ADR links stay, because ADR 0001 stays.

The alternatives are refused with their reasons. Keeping the file under a
"superseded" header leaves the route in place: both indexes are where a reader
finds documents, and one of them already said superseded while the file was
still read as current. Moving it into an `archive/` directory adds a third shelf
to a two-shelf memory ([ADR 0005](../adr/0005-repository-docs-as-memory.md)) for
a document whose decision already lives in `docs/adr/`.

**D10 — The contract is a spec beside 0003, not a ninth amendment inside it.**
The version story spans files the harness spec does not own —
`image/manifest.json`'s three classes, `image check`, `.release-please-manifest.json`,
the release workflow — and it takes something away (`next_image_tag`) that spec
0003 asks for today. Spec 0003 stays the harness: the run, the mount set, the
overlay merge, the credentials, the preflight, the egress, the probes, the
sandbox's lifetime and the image's contents. Its `Build and load` clause loses
the `sbx-pi:<pi>-<n>` shape and gains a pointer here; the contract lives in this
file, whose first page answers "what version is this image" without a reader
knowing that question belongs to the harness spec.

The precedent is spec 0005, which took the image's contents out to a file beside
0003 for the same reason and left 0003 a short amendment section naming it.
Refused: a ninth `## Amendment —` section inside 0003 — a two-thousand-five-hundred-line
file, a reviewer scrolling to a hunk, and a tag rule that becomes findable only
by someone who already suspects where it is.

**D11 — The decision is ADR 0003's revision 7, not a new ADR 0008.** The
decision changes decision 8 — "one image, built locally, loaded with `sbx
template load`, pinned by digest" — by adding the assertion rule to the image's
list and by replacing the sentence that named a tag. It is not a decision beside
that one; it is what that decision's image is called. The repository has
recorded every harness change since revision 3 as a revision section of ADR
0003, so a reader of the harness decision finds the current shape in one file
and a superseded sentence in none.

Refused: ADR 0008, "the repository version is the image tag". The sentence is
true and would read well alone, but a reader asking "what tag does the build
produce" would have to leave the image decision to find its answer, and ADR
0003's rejected-alternatives list — one image for every repository, no registry
— is where the death of a locally-counted tag belongs. Also refused: editing
decision 8 in place without a revision section. The revision is dated, rides its
epic and states what it changes, which is the only thing that keeps an immutable
decision readable six revisions later.

**What this specification does not change.** The harness: the run, the five
mount paths and the read-only cache, the global → workspace → project → repo →
run merge, the credential groups and their sidecars, the preflight and its
place, the one `**` TCP egress allow, the probes, the sandbox's name and
lifetime, the orphan sweep. The image's contents and the toolchain cache
(spec 0005). The operator state `main` owes and its four rows (spec 0006, ADR
0006). The platform floor and everything that carries it: this repository's
`multica_version` is a pin like every other, moved to its newest release by the
pins child, and no document here states what another repository requires of it.
No settings, no bootstrap contract, no `sbx` surface, no second host entry
point, no `justfile`, and no check that needs Docker.

## Testing Decisions

The check stays the one the repository has — `shellcheck` over the file list in
`.github/workflows/ci.yml`, `tests/run.sh`, `tests/image.sh` — and no file this
specification adds is on that list. What changes is what those checks read.

- **`image check` refuses an incomplete pin.** A manifest key missing its class's
  pin — no sha256 beside an artifact URL, no tarball URL beside `wrangler_version`,
  a `base` without `@sha256:` — fails `validate_manifest` before Docker runs.
  `tests/run.sh`'s existing fixture-directory cases gain one per class, so the
  refusal is asserted with a manifest rather than a sentence.
- **The build asserts every key.** `tests/image.sh` keeps one named assertion per
  manifest key, and it gains the two that are missing today: the `base_os`
  comparison against `/etc/os-release`, and the `wrangler` tarball's checksum
  verification. A key added without its line is a failing check.
- **The tag is the version, and nothing else.** `tests/run.sh`'s image-build case
  asserts the tag is `sbx-pi:<version>` read from the fixture's version file, and
  that a local tag of another shape — `sbx-pi:9.9.9-42` in the fake docker's
  listing — changes nothing. That is the deletion's assertion: with the counter
  present, that fixture produces `sbx-pi:<pi>-43`. The fake docker's `image ls`
  stops being read, which is provable from its invocation log.
- **The version file is refused when it is wrong.** A missing
  `.release-please-manifest.json`, a non-semver value or a version that is not a
  string fails `image build` before the build; `tests/image.sh` asserts the file
  exists in the tree. `image check` stays manifest-only, because its `SBX_IMAGE_DIR`
  seam points at a manifest directory and a sibling-file read would break it.
- **The deletion is asserted by absence.** `tests/image.sh` carries no reference
  to the deleted spec; a repository-wide `grep` for `0001-per-epic-sandbox` and
  for `sbx-pi:<pi>-<n>` finds only historical citations inside dated records —
  ADR 0003's `1.6.0-11` rollback entry and the test fixtures that name a built
  tag — and no live statement of a shape that no longer exists.
- **No new seam.** `tests/fake-docker` already answers an image listing and
  `tests/fake-sbx` already answers `template load`; the build's inputs become one
  file read, which the existing fixture tree can write.

## Live acceptance

Run by the operator on the host, after the pins child and the tag child have
merged to `MIR-511`. No lane performs this and no ticket's acceptance is this
table — it is the readback D7 owes, and it is recorded on the pins child.

| Scenario | Shape | Expected evidence |
| --- | --- | --- |
| the build | `bin/multica-pi-sbx image build` at the branch head | `image check` green first; the build prints `sbx-pi:<version>` from `.release-please-manifest.json` and ends with the digest |
| the load and the pin | `sbx template load` and the pin write | the pin file names that digest and that tag; `image pin` prints the digest |
| the toolchain readback | a sandbox from the pin, its tool versions against the manifest | every declared value matches; the table, the manifest's commit, the date and the reader are recorded on the pins child |
| a moved base | the new digest's `os-release` and engine against the manifest | `base_os`, `docker_version` and `compose_version` are the new base's, not the old one's |
| a rebuild without a bump | a second build at the same version | the tag is the same and the pin is refused without `--force`, with the replaced digest written as rollback material |
| a run | a real run from the new pin | the in-image CLI reports the version the manifest pins, and `image verify` agrees |

## Out of Scope

- Any pin this manifest does not declare. No new tool, no new package, no base
  template beyond the one the `FROM` names.
- The platform floor, its carriers and its ADR. Another repository owns the
  number; this one owns the runtime that reports one.
- The `sbx` settings, the credential layout and the bootstrap contract
  ([MIR-504](https://multica.ai/miran248/issues/MIR-504)).
- A registry, a pushed image, or a CI job that builds one. The image is built on
  the host that runs the seats.
- Removing the retained amd64 pins, or making this host build amd64. `AGENTS.md`
  records why that is its own ticket.
- A newer Pi replacing the `bash-workdir` extension. The pin moves to whatever
  Pi is newest; if that Pi makes the extension redundant, the pins child says so
  on its ticket and deleting it is a change with its own tests.
- Deleting or editing ADR 0001. The decision stays where it is.
- A `justfile`, a `host/` script or any second host entry point.

## Proposed breakdown (MIR-511)

| Stage | Ticket | Blocked by | Delivers |
| --- | --- | --- | --- |
| 1 | [MIR-512](https://multica.ai/miran248/issues/MIR-512) | — | This specification, [ADR 0003](../adr/0003-docker-sandboxes-harness.md)'s revision 7, spec 0003's pointer at its `Build and load` clause, and the routes to this spec in `docs/specs/README.md` and `docs/README.md`; approved by its pull request merging into `MIR-511`. |
| 2 | [MIR-515](https://multica.ai/miran248/issues/MIR-515) | — | Every manifest pin at its newest release with its class's pin — the base digest and `base_os` among them, `wrangler`'s tarball URL and checksum among them; the Dockerfile asserting every key; `image check`'s per-class completeness; `tests/image.sh`'s one line per key; and the operator's readback, its table recorded on this ticket. |
| 3 | [MIR-516](https://multica.ai/miran248/issues/MIR-516) | — | release-please's four files and the seeded version; `next_image_tag` deleted and `image build` tagging `sbx-pi:<version>` from the manifest file; `tests/run.sh`'s tag-shape case; `docs/specs/0001-per-epic-sandbox.md` deleted with the three routes corrected; `image/README.md`'s tag sentence; and `docs/adr/README.md`'s 0003 entry naming the revisions ADR 0003's own status line records, which it has lagged by three. |
| 4 | [MIR-517](https://multica.ai/miran248/issues/MIR-517) | — | `MIR-511` squashed to `main` with a promotion commit whose type is the version's lever, the integration branch deleted, the checks green at the released head, and both delivery children cited with their merged pull requests. |

Stages 2 and 3 touch disjoint files — a version table and a deletion — so
neither waits on the other's review. The platform's stage barrier serializes
them anyway, and it gives the order worth having: the pins land first, so the
readback observes the image the refreshed manifest describes, and the tag it
wears is whatever the manifest says at that commit. The two facts are separate,
which is the point of the whole specification. The release is last because it
promotes what both changed, and no child carries a manual blocker.

## Further Notes

The evidence, so the next reader does not re-derive it. `image/manifest.json`
carries fifty-nine pinned keys across the three classes above — twelve values the
base template carries, eight downloaded artifacts at five keys each, three
packages — plus `schema`, `description`, `platforms` and the three probe values,
which are not pins. The build asserts every one except `base_os`, which is a
`LABEL` and nothing more, and the `wrangler` artifact, whose version is asserted
at `:268` while its install at `:231` binds no URL and no checksum — which is
why the rule is stated as a class rather than as two line fixes. Some assertions
sit in the closing block and `multica --version` beside its install at `:196`,
so "asserted" is a property of the build and not of one `RUN`.

`next_image_tag`'s three inputs are visible in its twenty-odd lines: a
`docker image ls` scrape, the pin file's `image` field, and the highest counter
either yields. `docs/specs/0001-per-epic-sandbox.md` is 254 lines of `msbx`
contract, linked from two indexes and from spec 0003, and ADR 0003 retired its
subject in one decision.

What a reviewer should look for: that the specification states a rule and not a
set of edits; that `base_os`, `wrangler` and the retained amd64 pins are each
decided rather than assumed; that the tag's one input is a committed file; that
the trade of a reused tag is bounded by the digest pin and `--force`; that the
readback's home is ADR 0006's shape and not a new one; that the deletion names
every route it corrects; and that no floor number from another repository's
catalog appears anywhere in it.
