<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.13.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. It still requires one exact version of ferro-time, which has a Ruby API. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.13.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`. Where Ruby itself allocates the object, as in `Notification.new`, the call may abort the process instead, which skips every `ensure`.

## [0.12.2] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/notify_rust"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.12.1] - 2026-12-30

### Fixed

- `gem install` and Bundler install ferro-notify_rust from RubyGems.org. With 0.12.0, `gem install` stopped with "ferro-notify_rust requires" and the name of a gem, and Bundler raised `APIResponseMismatchError`, because the RubyGems.org index left out some of the gems that 0.12.0 requires. Install this release or a later one.

## [0.12.0] - 2026-12-30

### Added

- ferro-notify_rust carries notify-rust, with the crates only notify-rust uses, as a shared library beside its extension, so another Ferro gem whose Rust is built against that library uses the same copy of the crate. That gem takes and makes a `Notification`, a `NotificationHandle`, an `Error`, or another of ferro-notify_rust's values as notify-rust's, and what it does with notifications keeps what this gem's reference says of threads, interrupts, Ractors, errors, and the program's exit. On macOS, both gems share the one application that `set_application` sets. It runs with the build you chose for ferro-notify_rust. Where you have since installed ferro-notify_rust with another, or on macOS ferro-time, requiring that gem raises `LoadError`, which says to install it again from source.
- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding the default build, with an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0). Each installs with the precompiled gems of the gems it requires, for the same system. On Windows, use the Ruby 4.1 extension only on Outfit's build: another Ruby 4.1 of the same ABI loads it without an error and then reads wrong String and Array lengths.

### Changed

- Binds notify-rust 4.19.1, where it bound 4.19.0.
- **Breaking:** `Urgency.from_str` replaces `Urgency.try_from`, since notify-rust 4.19.1 implements `FromStr` for `Urgency` where 4.19.0 implemented `TryFrom<&str>`. Call `Urgency.from_str(string)` where you called `Urgency.try_from(string)`: it takes the same Strings and raises the same `Error::Conversion` for any other.
- On macOS without `preview-macos-un`, waits for the person look for notifications that are gone together, with one query of the notification center every half second off the main thread, where each wait made its own on the main thread.
- **Breaking:** Requires ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-log, ferro-bitflags, ferro-cfg_if, ferro-num_traits, ferro-crossbeam_utils, ferro-either, ferro-smallvec, ferro-image, ferro-thiserror, ferro-unicode_ident, ferro-proc_macro2, ferro-serde_core, ferro-serde, ferro-winnow, ferro-libc, ferro-time, ferro-futures_core, ferro-futures_io, ferro-parking, ferro-pin_project_lite, ferro-rustix, ferro-objc2, ferro-block2, ferro-dispatch2, ferro-core_foundation_sys, ferro-objc2_core_foundation, ferro-objc2_foundation, ferro-windows_link, ferro-windows_core, ferro-windows, and ferro-windows_version, each at one exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses, where ferro-notify_rust's extension held a copy of each. On Linux, `Image.open` reads with ferro-image's copy of the `image` crate, where the extension held its own, and each format opens as before. Update every Ferro gem in an app together, since they require each other at exact versions.
- **Breaking:** Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc, where Rust 1.89 or newer (1.90 with `preview-macos-un`) built the gem. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- **Breaking:** Choosing a feature with `gem install` takes two commands, `gem install --platform=ruby ferro-notify_rust` and then the same command with `-- --features=...`. RubyGems passes the flags to every gem that a command installs, and ferro-time, which the gem now requires, refuses a feature it doesn't have. Bundler's `build.ferro-notify_rust` setting reaches this gem alone.
- On macOS, `require` raises `LoadError` when ferro-time has been installed with other features than ferro-notify_rust was built with, such as `large-dates` beside a precompiled gem. Install ferro-notify_rust again, from source.
- The gem builds with bytes 1.12.2, libc 0.2.192, log 0.4.35, mac-notification-sys 0.6.16, memchr 2.8.4, pin-project-lite 0.2.19, rustix 1.1.7, serde 1.0.230, smallvec 1.16.6, thiserror 2.0.27, and winnow 1.0.5, where it built with 1.12.1, 0.2.191, 0.4.34, 0.6.15, 2.8.3, 0.2.17, 1.1.5, 1.0.229, 1.16.4, 2.0.21, and 1.0.4, and with futures-lite 2.7.0, where it built with 2.6.1. futures-lite 2.7.0 changes nothing that the gem does.

### Fixed

- On Linux in a build with `z`, the default, a wait for the person, and `handle_action`, get every signal the notification server sends while they go on. A signal that arrived while a wait handled another, such as one of several sent at once, was lost, so the wait could miss the action the person chose or the notification's closing, and go on waiting.
- On macOS without `preview-macos-un`, the gem no longer leaks the memory of each notification it shows, or of that notification's images, and `get_bundle_identifier_or_default` no longer leaks the script it runs.
- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.11.6] - 2026-12-29

### Changed

- Installing the gem with Bundler from its git repository needs `submodules: true` on the Gemfile line, as the README's install line shows, since Bundler builds the extension against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.

### Fixed

- On Linux, `Version#max` and `Version#min` answer for a `Version` of any class, as notify-rust's `Ord::max` and `Ord::min` do, where they raised `TypeError` when the receiver was an instance of a subclass and the argument was a plain `Version` or an instance of another subclass. An argument that is not a `Version` still raises `TypeError`.

