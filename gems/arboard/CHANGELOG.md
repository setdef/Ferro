<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.10.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. It still requires one exact version of ferro-percent_encoding, which has a Ruby API. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.10.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`.

## [0.9.2] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/arboard"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.9.1] - 2026-12-30

### Fixed

- `gem install` and Bundler install ferro-arboard from RubyGems.org. With 0.9.0, `gem install` stopped with "ferro-arboard requires" and the name of a gem, and Bundler raised `APIResponseMismatchError`, because the RubyGems.org index left out some of the gems that 0.9.0 requires. Install this release or a later one.

## [0.9.0] - 2026-12-30

### Added

- ferro-arboard carries arboard, with the crates only arboard uses, as a shared library beside its extension, so another Ferro gem whose Rust is built against that library uses the same copy of the crate. That gem takes and makes a `Clipboard`, an `ImageData`, a `LinuxClipboardKind`, a `Get`, a `Set`, a `Clear`, or an `Error` of ferro-arboard's as arboard's value, and what it does with the clipboard keeps what this gem's reference says of threads, interrupts, Ractors, errors, and the program's exit. It runs with the build you chose for ferro-arboard. Where you have since installed ferro-arboard with another, requiring that gem raises `LoadError`, which says to install it again from source.
- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding the default build, without `wayland-data-control`, with an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0). Each installs with the precompiled gems of the gems it requires, for the same system. On Windows, use the Ruby 4.1 extension only on Outfit's build: another Ruby 4.1 of the same ABI loads it without an error and then reads wrong String and Array lengths.

### Changed

- **Breaking:** Requires ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-bitflags, ferro-cfg_if, ferro-num_traits, ferro-log, ferro-percent_encoding, ferro-memchr, ferro-thiserror, ferro-libc, ferro-smallvec, ferro-crossbeam_utils, ferro-either, ferro-image, ferro-windows_link, ferro-windows_sys, ferro-rustix, ferro-x11rb, ferro-parking_lot, ferro-objc2, ferro-block2, ferro-dispatch2, ferro-objc2_core_foundation, ferro-objc2_foundation, ferro-objc2_core_graphics, ferro-objc2_uniform_type_identifiers, and ferro-objc2_app_kit, each at one exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses, where ferro-arboard's extension held a copy of each. ferro-image carries the `image` crate, which arboard uses for pictures. An install from source compiles ferro-image with every image format it holds. Update every Ferro gem in an app together, since they require each other at exact versions.
- **Breaking:** Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc, where Rust 1.88 or newer built the gem. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- The gem builds with libc 0.2.192, log 0.4.35, memchr 2.8.4, rustix 1.1.7, smallvec 1.16.6, and thiserror 2.0.27, where it built with 0.2.191, 0.4.34, 2.8.3, 1.1.5, 1.16.4, and 2.0.21.

### Fixed

- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.8.4] - 2026-12-29

### Changed

- Installing the gem with Bundler from its git repository needs `submodules: true` on the Gemfile line, as the README's install line shows, since Bundler builds the extension against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.

### Fixed

- A copy the gem makes of your data raises `NoMemoryError` when memory runs out, as Ruby's own copies do, where it ended the process: `ImageData.new`'s copy of bytes it cannot keep, the text of `ImageData#debug`, and the copy a write makes of its text, HTML, image, or paths before the crate sees them. The clipboard keeps what it held.
- On Windows with Ruby 4.0, a read whose text or image is `2**31` bytes or more raises `ArgumentError` ("string sizes too big"), where it raised another message or returned a String of the wrong length.

## [0.8.3] - 2026-12-11

### Fixed

- On Windows with a Ruby 4.1 whose String lengths are 32 bits, such as one built with MinGW from Ruby's master, `ImageData.new` takes bytes of `2**31 - 1`, the longest String there, and `ImageData#into_owned_bytes` copies them, where each ended the process. `ImageData` keeps a frozen binary `String` that is a subclass's instance, or has instance variables, as a copy of its own.

## [0.8.2] - 2026-12-06

### Added

- std's `Error` on `Error`: `source`, which answers `nil`, and the class method `Error.description(error)`, which answers std's default text for any variant and warns as deprecated. It is a class method because `Error::Unknown` has a field named `description`. `cause` stays Ruby's `Exception#cause`.

### Fixed

