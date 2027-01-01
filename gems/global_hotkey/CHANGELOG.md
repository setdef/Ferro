<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.14.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.14.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`.

## [0.13.2] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/global_hotkey"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.13.1] - 2026-12-30

### Fixed

- `gem install` and Bundler install ferro-global_hotkey from RubyGems.org. With 0.13.0, `gem install` stopped with "ferro-global_hotkey requires" and the name of a gem, and Bundler raised `APIResponseMismatchError`, because the RubyGems.org index left out some of the gems that 0.13.0 requires. Install this release or a later one.

## [0.13.0] - 2026-12-30

### Added

- ferro-global_hotkey carries global-hotkey as a shared library beside its extension, so another Ferro gem whose Rust is built against that library uses the same copy of the crate: it reads the same event channel, meets the same event handler, registers hotkeys with a `GlobalHotKeyManager` this gem made, and takes and makes a `HotKey`, `Modifiers`, `Code`, `HotKeyState`, `GlobalHotKeyEvent`, or error as the crate's value.
- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0). Each installs with the precompiled gems of the gems it requires, for the same system. On Windows, use the Ruby 4.1 extension only on Outfit's build: another Ruby 4.1 of the same ABI loads it without an error and then reads wrong String and Array lengths.

### Changed

- **Breaking:** Requires ferro-bitflags, ferro-crossbeam_utils, ferro-crossbeam_channel, ferro-once_cell, ferro-thiserror, ferro-rustix, ferro-x11rb, ferro-objc2, ferro-block2, ferro-libc, ferro-dispatch2, ferro-objc2_core_foundation, ferro-objc2_foundation, ferro-objc2_core_graphics, ferro-objc2_uniform_type_identifiers, and ferro-objc2_app_kit, each at one exact version, and loads them before its extension, beside ferro-std, ferro-rb_sys, ferro-bytes, and ferro-magnus. Each carries one Rust crate as a shared library that every Ferro gem in a process uses, where ferro-global_hotkey's extension held a copy of each crate it shares. Update every Ferro gem in an app together, since they require each other at exact versions.
- The gem builds with rustix 1.1.7 and thiserror 2.0.27, where it built with 1.1.5 and 2.0.21.

### Fixed

- `GlobalHotKeyEvent.set_event_handler` starts its Ruby thread only when the crate keeps the handler. A first call made after the crate had sent an event, when the crate ignores any handler, left a thread that waited until the process ended.
- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.12.0] - 2026-12-29

### Changed

- **Breaking:** Requires ferro-std 0.1.0, ferro-rb_sys 0.1.0, ferro-bytes 0.1.0, and ferro-magnus 0.1.0, each at that exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses: Rust's standard library, rb-sys, bytes, and magnus. So installing with Bundler takes one `git` block that lists ferro-global_hotkey and these four gems, as the README shows.
- **Breaking:** Installing needs rustc 1.100.1 and stops with an error, before it builds anything, for any other rustc, where any rustc from 1.85 on built the gem. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- Installing the gem with Bundler from its git repository needs `submodules: true` on the Gemfile lines, as the README's show, since Bundler builds ferro-magnus against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.

### Fixed

- `max` and `min` on `HotKeyState`, `GlobalHotKeyEvent`, `Hotkey::Code`, and `Hotkey::Modifiers` answer for a value of any class, as the crates' `Ord::max` and `Ord::min` do, where they raised `TypeError` when the receiver was an instance of a subclass and the argument was a plain value of the class, or an instance of another subclass. An argument that is not one of those types still raises `TypeError`.

## [0.11.4] - 2026-12-11

### Added

- std's `Error` on the four error types of other crates that global-hotkey hands out: `GlobalHotKeyEventReceiver::RecvError`, `GlobalHotKeyEventReceiver::TryRecvError`, `GlobalHotKeyEventReceiver::RecvTimeoutError`, and `Hotkey::UnrecognizedCodeError`. `source` answers `nil`, and `description` answers std's default text and warns as deprecated, as on `Error`. `cause` stays Ruby's `Exception#cause`.
- `max` and `min` on `HotKeyState`, `GlobalHotKeyEvent`, `Hotkey::Code`, and `Hotkey::Modifiers`, which answer the greater or the lesser of the receiver and the argument as the crates' `Ord::max` and `Ord::min` do: one of the two objects, and on a tie the argument for `max` and the receiver for `min`, where `[a, b].max` answers `a`. An argument of another class raises `TypeError`.