## [0.11.5] - 2026-12-12

### Added

- On Linux, `Version.from_str`, which makes the `Version` notify-rust's `FromStr` makes from a String: `"1.3"` answers major 1 and minor 3, and later dot-separated parts are ignored. A String with no second part raises `Error::SpecVersion`, and a part that is not an integer raises `Error::Parse`, each with the crate's text.

### Fixed

- On Linux, `Version#debug` asked the notification server the first time it ran in a process, which fixed `SPEC_VERSION` for the rest of the process and released Ruby's global VM lock for the round trip; it reads no D-Bus and holds the lock.

## [0.11.4] - 2026-12-11

### Added

- On Linux, `max` and `min` on `Version`, which answer the greater or the lesser of the receiver and the argument as notify-rust's `Ord::max` and `Ord::min` do: one of the two objects, and on a tie the argument for `max` and the receiver for `min`, where `[a, b].max` answers `a`. An argument that is not a `Version` raises `TypeError`.

## [0.11.3] - 2026-12-06

### Added

- std's `Error` on `Error` and, on Linux, `ImageError`: `source`, which answers `nil`, except for `ImageError::CantOpen`, which answers the image crate's error as `Errno`, `IOError`, or `RuntimeError`; and `description`, which answers std's default text and warns as deprecated. `cause` stays Ruby's `Exception#cause`.

### Changed

- The README and CHANGELOG are CC-BY-4.0 instead of CC-BY-SA-4.0, as the gem's code is permissive.

### Fixed

- `Notification#finalize` on an instance of a subclass of `Notification` answered a base `Notification`; it now answers an instance of the subclass, as `dup` does. A handle's `finalize` still answers a `Notification`.
- Two Ractors that made the first instances of a `Data` class of the gem at once could fail with `TypeError` ("corrupted struct") on Ruby 4.1.0-preview1; they no longer do.
- On Windows, installing from a git source or from the packaged gem under a deep folder (a path past 260 characters) no longer fails to compile with "unable to copy file" from `gcc-ar`: the build uses a short folder of the temporary folder.

## [0.11.1] - 2026-12-04

### Fixed

- On macOS, an instance of a subclass of a `MacOsError`, `ApplicationError`, or `NotificationError` variant raised `NoMethodError` from `debug`, or answered `nil` when the subclass had a name of its own; it now has its parent's `debug` text (a build with `preview-macos-un` also gives it its parent's message).

## [0.11.0] - 2026-12-04

### Changed

- **Breaking:** On a subclass, `Image.from_rgb`, `from_rgba`, and `open` (Linux) and `NotificationHandle.new` (macOS) answer an instance of that subclass, where they answered an `Image` or a `NotificationHandle`.
- **Breaking:** `Image#dup` and `#clone` on an instance of a subclass answer an instance of that subclass, where they answered an `Image`.

### Fixed

- An instance of a subclass of a `Hint` variant raised `TypeError` or `NoMethodError` from `debug`, `as_bool`, `as_i32`, and `as_str`; it now works as its parent's instance does.

## [0.10.5] - 2026-12-02

### Fixed

- In a build with dbus-rs and without zbus (`d` or `d_vendored` without the default `z`), the calls that fixed 0.10.4 for zbus run Ruby's garbage collector once and try again when opening the D-Bus connection fails because the process has no file descriptor left, where they raised `Error::Dbus` ("Failed to open socket: Too many open files"); a build with `z` and `DBUSRS` set retries the same way.

