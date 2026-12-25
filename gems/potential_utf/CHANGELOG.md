<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-potential_utf are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-potential_utf/vX.Y.Z`.

## [Unreleased]

### Added

- `require "ferro/potential_utf"`, which loads potential_utf 0.1.6, the Rust crate of string and character types whose contents aren't checked to be valid Unicode, as one shared library that the gem carries beside its extension. ferro-potential_utf loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-stable_deref_trait, ferro-zerofrom, ferro-yoke, ferro-zerovec, and ferro-writeable. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, runs on this copy of potential_utf once ferro-potential_utf is loaded. The gem doesn't bind any item of potential_utf yet.
- Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang.

[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/potential_utf
