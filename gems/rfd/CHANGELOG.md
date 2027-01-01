<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.9.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. It still requires one exact version of ferro-percent_encoding and ferro-raw_window_handle, which have a Ruby API. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.9.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`.

## [0.8.2] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/rfd"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.8.1] - 2026-12-30

### Fixed

- `gem install` and Bundler install ferro-rfd from RubyGems.org. With 0.8.0, `gem install` stopped with "ferro-rfd requires" and the name of a gem, and Bundler raised `APIResponseMismatchError`, because the RubyGems.org index left out some of the gems that 0.8.0 requires. Install this release or a later one.

## [0.8.0] - 2026-12-30

### Added

- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding the default build, with an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0). Each installs with the precompiled gems of the gems it requires, for the same system. On Windows, use the Ruby 4.1 extension only on Outfit's build: another Ruby 4.1 of the same ABI loads it without an error and then reads wrong String and Array lengths.
- ferro-rfd carries rfd, with the crates only rfd uses, as a shared library beside its extension, so another Ferro gem whose Rust is built against that library uses the same copy of the crate. That gem takes and makes a dialog, a `FileHandle`, a set of buttons, a level, an answer, or a `Future` of ferro-rfd's as rfd's value, and the dialogs it shows keep what this gem's reference says of threads, interrupts, parents, and errors. It runs with the build you chose for ferro-rfd. Where you have since installed ferro-rfd with another, requiring that gem raises `LoadError`, which says to install it again from source.

### Changed

- **Breaking:** `set_parent` raises `TypeError` for a handle of a class of your own with a field that is neither an Integer nor a `nil` the field takes, such as a Float, which it converted to an Integer before. ferro-raw_window_handle's classes, which take the place of rfd's, raise it as they are made.
- **Breaking:** `set_parent` raises `NoMethodError` for a display handle of a class of your own with no `display`, where it printed the object with Ruby's `Kernel#display` and read `nil`.
- **Breaking:** The handle classes are ferro-raw_window_handle's, and `Ferro::Rfd` no longer has `Ferro::Rfd::Win32WindowHandle`, `Ferro::Rfd::XlibWindowHandle`, `Ferro::Rfd::XcbWindowHandle`, `Ferro::Rfd::WaylandWindowHandle`, `Ferro::Rfd::AppKitWindowHandle`, `Ferro::Rfd::UiKitWindowHandle`, `Ferro::Rfd::OrbitalWindowHandle`, `Ferro::Rfd::OhosNdkWindowHandle`, `Ferro::Rfd::DrmWindowHandle`, `Ferro::Rfd::GbmWindowHandle`, `Ferro::Rfd::WinRtWindowHandle`, `Ferro::Rfd::WebWindowHandle`, `Ferro::Rfd::WebCanvasWindowHandle`, `Ferro::Rfd::WebOffscreenCanvasWindowHandle`, `Ferro::Rfd::AndroidNdkWindowHandle`, `Ferro::Rfd::HaikuWindowHandle`, `Ferro::Rfd::WindowsDisplayHandle`, `Ferro::Rfd::XlibDisplayHandle`, `Ferro::Rfd::XcbDisplayHandle`, `Ferro::Rfd::WaylandDisplayHandle`, `Ferro::Rfd::AppKitDisplayHandle`, `Ferro::Rfd::UiKitDisplayHandle`, `Ferro::Rfd::OrbitalDisplayHandle`, `Ferro::Rfd::OhosDisplayHandle`, `Ferro::Rfd::DrmDisplayHandle`, `Ferro::Rfd::GbmDisplayHandle`, `Ferro::Rfd::WebDisplayHandle`, `Ferro::Rfd::AndroidDisplayHandle`, and `Ferro::Rfd::HaikuDisplayHandle`. Write `Ferro::RawWindowHandle` in place of `Ferro::Rfd`, as in `Ferro::RawWindowHandle::Win32WindowHandle`: each class has the same name and fields. A handle class of your own, named for one of raw-window-handle's structs, needs no change.
- `set_parent` also takes ferro-raw_window_handle's `WindowHandle`, `DisplayHandle`, `RawWindowHandle`, and `RawDisplayHandle`, and reads a `window_handle` or `display_handle` that raises `Ferro::RawWindowHandle::HandleError` as no handle, as rfd does.
- **Breaking:** Requires ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-log, ferro-percent_encoding, ferro-bitflags, ferro-cfg_if, ferro-libc, ferro-rustix, ferro-smallvec, ferro-memchr, ferro-futures_core, ferro-futures_io, ferro-pin_project_lite, ferro-objc2, ferro-block2, ferro-dispatch2, ferro-objc2_core_foundation, ferro-objc2_foundation, ferro-objc2_core_graphics, ferro-objc2_uniform_type_identifiers, ferro-objc2_app_kit, ferro-windows_link, ferro-windows_sys, and ferro-raw_window_handle, each at one exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses. Update every Ferro gem in an app together, since they require each other at exact versions.
- **Breaking:** Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc, where any rustc from 1.92 on built the gem. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- The gem builds with bytes 1.12.2, libc 0.2.192, log 0.4.35, memchr 2.8.4, pin-project-lite 0.2.19, rustix 1.1.7, and smallvec 1.16.6, where it built with 1.12.1, 0.2.191, 0.4.34, 2.8.3, 0.2.17, 1.1.5, and 1.16.4.
- **Breaking:** On an object of your own class that includes `Ferro::Rfd::MessageDialogResult`, `to_s`, `debug`, and `==` with another object of that class raise `TypeError`, where they raised `NoMethodError`, or took what the class's `name` method answered for the name of rfd's variant.