## [0.10.4] - 2026-12-02

### Fixed

- On Linux, `Notification#show`, `#show_async`, `#show_async_at_bus`, `#show_debug`, `Ferro::NotifyRust.get_capabilities`, `.get_server_information`, and `.handle_action` run Ruby's garbage collector once and try again when opening the D-Bus connection fails because the process has no file descriptor left, where a loop that showed notifications and dropped their handles raised `Error::Zbus` ("Too many open files") once its handles held every descriptor.

## [0.10.3] - 2026-12-01

## [0.10.2] - 2026-12-01

## [0.10.1] - 2026-12-01

### Fixed

- `Notification#hints=` raises `TypeError` for an argument that is not an Enumerable, where it raised `NoMethodError` naming `map`.
- On Windows with Ruby 4.1, a String of 2 GiB or more, or an Array of `2**31` or more elements, that reaches the gem is read whole, where a length from `2**31` up to `2**32` ended the process and one of `2**32 + N` read as `N`.

## [0.10.0] - 2026-12-01

### Changed

- **Breaking:** On macOS without `preview-macos-un` and on Windows, `Thread#raise`, `Thread#kill`, `Timeout`, Ctrl-C, and the process's exit end `NotificationHandle#wait_for_action`, `#wait_for_response`, and `#on_close`, where they took effect only once the person acted on the notification, and a process whose thread waited there could not exit; the wait goes on in the background until the person acts or the process exits. On macOS a wait on the main thread still runs the main run loop while it waits, so the person's answer arrives as before.

## [0.9.0] - 2026-12-01

### Changed

- **Breaking:** On Linux, `Thread#raise`, `Thread#kill`, `Timeout`, Ctrl-C, and the process's exit end `Ferro::NotifyRust.handle_action`, where they took effect only once the person acted on the notification, and a process whose thread waited there could not exit; the wait goes on in the background, with its connection, until the signal comes or the process exits.

## [0.8.1] - 2026-12-01

## [0.8.0] - 2026-12-01

### Added

- On Linux, `Image#dup` and `#clone` answer a frozen copy equal to the image, as notify-rust's `Clone` makes one; they raised `TypeError`.
- `Error.from(text)`, notify-rust's `From<&str> for Error`: it answers the `Error::Msg` that notify-rust makes of the text.

### Changed

- **Breaking:** With `preview-macos-un`, `schedule_raw` raises `ArgumentError`, with the text of core's `Duration::try_from_secs_f64`, for a timestamp that is infinite or `2**64` seconds or more ahead, where it raised `Error`, "notify-rust panicked".
- **Breaking:** With `preview-macos-un`, `MacOsError#==` is true for two errors of one class with one `debug` text, as mac-usernotifications' derived `PartialEq` compares them, where `Exception#==` also compared the messages and backtraces.
- **Breaking:** `Notification`'s readers (`appname`, `summary`, `subtitle`, `body`, `icon`, `actions`, and on Linux `hints`), and a handle's, answer frozen copies, deeply, where they answered copies Ruby code could change: `notification.actions << "x"` raises `FrozenError` now, where it changed a copy and lost the change.

## [0.7.0] - 2026-12-01

### Changed

- **Breaking:** `Hint.from_key_val` raises `RuntimeError` where it raised `ArgumentError`, since notify-rust's error is a `String`, which is only a message.

## [0.6.0] - 2026-11-30

### Added

- Leaving out notify-rust's default `z` at install: `--no-default-features --features=d`, or `d_vendored`, builds dbus-rs alone, with no zbus, no async methods, no `Future` on Linux, and no `Error::Zbus`.

### Changed

- **Breaking:** The gem is `ferro-notify_rust`, where it was `ferro-notify-rust`, since RubyGems' naming guide puts an underscore between the words of one name: list `ferro-notify_rust` in a Gemfile, with `glob: "gems/notify_rust/*.gemspec"`, and choose its features with `bundle config set build.ferro-notify_rust`; its release tags are `ferro-notify_rust/vX.Y.Z`. `require "ferro/notify_rust"` and `Ferro::NotifyRust` are unchanged.
- **Breaking:** `FEATURES` lists notify-rust's default `z` where it is built, so the default build's is `["z"]`, no longer empty.

