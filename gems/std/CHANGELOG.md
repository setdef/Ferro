<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-std are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the gem
follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for the
extensions of other gems that are built on it, since it has no Ruby API.
Releases are tagged `ferro-std/vX.Y.Z`.

## [Unreleased]

## [0.1.6] - 2027-01-01

### Added

- An install from source of a Ferro gem puts the license notices of the crates in it in a `licenses` folder beside the gem's extension: `LICENSE-DEPENDENCIES.md`, which lists every crate in that build with its license, copyright notices, and NOTICE files, and each license text that the gem's `LICENSES` folder doesn't have. ferro-std's has Rust's notices for std. Every Ferro gem that compiles with this release of ferro-std gets them, whatever its version.
- `LICENSE-MIT`, the gem's MIT license with its copyright line, for whoever passes the notice on to copy.

### Changed

- On Linux with musl, the file with Rust's notices for std in the `licenses` folder is `LICENSE-RUST-STANDARD-LIBRARY.html`, its name in a precompiled gem.

## [0.1.5] - 2027-01-01

### Fixed

- On Linux with musl, an app with Ferro's gems runs where GCC's `libgcc_s.so.1` isn't installed, as in an Alpine image without the `libgcc` package, where `require "ferro/std"` raised `LoadError`. ferro-std carries LLVM's unwinder, from the Rust toolchain that compiles it, and the other Ferro gems link with it when they compile. Where the system has GCC's, the gems use that one. An app built with Fledge no longer lists `libgcc_s.so.1` in `system-libraries` for Ferro's gems. The licenses of the unwinder and of std are in the `licenses` folder beside the extension.

## [0.1.4] - 2027-01-01

### Fixed

- An install from source of Ferro's gems for a target given to Cargo or rb_sys, as with `CARGO_BUILD_TARGET`, builds them on that target's std. ferro-std carried the std of the machine that compiled them, so the gems, built for another Linux such as one with musl, needed a std that no gem carried. The install now stops, naming the target and what to install, where the Rust toolchain has no shared std for it, or, for Linux, where the C compiler compiles for another machine.
- Compiling for Linux with musl on a system without musl no longer needs Alpine's packages.

## [0.1.3] - 2027-01-01

### Changed

- An install from source of a Ferro gem can build with any release of another Ferro gem in a range that the gem requires, such as `~> 0.1.3`, where it could find only one exact version. It takes the newest release in the range that is installed.

## [0.1.2] - 2027-01-01

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/std"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there, "The specified module could not be found.", and so did each Ferro gem that requires ferro-std.
- On Windows, loading ferro-std or a Ferro gem that requires it leaves `PATH` and RubyInstaller's DLL folders as they were. With a Ruby that isn't RubyInstaller's, each gem put the folder of its extension first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.1.1] - 2026-12-30

### Added

- The code with which a Ferro gem records the Cargo features its shared library was built with, as ferro-time does with `large-dates`, and with which a gem on that library raises `LoadError` where the two builds differ. The Ferro gems that need it require this version.

### Fixed

- On Linux, an install from source of a Ferro gem links its extension with LLD, where the Rust toolchain or `PATH` has one and the C compiler can use it, so that the extension records every shared library it imports from. GNU ld left some of them out.
- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages, and stops with an error, before it builds anything, where LLD, clang, or libclang is missing. Alpine's `rust` package can't build it.

## [0.1.0] - 2026-12-29

### Added

- `require "ferro/std"`, which loads std 1.100.1, Rust's standard library, as one shared library that the gem carries beside its extension. An extension that rustc 1.100.1 linked with std as a shared library, for the same target, loads once ferro-std is loaded, and runs on its copy. The gem doesn't bind any item of std yet.
- Installing from source needs rustc 1.100.1, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- Precompiled gems, which install without Rust: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with std's shared library beside each. A precompiled gem carries `LICENSE-RUST-STANDARD-LIBRARY.html`, Rust's notices for std, which give the license of each part of it.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-std/v0.1.6...HEAD
[0.1.6]: https://github.com/setdef/Ferro/releases/tag/ferro-std/v0.1.6
[0.1.5]: https://github.com/setdef/Ferro/releases/tag/ferro-std/v0.1.5
[0.1.4]: https://github.com/setdef/Ferro/releases/tag/ferro-std/v0.1.4
[0.1.3]: https://github.com/setdef/Ferro/releases/tag/ferro-std/v0.1.3
[0.1.2]: https://github.com/setdef/Ferro/releases/tag/ferro-std/v0.1.2
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-std/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-std/v0.1.0
