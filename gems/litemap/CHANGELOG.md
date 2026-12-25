<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-litemap are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-litemap/vX.Y.Z`.

## [Unreleased]

### Added

- `require "ferro/litemap"`, for Ferro gems whose Rust was built by rustc 1.100.1 against litemap 0.8.3, Rust's key-value map kept in one sorted vector, which the gem carries as one shared library beside its extension. rustc compiles none of litemap into the library, so only on macOS does a process load it: there the linker records the library in each such gem's extension, which then loads once ferro-litemap is loaded. ferro-litemap loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, and ferro-magnus. The gem doesn't bind any item of litemap yet.
- Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang.

[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/litemap
