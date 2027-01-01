<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-core_foundation_sys are recorded here. The
format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the gem follows [Semantic
Versioning](https://semver.org/spec/v2.0.0.html) for the extensions of
other gems that are built on it, since it has no Ruby API. Releases are
tagged `ferro-core_foundation_sys/vX.Y.Z`.

## [Unreleased]

## [0.1.3] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.
- The gem's version is about the extensions of other gems that are built on it, since the gem has nothing for Ruby code to call. A release that an extension built on the one before can't run with is a breaking one.

## [0.1.2] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

## [0.1.1] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

## [0.1.0] - 2026-12-30

### Added

- `require "ferro/core_foundation_sys"`, which on macOS loads core-foundation-sys 0.8.7, which declares the C functions, types, and constants of Apple's Core Foundation, as one shared library that the gem carries beside its extension. ferro-core_foundation_sys loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, and ferro-magnus. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, runs on this copy of core-foundation-sys once ferro-core_foundation_sys is loaded. On Linux and Windows, where no Ferro gem uses core-foundation-sys, it defines the `Ferro::CoreFoundationSys` module and loads nothing else. The gem doesn't bind any item of core-foundation-sys yet.
- Installing from source on macOS needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Linux and Windows the gem has nothing to compile, and needs what the gems it requires need. On Linux with musl, as on Alpine, an install from source needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.
- Precompiled gems, which install without Rust or libclang: macOS on arm64, holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with core-foundation-sys's shared library beside each; and Linux on x86_64 and arm64 with glibc 2.28 or newer, and Windows on x64 and arm64, holding no extension. Each installs with the precompiled gems of the gems it requires, for the same system, of the versions it requires.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-core_foundation_sys/v0.1.3...HEAD
[0.1.3]: https://github.com/setdef/Ferro/releases/tag/ferro-core_foundation_sys/v0.1.3
[0.1.2]: https://github.com/setdef/Ferro/releases/tag/ferro-core_foundation_sys/v0.1.2
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-core_foundation_sys/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-core_foundation_sys/v0.1.0