## [0.11.3] - 2026-12-06

### Added

- std's `Error` on `Error` and `Hotkey::HotKeyParseError`, which every variant inherits: `source`, which answers `nil`, and `description`, which answers std's default text and warns as deprecated. `cause` stays Ruby's `Exception#cause`.

### Fixed

- Two Ractors that made the first instances of a `Data` class of the gem at once could fail with `TypeError` ("corrupted struct") on Ruby 4.1.0-preview1; they no longer do.

## [0.11.2] - 2026-12-05

### Changed

- The README and CHANGELOG are CC-BY-4.0 instead of CC-BY-SA-4.0, as the gem's code is permissive.

### Fixed

- On Windows, installing from a git source or from the packaged gem under a deep folder (a path past 260 characters) no longer fails to compile with "unable to copy file" from `gcc-ar`: the build uses a short folder of the temporary folder.

## [0.11.1] - 2026-12-04

### Fixed

- `GlobalHotKeyEvent.set_event_handler` called on a subclass of `GlobalHotKeyEvent` after the first call changes nothing, as a later call on the class does, where it started a second handler that took some of the first handler's events.

## [0.11.0] - 2026-12-04

### Added

- `Hotkey::HotKey#repeat`, global-hotkey's new public field: whether holding the hotkey repeats its pressed events. `HotKey.new_with_repeat(mods, key, repeat)` makes one, and `HotKey.new` and `HotKey.from_str` make hotkeys that do not repeat. A hotkey that repeats sends `Pressed` on each repeat while it is held, then one `Released`: on Windows and X11 with the system's key repeat, and on macOS after the system's key repeat delay and then at its interval, which needs the main thread's run loop running.
- `HotKey#==`, `#eql?`, and `#hash` compare `mods`, `key`, and `id` and ignore `repeat`, as global-hotkey's `PartialEq` and `Hash` do.

### Changed

- Binds global-hotkey 0.11.0, up from 0.10.0. On macOS, a media key held down reports one press unless its hotkey repeats, where each of the system's auto-repeated key events reported another. On Windows, the release of a held hotkey is noticed every 10 ms, where it was every 50 ms.
- **Breaking:** `Hotkey::HotKey` has a fourth member, `repeat`, between `key` and `id`, so `to_h`, `deconstruct`, `deconstruct_keys`, and `inspect` show it, `HotKey.new` and `#with` take it, and a hotkey's `debug` text, and the messages of `Error::AlreadyRegistered` and `Error::FailedToUnRegister`, read `repeat: false` between `key` and `id`.
- On macOS, a second `GlobalHotKeyManager` made while the first lives no longer raises `Error::OsError`.
- **Breaking:** The positional form of `HotKey.new` with an id is `HotKey.new(mods, key, repeat, id)`, the order of the crate's fields, where it was `HotKey.new(mods, key, id)`. A third positional argument is now `repeat`, so an Integer there raises `TypeError`.

## [0.10.0] - 2026-12-04

### Fixed

- Ractors that each make their first `GlobalHotKeyManager` at once no longer hang the process.

### Changed

- **Breaking:** `Modifiers.all` and `Modifiers.from_iter` on a subclass of `Modifiers` answer an instance of that subclass, where they answered a `Modifiers`.

## [0.9.7] - 2026-12-02

### Fixed

- On macOS, a manager's calls end on `Timeout`, `Thread#kill`, `Thread#raise`, a signal's handler, Ctrl-C, and the process's exit while they wait for the gem's lock around Carbon, where the wait could not be ended, which hung a child forked while another thread was inside a call. A call already inside Carbon still finishes, so the hotkey can be registered all the same. A forked child must not use a manager it inherited, nor make one, before `exec`.

## [0.9.6] - 2026-12-02

### Fixed