## [0.5.0] - 2026-11-29

### Added

- With `preview-macos-un`, `InterruptionLevel.from(urgency)`, notify-rust's `From<Urgency> for InterruptionLevel`: Low is Passive, Normal is Active, and Critical is TimeSensitive.

### Changed

- `ActionResponse`'s variants and `ServerInformation` compare, `eql?`, and hash by identity, as notify-rust derives no `PartialEq` for either; compare `to_a` or `to_h` for the fields. `Timeout`, `NotificationId`, `Version` (Linux), and (macOS) `NotificationSettings` still compare equal by value but no longer `eql?` or hash alike, as notify-rust derives no `Hash` for them, so none is a Hash key for its value.

### Fixed

- `dup` and `clone` of an `Urgency`, a `Timeout`, a `CloseReason`, a `DbusStack` (Linux), and (macOS) an `InterruptionLevel`, an `AuthorizationStatus`, and a `NotificationSettingStatus` answer the value itself, as for notify-rust's `Copy` types, so a copy stays frozen and equal to its original; `clone(freeze: false)` raises `ArgumentError`.

## [0.4.1] - 2026-11-29

### Fixed

- With `d` or `d_vendored`, the thread behind a handle ends when Ruby collects the handle, where it could, rarely, wait forever.

## [0.4.0] - 2026-11-29

### Added

- notify-rust's `d` and `d_vendored` features, its dbus-rs transport beside zbus on Linux, chosen at install with `--features=d` (which links the system's libdbus-1) or `--features=d_vendored` (which compiles libdbus from the source libdbus-sys ships); notify-rust then sends through dbus-rs while `DBUSRS` is set, and `dbus_stack` answers `DbusStack::Dbus`.
- With `d` or `d_vendored`, `Error::Dbus` for dbus-rs's errors; `wait_for_action_async` and `close_async` raise `NotImplementedError` on a handle dbus-rs made, where notify-rust panics.

## [0.3.0] - 2026-11-29

### Added

- `actions(actions)`, notify-rust's deprecated setter that replaces every action with a flat Array of identifiers and labels; it warns in Ruby's `deprecated` category, which Ruby prints only while `Warning[:deprecated]` is on. `actions` without an argument still reads the field.
- On Linux, `show_debug`, notify-rust's deprecated `show` that first prints the notification to standard output; it warns as `actions(actions)` does.
- On macOS, `NotificationHandle.new(notification)`, which holds a copy of the notification as `show` makes one, with the same block.
- notify-rust's `preview-macos-un` feature, its `UNUserNotificationCenter` backend for macOS, chosen at install with `--features=preview-macos-un` (`gem install ferro-notify-rust -- --features=preview-macos-un`, or Bundler's `build.ferro-notify-rust`); `FEATURES` lists the features a build has. The center serves only a process that is part of a signed application bundle.
- With `preview-macos-un`: `InterruptionLevel` and `interruption_level`; `urgency`, which takes an `Urgency` or an `InterruptionLevel`; `id`, which takes a String, an Integer, or a `NotificationId`; `show_async`; `check_bundle`, `request_auth`, `request_auth_blocking`, `get_notification_settings`, and `get_notification_settings_blocking`, with `NotificationSettings`, `AuthorizationStatus`, and `NotificationSettingStatus`; a handle that sends at `show` and answers `id`, `update`, `update_async`, `close`, `close_async`, and every notification setter; `Error::MacUserNotifications`; and `MacOsError` as mac-usernotifications's error, with `NoBundleIdentifier`, `NotificationRejected`, `ResponseDeliveryInterupted`, and `MainThreadNotRunning`.
- With `preview-macos-un`, `set_application` and `get_bundle_identifier_or_default` warn as deprecated, as notify-rust deprecates them there; `set_application` raises `Error::MacNotificationSys`, and after it, in a process with no bundle, every call that would reach the notification center raises `MacOsError::NoBundleIdentifier`, where the center would end the process.

## [0.2.0] - 2026-11-29

### Added

- On macOS, `Notification#reply(placeholder)`, notify-rust 4.19.0's inline reply field, whose text arrives as `NotificationResponse::Reply` through `wait_for_response`.
- On macOS, `NsNotificationExt`, included in `Notification`, with `close_button(label)` and `actions_label(label)`, notify-rust 4.19.0's labels for the close button and the actions dropdown.


### Changed