- `Error::Unknown.new` raises `TypeError` for a `description` that is no String and answers no `to_str`, where it took any value and `debug` raised `TypeError` later.
- Two Ractors that made the first instances of a `Data` class of the gem at once could fail with `TypeError` ("corrupted struct") on Ruby 4.1.0-preview1; they no longer do.

## [0.8.1] - 2026-12-05

### Changed

- The README and CHANGELOG are CC-BY-4.0 instead of CC-BY-SA-4.0, as the gem's code is permissive.

### Fixed

- On Windows, installing from a git source or from the packaged gem under a deep folder (a path past 260 characters) no longer fails to compile with "unable to copy file" from `gcc-ar`: the build uses a short folder of the temporary folder.

## [0.8.0] - 2026-12-04

### Fixed

- Ractors that each make their first `Get`, `Set`, or `Clear` at once no longer hang the process.

### Changed

- **Breaking:** `Clipboard.new` on a subclass answers an instance of that subclass, where it answered a `Clipboard`.

## [0.7.4] - 2026-12-01

### Fixed

- On Windows with Ruby 4.0, `ImageData.new` takes bytes of `2**31 - 1`, the longest String there, where it ended the process.

## [0.7.3] - 2026-12-01

## [0.7.2] - 2026-12-01

### Fixed

- On Windows with Ruby 4.1, a String of 2 GiB or more, or an Array of `2**31` or more elements, that reaches the gem is read whole, where a length from `2**31` up to `2**32` ended the process and one of `2**32 + N` read as `N`.

## [0.7.1] - 2026-12-01

### Changed

- **Breaking:** On Windows, `set_image` raises `ConversionFailure` again for a `width` or `height` of 2**32 or more, where 0.7.0 wrote a one-row image of such a width as arboard's PNG step truncates it; arboard writes a different image, panics, or may abort the process at those sizes.

## [0.7.0] - 2026-12-01

### Changed

- **Breaking:** `ImageData.new` raises `TypeError` for a `width` or `height` that is not an Integer, or `bytes` that is not a String or an object with `to_str`, where the error came only when the image was used.
- **Breaking:** On Linux, `SetExtLinux#wait_until` raises `RangeError` for a deadline an `Instant` cannot hold (NaN, infinite, or out of range) when it is given, where the write that followed raised it, and the `Set` stays as it was.

### Fixed

- **Breaking:** On Windows, `set_image` raises `ConversionFailure` only for an image arboard panics or aborts on: a width of 2**32 or more with one row, whose low 32 bits fit the bytes, is written as arboard writes it (the narrower image its PNG step sees).

## [0.6.0] - 2026-12-01

### Changed

- **Breaking:** On Linux, `Thread#raise`, `Thread#kill`, `Timeout`, Ctrl-C, and the process's exit end a write that waits (`SetExtLinux#wait`, `#wait_until`, `#wait_once`), where they took effect only once another program took the clipboard, and a process whose thread waited there could not exit; the write goes on serving the contents in the background, holding its `Clipboard`'s turn, until another program takes them or the process exits.

## [0.5.2] - 2026-12-01

## [0.5.1] - 2026-12-01

### Fixed

- On macOS and Windows, calls on separate `Clipboard`s from threads or Ractors at the same moment no longer crash the process: one call at a time reaches the system's clipboard, whichever `Clipboard` it comes through, and a second waits its turn.

## [0.5.0] - 2026-12-01

### Added

- `Error::Unknown#deconstruct_keys` answers `{description:}`, so `in Error::Unknown(description:)` matches by the crate's field name, as `Unknown { description }` does in Rust.

### Changed

- **Breaking:** `Error::Unknown.new` requires its `description`, as the crate's field has no default; it defaulted `description` to `""`.

### Fixed

- A `Set` terminal method (`text`, `html`, `image`, `file_list`) that raises `TypeError` for its argument leaves the `Set` unused; it used the `Set` up, so a later call raised `IOError`, where Rust's compiler refuses a wrong type and consumes nothing.

## [0.4.0] - 2026-12-01

### Added

- `LinuxClipboardKind#to_i` answers a selection's integer value, 0 for `Clipboard`, 1 for `Primary`, and 2 for `Secondary`, what Rust's `as u8` gives for arboard's enum.

### Changed

