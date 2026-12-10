# Changelog

## [1.0.0](https://github.com/miran248/multica-sandbox/releases/tag/v1.0.0) (2026-12-10)

The baseline release: the repository's first tag. It names the harness as it
stands at this commit rather than a diff against an earlier version, because
there is no earlier version to diff against. release-please takes over from the
next release on, and every later entry is a release pull request it opened and
merged.

What `1.0.0` is:

- one Docker Sandbox per run, with Pi inside, created on the host that runs the
  agent by `bin/multica-pi-sbx`; the run's services start in the sandbox's own
  Docker Engine and a stateful database stays outside it;
- the host keeps Docker, `sbx`, the launcher and one image — no `msbx` box, no
  resolver and no host-side state for a run;
- the image is `image/manifest.json` and `image/Dockerfile`: every pin is
  asserted at build time, and the build names the tag `sbx-pi:<version>` from
  the repository's version;
- every run names the image's digest with `pullPolicy: never`, a moved tag is
  refused, and replacing a pin requires `--force`;
- the contract is [spec 0003](docs/specs/0003-docker-sandboxes-harness.md) as
  amended by [spec 0007](docs/specs/0007-the-image-version-story.md); the
  decisions are [ADR 0003](docs/adr/0003-docker-sandboxes-harness.md) and its
  revisions, with ADR 0006, 0008 and 0009 beside it.

<details>
<summary>All 46 commits, oldest first</summary>

#### Features (7)

- `4f984c1` feat(spike): add the Apple container driver spike, MIR-179
- `bba8dfc` feat(cli): command msbx, first-run verb init, role-first names, MIR-179
- `9f35720` feat(init): set up the host before checking it, MIR-179
- `5cc5561` feat(memory): drop the store's byte cap, MIR-407 (#45)
- `f161c52` feat(image): ship the subagent menu the image can run, MIR-454 (#56)
- `ab3ae4a` feat(image): advertise the three remaining native subagent types, MIR-456 (#57)
- `b82d3a3` feat(image): promote the harness refresh to main, MIR-517 (#81)

#### Bug Fixes (14)

- `611cac5` fix(image): detach the daemon forwarder from the run stdio, MIR-352 (#22)
- `3871a61` fix(image): name a rebuild in the pin refusal and quiet the probe, MIR-387 (#33)
- `ba703d9` fix(memory): resolve a sub-agent's parent transcript in the nested layout, MIR-393 (#38)
- `a5fe721` fix(memory): make a bare root sweep walk the agent dir it names, MIR-390 (#40)
- `5175d6b` fix(image): inject and stamp memory in a run with no checkout yet, MIR-396 (#42)
- `a4f8ba0` fix(launcher): resolve the ticket from the issue itself, MIR-399 (#43)
- `03df630` fix(launcher): answer model discovery from the image pin, MIR-401 (#44)
- `a43ec4e` fix(launcher): key a run by its task id's tail and record it by name, MIR-435 (#54)
- `5760a06` fix(launcher): select isolated Git metadata from the sandbox, MIR-474 (#65)
- `4f6455e` fix(image): the bash tool takes a workdir, so a run stops prefixing cd, MIR-492 (#72)
- `9ee1e62` fix(image): apply a leading cd as the call's directory and say so, MIR-494 (#73)
- `5f847e4` fix(image): drop the bash rule from the prompt and nudge once, MIR-496 (#74)
- `5e7a7e5` fix(launcher): report the pending restart on a failed settings read, MIR-510 (#83)
- `384819c` fix(readback): answer the four carried findings, MIR-531 (#88)

#### Chores (17)

- `b4118d3` chore(release): promote the Docker Compose sandbox to main, MIR-263 (#8)
- `95c9fc9` chore(release): promote the sandbox-native harness to main, MIR-337 (#18)
- `f1cb3d6` chore(release): promote the launcher rename to main, MIR-343 (#21)
- `de9e3a9` chore(release): promote the Pi cutover to main, MIR-361 (#26)
- `dfc5a97` chore(release): promote the project-memory slice to main, MIR-376 (#32)
- `eee93dd` chore(release): promote the roots-and-artifacts slice to main, MIR-385 (#35)
- `b6a2da4` chore(release): promote the roots-and-artifacts slice to main, MIR-385 (#37)
- `e588a95` chore(release): promote the memory retirement to main, MIR-421 (#49)
- `8089897` chore(release): promote the declared-toolchain slice to main, MIR-414 (#55)
- `5ab94e7` chore(release): promote the operator-state slice to main, MIR-465 (#61)
- `c384015` chore(release): promote the task-local checkout contract to main, MIR-473 (#64)
- `17a762a` chore(release): promote the workspace-credential slice to main, MIR-480 (#68)
- `ec0c7dc` chore(release): promote the five-scope config slice to main, MIR-487 (#71)
- `6a7c0f8` chore(release): promote the declared sbx settings slice to main, MIR-508 (#77)
- `e71b993` chore(release): promote the credential readback slice to main, MIR-528 (#87)
- `dad8a8b` chore(release): promote the durable-TMPDIR launcher slice to main, MIR-533 (#91)
- `87e869b` chore(main): release 1.1.0 (#82)

#### Documentation (4)

- `0415bdc` docs(spec): record that the Dsh pair stays, MIR-363 (#27)
- `f35e69c` docs(spec): record slice B's release in spec 0004's status header, MIR-392 (#39)
- `3025bb1` docs(agents): carry the store's retirement-consumer lesson into AGENTS.md, MIR-423 (#50)
- `e0ff7fe` docs(agents): record arm64-only harness support for now, MIR-457 (#58)

#### Tests (1)

- `69559fa` test(memory): drop the memory suite's source-text assertions, MIR-388 (#41)

#### CI (1)

- `69fc5a2` ci(workflows): delete the ci workflow, MIR-569 (#92)

#### Other (2)

- `3de1bff` Initial commit
- `16edd95` Merge pull request #1 from miran248/agent/planner/mir-179-driver-spike

</details>

---

This entry was written by hand because release-please cannot derive the
baseline: it bumps from a version it is given. From `1.0.0` on, its release
pull requests prepend their entries above this section.