- Binds notify-rust 4.19.0, which talks to D-Bus through zbus 6 on Linux; it bound 4.18.2. `Error::Zbus` carries zbus 6's messages.
- **Breaking:** the variants that carry data (`Timeout::Milliseconds`, the `Hint` variants, `CloseReason::Other`, `NotificationResponse::Action`, `Reply`, and `Closed`, `ActionResponse::Custom` and `Closed`, `NotificationId::Xdg` and `Mac`) hold their fields by position, as notify-rust leaves them: `new` takes them positionally, and `to_a` and `deconstruct` give them back, so `in NotificationResponse::Action[key]` matches. The readers (`value`, `key`, `text`, `reason`, `raw_reason`), keyword construction, `to_h`, `with`, and hash patterns are gone.
- **Breaking:** building a variant refuses a field Rust would refuse: a non-String text field, anything but `true` or `false` for a `bool`, an Integer outside the field's Rust type (`RangeError`), or another class where a `CloseReason`, `Urgency`, or `Image` goes, raises at `new` instead of when the value is used; an integer field holds the Integer Rust holds, so `Hint::X.new(1.5)` holds 1.
- **Breaking:** on macOS, mac-notification-sys's errors, which notify-rust re-exports, have a tree of their own: `set_application` raises `MacOsError::Application`, whose one field is an `ApplicationError::AlreadySet` or `CouldNotSet` holding the bundle identifier by position, where it raised `Error::MacNotificationSys::Application::AlreadySet` or `CouldNotSet` with a `name` reader. `MacOsError::Notification` holds a `NotificationError` (`ScheduleInThePast`, `UnableToSchedule`, `UnableToDeliver`). Each answers `debug` with mac-notification-sys's `Debug` text.
- **Breaking:** on macOS, notify-rust's own error around mac-notification-sys's, which `schedule`, `schedule_raw`, and the waits raise, is `Error::MacNotificationSys` itself, with its message and `debug`, where it was a leaf class under it, since notify-rust keeps the inner error private.
- On macOS, `wait_for_action` and `wait_for_response` wait for the user's click on a notification with no buttons too, as notify-rust 4.19.0 does, where they returned once it was delivered.

### Fixed

- On Ruby 4.1, an unfrozen `Notification` passed to another Ractor arrives there as its own copy, as on Ruby 4.0, where Ruby 4.1 raised `Ractor::Error` ("can not copy").
- On Windows with Ruby 4.1, where RubyInstaller makes Ruby's lengths and indices 64 bits and `long` 32, the extension passes them at their own width, through a patched magnus 0.9.3 the gem ships; it passed them as 32 bits.
- A value without data (`Urgency::Low`, `Timeout::Never`, `CloseReason::Expired`, `NotificationResponse::Default`, `Hint::Invalid`) equals its `dup`, `clone`, and `Marshal` copies, as Rust's `Copy` and `PartialEq` make it, so `NotificationResponse::Default.dup.is_default_action` is true and a variant holding one equals its `Marshal` copy.

## [0.1.0] - 2026-11-05

### Added

- `to_a` on every variant that carries data (`Timeout::Milliseconds`, `Hint::Category` and the other `Hint` variants, `CloseReason::Other`, `NotificationResponse::Action`, `Reply`, and `Closed`, `ActionResponse::Custom` and `Closed`, `NotificationId::Xdg` and `Mac`), answering what `deconstruct` does.
- `Urgency#to_i`, the integer Rust's `as` gives each variant: Low 0, Normal 1, Critical 2.
- `Notification.default`, notify-rust's `impl Default for Notification`.
- On Linux, `SPEC_VERSION`, notify-rust's own lazily read specification version, loaded the first time it is named, as a `Version` with `major` and `minor` that compares as notify-rust's does.
- `debug` on `Notification`, `NotificationHandle`, every value (`Urgency`, `Timeout`, `CloseReason`, `NotificationResponse`, `ActionResponse`, `Hint`, `NotificationId`, `ServerInformation`; on Linux `Image`, `DbusStack`, `Version`), and every error, answering notify-rust's `Debug` text as Rust formats it; an error notify-rust raised keeps the text of the value it returned.
- `Timeout.from` and `Notification#timeout` take a Rust `Duration` as a non-Integer `Numeric` number of seconds, notify-rust's `From<Duration> for Timeout`; an Integer stays milliseconds.


### Changed