### Fixed

- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, `rustup`, `pkgconf`, and `wayland-dev` packages.

## [0.7.10] - 2026-12-29

### Fixed

- A copy the gem makes of your data raises `NoMemoryError` when memory runs out, as Ruby's own copies do, where it ended the process: the texts and paths you give a dialog, the labels of custom buttons, the bytes of `FileHandle#write`, and the Strings and Arrays the gem answers, `debug` texts included. `FileHandle#write` makes one copy of its bytes where it made three.

### Changed

- Installing the gem with Bundler from its git repository needs `submodules: true` on the Gemfile line, as the README's install line shows, since Bundler builds the extension against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.

## [0.7.9] - 2026-12-11

### Fixed

- On Windows with a Ruby 4.1 whose String lengths are 32 bits, such as one built with MinGW from Ruby's master, the dialogs' text arguments and `FileHandle#write` take a String of `2**31 - 1` bytes, the longest there, where they ended the process.

## [0.7.8] - 2026-12-06

### Fixed

- Two Ractors that made the first instances of a `Data` class of the gem at once could fail with `TypeError` ("corrupted struct") on Ruby 4.1.0-preview1; they no longer do.

## [0.7.7] - 2026-12-05

### Changed

- The README and CHANGELOG are CC-BY-4.0 instead of CC-BY-SA-4.0, as the gem's code is permissive.

### Fixed

- On Windows, installing from a git source or from the packaged gem under a deep folder (a path past 260 characters) no longer fails to compile with "unable to copy file" from `gcc-ar`: the build uses a short folder of the temporary folder.

## [0.7.6] - 2026-12-04

### Fixed

- Ractors that each make their first `MessageDialog` or `AsyncMessageDialog` at once no longer hang the process.

## [0.7.5] - 2026-12-02

### Fixed

- On Windows with Ruby 4.0, `FileHandle#write` takes data of `2**31 - 1` bytes, the longest String there, where it ended the process, and a title, file name, or other text of that length is taken, where it raised `ArgumentError`.

## [0.7.4] - 2026-12-01

### Fixed

- On Windows with Ruby 4.1, a String of 2 GiB or more, or an Array of `2**31` or more elements, that reaches the gem is read whole, where a length from `2**31` up to `2**32` ended the process and one of `2**32 + N` read as `N`.

## [0.7.3] - 2026-12-01

## [0.7.2] - 2026-12-01

## [0.7.1] - 2026-12-01

## [0.7.0] - 2026-11-30

### Changed