- **Breaking:** an `ImageData` holds its `bytes` as a binary String, a frozen binary copy of a String in another encoding; it kept the String's encoding.
- **Breaking:** `Set#image` passes an image with a zero `width` or `height` and no bytes to arboard, which does not panic on it: arboard raises `ConversionFailure` for it, on Windows once it has emptied the clipboard, and through Wayland's protocol the Secondary selection raises `ClipboardNotSupported` first; ferro-arboard raised `ConversionFailure` itself and left the clipboard as it was.

### Fixed

- **Breaking:** `LinuxClipboardKind.allocate` is undefined, and `Marshal.load` gives back the constant a selection was dumped from; each made a selection that was none of the three.
- On Linux, `Set#image` passes an image whose `width` or `height` is 2**32 or more to arboard when its byte count matches the four bytes per pixel of those sizes taken modulo 2**32, as arboard's PNG encoder counts them; ferro-arboard raised `ConversionFailure` for it. Windows still refuses such an image, since arboard allocates a row of `width * 4` bytes there and aborts the process when it cannot.
- Every write and every clear releases Ruby's global VM lock while arboard works, as a read does: on X11 each waits on the X server's connection, on Windows arboard retries opening a clipboard another program holds, and on macOS each goes through the pasteboard server; they held the lock.
- On Linux, freeing a process's last `Clipboard` hands its contents to a clipboard manager on a separate thread, so the garbage collection that frees it no longer waits up to 100 ms for the manager with Ruby's global VM lock held; a process that exits still waits for the handover.

## [0.3.0] - 2026-11-30

### Changed

- **Breaking:** `dup` and `clone` of a `Get`, `Set`, or `Clear` raise `TypeError`, as arboard's builders are not `Clone`, and sending one to another Ractor raises `TypeError` on Ruby 4.0 and `Ractor::Error` on Ruby 4.1; they answered a second builder over the same clipboard.

### Fixed

- **Breaking:** `SetExtLinux#wait_until` with `-Float::INFINITY`, or a deadline further in the past than Rust's `Instant` reaches, raises `RangeError` with Rust's panic text when the write runs, as a NaN or `Float::INFINITY` deadline does; it waited for nothing.
- On macOS and Windows, every read releases Ruby's global VM lock while it waits for the program that owns the clipboard, which a program that supplies its data only when asked can make last as long as it takes on macOS and up to 30 seconds on Windows; it held the lock.
- On Linux, `Clipboard.new` releases Ruby's global VM lock while it connects to the display server, so other threads run while a remote X server that does not answer keeps it waiting; it held the lock.
- **Breaking:** an `ImageData` holds its `bytes` frozen, so a `dup`, `clone`, `with`, or `to_owned_img` can no longer change the original's bytes: `ImageData.new` freezes a copy of a String that is not frozen, `Get#image` returns frozen bytes, and `into_owned_bytes` answers an unfrozen copy where it answered the image's String itself.

## [0.2.0] - 2026-11-30

### Added

- `FEATURES` lists the Cargo features the extension was built with, `["wayland-data-control"]` or `[]`.
- `ImageData#into_owned_bytes` answers the image's `bytes` and `ImageData#to_owned_img` the image itself, as arboard's two methods that make an image own its bytes.

### Changed

- **Breaking:** `ImageData#debug` and `Set#image` raise `TypeError` for a `width` or `height` that is not an Integer; a Float's fraction was dropped, and an object with `to_int` was converted.
- **Breaking:** `ImageData` compares, `eql?`, and hashes by identity, as arboard derives no `PartialEq` for it; compare `to_h` for the fields.
- **Breaking:** the extension builds arboard without its `wayland-data-control` feature, as arboard ships it, so on Linux a clipboard always uses X11, through XWayland on a Wayland desktop. Install with `--features=wayland-data-control` to keep the Wayland data-control clipboard, where the Secondary selection raises `ClipboardNotSupported`, a text read after `set_html(html, nil)` returns the HTML, and `wait_once` returns at once.

### Fixed

- **Breaking:** `dup` and `clone` of a `LinuxClipboardKind` answer the value itself, as for arboard's `Copy` type, so a copy stays frozen and one of the three constants; it was a new, unfrozen object, and `clone(freeze: false)` now raises `ArgumentError`.

## [0.1.1] - 2026-11-29

### Fixed

- On Windows with Ruby 4.1, where RubyInstaller makes Ruby's lengths and indices 64 bits and `long` 32, the extension passes them at their own width, through a patched magnus 0.9.3 the gem ships; it passed them as 32 bits.

## [0.1.0] - 2026-11-05

### Added