- **Breaking:** On Linux, a `NotificationHandle` setter or `update` while another thread's `wait_for_action_async` or `close_async` runs waits for it to end, which Ctrl-C, `Thread#raise`, and `Thread#kill` can cut short, instead of raising `Error` ("already borrowed"); any call while `update` runs waits for it instead of raising ("already mutably borrowed"). From a signal trap on the waiting thread itself it raises `ThreadError`. Code that rescued `Error` for "already borrowed" or "already mutably borrowed" now waits, or gets `ThreadError`.
- `Error::Conversion.new(reason)` builds notify-rust's message, `Conversion Error: ` and the reason, as `ErrorKind::Conversion` displays it; errors notify-rust raises keep the same message.
- **Breaking:** a `NotificationHandle` works until a call that notify-rust's takes `self` for: `wait_for_action`, `wait_for_response`, `on_close`, and on Linux `close`, and the end of `show`'s block, where Rust drops it. Any later call on it raises `IOError`, instead of waiting again (Linux), returning without calling its block (macOS, Windows), or raising `Error` (Windows setters). On macOS, `show` without a block uses the handle up at once. On Linux, `wait_for_action_async` and `close_async` borrow the handle and leave it usable, and a used-up handle frees its D-Bus connection then, once any borrowing call ends, rather than when garbage-collected; a setter or `update` waiting for its turn then raises `IOError`.
- **Breaking:** a Linux `Future` answers once, as `.await` takes a Rust future: the `value` that returns or raises its outcome uses it up, and a later `value` raises `IOError`; `dup` and `clone` raise `TypeError`.
- **Breaking:** `inspect` is Ruby's own on every class; notify-rust's `Debug` text, which `Notification#inspect` and `Image#inspect` answered and the enum constants imitated, moved to `debug`.
- **Breaking:** a wait without a block (`wait_for_action`, `wait_for_response`, `on_close`, and on Linux `handle_action`) raises `ArgumentError` before it waits, instead of waiting and then losing the answer.
- **Breaking:** `Timeout.from` and `Notification#timeout` read a Float or Rational as seconds, notify-rust's `From<Duration>`, where `Timeout.from` read it as milliseconds and `timeout` raised `TypeError`.
- **Breaking:** an allocated but uninitialized `Notification` raises Ruby's `TypeError` instead of `Error`.

### Removed

- **Breaking:** `Notification.at_bus` (Linux), which notify-rust hides and deprecates as "a test only feature", and the deprecated `actions(list)` setter; the `actions` field still reads and writes through `actions` and `actions=`.

### Fixed

