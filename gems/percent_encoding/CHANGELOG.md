<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-percent_encoding are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-percent_encoding/vX.Y.Z`.

## [Unreleased]

## [0.3.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.3.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`. A copy for another Ractor may abort the process instead, which skips every `ensure`.

## [0.2.1] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/percent_encoding"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.2.0] - 2026-12-30

### Added

- On Ruby 4.1, another Ractor gets a copy of a `PercentEncode` or `PercentDecode` where it stands. Before, sending one raised `Ractor::Error`.

### Changed

- **Breaking:** A `PercentDecode#decode_utf8` that raises `Encoding::InvalidByteSequenceError` uses the iterator up, as the crate's `decode_utf8` does whatever it answers. Before, the iterator stayed usable.
- Requires the releases of ferro-rb_sys, and of the other Ferro gems it runs on, that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- A `dup` or `clone` of a `PercentEncode` or `PercentDecode` walks itself. Before, `to_a`, `each`, and every other method of `Enumerable` on a copy gave the original's items and used them up, and a copy of a frozen or used-up iterator raised.
- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.1.0] - 2026-12-29

### Added

- `require "ferro/percent_encoding"`, which loads percent-encoding 2.3.2, the crate that percent-encodes and decodes text and bytes, as one shared library that the gem carries beside its extension. ferro-percent_encoding loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, and ferro-magnus. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, runs on this copy of percent-encoding, and takes and makes its sets as the crate's `AsciiSet`.
- `Ferro::PercentEncoding.percent_encode_byte`, `percent_encode`, `utf8_percent_encode`, `percent_decode`, and `percent_decode_str`, and the sets `CONTROLS` and `NON_ALPHANUMERIC`, the crate's functions and constants.
- `Ferro::PercentEncoding::AsciiSet`, the crate's set of ASCII bytes, frozen, with `EMPTY`, `add`, `remove`, `union` and `+`, `complement` and `!`, `==`, and `debug`. `add` and `remove` raise `IndexError` for a byte past ASCII, with the text Rust panics with, where the crate would panic.
- `Ferro::PercentEncoding::PercentEncode`, an Enumerator of the encoded pieces, and `PercentDecode`, an Enumerator of the decoded bytes, each with the crate's `size_hint`, `to_s`, and `debug`, and `PercentEncode#==`. `PercentDecode#decode_utf8` and `decode_utf8_lossy` use the decoding up, after which it raises `IOError`; `decode_utf8` raises `Encoding::InvalidByteSequenceError` for bytes that aren't UTF-8.
- Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang.
- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with percent-encoding's shared library beside each. Each installs with the precompiled gems of the gems it runs on, for the same system, of the versions it requires, which you download from their releases, as the README shows.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-percent_encoding/v0.3.1...HEAD
[0.3.1]: https://github.com/setdef/Ferro/releases/tag/ferro-percent_encoding/v0.3.1
[0.3.0]: https://github.com/setdef/Ferro/releases/tag/ferro-percent_encoding/v0.3.0
[0.2.1]: https://github.com/setdef/Ferro/releases/tag/ferro-percent_encoding/v0.2.1
[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-percent_encoding/v0.2.0
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-percent_encoding/v0.1.0
