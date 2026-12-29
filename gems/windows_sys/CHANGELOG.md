<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-windows_sys are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-windows_sys/vX.Y.Z`.

## [Unreleased]

## [0.1.0] - 2026-12-29

### Added

- `require "ferro/windows_sys"`, which on Windows loads ferro-windows_sys, carrying windows-sys 0.61.2, Rust's declarations of the functions, types, and constants of Windows' API, as one shared library beside its extension. 0.61.2 isn't windows-sys's latest release: it is the release the crates in the other Ferro gems build with. ferro-windows_sys loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, and ferro-windows_link. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, builds against this copy of windows-sys. On Linux and macOS, where no Ferro gem uses windows-sys, it defines the `Ferro::WindowsSys` module and loads nothing else. The gem doesn't bind any item of windows-sys yet.
- Installing from source on Windows needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang. On Linux and macOS the gem has nothing to compile, and needs what the gems it requires need.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-windows_sys/v0.1.0...HEAD
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-windows_sys/v0.1.0