- On Linux, `GlobalHotKeyManager#register`, `#unregister`, `#register_all`, and `#unregister_all` end on `Timeout`, `Thread#kill`, `Thread#raise`, a signal's handler, Ctrl-C, and the process's exit, where an interrupt took effect only once the call returned, and a call in a forked child, which gets no answer, or with a stopped X server could not be ended short of SIGKILL. The call goes on after an interrupt, so the hotkey can be registered all the same. A forked child must not use a manager it inherited.

## [0.9.5] - 2026-12-01

## [0.9.4] - 2026-12-01

### Fixed

- On Windows with Ruby 4.1, a String of 2 GiB or more, or an Array of `2**31` or more elements, that reaches the gem is read whole, where a length from `2**31` up to `2**32` ended the process and one of `2**32 + N` read as `N`.

## [0.9.3] - 2026-12-01

### Fixed

- On macOS, `GlobalHotKeyManager.new` works after a manager made on a Ractor, or on a thread under `RUBY_MN_THREADS=1`, has ended and been collected, where it raised `OsError` ("Operation timed out"). A collected manager is cleaned up by the next call of any manager on any thread, not only its maker's.

## [0.9.2] - 2026-12-01

### Fixed

- On macOS, `GlobalHotKeyManager.new` works after a manager made on a thread that has ended is collected, where it raised `OsError` ("Operation timed out") because the collected manager's Carbon handler stayed installed.

## [0.9.1] - 2026-12-01

## [0.9.0] - 2026-12-01

### Changed

- **Breaking:** `Hotkey::HotKey.new` with fewer than two positional arguments and no keywords raises `ArgumentError`, as global-hotkey's `new` takes two, where `HotKey.new` and `HotKey.new(mods)` raised `TypeError`.

### Fixed

- An interrupt that ends a wait of `GlobalHotKeyEventReceiver` (`recv`, `recv_timeout`, `recv_deadline`, `iter`) loses no event: one that arrived before the interrupt raised stays in the channel for the next read, where it was discarded.

## [0.8.0] - 2026-12-01

### Added

- `Hotkey::Code.default`, keyboard-types' `Default` for `Code`: `Code::Unidentified`.
- `Error.from`, global-hotkey's `From<std::io::Error>` for `Error`: an `Error::OsError` that holds the `SystemCallError` or `IOError`, as `Error::OsError.new` builds it.
- `Hotkey::HotKey.id`, `GlobalHotKeyEvent.id`, and `GlobalHotKeyEvent.state`, global-hotkey's methods of the names of those public fields, as class methods that take the `HotKey` or event; the instance readers `#id` and `#state` are the fields.

### Changed

- A `GlobalHotKeyManager` made shareable with `Ractor.make_shareable` crosses to another Ractor as itself on Linux and macOS, where global-hotkey's manager is `Send` and `Sync`; on Windows, where it is neither, `Ractor.make_shareable` raises `Ractor::Error`; on macOS, `new`, `register`, `unregister`, `register_all`, and `unregister_all` take one lock in the process, since Carbon's `RegisterEventHotKey` is not thread safe, and wait for it with Ruby's global VM lock released.
- **Breaking:** `dup` and `clone` of `GlobalHotKeyEventReceiver::Iter`, `TryIter`, and `IntoIter` and of `Hotkey::Modifiers::IterNames` raise `TypeError`, as crossbeam's and bitflags' types are neither `Copy` nor `Clone`, where Enumerator's copy made a second iterator.
- **Breaking:** `Hotkey::Modifiers#iter` and `#each` without a block answer a `Hotkey::Modifiers::Iter`, `Modifiers.iter_defined_names` a `Modifiers::IterDefinedNames`, and `#iter_equal_names` a `Modifiers::IterEqualNames`, each an `Enumerator` subclass named for bitflags' type whose `dup` and `clone` raise `TypeError`, where each answered a plain `Enumerator` whose copy made a second iterator.

### Fixed

- **Breaking:** `GlobalHotKeyEventReceiver::TryIter#next_values` and `#peek_values` read the channel on every call, as `next` and `peek` do, so a `TryIter` that raised `StopIteration` from either answers an event that arrives later, where they stayed ended until `rewind`.

## [0.7.0] - 2026-11-30

