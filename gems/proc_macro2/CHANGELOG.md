<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-proc_macro2 are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-proc_macro2/vX.Y.Z`.

## [Unreleased]

### Changed

- Requires the releases of ferro-rb_sys, and of the other Ferro gems it runs on, that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

## [0.1.1] - 2026-12-29

### Changed

- Requires ferro-std 0.1.1, ferro-rb_sys 0.1.1, ferro-bytes 0.1.1, ferro-magnus 0.1.1, and ferro-unicode_ident 0.1.1, each at that exact version, where it required 0.1.0 of each. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

## [0.1.0] - 2026-12-29

### Added

- `require "ferro/proc_macro2"`, which loads proc-macro2 1.0.112, which reads and writes Rust tokens, and which ferro-time uses, as one shared library that the gem carries beside its extension. ferro-proc_macro2 loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, and ferro-unicode_ident. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, runs on this copy of proc-macro2 once ferro-proc_macro2 is loaded. The gem doesn't bind any item of proc-macro2 yet.
- Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-proc_macro2/v0.1.1...HEAD
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-proc_macro2/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-proc_macro2/v0.1.0
