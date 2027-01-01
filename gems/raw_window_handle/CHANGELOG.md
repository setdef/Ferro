<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-raw_window_handle are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-raw_window_handle/vX.Y.Z`.

## [Unreleased]

## [0.1.3] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.1.2] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

## [0.1.1] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/raw_window_handle"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.1.0] - 2026-12-30

### Added

- `Ferro::RawWindowHandle`, which binds raw-window-handle 0.6.2, with a frozen `Data` class for each of the crate's window and display handles, such as `Win32WindowHandle` and `WaylandDisplayHandle`, on every system. Each has the crate's fields as Integers, and `debug`, the crate's text. `AppKitWindowHandle` holds a macOS window's `windowNumber` where the crate's holds a pointer to its view, and has `debug` on macOS alone.
- A handle holds only what the crate's fields can hold. `new` and `with` raise `TypeError` for a field that is neither an Integer nor a `nil` the field takes, and `RangeError` for a number that the field can't hold, zero among them where the crate has no zero. A gem holds a handle of a class of your own to the same as it reads one, and raises `NoMethodError` for a field the class lacks.
- `RawWindowHandle` and `RawDisplayHandle`, with a class for each of the crate's variants, for telling one system's handle from another's in a `case`. `from` of a variant's class, such as `RawWindowHandle::Xlib.from`, takes that variant's handle alone, and raises `TypeError` for another's.
- `WindowHandle` and `DisplayHandle`, which an object's `window_handle` and `display_handle` answer, with the crate's `borrow_raw`, `as_raw`, `as_ref`, and `borrow`, the deprecated `raw_window_handle` and `raw_display_handle`, and `DisplayHandle.uikit`, `appkit`, `orbital`, `ohos`, `windows`, `web`, `android`, and `haiku`.
- `HasRawWindowHandle` and `HasRawDisplayHandle`, the crate's deprecated traits as refinements: after `using` one, any object that answers `window_handle` or `display_handle` answers `raw_window_handle` or `raw_display_handle`, with a deprecation warning.
- `HandleError::NotSupported` and `HandleError::Unavailable`, for a `window_handle` or `display_handle` that has no handle to answer.
- raw-window-handle as one shared library that the gem carries beside its extension. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, runs on this copy of raw-window-handle, and takes and makes the gem's handles as the crate's own types. A panic in its work with a handle, or in a handle method it gives the library, raises `RuntimeError`. ferro-raw_window_handle loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags, and ferro-dispatch2.
- Installing the gem from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang. On Linux with musl, as on Alpine, an install from source needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.
- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with raw-window-handle's shared library beside each. Each installs with the precompiled gems of the gems it runs on, for the same system, of the versions it requires.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-raw_window_handle/v0.1.3...HEAD
[0.1.3]: https://github.com/setdef/Ferro/releases/tag/ferro-raw_window_handle/v0.1.3
[0.1.2]: https://github.com/setdef/Ferro/releases/tag/ferro-raw_window_handle/v0.1.2
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-raw_window_handle/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-raw_window_handle/v0.1.0