### Changed

- **Breaking:** The gem is `ferro-global_hotkey`, where it was `ferro-global-hotkey`, since RubyGems' naming guide puts an underscore between the words of one name: list `ferro-global_hotkey` in a Gemfile, with `glob: "gems/global_hotkey/*.gemspec"`; its release tags are `ferro-global_hotkey/vX.Y.Z`. `require "ferro/global_hotkey"` and `Ferro::GlobalHotkey` are unchanged, and the thread `set_event_handler` starts is named `ferro-global_hotkey handler`.

## [0.6.0] - 2026-11-30

### Fixed

- **Breaking:** `GlobalHotKeyEventReceiver::TryIter#next` and `#peek` read the channel on every call, as crossbeam's `TryIter` does, so a `TryIter` that raised `StopIteration` answers an event that arrives later, where it stayed ended until `rewind`; the event `peek` took comes first from `next`, `each`, and `to_a`.
- **Breaking:** `Hotkey::Modifiers::Flag.new` and `#with` raise `TypeError` for a `name` that is not a String or a `value` that is not a Modifiers, where any object was taken and `is_named` or `debug` failed later; the name is frozen.

## [0.5.0] - 2026-11-30

### Added

- `Hotkey::Modifiers.from_iter`, bitflags' `FromIterator`: the union of the flags values an Enumerable yields.
- `Hotkey::Modifiers::IterNames`, bitflags' `IterNames`, the Enumerator `Modifiers#iter_names` answers, with `remaining`: the bits it has not yielded yet.
- `GlobalHotKeyEventReceiver::Iter`, `TryIter`, and `IntoIter`, crossbeam's iterators, the Enumerators `iter`, `try_iter`, and `each` without a block answer, with `debug`: crossbeam's `Debug` text.

### Changed

- **Breaking:** `Modifiers#iter_names` answers a `Modifiers::IterNames`, and `GlobalHotKeyEventReceiver#iter`, `#try_iter`, and `#each` without a block an `Iter`, `TryIter`, and `IntoIter`, where each answered an `Enumerator` itself; each is still an `Enumerator`, so only a check of its exact class gets a different answer.

### Fixed

- **Breaking:** `HotKey.new`, `HotKey#with`, and `Modifiers.from_bits`, `from_bits_truncate`, and `from_bits_retain` raise `TypeError` for an id or bits that is not an Integer, where a Float was cut to an Integer and an object that answers `to_int` was converted; an `id` of `false` raises, where `HotKey.new` ignored it and computed the id.
- **Breaking:** `GlobalHotKeyEvent.new` and `with` raise `TypeError` for an `id` that is not an Integer or a `state` that is not a `HotKeyState`, and `RangeError` for an `id` outside 0 to 4294967295, where the event was built and `debug` raised.
- **Breaking:** `GlobalHotKeyManager#dup` and `#clone` raise `TypeError`, as global-hotkey's manager cannot be copied; they answered a second manager over the same registrations.

## [0.4.0] - 2026-11-29

### Changed

- **Breaking:** `Modifiers::Flag` compares, `eql?`, and hashes by identity, as bitflags derives no `PartialEq` for it; compare `to_h`. `GlobalHotKeyEvent` is `==` by value but no longer `eql?` or hash alike, as global-hotkey derives no `Hash` for it.
- `GlobalHotKeyEventReceiver::RecvError`, `TryRecvError`, and `RecvTimeoutError` compare with `==` by variant, as crossbeam's derived `PartialEq` does, so a raised error equals a fresh one; `eql?` and `hash` stay the object's, as crossbeam derives no `Hash`.
- `Hotkey::Code`, `Hotkey::Modifiers`, and `HotKeyState` are `Copy` in Rust, so `dup` and `clone` answer the value itself, and `clone(freeze: false)` raises `ArgumentError`, as for an `Integer`.
- `Hotkey::HotKey#with` checks its fields as `HotKey.new` with an `id` does, raising `TypeError` or `RangeError` for a wrong one, where it raised at the next call that reached global-hotkey.

## [0.3.0] - 2026-11-29

### Added

