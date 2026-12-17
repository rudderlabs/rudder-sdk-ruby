# Changelog

## [3.2.3](https://github.com/rudderlabs/rudder-sdk-ruby/compare/v3.2.2...v3.2.3) (2026-12-15)


### Miscellaneous

* define the client's public API explicitly on Rudder::Analytics ([#55](https://github.com/rudderlabs/rudder-sdk-ruby/issues/55)) ([19c6045](https://github.com/rudderlabs/rudder-sdk-ruby/commit/19c604596dc6004b8b56fd957a475357f4bf23c1))
* enforce minimum unit test coverage in ci ([#70](https://github.com/rudderlabs/rudder-sdk-ruby/issues/70)) ([53d1734](https://github.com/rudderlabs/rudder-sdk-ruby/commit/53d173490a3b61b09cfcce3525cb2763154a2b1a))
* validate example app in ci ([#71](https://github.com/rudderlabs/rudder-sdk-ruby/issues/71)) ([b4e7a61](https://github.com/rudderlabs/rudder-sdk-ruby/commit/b4e7a6167e06ea88a901df5fd08a562aaf25c4b7))

## [3.2.2](https://github.com/rudderlabs/rudder-sdk-ruby/compare/v3.2.1...v3.2.2) (2026-11-30)


### Bug Fixes

* omit credentials from stub request logs ([#66](https://github.com/rudderlabs/rudder-sdk-ruby/issues/66)) ([b34752b](https://github.com/rudderlabs/rudder-sdk-ruby/commit/b34752bc591f4c88b4f9cdbe46c1023d9060e036))
* patch oj in development and restore ruby 2.0 runtime compatibility ([#29](https://github.com/rudderlabs/rudder-sdk-ruby/issues/29)) ([d426262](https://github.com/rudderlabs/rudder-sdk-ruby/commit/d4262624989f1b52b5554d6e0b0d3e86e7703ec8))
* report oversized events to error callbacks ([#67](https://github.com/rudderlabs/rudder-sdk-ruby/issues/67)) ([325a0ff](https://github.com/rudderlabs/rudder-sdk-ruby/commit/325a0ff9b47a5fe6922062b2d05a052b040951bb))


### Miscellaneous

* apply security-first dependabot policy ([#57](https://github.com/rudderlabs/rudder-sdk-ruby/issues/57)) ([bde2ce6](https://github.com/rudderlabs/rudder-sdk-ruby/commit/bde2ce6aaa96baff1aed2e28fe2328ce91890c8b))
* **deps-dev:** update rake to the patched 12.3 series ([#32](https://github.com/rudderlabs/rudder-sdk-ruby/issues/32)) ([1898566](https://github.com/rudderlabs/rudder-sdk-ruby/commit/189856631d24c4e60a55ae004e66c0d3d839f8e2))
* **deps-dev:** update tzinfo requirement to 1.2.11 ([#28](https://github.com/rudderlabs/rudder-sdk-ruby/issues/28)) ([2de8b67](https://github.com/rudderlabs/rudder-sdk-ruby/commit/2de8b671130f85d69c9a287600f1e80145b2a07c))
* import unit test coverage into sonarcloud ([#63](https://github.com/rudderlabs/rudder-sdk-ruby/issues/63)) ([ecf27f0](https://github.com/rudderlabs/rudder-sdk-ruby/commit/ecf27f0bd8848345560e47eda5cac66e9c94bc98))
* move the PR title check to check-pr-title v2.0.3 ([#58](https://github.com/rudderlabs/rudder-sdk-ruby/issues/58)) ([06f2278](https://github.com/rudderlabs/rudder-sdk-ruby/commit/06f2278a96123f412903530758a95cef560d5c96))
* remove notion-pr-sync workflow ([#52](https://github.com/rudderlabs/rudder-sdk-ruby/issues/52)) ([d6520d8](https://github.com/rudderlabs/rudder-sdk-ruby/commit/d6520d8dafe8c06c0cc5ac637a73d7e9e461babd))
* remove unused solargraph dev dependency ([#68](https://github.com/rudderlabs/rudder-sdk-ruby/issues/68)) ([3afb6b4](https://github.com/rudderlabs/rudder-sdk-ruby/commit/3afb6b4e86fb7c7a9ff72585c6a85a67ef68fc54))
* retain resolved bundler inventory over https ([#60](https://github.com/rudderlabs/rudder-sdk-ruby/issues/60)) ([b25f7cc](https://github.com/rudderlabs/rudder-sdk-ruby/commit/b25f7ccc7ab5a6728a49711ac97ea0413f09babf))
* run full live e2e on release prs ([#62](https://github.com/rudderlabs/rudder-sdk-ruby/issues/62)) ([fa903a4](https://github.com/rudderlabs/rudder-sdk-ruby/commit/fa903a48895a85cc99b9c4800827e5960887f41e))
* switch branding images to CDN URLs ([#56](https://github.com/rudderlabs/rudder-sdk-ruby/issues/56)) ([c2f5ad6](https://github.com/rudderlabs/rudder-sdk-ruby/commit/c2f5ad69d088a01a43e893d52b65e21bf23fbb71))
* update e2e action pin ([#64](https://github.com/rudderlabs/rudder-sdk-ruby/issues/64)) ([3f71ecc](https://github.com/rudderlabs/rudder-sdk-ruby/commit/3f71ecc0442d5e425f943829bb2cdacc3756183e))
* update readme with new branding images ([#54](https://github.com/rudderlabs/rudder-sdk-ruby/issues/54)) ([10fc469](https://github.com/rudderlabs/rudder-sdk-ruby/commit/10fc469699d042b34f8ae30b3da2eab06a92c5a8))
* upgrade development ruby and activesupport ([#69](https://github.com/rudderlabs/rudder-sdk-ruby/issues/69)) ([d9bedf4](https://github.com/rudderlabs/rudder-sdk-ruby/commit/d9bedf4d9665e1fbbe1209c63077af8fd5ec18fb))
* validate the exact published ruby gem ([#59](https://github.com/rudderlabs/rudder-sdk-ruby/issues/59)) ([60eb519](https://github.com/rudderlabs/rudder-sdk-ruby/commit/60eb51922ee667195e0f67ba7e3cbb10d6e83806))
* verify published e2e with per-run cleanup ([#61](https://github.com/rudderlabs/rudder-sdk-ruby/issues/61)) ([5543e56](https://github.com/rudderlabs/rudder-sdk-ruby/commit/5543e56753276f9c8def3f3f82ff0094a6c2a8b6))


### Documentation

* fix on_error arity and document on_error_with_messages ([#65](https://github.com/rudderlabs/rudder-sdk-ruby/issues/65)) ([f776661](https://github.com/rudderlabs/rudder-sdk-ruby/commit/f77666104eac1dbeefe34b959f17beec78a9121e))

## [3.2.1](https://github.com/rudderlabs/rudder-sdk-ruby/compare/v3.2.0...v3.2.1) (2026-07-22)


### Miscellaneous

* sdk-5164 automate rubygems publishing ([#50](https://github.com/rudderlabs/rudder-sdk-ruby/issues/50)) ([83a1e2e](https://github.com/rudderlabs/rudder-sdk-ruby/commit/83a1e2e184b19742453932fb4caccca8e2b8f931))

## [3.2.0](https://github.com/rudderlabs/rudder-sdk-ruby/compare/v3.1.1...v3.2.0) (2026-07-16)


### Features

* sdk-4946 implement retry handling in ruby sdk ([#46](https://github.com/rudderlabs/rudder-sdk-ruby/issues/46)) ([27857aa](https://github.com/rudderlabs/rudder-sdk-ruby/commit/27857aac0a2cebf0a538398dd827a5a817422d22))


### Miscellaneous

* add DeepWiki badge to README.md ([#41](https://github.com/rudderlabs/rudder-sdk-ruby/issues/41)) ([339b863](https://github.com/rudderlabs/rudder-sdk-ruby/commit/339b86310b0c3c949fab193cd265e3aaf332b77d))
* apply security best practices from step security ([#33](https://github.com/rudderlabs/rudder-sdk-ruby/issues/33)) ([975ed45](https://github.com/rudderlabs/rudder-sdk-ruby/commit/975ed453dcae3e851dc875cece2f84cc9547e863))
* apply security best practices from step security ([#34](https://github.com/rudderlabs/rudder-sdk-ruby/issues/34)) ([57f7f41](https://github.com/rudderlabs/rudder-sdk-ruby/commit/57f7f417bd1ec18c20e310e3ab4a046733158cb3))
* **ci:** migrate from PAT to GitHub App token [SEC-58] ([#40](https://github.com/rudderlabs/rudder-sdk-ruby/issues/40)) ([c9cb6c2](https://github.com/rudderlabs/rudder-sdk-ruby/commit/c9cb6c29f0bf6b5597aa15b9b530546413932554))
* **codeowners:** set sdk_team as code owners ([#49](https://github.com/rudderlabs/rudder-sdk-ruby/issues/49)) ([6065e2c](https://github.com/rudderlabs/rudder-sdk-ruby/commit/6065e2c67e219d1e3c418e62afc22f11cb3fc454))
* sdk-4990 migrate ruby sdk to release-please ([#47](https://github.com/rudderlabs/rudder-sdk-ruby/issues/47)) ([3ee2e8b](https://github.com/rudderlabs/rudder-sdk-ruby/commit/3ee2e8b873b0200049b0f621aa68b0d3a0fb796c))
* **vuln:** pin and bump action refs (SEC-171) ([#43](https://github.com/rudderlabs/rudder-sdk-ruby/issues/43)) ([240c484](https://github.com/rudderlabs/rudder-sdk-ruby/commit/240c4844de76d08ce556e681bc16610eed839a2a))
* **vuln:** scope workflow permissions to least privilege (SEC-167) ([#45](https://github.com/rudderlabs/rudder-sdk-ruby/issues/45)) ([ad9c5a1](https://github.com/rudderlabs/rudder-sdk-ruby/commit/ad9c5a104d20f321712b86c361732ed601076cc4))
* **vuln:** zizmor --fix=all findings (SEC-199) ([#44](https://github.com/rudderlabs/rudder-sdk-ruby/issues/44)) ([3d8614b](https://github.com/rudderlabs/rudder-sdk-ruby/commit/3d8614bc2a17affb67d98f351bf2e4305413494d))
