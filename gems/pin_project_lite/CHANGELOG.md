<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-pin_project_lite are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-pin_project_lite/vX.Y.Z`.

## [Unreleased]

## [0.1.0] - 2026-12-29

### Added

- `require "ferro/pin_project_lite"`, which on Linux and macOS loads pin-project-lite 0.2.19, Rust's `pin_project!` macro, which futures-util and event-listener use, as one shared library that the gem carries beside its extension. ferro-pin_project_lite loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, and ferro-magnus. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, runs on this copy of pin-project-lite once ferro-pin_project_lite is loaded. On Windows, where no Ferro gem uses pin-project-lite, it defines the `Ferro::PinProjectLite` module and loads nothing else. The crate's one item is a macro, so there is nothing to call from Ruby.
- Installing from source on Linux and macOS needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows the gem has nothing to compile, and needs what the gems it requires need.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-pin_project_lite/v0.1.0...HEAD
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-pin_project_lite/v0.1.0
