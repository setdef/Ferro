<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-form_urlencoded are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-form_urlencoded/vX.Y.Z`.

## [Unreleased]

### Added

- `Ferro::FormUrlencoded::Target`, the crate's implementation of its `Target` trait for `String`: after `using Ferro::FormUrlencoded::Target`, a String answers `as_mut_string` and `finish`.

### Changed

- **Breaking:** `ParseIntoOwned` is one iterator, as the crate's type is: `next` and a walk move it, so a walk yields the pairs that remain and leaves it past them, and a second `to_a` answers `[]`. A walk started from where the `ParseIntoOwned` was made, whatever `next` had taken. `rewind` still goes back there.

### Fixed

- `next` and `peek` of a frozen `Parse` or `ByteSerialize`, and a walk of a frozen `ByteSerialize`, raise `FrozenError` without moving the iterator. They moved it first, so an item was lost.
- A frozen `Serializer` raises `FrozenError` from `clear`, `append_pair`, `append_key_only`, `extend_pairs`, and `extend_keys_only`, and leaves its target as it was. They wrote to it.
- Threads that share a `Parse` or a `ByteSerialize` and call `next` or `peek` each get items no other thread gets, and none is lost. Two threads could get the same item.
- A `dup`, a `clone`, a walk, and the `into_owned` of a `Parse` that had peeked a pair yield Strings of their own. They shared the peeked Strings, so changing them in one changed what another yielded.
- `next` of a `ParseIntoOwned` works from a second thread, where it raised `FiberError`. A frozen one raises `FrozenError` from `next`, and from a `peek` or a walk that would move it.
- A call of a `Serializer` from code that one of its calls runs, such as `finish` from an encoding override, raises `RuntimeError`, and another thread's call waits. A `finish` from an override succeeded, and the pair then went to the finished target.
- A `BasicObject` that lacks what a parameter asks for, as an encoding override, a target, an Enumerable, or an item, raises `TypeError`, where it raised `NoMethodError`.

## [0.1.1] - 2026-12-30

### Changed

- Requires the releases of ferro-rb_sys, and of the other Ferro gems it runs on, that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.1.0] - 2026-12-29

### Added

- `require "ferro/form_urlencoded"`, which defines `Ferro::FormUrlencoded`, form_urlencoded 1.2.3 bound one to one: `parse` and `byte_serialize`, the `Parse`, `ParseIntoOwned`, and `ByteSerialize` iterators, and `Serializer`, which writes `application/x-www-form-urlencoded` text to a String or to an object that responds to `as_mut_string` and `finish`. Where the crate takes any `AsRef<str>`, as `Serializer#extend_pairs` does, a ferro-url `Url` passes as its `as_str`. ferro-url's `Ferro::Url::FormUrlencoded` is this module.
- The gem loads form_urlencoded as one shared library that it carries beside its extension. ferro-form_urlencoded loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, and ferro-percent_encoding. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, runs on this copy of form_urlencoded, and takes and makes the values of its wrapped iterators.
- Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang.
- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with form_urlencoded's shared library beside each. Each installs with the precompiled gems of the gems it runs on, for the same system, of the versions it requires, which you download from their releases, as the README shows.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-form_urlencoded/v0.1.1...HEAD
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-form_urlencoded/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-form_urlencoded/v0.1.0