- `debug` on each `Error` variant, `ImageData`, and (Linux) `LinuxClipboardKind`, answering arboard's `Debug` text as Rust formats it.

### Changed

- **Breaking:** `Get`, `Set`, and `Clear` work once, as arboard's builders do: the method that finishes one uses it up, even when it raises, and any later call on it, options included, raises `IOError`.
- **Breaking:** `LinuxClipboardKind#inspect` is Ruby's default, naming the class, instead of the constant path; arboard's `Debug` text moved to `debug`.
- `SetExtLinux#wait_until` given a non-`Numeric` raises `TypeError` saying it expects a `Numeric`, not a `Float`.
- On macOS, `set_image` hands arboard a buffer longer than `width * height * 4`, which arboard draws from its first bytes, instead of raising `ConversionFailure`; it still refuses an empty buffer or a size that overflows.

### Fixed

- A clipboard call no longer stalls every Ruby thread, the gem no longer raises `ClipboardOccupied` for its own lock, and a call waits its turn, which `Thread#raise` and `Thread#kill` can end.
- `Thread#raise`, `Thread#kill`, and Ctrl-C end a call waiting for another thread's call on the same `Clipboard`.

## [0.1.0.pre.2] - 2026-10-25

### Added

- `Ferro::Arboard::Clipboard` binding arboard 3.7.0: `new`, `get_text`, `set_text`, `set_html`, `get_image`, `set_image`, `clear`, `clear_with`, `get`, and `set`.
- `Get` (`text`, `image`, `html`, `file_list`), `Set` (`text`, `html`, `image`, `file_list`), and `Clear` (`default`) builders.
- `ImageData`, a `Data` of `width`, `height`, and RGBA `bytes`.
- `Error` with `ContentNotAvailable`, `ClipboardNotSupported`, `ClipboardOccupied`, `ConversionFailure`, and `Unknown` (with `description`), each carrying arboard's message.
- Linux only: `LinuxClipboardKind`, `GetExtLinux#clipboard`, `SetExtLinux` (`wait`, `wait_until`, `wait_once`, `clipboard`, `exclude_from_history`), and `ClearExtLinux#clipboard`.
- macOS only: `SetExtApple#exclude_from_history`. Windows only: `SetExtWindows` (`exclude_from_monitoring`, `exclude_from_cloud`, `exclude_from_history`).
- Images arboard would panic on (a zero width or height, or a byte count other than `width * height * 4`) raise `Error::ConversionFailure` instead; any panic inside arboard raises `Error` instead of ending the process.
- Calls that can block (Linux reads and waiting writes) release Ruby's global VM lock, so other threads run meanwhile; the extension is Ractor-safe, and a frozen `Clipboard` is shareable.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-arboard/v0.10.1...HEAD
[0.10.1]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.10.1
[0.10.0]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.10.0
[0.9.2]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.9.2
[0.9.1]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.9.1
[0.9.0]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.9.0
[0.8.4]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.8.4
[0.8.3]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.8.3
[0.8.2]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.8.2
[0.8.1]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.8.1
[0.8.0]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.8.0
[0.7.4]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.7.4
[0.7.3]: https://github.com/setdef/Ferro/commit/93e2ef2cd94dddf56079625afd855cb5bf875d2d
[0.7.2]: https://github.com/setdef/Ferro/commit/4ba6b20025b3f48891381c5bffd42d0dab139daf
[0.7.1]: https://github.com/setdef/Ferro/commit/14fb2ed1cde9b537c66d8365eabdf62fa07a1c71
[0.7.0]: https://github.com/setdef/Ferro/commit/1b7c96f1171ddfe2996266ff2291cdb2ddda8e81
[0.6.0]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.6.0
[0.5.2]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.5.2
[0.5.1]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.5.1
[0.5.0]: https://github.com/setdef/Ferro/commit/36be672d744be57dc5adbfa00fe3db27240f572f
[0.4.0]: https://github.com/setdef/Ferro/commit/113abf45e9474a1575ca7fddb8d1154944f99a48
[0.3.0]: https://github.com/setdef/Ferro/commit/24ca0fe649e1eb671d268bc7ba7163c622eb9f5d
[0.2.0]: https://github.com/setdef/Ferro/commit/1f06b25cc7aeb863b8e57cab49c781cfbed4d3c9
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.1.0
[0.1.0.pre.2]: https://github.com/setdef/Ferro/releases/tag/ferro-arboard/v0.1.0.pre.2