- `GlobalHotKeyEventReceiver#recv_deadline`, crossbeam's `Receiver::recv_deadline`, taking its `Instant` as a number of seconds on the monotonic clock, as `Process.clock_gettime(Process::CLOCK_MONOTONIC)` returns it.

## [0.2.0] - 2026-11-29

### Added

- `Hotkey::Modifiers.iter_defined_names` and `Modifiers#iter_equal_names`, bitflags' `Flags` methods, as Enumerators.

### Changed

- **Breaking:** an error variant with a field is built from the field alone, as in Rust, and takes global-hotkey's message for it: `Error::FailedToRegister.new("F24").message` is `"Unable to register hotkey: F24"`, and `raise Error::FailedToRegister, "F24"` makes `"F24"` the field. `new(message, field)` is gone; the field is required, and one of the wrong type raises `TypeError` where the error is built.
- **Breaking:** `Error::HotKeyParseError` holds a `Hotkey::HotKeyParseError` as its field, where it held a String, as global-hotkey 0.10.0's variant does; its message is the parse error's.
- Binds global-hotkey 0.10.0, up from 0.9.0. On macOS, registering a hotkey the process already holds, or one another app holds exclusively, raises `Error::AlreadyRegistered` where it raised `Error::FailedToRegister`, and any other refusal's message ends with Carbon's status, as in `(OSStatus -50)`. On Linux, `Code::NumpadEnter` and `NumpadEqual` register, and `Code::Quote` grabs the apostrophe key.

### Removed

- **Breaking:** `Error::UnrecognizedHotKeyCode`, `Error::EmptyHotKeyToken`, and `Error::UnexpectedHotKeyFormat`, which global-hotkey 0.10.0 removed and nothing raised.

### Fixed

- On Linux, `register`, `unregister`, `register_all`, and `unregister_all` let other Ruby threads run while they wait for global-hotkey's X11 thread; they held Ruby's global VM lock for up to about 50 ms a call, and for as long as the X server did not answer.
- On Windows with Ruby 4.1, where RubyInstaller makes Ruby's lengths and indices 64 bits and `long` 32, the extension passes them at their own width, through a patched magnus 0.9.3 the gem ships; it passed them as 32 bits.

## [0.1.0] - 2026-11-05

### Added

- `TryRecvError#is_empty` and `#is_disconnected`; `RecvTimeoutError#is_timeout` and `#is_disconnected`.
- `TryRecvError.from` and `RecvTimeoutError.from`, which convert a `RecvError` to a `Disconnected` with crossbeam's text.
- `Hotkey::Modifiers::FLAGS`, an Array of `Hotkey::Modifiers::Flag` (`name`, `value`, `is_named`, `is_unnamed`); `Modifiers#known_bits`, `#unknown_bits`, `#contains_unknown_bits`, and `Modifiers.all_named`.
- `deconstruct` and `to_a` on every error variant with a field: the String, the `HotKey`, or `OsError`'s `io::Error` (a `SystemCallError` on Unix, an `IOError` otherwise), so `in Error::AlreadyRegistered[hotkey]` matches as in Rust.
- `debug`, global-hotkey's, keyboard-types', bitflags', or crossbeam's `Debug` text formatted by Rust, on `Code`, `HotKeyState`, `Modifiers`, `Modifiers::Flag`, `HotKey`, `GlobalHotKeyEvent`, `GlobalHotKeyEventReceiver`, each error variant, `UnrecognizedCodeError`, and the receive errors.
- `Code#to_i` and `HotKeyState#to_i`, Rust's `as u32`.
- `GlobalHotKeyEventReceiver#each` and `Modifiers#each`, Rust's `IntoIterator`.

### Changed

- `RecvError.new`, `TryRecvError::Empty.new`, `TryRecvError::Disconnected.new`, `RecvTimeoutError::Timeout.new`, and `RecvTimeoutError::Disconnected.new` carry crossbeam's text as their message, not the class name.
- `Modifiers#iter` and `#iter_names` return Enumerators, not Arrays.
- `inspect` on `Code`, `HotKeyState`, and `Modifiers` is Ruby's own; their Rust text is `debug`.
- The deprecated `Code::Hyper`, `Super`, `Turbo`, `Modifiers::HYPER`, and `SUPER` are left out of the RDoc; they still exist and warn.

