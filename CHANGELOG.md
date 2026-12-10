# Changelog

## [1.1.0](https://github.com/miran248/multica-sandbox/compare/v1.0.0...v1.1.0) (2026-12-10)


### Features

* **cli:** add msbx with doctor and init, MIR-179 ([16edd95](https://github.com/miran248/multica-sandbox/commit/16edd95214b1a5bcb2128e55e98ad7b85ad12fc0))
* **cli:** command msbx, first-run verb init, role-first names, MIR-179 ([bba8dfc](https://github.com/miran248/multica-sandbox/commit/bba8dfc9703461edebbe232404c8c51beca6198d))
* **image:** advertise the three remaining native subagent types, MIR-456 ([#57](https://github.com/miran248/multica-sandbox/issues/57)) ([ab3ae4a](https://github.com/miran248/multica-sandbox/commit/ab3ae4a1f4b52a8d8e6b701b2e9fa2a921e6e0d4))
* **image:** promote the harness refresh to main, MIR-517 ([#81](https://github.com/miran248/multica-sandbox/issues/81)) ([b82d3a3](https://github.com/miran248/multica-sandbox/commit/b82d3a32982686ceed6a418bc579033c4a30fe57))
* **image:** ship the subagent menu the image can run, MIR-454 ([#56](https://github.com/miran248/multica-sandbox/issues/56)) ([f161c52](https://github.com/miran248/multica-sandbox/commit/f161c522d7036474befeca83395048c8be18db64))
* **init:** set up the host before checking it, MIR-179 ([9f35720](https://github.com/miran248/multica-sandbox/commit/9f35720e3e7d1daeaafba73636b94a845f07139a))
* **memory:** drop the store's byte cap, MIR-407 ([#45](https://github.com/miran248/multica-sandbox/issues/45)) ([5cc5561](https://github.com/miran248/multica-sandbox/commit/5cc5561084c052841b8a87ab2c1f57f512c369c6))
* **spike:** add the Apple container driver spike, MIR-179 ([4f984c1](https://github.com/miran248/multica-sandbox/commit/4f984c14223649014b177da73ebfab2e75474dff))


### Bug Fixes

* **image:** apply a leading cd as the call's directory and say so, MIR-494 ([#73](https://github.com/miran248/multica-sandbox/issues/73)) ([9ee1e62](https://github.com/miran248/multica-sandbox/commit/9ee1e62bf5a5a83c7399400a62ad356cf9a11c2d))
* **image:** detach the daemon forwarder from the run stdio, MIR-352 ([#22](https://github.com/miran248/multica-sandbox/issues/22)) ([611cac5](https://github.com/miran248/multica-sandbox/commit/611cac568421bb495fbebd01123810e3b38ff242))
* **image:** drop the bash rule from the prompt and nudge once, MIR-496 ([#74](https://github.com/miran248/multica-sandbox/issues/74)) ([5f847e4](https://github.com/miran248/multica-sandbox/commit/5f847e47d089d8de45c2fd390a061c800fa53dde))
* **image:** inject and stamp memory in a run with no checkout yet, MIR-396 ([#42](https://github.com/miran248/multica-sandbox/issues/42)) ([5175d6b](https://github.com/miran248/multica-sandbox/commit/5175d6bf00a19b08d7b83b8b94d38bcde709abd9))
* **image:** name a rebuild in the pin refusal and quiet the probe, MIR-387 ([#33](https://github.com/miran248/multica-sandbox/issues/33)) ([3871a61](https://github.com/miran248/multica-sandbox/commit/3871a613de9ceec634a8f9467b9aacf761a4bfd9))
* **launcher:** answer model discovery from the image pin, MIR-401 ([#44](https://github.com/miran248/multica-sandbox/issues/44)) ([03df630](https://github.com/miran248/multica-sandbox/commit/03df630eb283306051bc66daebb6e14f196fb900))
* **launcher:** key a run by its task id's tail and record it by name, MIR-435 ([#54](https://github.com/miran248/multica-sandbox/issues/54)) ([a43ec4e](https://github.com/miran248/multica-sandbox/commit/a43ec4e6584afe924170ba417650ca861711bd81))
* **launcher:** report the pending restart on a failed settings read, MIR-510 ([#83](https://github.com/miran248/multica-sandbox/issues/83)) ([5e7a7e5](https://github.com/miran248/multica-sandbox/commit/5e7a7e5c892caabdeee26f151a98f7bea309a13d))
* **launcher:** resolve the ticket from the issue itself, MIR-399 ([#43](https://github.com/miran248/multica-sandbox/issues/43)) ([a4f8ba0](https://github.com/miran248/multica-sandbox/commit/a4f8ba0fb763a8a6ee02660e5265a36fd90d4ce4))
* **launcher:** select isolated Git metadata from the sandbox, MIR-474 ([#65](https://github.com/miran248/multica-sandbox/issues/65)) ([5760a06](https://github.com/miran248/multica-sandbox/commit/5760a065c6b6e190c43a3335c50203a4e150b949))
* **memory:** make a bare root sweep walk the agent dir it names, MIR-390 ([#40](https://github.com/miran248/multica-sandbox/issues/40)) ([a5fe721](https://github.com/miran248/multica-sandbox/commit/a5fe721e7c9a6d378d118385e2288ab7e1dde2ac))
* **memory:** resolve a sub-agent's parent transcript in the nested layout, MIR-393 ([#38](https://github.com/miran248/multica-sandbox/issues/38)) ([ba703d9](https://github.com/miran248/multica-sandbox/commit/ba703d9d9fed77e16590c9950623ce557423de3e))
* **readback:** answer the four carried findings, MIR-531 ([#88](https://github.com/miran248/multica-sandbox/issues/88)) ([384819c](https://github.com/miran248/multica-sandbox/commit/384819cf16a08149d1eb048a658cfc95102b636b))

## Changelog

The harness's releases. `image build` tags the image with the version in
`.release-please-manifest.json`, and release-please writes one entry here per
release pull request it merges. 1.0.0 is the seed release-please cannot derive;
entries below accumulate from the next one.
