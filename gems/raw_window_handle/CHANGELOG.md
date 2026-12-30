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

### Added

- `Ferro::RawWindowHandle::HasRawWindowHandle` and `HasRawDisplayHandle`, the crate's deprecated traits as refinements: after `using` one, any object that answers `window_handle` or `display_handle` answers `raw_window_handle` or `raw_display_handle`, with a deprecation warning.

### Changed

- **Breaking:** A handle's `new` and `with` raise `TypeError` for a field that is neither an Integer nor a `nil` the field takes, and `RangeError` for a number that the crate's field can't hold, zero among them where the crate has no zero. Before, they took any value, and only `debug` or a gem that took the handle raised.
- **Breaking:** A field must be an Integer, where an object with `to_int` was converted, so that a Float such as `1.9` stood for window 1. `debug` and a gem that takes a handle of a class of your own raise `TypeError` for it.
- **Breaking:** A display handle of a class of your own with no `display` raises `NoMethodError` where a gem reads it, as a handle that lacks any other field does. Before, Ruby's `Kernel#display` printed the object, and the gem read its `nil`.
- **Breaking:** `from` of a variant's class, such as `RawWindowHandle::Xlib.from`, raises `TypeError` for another variant's handle, where it answered that variant. On a subclass of a variant's class it answers the subclass.

### Fixed

- An extension that gives Ruby a handle with `window_into_ruby` or `display_into_ruby` raises `RuntimeError` where its handle method panics, in place of Ruby's `fatal`, which ended the process.

## [0.1.0] - 2026-12-30

### Added

- `Ferro::RawWindowHandle`, which binds raw-window-handle 0.6.2, with a frozen `Data` class for each of the crate's window and display handles, such as `Win32WindowHandle` and `WaylandDisplayHandle`, on every system. Each has the crate's fields as Integers, and `debug`, the crate's text. `AppKitWindowHandle` holds a macOS window's `windowNumber` where the crate's holds a pointer to its view, and has `debug` on macOS alone.
- `RawWindowHandle` and `RawDisplayHandle`, with a class for each of the crate's variants, for telling one system's handle from another's in a `case`.
- `WindowHandle` and `DisplayHandle`, which an object's `window_handle` and `display_handle` answer, with the crate's `borrow_raw`, `as_raw`, `as_ref`, and `borrow`, the deprecated `raw_window_handle` and `raw_display_handle`, and `DisplayHandle.uikit`, `appkit`, `orbital`, `ohos`, `windows`, `web`, `android`, and `haiku`.
- `HandleError::NotSupported` and `HandleError::Unavailable`, for a `window_handle` or `display_handle` that has no handle to answer.
- raw-window-handle as one shared library that the gem carries beside its extension. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, runs on this copy of raw-window-handle, and takes and makes the gem's handles as the crate's own types. ferro-raw_window_handle loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags, and ferro-dispatch2.
- Installing the gem from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang. On Linux with musl, as on Alpine, an install from source needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.
- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with raw-window-handle's shared library beside each. Each installs with the precompiled gems of the gems it runs on, for the same system, of the versions it requires.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-raw_window_handle/v0.1.0...HEAD
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-raw_window_handle/v0.1.0