- **Breaking:** An input rfd panics on in a terminal method raises the same `ArgumentError` from the terminal method (`pick_file`, `save_file`, `show`, and the rest), where the setter given it raised: a NUL byte in a filter in the default and portal builds, or in a title, description, or custom label in the GTK3 build, and a parent window of another system on Windows and macOS, or a Wayland window with its Wayland display given to a file dialog in the default build. The setters take such an input, as rfd's do, so `debug` shows it and `dup` copies it.
- **Breaking:** In the default build, a `MessageDialog` or `AsyncMessageDialog` takes a Wayland window with its Wayland display as its parent, where it raised `ArgumentError`, since rfd never reads a message dialog's parent on Linux; a file dialog still refuses the pair.
- **Breaking:** In the GTK4 build, a NUL byte in a file name set beside a directory raises `ArgumentError` from `pick_file`, `pick_files`, `pick_folder`, and `pick_folders`, with the text of the panic GTK's library raises on the joined path (`Invalid path with NUL bytes: NulError(...)`), before rfd sees it, where it raised `Ferro::Rfd::Error` once GTK had panicked.
- **Breaking:** On macOS, a dialog started on a thread rfd cannot show it from raises `ThreadError` with rfd's panic text, where it raised `Ferro::Rfd::Error` with `rfd panicked: ` before it: a dialog opened off the main thread while no app runs its event loop, and an `AsyncFileDialog`, or an `AsyncMessageDialog` with a parent window, started off the main thread of an app that runs its event loop with no window.
- **Breaking:** A `MessageDialog` or `AsyncMessageDialog` stays with the Ractor that made it, frozen or not, as rfd's `MessageDialog` is `Send` and not `Sync`: sending one to another Ractor raises `TypeError` on Ruby 4.0 and `Ractor::Error` on Ruby 4.1, where it arrived as a copy, and `Ractor.make_shareable` raises `Ractor::Error`, where it made the dialog shareable. `Marshal.dump` of one raises `TypeError`.

## [0.6.1] - 2026-11-30

### Fixed

- A thread that calls `value` on a frozen `Future` while another thread or Ractor waits on it waits too, and gets the same answer, where it raised `ThreadError`.

## [0.6.0] - 2026-11-30

### Added

- `MessageLevel#to_i`, the integer Rust's `as` gives a level: 0 for `Info`, 1 for `Warning`, and 2 for `Error`.

### Changed

- A frozen `Future` is never used up: `value` answers again at each call, where it raised `FrozenError`, and `Ractor.make_shareable` makes a `Future` that any Ractor may wait on, where it raised `Ractor::Error`.
- **Breaking:** A `dup` or `Marshal` copy of a `FileHandle`, or of a `MessageButtons` or `MessageDialogResult` constant such as `MessageButtons::Ok`, is frozen, as the original is, so Ractors share it; such copies were unfrozen.
- A frozen dialog is never used up: its terminal methods (`pick_file`, `save_file`, `show`, and the rest) show it at each call, where they raised `FrozenError`, so a dialog `Ractor.make_shareable` froze can be shown. Its setters still raise `FrozenError`.
- **Breaking:** `FileHandle.from(path)` makes a handle, as rfd's `From<PathBuf> for FileHandle` does, and `FileHandle.new` is private, since rfd has no `FileHandle::new`. Replace `FileHandle.new(path)` with `FileHandle.from(path)`.

## [0.5.0] - 2026-11-30

### Added

- A handle class for each of raw-window-handle's other window and display structs, for `set_parent`: `UiKitWindowHandle`, `OrbitalWindowHandle`, `OhosNdkWindowHandle`, `DrmWindowHandle`, `GbmWindowHandle`, `WinRtWindowHandle`, `WebWindowHandle`, `WebCanvasWindowHandle`, `WebOffscreenCanvasWindowHandle`, `AndroidNdkWindowHandle`, and `HaikuWindowHandle`, and `UiKitDisplayHandle`, `OrbitalDisplayHandle`, `OhosDisplayHandle`, `DrmDisplayHandle`, `GbmDisplayHandle`, `WebDisplayHandle`, `AndroidDisplayHandle`, and `HaikuDisplayHandle`. Linux ignores such a window, as rfd does, and Windows and macOS refuse one with `ArgumentError` and rfd's panic text.

### Changed