### Removed

- `Error::AlreadyRegistered#hotkey` and `Error::FailedToUnRegister#hotkey`, names global-hotkey does not give its tuple fields: use `to_a` or a pattern.

### Fixed

- `recv`, `recv_timeout`, `iter`, and the `set_event_handler` thread no longer stall every Ruby thread until an event arrives or the timeout passes when started with an interrupt pending that Ruby holds back (as inside a custom `Exception#backtrace`): the gem never waits with the GVL held.
- `GlobalHotKeyEventReceiver#dup` returns a frozen, Ractor-shareable receiver, as documented.
- A handler block or an `iter` or `try_iter` consumer block that raises `StopIteration` no longer ends delivery or iteration silently; the exception propagates like any other.

## [0.1.0.pre.1] - 2026-10-26

### Added

- `Ferro::GlobalHotkey::GlobalHotKeyManager` binding global-hotkey 0.9.0: `new`, `register`, `unregister`, `register_all`, and `unregister_all`.
- `Hotkey::HotKey`, a Data with `mods`, `key`, and `id`: `new(mods, key)`, `from_str`, `try_from`, `matches`, `into_string`, and `to_s`; and `Hotkey::CMD_OR_CTRL`.
- `Hotkey::Code` with a constant for each of keyboard-types 0.8.3's codes and `Code.from_str`; `Hotkey::Modifiers` with its flags and bitflags' methods and operators.
- `GlobalHotKeyEvent` (`id`, `state`), `HotKeyState`, `GlobalHotKeyEvent.receiver`, and `GlobalHotKeyEvent.set_event_handler`, whose handler runs on a Ruby thread the gem starts.
- `GlobalHotKeyEventReceiver` with crossbeam's `try_recv`, `recv`, `recv_timeout`, `iter`, `try_iter`, `is_empty`, `is_full`, `len`, `capacity`, and `same_channel`; `recv` and `recv_timeout` release Ruby's global VM lock, and an interrupt ends them.
- `Error` with a subclass per global-hotkey error variant, `Hotkey::HotKeyParseError` with its three, `Hotkey::UnrecognizedCodeError`, and crossbeam's receive errors. A panic inside global-hotkey raises `Error` instead of ending the process.
- Built with global-hotkey's `serde` and `tracing` features.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-global_hotkey/v0.14.1...HEAD
[0.14.1]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.14.1
[0.14.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.14.0
[0.13.2]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.13.2
[0.13.1]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.13.1
[0.13.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.13.0
[0.12.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.12.0
[0.11.4]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.11.4
[0.11.3]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.11.3
[0.11.2]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.11.2
[0.11.1]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.11.1
[0.11.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.11.0
[0.10.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.10.0
[0.9.7]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.9.7
[0.9.6]: https://github.com/setdef/Ferro/commit/589f7b67e9a4a2323c4e144ee967fcf694e783ce
[0.9.5]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.9.5
[0.9.4]: https://github.com/setdef/Ferro/commit/b5ef315d8ba2243ea404ec92f120bac4f3fa77dc
[0.9.3]: https://github.com/setdef/Ferro/commit/dd383d41d3305d4474c737bc676cc7a1ee277f62
[0.9.2]: https://github.com/setdef/Ferro/commit/e7a637b77f024c961107e8e78c5c8ba1136ef5bc
[0.9.1]: https://github.com/setdef/Ferro/commit/71f2530388c32c7b89adfd997efa454e9fe51f9f
[0.9.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.9.0
[0.8.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global_hotkey/v0.8.0
[0.7.0]: https://github.com/setdef/Ferro/commit/9abebb9f76311f318476014332ea4d2b50bfbc09
[0.6.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global-hotkey/v0.6.0
[0.5.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global-hotkey/v0.5.0
[0.4.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global-hotkey/v0.4.0
[0.3.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global-hotkey/v0.3.0
[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global-hotkey/v0.2.0
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-global-hotkey/v0.1.0
[0.1.0.pre.1]: https://github.com/setdef/Ferro/releases/tag/ferro-global-hotkey/v0.1.0.pre.1
