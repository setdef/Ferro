<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-unicode_ident are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-unicode_ident/vX.Y.Z`.

## [Unreleased]

### Changed

- Requires the releases of ferro-rb_sys, and of the other Ferro gems it runs on, that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

## [0.1.1] - 2026-12-29

### Changed

- Requires ferro-std 0.1.1, ferro-rb_sys 0.1.1, ferro-bytes 0.1.1, and ferro-magnus 0.1.1, each at that exact version, where it required 0.1.0 of each. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

## [0.1.0] - 2026-12-29

### Added

- `require "ferro/unicode_ident"`, which loads unicode-ident 1.0.27, which says whether a character can start or continue a Unicode identifier, and which proc-macro2 uses, as one shared library that the gem carries beside its extension. ferro-unicode_ident loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, and ferro-magnus. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, runs on this copy of unicode-ident once ferro-unicode_ident is loaded. The gem doesn't bind any item of unicode-ident yet.
- Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-unicode_ident/v0.1.1...HEAD
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-unicode_ident/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-unicode_ident/v0.1.0
