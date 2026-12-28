# Changelog

## [1.4.1](https://github.com/miran248/multica-sandbox/compare/v1.4.0...v1.4.1) (2026-12-28)


### Bug Fixes

* **launcher:** ensure the shared sandboxd outside run cleanup, MIR-982 ([a37892b](https://github.com/miran248/multica-sandbox/commit/a37892b26139f19695a48cd51b50a0a8f304f224))

## [1.4.0](https://github.com/miran248/multica-sandbox/compare/v1.3.0...v1.4.0) (2026-12-27)


### Features

* **image:** bump the harness image pins for Multica CLI 0.17.4, MIR-973 ([#119](https://github.com/miran248/multica-sandbox/issues/119)) ([082ccd8](https://github.com/miran248/multica-sandbox/commit/082ccd89066911d410723eb8720775df57e4f501))


### Bug Fixes

* **launcher:** allow in-place local_directory workdirs under ~/projects, MIR-975 ([#121](https://github.com/miran248/multica-sandbox/issues/121)) ([02acfd9](https://github.com/miran248/multica-sandbox/commit/02acfd91f068ab4c499ae0cbdaad762b48c62f20))

## [1.3.0](https://github.com/miran248/multica-sandbox/compare/v1.2.0...v1.3.0) (2026-12-18)


### Features

* **image:** install CPython build prerequisites for the python plugin, MIR-945 ([#117](https://github.com/miran248/multica-sandbox/issues/117)) ([7f80547](https://github.com/miran248/multica-sandbox/commit/7f80547834ab0fb7c135ead1762f3c1323cddd6f))

## [1.2.0](https://github.com/miran248/multica-sandbox/compare/v1.1.0...v1.2.0) (2026-12-18)


### Features

* **image:** bump the harness image pins for Multica CLI 0.17.0, MIR-940 ([#114](https://github.com/miran248/multica-sandbox/issues/114)) ([98251a1](https://github.com/miran248/multica-sandbox/commit/98251a1a614a55fde18815330b4aceca54fcac8e))


### Bug Fixes

* **launcher:** move the credential root to ~/.config/multica-sbx, MIR-943 ([#115](https://github.com/miran248/multica-sandbox/issues/115)) ([65fc795](https://github.com/miran248/multica-sandbox/commit/65fc795ac2bd799bf72d61550145edeab18e5700))

## [1.1.0](https://github.com/miran248/multica-sandbox/compare/v1.0.0...v1.1.0) (2026-12-17)


### Features

* **image:** add CodeGraph CLI 1.6.0 to the harness image, MIR-933 ([#113](https://github.com/miran248/multica-sandbox/issues/113)) ([8b69edb](https://github.com/miran248/multica-sandbox/commit/8b69edb466f0c5163a85689d1702b82ff2896555))
* **image:** bump the harness Multica CLI to 0.15.1, MIR-768 ([32ce7e3](https://github.com/miran248/multica-sandbox/commit/32ce7e3cf9d76e5bc1c59aecd10cbe702b44d2bf))
* **image:** bump the harness Multica CLI to 0.16.0, MIR-769 ([f3a098f](https://github.com/miran248/multica-sandbox/commit/f3a098fd609b02efd16b412859a48774f8804548))


### Bug Fixes

* **identity:** resolve the run's git identity host-side, never in the run ([#97](https://github.com/miran248/multica-sandbox/issues/97)) ([85f00be](https://github.com/miran248/multica-sandbox/commit/85f00be92a13dd1ecd4bff0ac2a94ceff8520800))
* **launcher:** stage host --extension files into the mount set, MIR-769 ([5b04d86](https://github.com/miran248/multica-sandbox/commit/5b04d86fff4588d8ddfaf4b211621c586fe5aadb))


### Documentation

* **spec:** the Multica DSH runtime on 0.3.0-rc.2, MIR-874 ([#111](https://github.com/miran248/multica-sandbox/issues/111)) ([#112](https://github.com/miran248/multica-sandbox/issues/112)) ([2ac4c18](https://github.com/miran248/multica-sandbox/commit/2ac4c18db3a24d9d4cbd3c667409a73a9ff400a3))


### Miscellaneous Chores

* **release:** release the exported Git identity slice, MIR-872 ([#110](https://github.com/miran248/multica-sandbox/issues/110)) ([51d901f](https://github.com/miran248/multica-sandbox/commit/51d901f3cb8c5297fd55380ab93e770d32f4ef7a))
* **release:** release the run-input slice, MIR-680 ([#107](https://github.com/miran248/multica-sandbox/issues/107)) ([e36b696](https://github.com/miran248/multica-sandbox/commit/e36b6962c92241b5119d405277f54628cc8718ab))
* **release:** release the run-root slice, MIR-673 ([#103](https://github.com/miran248/multica-sandbox/issues/103)) ([736f146](https://github.com/miran248/multica-sandbox/commit/736f14661b19e1cb83f6b4b0cd14792f2f6ba9f7))

## 1.0.0 (2026-12-10)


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


### Documentation

* **agents:** carry the store's retirement-consumer lesson into AGENTS.md, MIR-423 ([#50](https://github.com/miran248/multica-sandbox/issues/50)) ([3025bb1](https://github.com/miran248/multica-sandbox/commit/3025bb13d29649d9f0b247fe573091f320efdc61))
* **agents:** record arm64-only harness support for now, MIR-457 ([#58](https://github.com/miran248/multica-sandbox/issues/58)) ([e0ff7fe](https://github.com/miran248/multica-sandbox/commit/e0ff7fe47c8cd0d759f17cbe437cba56f1fb4f5f))
* **spec:** record slice B's release in spec 0004's status header, MIR-392 ([#39](https://github.com/miran248/multica-sandbox/issues/39)) ([f35e69c](https://github.com/miran248/multica-sandbox/commit/f35e69cd4ce6525c2c0f940fbf0ea3789ed330e3))
* **spec:** record that the Dsh pair stays, MIR-363 ([#27](https://github.com/miran248/multica-sandbox/issues/27)) ([0415bdc](https://github.com/miran248/multica-sandbox/commit/0415bdc736cfd4a1c7323c197adf3e9305d99b8c))


### Tests

* **memory:** drop the memory suite's source-text assertions, MIR-388 ([#41](https://github.com/miran248/multica-sandbox/issues/41)) ([69559fa](https://github.com/miran248/multica-sandbox/commit/69559fa121a3d42579c66b0e85b0f081ba98e0bc))


### Continuous Integration

* **workflows:** delete the ci workflow, MIR-569 ([#92](https://github.com/miran248/multica-sandbox/issues/92)) ([69fc5a2](https://github.com/miran248/multica-sandbox/commit/69fc5a28572cc27a4d063d47160e12779ad66a33))


### Miscellaneous Chores

* **release:** promote the credential readback slice to main, MIR-528 ([#87](https://github.com/miran248/multica-sandbox/issues/87)) ([e71b993](https://github.com/miran248/multica-sandbox/commit/e71b993ca5004954e2b05f3718c9eb84c6edc6d1))
* **release:** promote the declared sbx settings slice to main, MIR-508 ([#77](https://github.com/miran248/multica-sandbox/issues/77)) ([6a7c0f8](https://github.com/miran248/multica-sandbox/commit/6a7c0f8beb44315e632396b0cc0d56e78307e2bc))
* **release:** promote the declared-toolchain slice to main, MIR-414 ([#55](https://github.com/miran248/multica-sandbox/issues/55)) ([8089897](https://github.com/miran248/multica-sandbox/commit/8089897302a3d789479e9217f9446c4f9750bb1e))
* **release:** promote the Docker Compose sandbox to main, MIR-263 ([#8](https://github.com/miran248/multica-sandbox/issues/8)) ([b4118d3](https://github.com/miran248/multica-sandbox/commit/b4118d3218ce63653234b99f25d9deb1fb623950))
* **release:** promote the durable-TMPDIR launcher slice to main, MIR-533 ([#91](https://github.com/miran248/multica-sandbox/issues/91)) ([dad8a8b](https://github.com/miran248/multica-sandbox/commit/dad8a8b242ccbb0eb7736984fd97e2365d928f9a))
* **release:** promote the five-scope config slice to main, MIR-487 ([#71](https://github.com/miran248/multica-sandbox/issues/71)) ([ec0c7dc](https://github.com/miran248/multica-sandbox/commit/ec0c7dc2ccd9972fa2157a6ecc567a1ef976db83))
* **release:** promote the launcher rename to main, MIR-343 ([#21](https://github.com/miran248/multica-sandbox/issues/21)) ([f1cb3d6](https://github.com/miran248/multica-sandbox/commit/f1cb3d6556005c3a31bdb5821c6b8c9806f3d4f3))
* **release:** promote the memory retirement to main, MIR-421 ([#49](https://github.com/miran248/multica-sandbox/issues/49)) ([e588a95](https://github.com/miran248/multica-sandbox/commit/e588a95ade49bc288c6770f3bb3930e2766c346b))
* **release:** promote the operator-state slice to main, MIR-465 ([#61](https://github.com/miran248/multica-sandbox/issues/61)) ([5ab94e7](https://github.com/miran248/multica-sandbox/commit/5ab94e764b27a71e371262fa2795366b179e90f5))
* **release:** promote the Pi cutover to main, MIR-361 ([#26](https://github.com/miran248/multica-sandbox/issues/26)) ([de9e3a9](https://github.com/miran248/multica-sandbox/commit/de9e3a9febaa8ab1786a56a7378183ad3d2dc8ee))
* **release:** promote the project-memory slice to main, MIR-376 ([#32](https://github.com/miran248/multica-sandbox/issues/32)) ([dfc5a97](https://github.com/miran248/multica-sandbox/commit/dfc5a970d53615e6707acb77e86c5386a8c76d8a))
* **release:** promote the roots-and-artifacts slice to main, MIR-385 ([#35](https://github.com/miran248/multica-sandbox/issues/35)) ([eee93dd](https://github.com/miran248/multica-sandbox/commit/eee93dd606cec26f3c85bec1a08877bb73f4f586))
* **release:** promote the roots-and-artifacts slice to main, MIR-385 ([#37](https://github.com/miran248/multica-sandbox/issues/37)) ([b6a2da4](https://github.com/miran248/multica-sandbox/commit/b6a2da459d76e16d18ffd0c6c012f02fc5aafc70))
* **release:** promote the sandbox-native harness to main, MIR-337 ([#18](https://github.com/miran248/multica-sandbox/issues/18)) ([95c9fc9](https://github.com/miran248/multica-sandbox/commit/95c9fc932a34418c8252bee748628cc8d7f38e0b))
* **release:** promote the task-local checkout contract to main, MIR-473 ([#64](https://github.com/miran248/multica-sandbox/issues/64)) ([c384015](https://github.com/miran248/multica-sandbox/commit/c38401579bfacf9cc6d10b28796575c2de33a00c))
* **release:** promote the workspace-credential slice to main, MIR-480 ([#68](https://github.com/miran248/multica-sandbox/issues/68)) ([17a762a](https://github.com/miran248/multica-sandbox/commit/17a762a56d8e8be51b5563d57ef04fe0478c2775))
* **release:** reset the baseline to a 0.0.0 seed, MIR-572 ([#95](https://github.com/miran248/multica-sandbox/issues/95)) ([2fa67da](https://github.com/miran248/multica-sandbox/commit/2fa67daba680ed8d541468c4247768eef37bfb59))
