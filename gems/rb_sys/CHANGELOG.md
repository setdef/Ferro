<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-rb_sys are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the gem
follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for the
extensions of other gems that are built on it, since it has no Ruby API.
Releases are tagged `ferro-rb_sys/vX.Y.Z`.

## [Unreleased]

## [0.1.3] - 2027-01-01

### Changed

- Requires a range of releases of ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update ferro-std, or this gem, and leave the other as it is. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.
- The gem's version is about the extensions of other gems that are built on it, since the gem has nothing for Ruby code to call. A release that an extension built on the one before can't run with is a breaking one.

## [0.1.2] - 2027-01-01

### Changed

- Requires the release of ferro-std that is made together with this one, at its exact version. A precompiled gem installs with the precompiled gem of that release, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/rb_sys"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.1.1] - 2026-12-30

### Changed

- Requires the release of ferro-std that is made together with this one, at that exact version. A precompiled gem installs with the precompiled gem of that release, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- The shared library of rb-sys is built so that a gem whose build asks libc or memchr for their default features, as ferro-usage_lib's `validation` build does, or proc-macro2 for its `span-locations` feature, as ferro-rfd's GTK4 build does, can use it. Its symbols have other names than before, so a gem built against the library of an earlier release doesn't load with this one.

### Fixed

- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.1.0] - 2026-12-29

### Added

- `require "ferro/rb_sys"`, which loads rb-sys 0.9.130, the crate of Rust's bindings to Ruby's C API, as one shared library that the gem carries beside its extension. It loads ferro-std first, which the gem requires at one exact version, and the library runs on ferro-std's copy of std. An extension that rustc 1.100.1 linked with that library, for the same target, loads once ferro-rb_sys is loaded, and runs on its copy. The gem doesn't bind any item of rb-sys yet.
- Installing from source needs rustc 1.100.1, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang.
- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with rb-sys's shared library beside each. Each installs with ferro-std's precompiled gem for the same system, of the version it requires.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-rb_sys/v0.1.3...HEAD
[0.1.3]: https://github.com/setdef/Ferro/releases/tag/ferro-rb_sys/v0.1.3
[0.1.2]: https://github.com/setdef/Ferro/releases/tag/ferro-rb_sys/v0.1.2
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-rb_sys/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-rb_sys/v0.1.0