- A blocking call (showing, waiting, `update`, `handle_action`, AppleScript's bundle lookup) no longer stalls every Ruby thread when interrupts keep arriving, or when it is made from an `Exception#backtrace` with one pending: it never runs with the global VM lock held.
- A frozen `Notification`, such as one shared between Ractors, could be reset to a new one by calling `initialize` again through `send`; it now raises `FrozenError`, and so does `update` on a frozen Linux `NotificationHandle`.

## [0.1.0.pre.4] - 2026-11-01

### Fixed

- `Hint.from_key_val` and reading a Linux notification's hints could crash Ruby: the hint's fields were held where the garbage collector does not look while the tag array was allocated.

## [0.1.0.pre.3] - 2026-10-27

### Fixed

- On macOS, `Notification#schedule` accepts a Ruby `Time` again when ferro-time is loaded: it checks for `::Time`, which a bare `Time` inside `Ferro` no longer names once `Ferro::Time` exists.

## [0.1.0.pre.2] - 2026-10-27

### Fixed

- Reading a field of a `Notification` shared between Ractors no longer hangs the process: Ruby values are made after the notification's lock is released, so a garbage collection never waits on a Ractor blocked in that lock.

## [0.1.0.pre.1] - 2026-10-26

### Added

- `Ferro::NotifyRust::Notification` binding notify-rust 4.18.2: `new`, `appname`, `summary`, `subtitle`, `body`, `icon`, `auto_icon`, `image_path`, `sound_name`, `timeout`, `actions` (deprecated), `action`, `id`, `finalize`, `show`, and its public fields as readers and writers; on Linux also `hint`, `hints`, `urgency`, `image_data`, `image`, `show_async`, `show_async_at_bus`, and `Notification.at_bus` (deprecated); on Windows `urgency` and `app_id`; on macOS `schedule` and `schedule_raw`.
- `NotificationHandle` with `wait_for_action`, `wait_for_response`, and `on_close`; on Linux also `close`, `close_async`, `wait_for_action_async`, `update`, and `id`; on Linux and Windows every `Notification` setter and field, as notify-rust's `Deref` gives.
- `show` takes a block: on macOS, where notify-rust sends a notification when its handle drops, the handle drops when the block ends, and `show` without a block sends at once.
- `Urgency`, `Timeout` (with `Milliseconds`), `Hint` and its variants, `CloseReason`, `NotificationResponse`, `ActionResponse`, `NotificationId`, and `ServerInformation`, with notify-rust's conversions (`Urgency.try_from`, `Urgency.from`, `Timeout.from`, `Timeout.from_str`, `Timeout#to_i`, `CloseReason.from`, `Hint.from_key_val`, `Hint#as_bool`, `#as_i32`, `#as_str`).
- On Linux: `get_capabilities`, `get_server_information`, `handle_action`, `dbus_stack`, `DbusStack`, `Image` (`from_rgb`, `from_rgba`, `open`), `ImageError`, and `Future`; on macOS: `set_application` and `get_bundle_identifier_or_default`.
- `Error` with a subclass per notify-rust error kind (`Msg`, `Parse`, `SpecVersion`, `Conversion`, `ImplementationMissing`; `Zbus` and `Image` on Linux; `MacNotificationSys` and mac-notification-sys's kinds under it on macOS). A panic inside notify-rust raises `Error` instead of ending the process.
- Showing and waiting release Ruby's global VM lock; on Linux an interrupt ends a wait.
- Built with notify-rust's `z` (zbus), `images`, and `chrono` features; `d`, `tokio`, `debug_namespace`, and `preview-macos-un` are not built.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-notify_rust/v0.13.1...HEAD
[0.13.1]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.13.1
[0.13.0]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.13.0
[0.12.2]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.12.2
[0.12.1]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.12.1
[0.12.0]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.12.0
[0.11.6]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.11.6
[0.11.5]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.11.5
[0.11.4]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.11.4
[0.11.3]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.11.3
[0.11.1]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.11.1
[0.11.0]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.11.0
[0.10.5]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.10.5
[0.10.4]: https://github.com/setdef/Ferro/commit/f37031166f38e2ef871e6c1e548ead182ca2eefb
[0.10.3]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.10.3
[0.10.2]: https://github.com/setdef/Ferro/commit/a9df1089d1d3d24faddd1209bffead8a19e49930
[0.10.1]: https://github.com/setdef/Ferro/commit/f27187c215077b9916e639acce08f3cb499c96c3
[0.10.0]: https://github.com/setdef/Ferro/commit/56367ca63f02feec53e4648ffa9c1ac9cc56dd02
[0.9.0]: https://github.com/setdef/Ferro/commit/7ba84d7831e27d2e077847ca5e8b2326d28f0486
[0.8.1]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.8.1
[0.8.0]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.8.0
[0.7.0]: https://github.com/setdef/Ferro/releases/tag/ferro-notify_rust/v0.7.0
[0.6.0]: https://github.com/setdef/Ferro/commit/4dddb29e979db02ec03327bfd69fbcfb227b7c06
[0.5.0]: https://github.com/setdef/Ferro/releases/tag/ferro-notify-rust/v0.5.0
[0.4.1]: https://github.com/setdef/Ferro/releases/tag/ferro-notify-rust/v0.4.1
[0.4.0]: https://github.com/setdef/Ferro/commit/94584af30b4ba123402ef1680be866ca1852480b
[0.3.0]: https://github.com/setdef/Ferro/commit/226db5c5a5be8f2fcd077df67f2c897027fa49c0
[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-notify-rust/v0.2.0
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-notify-rust/v0.1.0
[0.1.0.pre.4]: https://github.com/setdef/Ferro/releases/tag/ferro-notify-rust/v0.1.0.pre.4
[0.1.0.pre.3]: https://github.com/setdef/Ferro/releases/tag/ferro-notify-rust/v0.1.0.pre.3
[0.1.0.pre.2]: https://github.com/setdef/Ferro/releases/tag/ferro-notify-rust/v0.1.0.pre.2
[0.1.0.pre.1]: https://github.com/setdef/Ferro/releases/tag/ferro-notify-rust/v0.1.0.pre.1
