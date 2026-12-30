<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-notify_rust

ferro-notify_rust binds notify-rust to Ruby as `Ferro::NotifyRust`. Each
Rust module and each signature file explains its part. This document
holds what spans them: how the builds share files, the choices a reader
would otherwise undo, and what the gem leaves unbound.

The code and this document use three names for notify-rust's platforms.
"Linux" means notify-rust's XDG platforms, `all(unix, not(target_os =
"macos"))`, the BSDs included. "NS" means macOS without
`preview-macos-un`, whose backend is `NSUserNotificationCenter` through
mac-notification-sys. "UN" means macOS with it, whose backend is
`UNUserNotificationCenter` through mac-usernotifications.

## Builds and platforms

notify-rust compiles a different API on each system, and another again
with `preview-macos-un`, with `d`, or with `d` and without `z`, so the
gem has six builds:

| Build | Native modules | Signature platform |
|---|---|---|
| Linux | `linux.rs` with `linux_handle.rs` | `linux` |
| Linux with `d` or `d_vendored` | `linux.rs` with `linux_home.rs` and `linux_home_handle.rs` | `linux-d` |
| Linux with `d` or `d_vendored`, without `z` | the same | `linux-d-only` |
| NS | `macos.rs` | `macos` |
| UN | `macos_un.rs` | `macos-un` |
| Windows | `windows.rs` | `windows` |

A Ruby file in `lib/` holds what one or more builds share, and returns
before it defines anything in a build that lacks it, so `respond_to?`
answers as the crate compiles. A file's name says only where it began:
`linux_windows.rb` also serves UN, whose handle dereferences to its
notification as Linux's and Windows' do, and `apple.rb` serves both macOS
builds. The signature files split the same way, and `platform_sigs` in
`tasks/ferro_gems.rb` lists one file under several platforms where they
share it, as `async.rbs` serves UN and Linux with `z`.

Each side of `z` is a signature platform rather than a `feature_sigs`
side ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Steep checks every platform's code in every build, so leaving
`async.rbs` out of the build without `z` would leave UN's `Future`
undeclared, and a build without `z` only lacks what the others declare.

## The crates

`ext/ferro_notify_rust_dylib`, the library, is a Rust `dylib` that depends on
notify-rust from crates.io, re-exports it, and holds what another gem's Rust
needs to use notify-rust as this gem does: the Ruby objects that hold a
notification, a handle, and an image, and notify-rust's calls.
`ext/ferro_notify_rust` is the extension Ruby loads, a `cdylib`, for the reasons
ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_notify_rust_core` holds the Rust that calls nothing in
Ruby: catching a panic, the class each of notify-rust's errors raises, the
inputs the gem refuses, a Linux handle's lock and the thread one lives on with
`d`, what runs on either side of the call that releases the GVL, and the thread
a wait for the person runs on. The library links the core, and rustc has the
extension take it from there.

The extension takes plain Ruby data, calls the library, and answers plain Ruby
data, so a call through ferro-notify_rust and one through another gem run the
same code. A process holds one copy of the library, and with it one of each
thing that notify-rust's calls share ("One of each for the process").

