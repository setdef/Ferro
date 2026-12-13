<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-runtime are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the gem
follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for its
own API. Releases are tagged `ferro-runtime/vX.Y.Z`.

## [Unreleased]

### Added

- `Ferro::Runtime`: magnus, rb-sys, and Rust's standard library as shared libraries, built by rustc 1.100.1, which a Ferro gem's extension links in place of copies of its own, so that a process holds one copy of each. ferro-url's extension is the first to link them. Requiring `ferro/runtime` loads them; `Ferro::Runtime::RUSTC` names the rustc that built them, which a Ferro gem that compiles at install builds with, and `Ferro::Runtime.add_dll_directory` adds a folder to Windows' DLL search. A source install needs rustc 1.100.1 exactly, and on Windows x64, Rust's `x86_64-pc-windows-gnullvm` target and llvm-mingw's clang. Precompiled gems hold both libraries for Ruby 4.0 and a build of Ruby 4.1 on Linux with glibc (x86_64 and arm64), macOS on arm64, and Windows on x64 and arm64.

[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/runtime