- **Breaking:** A handle of another gem's class named for one of those structs no longer raises `TypeError`: a window reaches rfd on Linux and raises the `ArgumentError` above on Windows and macOS, and a display reaches rfd everywhere.
- **Breaking:** Text that does not convert to UTF-8 raises `EncodingError` from the setter given it (`set_title`, `set_file_name`, `set_format_label`, `set_description`), and from `new` on `MessageButtons`' custom sets and on `MessageDialogResult::Custom`, where it raised later, from the terminal method that had used the dialog up, or not at all; on Windows, so does `set_directory` for such a path.

### Fixed

- With the GTK3 backend, a title, description, or custom label in an encoding with zero bytes, such as UTF-16LE, reaches rfd when its converted text holds no NUL, where the setter raised `ArgumentError`.

## [0.4.0] - 2026-11-29

### Changed

- **Breaking:** `MessageDialogResult`'s `eql?` and `hash` are Ruby's identity, as rfd derives no `Hash` for it; `==` still compares by variant and label, so a result is no longer a Hash key for its value.
- **Breaking:** `MessageButtons::OkCustom`, `OkCancelCustom`, and `YesNoCancelCustom` compare, hash, and `eql?` by identity, as rfd derives no `PartialEq`, `Eq`, or `Hash` for `MessageButtons`; two sets with the same labels, and a `dup`, `clone`, or `Marshal` copy, no longer equal each other. Compare `to_a` for the labels.

### Fixed

- `dup` and `clone` of a `MessageLevel` answer the value itself, as for rfd's `Copy` type, so a copy stays one of the three constants; `clone(freeze: false)` raises `ArgumentError`.

## [0.3.0] - 2026-11-29

### Added

- rfd's XDG portal backend without Wayland, chosen at install with `--no-default-features --features=xdg-portal`, which builds without libwayland; `FEATURES` then reads `["xdg-portal"]`.
- rfd's `common-controls-v6` feature, chosen at install with `--features=common-controls-v6`: on Windows, message dialogs are task dialogs, whose buttons carry the custom labels and answer `MessageDialogResult::Custom`. The extension carries the manifest that selects version 6 of the common controls, so it loads in a stock `ruby.exe`; building it needs a resource compiler, such as MSYS2's `windres`.
- `WaylandWindowHandle` and `WaylandDisplayHandle`, raw-window-handle's Wayland handles, for `set_parent`. The default build refuses a Wayland window with a Wayland display with `ArgumentError`, since rfd's portal would read both addresses as libwayland objects; every other build passes them to rfd.

### Changed

- A handle of another gem's class named `WaylandWindowHandle` or `WaylandDisplayHandle` reaches rfd, or the refusal above, where it raised `TypeError`.

## [0.2.0] - 2026-11-29

### Added

- `FileDialog#set_show_hidden_files` and `#set_format_label`, and their `AsyncFileDialog` twins, from rfd 0.18.0.
- rfd's GTK3 and GTK4 backends, chosen at install with Cargo's flags in place of the XDG portal: `gem install ferro-rfd -- --no-default-features --features=gtk3` (or `gtk4`), or Bundler's `build.ferro-rfd` setting. `--features` without a list fails the install with a message saying how to write it.
- `Ferro::Rfd::FEATURES`, the Cargo features the extension was built with: `["xdg-portal", "wayland"]` by default.
- With the GTK3 backend, a NUL byte in a title, a description, or a custom button label raises `ArgumentError` with the text of rfd's panic, which would abort the process on GTK's thread.

### Changed

- **Breaking:** `MessageButtons::OkCustom`, `OkCancelCustom`, `YesNoCancelCustom`, and `MessageDialogResult::Custom` hold their labels by position, as rfd's tuple variants do: `new` takes them, and `deconstruct` and `to_a` give them back. They are no longer `Data` classes, so `ok_text`, `cancel_text`, `yes_text`, `no_text`, `custom`, `members`, `to_h`, `with`, and keyword arguments to `new` are gone, and `new` raises `TypeError` for a label that is not a String.
- Binds rfd 0.18.0, up from 0.17.2. On macOS, `save_file` with two or more filters shows them by name in a format picker, and `set_directory` holds when `set_file_name` is also set. On Linux, zenity starts in the dialog's directory, keeps a path with `|` or with spaces at either end whole, matches every file for an extension of `*` or `""`, and a custom OK button answers `MessageDialogResult::Custom` with its label, where it answered `Ok`.
- rfd's `Debug` text for `FileDialog` and `AsyncFileDialog`, which `debug` answers, ends with `show_hidden_files` and `format_label`.