An extension or library that links magnus's shared library can't build a Rust
test binary, since that library leaves Ruby's C API for the process to supply
(#554), so the Rust tests are all the core's, which doesn't link magnus. Test
hooks, the other way to keep them, would put a native function and a Ruby test
behind each. A file of one name in two crates holds the halves of one part, and
this document names a file without its crate.

The features an installer chooses are the extension's, whose `Cargo.toml`
hands each on to the library, and the library's to the core, which asks
notify-rust for them.

## One of each for the process

These are in the library, or in the crates it links, so every gem that uses it
shares them:

- on macOS, the application that notifications come from, which
  mac-notification-sys takes once (`src/lib.rs:53`, `:146-158`), its
  notification center's delegate, and the answers it waits for;
- with `preview-macos-un`, the record that the process had no application
  bundle when it first called `set_application` (`bundle.rs`), after which the
  crate's own check passes, and mac-usernotifications's worker thread and
  action categories; and
- on Linux, `SPEC_VERSION`, which notify-rust asks the server for once, and the
  runtime that zbus runs its connections on.

## The crates it shares

A process holds one copy of each crate
([ADR 008](../../../../docs/contributors/adr/008.md)), so the library takes
each crate of notify-rust's program that has a gem from that gem's shared
library, and builds as each of those gems' design documents lists for a gem
that uses it. `needs.yml` lists the gems. What is left in the library is
notify-rust and the crates that only its program uses, such as zbus and
mac-notification-sys.

- **`image` comes from ferro-image's library** on Linux, the one system whose
  notify-rust uses it. `Image.open` reads the formats that the library is built
  with ([ferro-image's design](../../../image/docs/contributors/design.md),
  "image's features"), and `test/test_image_formats.rb` holds what each one
  opens as.
- **The gem requires every gem in every build,** since a gemspec's
  dependencies are fixed when the gem is built. What the library links
  follows the build: zbus alone brings proc-macro2, rustix, serde,
  serde_core, unicode-ident, and winnow into Linux's program, so `z` turns
  their libraries on, and `preview-macos-un` turns on those that
  mac-usernotifications brings into macOS's.
- **ferro-time's library is built with `large-dates` or without,** by
  whoever installs it, and Cargo hashes the choice into the names that a
  library on it imports. mac-notification-sys uses time, so on macOS
  `extconf.rb` builds with the features ferro-time records and records them
  beside the extension, and `internal/time_library.rb` compares the two as the
  gem loads
  ([`gems/std/docs/contributors/design.md`](../../../std/docs/contributors/design.md),
  "The features a library was built with"). Linux's and Windows' libraries
  don't use that one, so there the gem records and compares nothing: a
  check there would refuse an extension that works. macOS's extension depends
  on `ferro_time_dylib` beside the library, since Cargo takes a feature of a
  dependency's, as `extconf.rb` asks for it, from the package it builds alone.

`test/test_lockfile.rb` compares what Cargo builds for each library's crate,
in each of the six builds, with what that crate's gem builds. It asks Cargo
and doesn't compare the lockfiles, since a lockfile also lists crates that no
build compiles: ferro-time's locks a serde_core below time that is another
release than ferro-serde_core's.

## Where the library is found

As ferro-rfd's is
([its design](../../../rfd/docs/contributors/design.md), "Where the library is
found"): by a soname that is its file name and a run-time search path of
`$ORIGIN` on Linux, where it links with the toolchain's LLD so that it records
each library it imports from; by an install name of
`@rpath/libferro_notify_rust_dylib.dylib` and an rpath of `@loader_path` on
macOS; and on Windows through ferro-std's `DllFolders`, which
`lib/ferro/notify_rust.rb` gives the extension's folder before it requires the
extension.

## The count of releases

The core counts each call that releases the GVL, in every build, and only the
gem's tests read the count, through a hook that the repository's build of the
extension has (`gvl_releases`), for the reason ferro-arboard's does
([its design](../../../arboard/docs/contributors/design.md), "The count of
releases"): a feature of the library's that turned it on would change the names
of the library's symbols, so an extension built as another gem's is wouldn't
load beside the repository's build.

## Notification is a native object

ferro-rfd's builders are Ruby objects that hold their settings until a
terminal call hands them to the native layer. notify-rust's
`Notification` cannot be held that way. A Linux, Windows, or UN handle
dereferences to the notification it showed, so a setter on the handle
changes the copy the server shows, and hints follow the crate's rules
for a repeated hint. So the native `Notification` wraps notify-rust's,
each setter runs notify-rust's, and the `Builder` module gives the same
setters to `Notification` and to each handle that dereferences to one.

A native method that changes the notification refuses a frozen
receiver, as a Rust `&mut self` method needs a `mut` binding. The waits
that take a handle by value do not refuse one: Rust moves a value out of
a binding that is not `mut`, and a frozen object stands for such a
binding.

## Forking

On Linux, a child forked while its parent holds a notification handle
never gets an answer from `show`. notify-rust's blocking `show`
hangs the same way in Rust: zbus runs every connection on zruntime's
process-wide runtime, a fork copies the record that a helper thread
holds the runtime, but not the thread, and neither zbus nor zruntime can
reset that state in a child. So the gem keeps the crate's behavior and
adds no error for it. The child's `show` still ends for an
interrupt, as every Linux wait on a future does, and `show`'s RDoc tells
a caller to close its handles before it forks. `test/desktop/test_fork.rb`
holds both.

## Moving to a new notify-rust release

notify-rust keeps its error's kind private, so the gem depends on the
exact text of the crate's output in several files, and a release can
change any of them:

- `failure.rs` reads the variant from the `Debug` text of notify-rust's
  `Error`, and each error class in `lib/` copies the variant's `Display`
  text.
- `descriptors.rs` recognizes a connection that ran out of file
  descriptors by the `Debug` shapes of zbus's and dbus-rs's errors, and
  by the text of `handle_action`'s panic.
- `response.rs` holds the text of the `NotImplementedError` the gem raises,
  the panic notify-rust's async methods raise on a dbus-rs handle.

The RDoc and the SPDX snippets cite notify-rust's source by line, and
every line number moves with a release.

## Cargo features and dependencies

notify-rust's features sort as
[`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)
sorts every crate's.

- **Built in:** `images_no_default_features`, and `chrono`, which
  `schedule` needs.
- **Offered:** `z`, the default, which the gem keeps as its default;
  `preview-macos-un`, which replaces the macOS backend and its API; and
  `d` and `d_vendored`, which add dbus-rs beside zbus on Linux, or, with
  `--no-default-features`, put it in zbus's place. `z` is offered because
  leaving it out changes what a Ruby caller sees beside `d`: every call
  goes through dbus-rs, and the async methods and `Error::Zbus` are gone
  (notify-rust 4.19.0 `src/xdg/mod.rs:410-475`,
  `src/notification.rs:547-565`). A bare `--no-default-features` is no
  option set: notify-rust refuses a Linux build with neither stack
  (`src/xdg/mod.rs:394-399`), and elsewhere it changes only `FEATURES`.
- **Dropped:** `tokio` and `z-with-tokio`, `env_logger`, and
  `debug_namespace`.

notify-rust's `images` feature adds `image`'s `rayon` and default formats to
`images_no_default_features`, and nothing of notify-rust's own. The gem
doesn't ask for it, since the default formats include `avif`, which brings in
rav1e, an AV1 encoder, and only writes AVIF, where notify-rust only opens
images. ferro-image's library has `rayon` and the other default formats, so
`Image.open` reads every format that it reads with `images`.

`tokio` and `z-with-tokio` change zbus alone: no file under notify-rust's
`src/` or `tests/` mentions tokio. They choose the runtime that runs a
connection's tasks and `zbus::block_on`, and make zbus's async locks
Tokio's (zbus 6.5.0 `src/runtime/mod.rs:57-93`, `src/utils.rs:139-184`,
`src/runtime/locks.rs:1-15`). notify-rust's API, errors, and D-Bus
messages are the same either way, and the gem polls every future itself,
so they reach only Rust. Should a later release give them an effect Ruby
sees, the library would have to enter a Tokio runtime around each
poll, since zbus built with `tokio` refuses a connection made outside one
(zbus 6.5.0 `src/connection/builder.rs:648-662`).

`env_logger` is an optional dependency no file under notify-rust's `src/`
uses. `debug_namespace` changes only `NOTIFICATION_DEFAULT_BUS`
(`src/xdg/mod.rs:41-48`), a `#[doc(hidden)]` static, so it is outside the
crate's public API, as the hidden-item row of
[`translation.md`](../../../../docs/contributors/design/translation.md)
says.

## Tests

### macOS with preview-macos-un

`UNUserNotificationCenter` serves only a process that is part of a
signed application bundle and that Launch Services started, so
`NotifySuite::AppBundle` in `test/test_helper.rb` builds one around the
test's Ruby, with the identifier `com.setdef.ferro.notify-rust-tests`.
macOS asks a person once whether the bundle may notify them, and keeps
the answer by identifier. Unanswered, the request reads `Denied` after
about 20 seconds, and the tests pass either way, since every test
notification times out after two seconds. To see the notifications
appear, turn on Allow Notifications for **Ferro notify-rust tests** in
System Settings, Notifications, in the account whose session runs the
tests. A notification center that rejects every notification from the
bundle, as GitHub's macOS runner's does, makes the tests that wait on one
skip, naming the authorization status they read.

## What the gem does not bind

The gem binds every public item of notify-rust 4.19.0 in each build,
deprecated items included, and defers nothing as impossible. These items
are outside notify-rust's public API, or are conversions with a type no
Ruby value is, as
[`translation.md`](../../../../docs/contributors/design/translation.md)'s
rows for hidden and private items and for other crates' types sort them.
Citations are notify-rust 4.19.0's.

| Item | Citation | Why |
|---|---|---|
| `Notification::at_bus` (Linux) | `src/notification.rs:139-151` | `#[doc(hidden)]` |
| `NOTIFICATION_DEFAULT_BUS`, `NOTIFICATION_INTERFACE`, `NOTIFICATION_OBJECTPATH` (Linux) | `src/xdg/mod.rs:41-55` | `#[doc(hidden)]` |
| `bail!`, `ensure!` | `src/error.rs:151-179` | `#[doc(hidden)]` |
| features `debug_namespace`, `tokio`, `z-with-tokio`, `env_logger` | `Cargo.toml:56`, `:68`, `:74-78`, `:119-121` | dropped ("Cargo features and dependencies") |
| `error::Result` | `src/error.rs:7` | an alias for `Result`, which a Ruby method expresses by returning or raising |
| `TryFrom<DynamicImage>`, `TryFrom<RgbImage>`, `TryFrom<RgbaImage>` for `Image` | `src/image.rs:94-124` | from the image crate's types; `Image.open`, `from_rgb`, and `from_rgba` make the same `Image` |
| `From<Option<ToastDismissalReason>> for CloseReason` (Windows) | `src/windows.rs:160-169` | from tauri-winrt-notification's type; the waits yield the `CloseReason` it makes |
| `From<&Hint> for (&str, zvariant::Value)` (Linux, `z`) | `src/hints.rs:176-209` | to zbus's type; `show` applies it |
| `From<(&String, &A)> for Hint`, `A` dbus-rs's `RefArg` (Linux, `d`) | `src/hints.rs:212-244` | from dbus-rs's type; `Hint.from_key_val` makes a `Hint` from a name and a value |
| `From<mac_usernotifications::CloseReason> for CloseReason`, `From<mac_usernotifications::NotificationResponse> for NotificationResponse` (UN) | `src/macos/unusernotifications.rs:172-193` | from mac-usernotifications's types; the waits yield what they make |
| `From<&Notification> for mac_usernotifications::Notification` (UN) | `src/macos/unusernotifications.rs:225-271` | to mac-usernotifications's type; `show` applies it |
| `From<num::ParseIntError>`, `From<ErrorKind>` for `Error` | `src/error.rs:135-147` | `Error::Parse` stands for the first; each `ErrorKind` variant is a subclass of `Error`, whose `new` makes what the second makes |
| `From<dbus::Error>`, `From<zbus::Error>`, `From<mac_notification_sys::error::Error>`, `From<mac_usernotifications::Error>` for `Error` | `src/error.rs:91-133` | from other crates' errors; the gem raises `Error::Dbus`, `Zbus`, `MacNotificationSys`, and `MacUserNotifications` where notify-rust applies them |
| `From<ImageError> for Error` (Linux) | `src/error.rs:118-124` | the gem raises `Error::Image` where notify-rust applies it |
| `From<image::ImageError> for ImageError` (Linux) | `src/image.rs:197-201` | from the image crate's error; `Image.open` raises `ImageError::CantOpen` where notify-rust applies it |
| the `From` impls for `HintMessage` and into `(MessageItem, MessageItem)` (Linux, `d`) | `src/hints/message.rs:38-152` | `HintMessage` is `pub(crate)` |
| `From<Timeout> for TimeoutMessage`, `TryFrom<&MessageItem> for TimeoutMessage` (Linux, `d`) | `src/timeout.rs:84-106` | `pub` in the private module `timeout`, not re-exported |
| `From<Image> for ImageMessage`, `From<ImageMessage> for MessageItem` (Linux, `d`) | `src/image.rs:191-229` | `pub` in the private module `image`, not re-exported |
| `From<DbusNotificationHandle>`, `From<ZbusNotificationHandle>` for `NotificationHandle` and `NotificationHandleInner` (Linux) | `src/xdg/mod.rs:357-386` | the sources are in private modules; `show` applies them |
| the `server` module | `src/xdg/mod.rs:32-39` | commented out, so notify-rust compiles none of it |
| `Send` and `Sync` | auto traits | translated: the extension is Ractor-safe, and the values and notifications are shareable |
