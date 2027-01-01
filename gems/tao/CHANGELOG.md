<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-tao are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the gem
follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for its
own API. Releases are tagged `ferro-tao/vX.Y.Z`.

## [Unreleased]

## [0.2.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. It still requires one exact version of ferro-percent_encoding, ferro-form_urlencoded, ferro-raw_window_handle, ferro-dpi, ferro-idna, and ferro-url, which have a Ruby API. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.2.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`. A `Marshal.load` of an event or a start cause that holds a value only tao makes, such as `StartCause::ResumeTimeReached`, may abort the process instead, which skips every `ensure`.

## [0.1.1] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/tao"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.1.0] - 2026-12-30

### Added

- `require "ferro/tao"`, which binds the event loop of tao 0.38.0 on Linux, macOS, and Windows, under tao's names: `EventLoop` with `new`, `run`, and `run_return`, `EventLoopBuilder`, `EventLoopWindowTarget`, `ControlFlow`, `StartCause`, the variants of `Event` that need no window, the device events (`DeviceEvent`, `DeviceId`, and `ElementState`), the keyboard's `KeyCode`, `NativeKeyCode`, `RawKeyEvent`, and `ModifiersState`, and `MouseScrollDelta`, `MouseButton`, and `TouchPhase`. Where tao panics, the gem raises `Ferro::Tao::Error`, or `ThreadError` for a loop built or used on the wrong thread.
- `Ferro::Tao::Dpi`, which is ferro-dpi's module, as `tao::dpi` is the dpi crate, and `Ferro::Tao::Rwh06`, which is ferro-raw_window_handle's, as `tao::rwh_06` is raw-window-handle 0.6.
- The gem can't open a window: tao's windows and their events aren't bound. `EventLoop#run_return` raises `NotImplementedError` when tao hands the loop a `WindowEvent`, `RedrawRequested`, or `Opened` event.
- ferro-tao loads the fifty-two Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-percent_encoding, ferro-form_urlencoded, ferro-stable_deref_trait, ferro-writeable, ferro-zerofrom, ferro-libc, ferro-smallvec, ferro-bitflags, ferro-cfg_if, ferro-log, ferro-once_cell, ferro-crossbeam_utils, ferro-crossbeam_channel, ferro-pin_project_lite, ferro-futures_core, ferro-windows_link, ferro-windows_core, ferro-futures_io, ferro-parking, ferro-windows_version, ferro-windows, ferro-parking_lot, ferro-litemap, ferro-yoke, ferro-utf8_iter, ferro-icu_properties_data, ferro-zerovec, ferro-zerotrie, ferro-tinystr, ferro-potential_utf, ferro-memchr, ferro-icu_locale_core, ferro-icu_collections, ferro-icu_provider, ferro-icu_properties, ferro-objc2, ferro-block2, ferro-dispatch2, ferro-objc2_core_foundation, ferro-objc2_foundation, ferro-objc2_core_graphics, ferro-objc2_uniform_type_identifiers, ferro-objc2_app_kit, ferro-core_foundation_sys, ferro-raw_window_handle, ferro-dpi, ferro-idna, and ferro-url. Each name after `ferro-` is the crate whose one copy every Ferro gem in a process shares.
- ferro-tao carries tao, with the crates only tao uses, as a shared library beside its extension, so another Ferro gem whose Rust is built against that library uses the same copy of the crate. That gem takes and makes ferro-tao's events, control flows, and keys as tao's values, and runs a program's one `EventLoop`, whichever of the two gems made it. A loop it runs keeps what this gem's reference says of threads, exceptions, `break`, and Ctrl-C.
- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0). Each installs with the precompiled gems of the gems it requires, for the same system.
- On Linux, ferro-tao links the system's GTK 3, D-Bus, and the libraries below them, and contains none of them, so the precompiled gem needs GTK 3 and D-Bus installed, and `require "ferro/tao"` raises `LoadError` where one is missing. Its `LICENSE-DEPENDENCIES.md` lists each library of the system it links, with its license and the text of each version of the LGPL among them.
- Installing from source needs Ruby 4.0 or newer, rustc 1.100.1, and libclang, and stops with an error, before it builds anything, for any other rustc. On Linux it needs the development packages of GTK 3 and D-Bus. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang. On Linux with musl, as on Alpine, an install from source needs Alpine's `build-base`, `clang-dev`, `lld`, `rustup`, `pkgconf`, `gtk+3.0-dev`, and `dbus-dev` packages.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-tao/v0.2.1...HEAD
[0.2.1]: https://github.com/setdef/Ferro/releases/tag/ferro-tao/v0.2.1
[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-tao/v0.2.0
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-tao/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-tao/v0.1.0