### Fixed

- On Windows with Ruby 4.1, where RubyInstaller makes Ruby's lengths and indices 64 bits and `long` 32, the extension passes them at their own width, through a patched magnus 0.9.3 the gem ships; it passed them as 32 bits.

## [0.1.0] - 2026-11-05

### Added

- `FileDialog.default`, `AsyncFileDialog.default`, `MessageDialog.default`, and `AsyncMessageDialog.default`, rfd's derived `Default`.
- `Win32WindowHandle.new(hwnd)`, `XlibWindowHandle.new(window)`, and `XcbWindowHandle.new(window)` default `hinstance` to `nil` and `visual_id` to 0 and `nil`, as raw-window-handle's `new` does.
- `debug` on `MessageLevel`, `MessageButtons`, `MessageDialogResult`, `FileHandle`, and the handle values (`AppKitWindowHandle`'s on macOS only, looking its window up), answering rfd's or raw-window-handle's `Debug` text as Rust formats it.

### Changed

- **Breaking:** the four dialogs' `inspect` is Ruby's own; rfd's `Debug` text moved to `debug`, which on macOS still looks an `AppKitWindowHandle` parent's window up. `inspect` on `MessageLevel`, `MessageButtons`, `MessageDialogResult`, and `FileHandle` is Ruby's too, instead of a constant path or rfd's text.
- **Breaking:** a dialog works once, as rfd's builders do: its terminal method (`pick_file`, `show`, and the rest) uses it up, even when it raises, and any later call on it, setters and `debug` included, raises `IOError`. A frozen dialog's terminal method raises `FrozenError`; `dup` one first.
- **Breaking:** a `Future` works once, as `.await` takes a Rust future: the `value` that returns its answer, or raises the exception it finished with, uses it up, and a later `value` raises `IOError`. An interrupted wait still leaves it pending.
- **Breaking:** a NUL byte in a filter is refused only on Linux, where rfd's portal backend panics on it, with that panic's text (``called `Result::unwrap()` on an `Err` value: NulError(...)``); elsewhere it reaches rfd. It raised `ArgumentError` ("string contains null byte") on every platform.
- **Breaking:** a window handle rfd cannot use here raises `ArgumentError` with rfd's whole panic text, `internal error: entered unreachable code: ` included.
- **Breaking:** on macOS, a dialog started off the main thread with no running app raises `Ferro::Rfd::Error` as rfd's caught panic would, `rfd panicked: ` before rfd's message.
- **Breaking:** on macOS, `debug` with an `AppKitWindowHandle` parent, from another thread with no running app, raises `ThreadError`; `inspect` raised `Ferro::Rfd::Error`.
- **Breaking:** `MessageButtons` and `MessageDialogResult` are modules, so `MessageButtons::OkCustom` and its siblings are `MessageButtons`, and `MessageDialogResult::Custom` is a `MessageDialogResult`. Both were classes, which code could subclass, and `MessageButtons::Ok.class` and `MessageDialogResult::Ok.instance_of?(MessageDialogResult)` no longer answer the enum, as the constants are instances of a private class that includes the module.
- **Breaking:** `set_can_create_directories` takes only `true` or `false`, and raises `TypeError` for anything else, as rfd's `bool` does. It took any truthy value.
- **Breaking:** On macOS, an `AppKitWindowHandle` parent whose window number names no window of the app, or a window without a content view, raises `ArgumentError` with the same message. It raised `Ferro::Rfd::Error`.
- **Breaking:** On macOS, `Future#value` on the main thread for a sheet that finishes on the main run loop raises `ThreadError` with the same message. It raised `Ferro::Rfd::Error`.

### Fixed

- A dialog no longer stalls every Ruby thread until the user answers, and `Future#value` no longer stalls them forever, when started with an interrupt pending that Ruby holds back (as inside a custom `Exception#backtrace`): the gem never runs a dialog or a wait with the GVL held.
- An interrupt that raises from `Future#value` just as the future finishes no longer loses its answer: the next `#value` returns it, where it raised `Ferro::Rfd::Error`.
- On macOS, an `AsyncMessageDialog` whose parent answers `nil` for `window_handle` shows rfd's own alert from any thread, as rfd does, instead of raising `Ferro::Rfd::Error`.
- `MessageDialogResult::Ok.dup`, `.clone`, and a `Marshal` copy equal `MessageDialogResult::Ok`, as rfd's `Clone` and `PartialEq` do.
- `set_buttons` takes a subclass of `MessageButtons::OkCustom`, `OkCancelCustom`, or `YesNoCancelCustom` as the variant it inherits, instead of raising `ArgumentError` when the dialog shows.

## [0.1.0.pre.3] - 2026-10-27

### Added

- `AppKitWindowHandle` (by `window_number`) and `AppKitDisplayHandle`, so `set_parent` takes a parent on macOS: the window is looked up on the main thread when the dialog runs, and an unknown number raises `Ferro::Rfd::Error`.

### Changed

- `set_parent` reads a handle by the name of its class and raw-window-handle's field names, so handle values from other gems work without copying.

## [0.1.0.pre.2] - 2026-10-26

### Added

- `Ferro::Rfd::FileDialog` binding rfd 0.17.2: `new`, `add_filter`, `set_directory`, `set_file_name`, `set_title`, `set_parent`, `set_can_create_directories`, `pick_file`, `pick_files`, `pick_folder`, `pick_folders`, and `save_file`; on macOS also `pick_file_or_folder` and `pick_files_or_folders`.
- `AsyncFileDialog` and `AsyncMessageDialog`, whose terminal methods return a `Future`; `Future#value` waits for it, interruptibly.
- `MessageDialog` (`set_level`, `set_title`, `set_description`, `set_buttons`, `set_parent`, `show`), `MessageLevel`, `MessageButtons` (with `OkCustom`, `OkCancelCustom`, `YesNoCancelCustom`), and `MessageDialogResult` (with `Custom`).
- `FileHandle` (`new`, `file_name`, `path`, `inner`, `read`, `write`, `to_path`).
- Parent windows for `set_parent`: `Win32WindowHandle`, `XlibWindowHandle`, `XcbWindowHandle`, `WindowsDisplayHandle`, `XlibDisplayHandle`, and `XcbDisplayHandle`. AppKit and Wayland handles are not bound.
- `#inspect` on every builder shows rfd's `Debug` text.
- Dialogs release Ruby's global VM lock while open. Calls rfd would panic on raise `ArgumentError` or `Ferro::Rfd::Error` instead: a NUL byte in a filter, a window handle the platform cannot use, and on macOS a dialog off the main thread without a running app; any other panic inside rfd raises `Ferro::Rfd::Error`.
- On Linux, rfd's XDG desktop portal backend (rfd's default); its GTK backend and Windows' `common-controls-v6` are not built.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-rfd/v0.9.1...HEAD
[0.9.1]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.9.1
[0.9.0]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.9.0
[0.8.2]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.8.2
[0.8.1]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.8.1
[0.8.0]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.8.0
[0.7.10]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.10
[0.7.9]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.9
[0.7.8]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.8
[0.7.7]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.7
[0.7.6]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.6
[0.7.5]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.5
[0.7.4]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.4
[0.7.3]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.3
[0.7.2]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.2
[0.7.1]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.1
[0.7.0]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.7.0
[0.6.1]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.6.1
[0.6.0]: https://github.com/setdef/Ferro/commit/5356a368bdf76ef10b66c8e577401a9c173859e2
[0.5.0]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.5.0
[0.4.0]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.4.0
[0.3.0]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.3.0
[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.2.0
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.1.0
[0.1.0.pre.3]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.1.0.pre.3
[0.1.0.pre.2]: https://github.com/setdef/Ferro/releases/tag/ferro-rfd/v0.1.0.pre.2
