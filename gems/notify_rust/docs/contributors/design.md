<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-notify_rust

ferro-notify_rust binds notify-rust, the crate that shows desktop
notifications through the XDG notification server on D-Bus (Linux and
the BSDs), the macOS notification center, and Windows toasts, to Ruby as
`Ferro::NotifyRust`. This document explains the gem to the people who
change it: how its Ruby and Rust halves divide the work, how a Rust
handle that sends when it drops becomes a Ruby object, how the gem waits
for a person without stopping Ruby, where the traps are, and what the
gem leaves unbound. The rules every gem follows are in
[`translation.md`](../../../../docs/contributors/design/translation.md) and
[`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md); this document records how
ferro-notify_rust applies them and the cases they leave to the gem.

## Sources

The gem binds notify-rust 4.19.0, the latest release, which
`gems/notify_rust/Cargo.lock` pins and the extension's `Cargo.toml` lists
as `=4.19.0`. Run `cargo metadata --format-version 1 --all-features` in
`gems/notify_rust` and open the directory of each crate's
`manifest_path`; `--all-features` is needed to list the crates only an
offered feature pulls in. The crates whose behavior the gem rests on are
these, at the versions the lockfile pins:

| Crate | Version | Where notify-rust uses it |
|---|---|---|
| mac-notification-sys | 0.6.15 | macOS, the default backend; its Objective-C half is `objc/notify.m` and `objc/notify.h` |
| mac-usernotifications | 0.3.1 | macOS with `preview-macos-un` |
| zbus, with zruntime | 6.5.0, 0.2.4 | Linux, feature `z` |
| dbus, libdbus-sys | 0.9.12, 0.2.7 | Linux, features `d` and `d_vendored` |
| tauri-winrt-notification | 0.8.1 | Windows |
| image | 0.25.10 | Linux, feature `images` |
| magnus, rb-sys | 0.9.4, 0.9.130 | every Ferro gem |

Citations are `file:line` in notify-rust 4.19.0 unless they name another
crate. notify-rust is `MIT OR Apache-2.0`, "Copyright (c) 2017 Hendrik
Sollich" (its `LICENSE-MIT`), so the gem's code is too, and prose or code
taken from notify-rust sits between SPDX snippet comments with that line.
mac-usernotifications is `MIT OR Apache-2.0` by the same author.

"Linux" in this document means notify-rust's XDG platforms,
`all(unix, not(target_os = "macos"))`, the BSDs included, as the crate
gates them. "NS" means macOS without `preview-macos-un`, whose backend is
`NSUserNotificationCenter` through mac-notification-sys, and "UN" means
macOS with it, whose backend is `UNUserNotificationCenter` through
mac-usernotifications.

## Names

notify-rust's name has a hyphen, which Cargo turns into an underscore
for the name Rust code imports, `notify_rust`. The gem is
`ferro-notify_rust`, by the translation table's row for a crate with a
hyphen ([`translation.md`](../../../../docs/contributors/design/translation.md), "Names"): its folder,
task names, and commit scope are `notify_rust`, its tags
`ferro-notify_rust/vX.Y.Z`, its require path `ferro/notify_rust`, its
module `Ferro::NotifyRust`, and its extension `ferro_notify_rust`. A
hyphen kept in the gem's name would read, by RubyGems' naming
convention, as an extension named `rust` of a gem named `ferro-notify`,
and `Bundler.require` would look for `ferro/notify/rust`, a nesting the
crate does not have.

The gem was `ferro-notify-rust`, in `gems/notify-rust`, through its
0.5.0 release, and those releases keep their tags under that name
(`ferro-notify-rust/v0.5.0`).

## Why no other gem may link notify-rust

On macOS, mac-notification-sys keeps state the process holds once. The
first time `set_application` runs or a notification is sent, it swaps
`-[NSBundle bundleIdentifier]` for one that reports the chosen
application's identifier, and makes its delegate the notification
center's one delegate (mac-notification-sys `src/lib.rs:119-158`,
`objc/notify.h`, `objc/notify.m:303-311`). A second copy of the crate in
the process would undo the first copy's swap and take its delegate, so
notifications would come from the wrong application and their answers
would reach the wrong copy. notify-rust therefore has exactly one native
home ([`repository.md`](../../../../docs/contributors/design/repository.md), "Which crates, in which gem"),
which is this gem, and the README tells users that no other library in
the process may link notify-rust or mac-notification-sys.

The gem leaves that state as the crate keeps it. The first
`set_application` wins and a second raises `AlreadySet`. Sending a
notification first claims the default, Finder's identifier, which
mac-notification-sys finds with AppleScript (`src/lib.rs:119-123`), so a
later `set_application` raises `AlreadySet` too.

## Builds and platforms

notify-rust compiles a different API on each system, and with
`preview-macos-un`, `d`, or `d` without `z` a different one again. The
gem has six:

| Build | Native module | Ruby files beyond the shared ones | Signature platform |
|---|---|---|---|
| Linux | `linux.rs` with `linux_handle.rs` | `linux.rb`, `zbus.rb`, `linux_windows.rb` | `linux` |
| Linux with `d` or `d_vendored` | `linux.rs` with `linux_home.rs` and `linux_home_handle.rs` | the same | `linux-d` |
| Linux with `d` or `d_vendored`, without `z` | the same | `linux.rb`, `linux_windows.rb` | `linux-d-only` |
| macOS (NS) | `macos.rs` | `apple.rb`, `apple_ns.rb` | `macos` |
| macOS with `preview-macos-un` (UN) | `macos_un.rs` | `apple.rb`, `user_notifications.rb`, `linux_windows.rb` | `macos-un` |
| Windows | `windows.rs` | `linux_windows.rb`, `windows.rb` | `windows` |

`lib.rs` picks the native module with the `cfg` that notify-rust gates
the same items by, and the extension reports its system as `PLATFORM`
and its features as `FEATURES`. Each platform's Ruby file returns before
defining anything unless `PLATFORM` and `FEATURES` match, so
`respond_to?` and `defined?` answer as the crate compiles. `apple.rb`
holds what both macOS builds have (`reply`, `NsNotificationExt`,
`schedule`, `schedule_raw`, `set_application`,
`get_bundle_identifier_or_default`, and `Error::MacNotificationSys`), as
notify-rust compiles them in both. `linux_windows.rb` holds what a handle
that dereferences to its notification needs, which Linux, Windows, and
UN share.

`NsNotificationExt` (`src/macos/ns_ext.rs`) is a trait notify-rust
implements for its `Notification` type, so it is a platform trait, not an
extension trait on a type the crate does not own. As ferro-arboard's
`SetExtApple` is, it is a module, defined and included in `Notification`
on macOS only. Rust brings a trait's methods into scope with `use`, and
Ruby has nothing to bring into scope for a module already included; the
translation table keeps refinements for traits on types a crate does not
own.

The signature files follow the same split. `platform_sigs` in
`tasks/ferro_gems.rb` lists each platform's files, and a file may serve
several platforms: `deref.rbs` declares the handle's `Deref` for Linux,
Windows, and UN, `linux_un.rbs` the handle's `id`, `close`, and `update`
for Linux and UN, and `async.rbs` the `Future`, `show_async`, and
`close_async` for UN and for Linux with `z`, since Steep reads every file
at once and one declaration must describe them all. `zbus.rbs` declares
what only Linux with `z` has, `Error::Zbus`, `show_async_at_bus`, and
`wait_for_action_async`, and `zbus.rb` defines it. The gem's
`platform_probe` prints `macos-un` for a UN build, `linux-d` for a build
with `d`, and `linux-d-only` for one with `d` and without `z`, so
`rbs:parity` checks each against its files. Each side of `z` is a
signature platform, not a `feature_sigs` side
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md), "Tests and CI build every
offered option"): a build without `z` only lacks what the others
declare, and leaving `async.rbs` out of Steep there would leave UN's
`Future` undeclared, since Steep checks every platform's code in every
build.

## How the halves divide the work

Ruby holds the public API: every class, constant, RDoc, and RBS
signature. The extension defines the wrapped types (`Notification`,
`NotificationHandle`, and on Linux `Image`) with private methods that
run notify-rust's calls, and a private module, `Native`, holding the
conversions and the functions that format `Debug` texts. Ruby checks an
argument's class before a native call where Rust's type checker would
refuse it, so a wrong argument raises Ruby's `TypeError` before anything
reaches notify-rust.

### Notification is a native object

ferro-rfd's builders are Ruby objects that hold their settings until a
terminal call hands them to the native layer. notify-rust's builder
cannot be held that way. Its handle dereferences to the notification it
showed, so `handle.summary("x").update` changes the copy the server
shows (`src/xdg/mod.rs:290-317`, `:330-354`), and hints live in a
`HashSet` and in a map keyed by name (`src/notification.rs:52-113`),
whose rules for a repeated hint are the crate's. So the native
`Notification` wraps notify-rust's in a `Mutex`, and every Ruby setter
calls a private method that runs notify-rust's setter.

The setters live in one Ruby module, `Builder`, which `Notification`
includes and so does each handle that dereferences to its notification
(Linux, Windows, UN). On the native side the trait `Holds` in
`notification.rs` is what a `Notification` and such a handle share, and
the `define_builder!` macro defines the same private setters on each
class, since magnus's `method!` cannot take a generic parameter. A
setter returns its receiver, as Rust's `&mut Notification` does, so a
handle's setter returns the handle and `handle.summary("x").update`
chains.

A setter on a frozen receiver raises Ruby's `FrozenError` (magnus's
`check_frozen`). Every native method that changes the notification
checks first, `initialize` and `show_debug` included, and so does the
Linux handle's `update`, which takes `&mut self` as the setters do.
Ruby code can reach `initialize` again through `send` on a frozen
notification another Ractor shares, and without the check it would
reset that shared notification. The waits that take a handle by value
do not check: Rust moves a value out of a binding that is not `mut`, and
a frozen object is that binding's counterpart.

The public fields read and write through accessors of the same names,
as notify-rust's test assigns them (`tests/realworld.rs`,
`build_pattern`). A field holds what its setter stored, so `timeout=`
takes only a `Timeout`, as the field holds one
(`src/notification.rs:113`), while the setter `timeout` takes what
`Timeout.from` takes, as Rust's takes anything `Into<Timeout>`. On Linux
`hints` answers a `Set` of the hints in notify-rust's `HashSet`, and, as
notify-rust warns there, it leaves out `Custom` and `CustomInt`, which
live in the map. `dup` and `clone` are notify-rust's `Clone`, and
`finalize` answers a copy, as the crate's does.

`finalize` is a copy, so it follows the translation table's row for a
method that derives a value from an instance: on a `Notification` it
answers an instance of the receiver's class, as `dup` does, so a
subclass's `finalize` answers a copy of that subclass. A handle's
`finalize` answers a `Notification`: its copy is of the notification the
handle holds, another type than the handle, so nothing in the receiver's
class could hold it. `Builder#finalize` is the one Ruby method both share,
and it passes the class to the native method, which wraps the copy in it
(`Ruby::obj_wrap_as`, after `require_class`, since that call checks
nothing and `send` reaches the private native method). Ruby chooses the class
because magnus's `class()` answers the object's singleton class when it
has one, and a copy must not inherit the receiver's singleton methods.
The copy starts with no instance variables of the receiver, where `dup`
copies them, and runs no `initialize`, so a subclass whose `initialize`
takes arguments still copies. `show`, which answers a handle, and the
class methods that make a value already follow the table.

Each reader answers a frozen copy, deeply: the Strings, the `actions`
Array and its Strings, and the `hints` Set are frozen, and so are the
hints and the timeout in them. notify-rust's `Notification` has private
fields and goes back into the crate, so the translation table's row for
such a struct gives readers that answer, and `n.actions << "x"` raises
`FrozenError` where it would otherwise change a copy and lose the
change. The native layer copies a field out anyway, so Ruby freezes the
copy it was handed, which nothing else holds. A handle's readers are the
same methods.

On a Linux handle the handle's inherent `id`, the server's number for the
notification, hides the setter `id(u32)` it would otherwise get through
`Deref`, as Rust's method resolution picks the inherent method first. On
Windows the handle has no inherent `id` method, so `id` is the setter.

### Allocation

Ruby's allocator makes an empty notification, and `initialize` builds
notify-rust's. `Notification::new` calls `exe_name`, which unwraps the
executable's path, its file name, and its UTF-8 text
(`src/notification.rs:24-33`), so it panics without `/proc` on Linux or
for a non-UTF-8 path to `ruby`. A panic in magnus's `extern "C"`
allocator would abort the process. `initialize` is a method magnus
guards, so it builds the notification under `capture`, and the panic
raises `Error`. A notification that was only allocated
(`Notification.allocate`) raises Ruby's `TypeError` from every method,
"uninitialized ...", as `Time.allocate.year` raises "uninitialized
Time", since using it breaks Ruby's rules, not notify-rust's.

Undefining the allocator instead would also take away Ruby's `dup` and
`clone`, which would then need native versions that keep Ruby's
semantics (singleton classes, instance variables, `clone(freeze:)`), so
the gem keeps the allocator.

## Showing and handles

### macOS sends when the handle drops

On NS, notify-rust's `show` sends nothing. It answers a handle holding a
copy of the notification, and the handle sends it when it drops, unless
a wait sends it first and waits
(`src/macos/nsusernotifications.rs:142-162`, `:268-273`). Rust drops a
handle nobody binds at the end of the statement, so
`Notification::new().show()?` shows at once. Ruby has no drop at the end
of a scope: the handle would drop when the garbage collector frees it,
seconds or minutes later, inside the collector.

Ruby's way to end something at a known point is a block, so:

- `show { |handle| ... }` yields the handle and uses it up when the block
  ends, by an exception too, as Rust drops on unwinding. On NS that drop
  sends, unless a wait inside the block already sent. `show` answers the
  block's value.
- On NS, `show` without a block uses the handle up at once, so the
  notification appears, and answers the used-up handle.
- On Linux, Windows, and UN, `show` sends before it returns
  (`src/xdg/mod.rs:414-416`, `src/windows.rs:14-48`,
  `src/macos/unusernotifications.rs:273-283`), and the handle's drop
  only frees a connection, a channel, or nothing. There `show` without a
  block answers the live handle notify-rust's `show` returns.

`NotificationHandle.scope` in `notification_handle.rb` holds that rule,
and `NotificationHandle.new(notification)` follows it too: on NS it
holds a copy and sends at the end of its block or at once, as `show`
does, and on UN it sends at once and answers a live handle. notify-rust
means to make that constructor private in 5.0 ("TODO",
`src/macos/nsusernotifications.rs:16`), but at 4.19.0 it is public, so
it is bound.

On NS `schedule` and `schedule_raw` answer a handle that holds no
notification, as notify-rust's do
(`src/macos/nsusernotifications.rs:275-291`), so the first wait on it
returns at once without calling its block.

An interrupt between `show` and its block's `ensure` can leave an NS
handle holding a notification for the garbage collector. Its free drops
notify-rust's handle on a new thread (`macos.rs`), so the send never
runs inside the collector with the GVL held. A process that exits first
may never send it.

### Consumed handles

notify-rust's waits (`wait_for_action`, `wait_for_response`, `on_close`)
take `self` on every platform, and so does the Linux `close`
(`src/xdg/mod.rs:101`, `:134`, `:214`, `:269`;
`src/macos/nsusernotifications.rs:32`, `:73`, `:113`;
`src/windows.rs:111`, `:123`, `:136`). Each uses the handle up, as the
consumed-value row of [`translation.md`](../../../../docs/contributors/design/translation.md) has it, and
so does the end of `show`'s block, where Rust drops it. Every native
handle keeps a `Slot` (`slot.rs`): live until a consuming call takes it,
then the name of that call, which the message of every later
call's `IOError` contains, as a closed IO's does. A consuming call marks
the handle used up before it waits, as Rust moves the value into the
call, so a wait that raises or is interrupted uses the handle up too. A
wait without its block raises `ArgumentError` before it marks anything,
since Rust requires the closure, so the handle stays live and no answer
is lost.

Linux's `wait_for_action_async` and `close_async` borrow the handle
(`src/xdg/mod.rs:183`, `:229`), so they leave it usable. `Notification`
is consumed by nothing: `show`, `finalize`, and the async shows borrow
it.

### The Linux handle's lock

Any Ruby thread may call a Linux handle, and notify-rust's handle waits
and closes through `&self` and changes through `&mut self`. So the
native handle takes, at run time, the turns Rust's borrow checker hands
out at compile time: any number of shared turns, or one exclusive turn
(`lock.rs`). A borrowing wait, `close_async`, `id`, `debug`, and the
field readers take a shared turn, so a `close_async` from another thread
ends a `wait_for_action_async`, as notify-rust's example for
`close_async` does (`src/xdg/mod.rs:155-180`). A setter or `update`
takes the exclusive turn.

A shared turn can last as long as the person takes to answer, so a
thread waiting for its turn waits with the GVL released and an
unblocking function, and `Thread#raise`, `Thread#kill`, Ctrl-C, and
process exit end that wait. That is the error rule's "waits rather than
refuses", as Ruby's `Mutex` makes a second thread wait. std's `RwLock`
cannot be cut short, and it queues new readers behind a waiting writer:
a setter queued behind a wait would keep a later `close_async` from
ending that wait, with both threads beyond an interrupt's reach. So
`lock.rs` counts the turns under a `Mutex` with a `Condvar`, grown from
ferro-arboard's one-turn lock, and readers go first: a shared turn is
granted whenever no exclusive one is out, even with a writer waiting.

A setter takes its turn with the GVL held when the turn is free, and
runs there, since it is short. `update` takes and gives back its turn
without the GVL, so no Ruby code runs while an exclusive turn is out. A
shared turn does outlive Ruby code on the thread that holds it: between
the tries of a future's wait, a signal trap can run Ruby code on the
waiting thread, and a setter there would wait for itself forever. Each
shared turn therefore records its Ruby thread by `object_id` (never a
`VALUE`, which compaction could move), and a setter or `update` on a
thread that holds one raises `ThreadError`, "already borrowed: ...", as
`Mutex#lock` raises for a thread that holds the lock. A setter in a
wait's block cannot hit this: the block runs after the native wait
returns and its turn ends.

A consuming call retires the lock (`Lock::retire`), as Rust moves a
value out of the place that held it. The lock lets go of its reference,
so notify-rust's handle, and its D-Bus connection (a socket and zbus's
executor thread, `src/xdg/zbus_rs.rs:61`), drops when the last turn out
ends, or at once when none is, not when the garbage collector frees the
Ruby object. A shared turn already out on another thread finishes first,
as no Rust borrow outlives a move; an exclusive turn out drops the value
instead of putting it back; and a thread waiting for a turn wakes and
raises `IOError` naming the consuming call. The drop can run with the
GVL held, at the end of a Ruby method, which is sound because it never
waits: zbus's `ConnectionInner` drop only notifies its listeners (zbus
6.5.0 `src/connection/mod.rs:134-141`).

### The Linux handle with dbus-rs

With dbus-rs built, by the `d` or `d_vendored` feature, notify-rust's
Linux `NotificationHandle` is neither `Send` nor `Sync`. Its dbus-rs
variant holds dbus 0.9.12's `ffidisp::Connection`
(`src/xdg/dbus_rs/handle.rs:14-19`), whose state is `Cell`s and
`RefCell`s around a raw pointer (dbus `src/ffidisp/connection.rs:16-24`),
and the enum makes the whole type neither, whichever stack made the
handle. magnus wraps only `Send` values (magnus 0.9.4
`src/typed_data.rs:415-418`), and any Ruby thread reaches a handle, so
the handle cannot live in the Ruby object.

A Rust caller keeps such a handle on the thread that made it, and so
does the gem (`linux_home.rs`). Showing starts a thread, the handle's
home, which makes the handle and keeps it, and every call reaches the
handle as a job sent to that thread, answered through a oneshot channel
that the calling Ruby thread polls with the GVL released, so an
interrupt ends the Ruby side's wait. The home thread runs notify-rust's
futures as a single-threaded executor, so a wait and a close that borrow
the handle run together, as two futures joined on one Rust thread do,
and a job that needs the handle to itself waits until no future borrows
it. A future whose caller stopped waiting is dropped, as dropping a Rust
future cancels it. The Ruby object keeps the handle's notification
under the same lock as the default build (`linux_home_handle.rs`), so
the turns are the same, and a setter changes that copy and sends the
change to the home thread, as `DerefMut` changes the notification
inside the handle. When Ruby collects the handle, the home's channel
closes before the thread is woken, and the thread ends once its futures
do, dropping notify-rust's handle there.

notify-rust chooses the stack at each `show` by the environment: dbus-rs
while `DBUSRS` is set, zbus otherwise (`src/xdg/mod.rs:445-452`), and
`dbus_stack` answers accordingly. The gem reads nothing itself; it calls
notify-rust, and the RDoc says how to switch. notify-rust's
`show_async` always goes through zbus (`src/xdg/mod.rs:418-425`).

On the home thread, a zbus show polls `show_async`, as the default build
does, and only a dbus-rs show calls notify-rust's blocking `show`.
notify-rust's blocking `show` through zbus does not work there: zbus
runs its future as a task of its runtime, an image hint reads the lazy
`SPEC_VERSION`, which blocks on that runtime again, and zruntime panics
for a thread that already runs it (zruntime 0.2.4 `src/lib.rs:124-125`),
which poisons the lazy value for the process.

A dbus-rs handle's waits and closes run notify-rust's blocking calls on
the home thread, which nothing outside dbus-rs can end: an interrupt ends
the Ruby wait, and dbus-rs's wait ends on its thread when the
notification closes. Its async methods panic with `unimplemented!`
(`src/xdg/mod.rs:187-191`, `:230-234`), so the gem refuses them first
("Panics").

A build with `d` or `d_vendored` and without `z` has no zbus. notify-rust
then sends every `show` through dbus-rs whatever the environment holds,
and `dbus_stack` answers `Dbus` (`src/xdg/mod.rs:437-440`, `:462-465`),
so every handle is a dbus-rs one and lives on a home thread as above.
notify-rust compiles no async method there (`src/notification.rs:547-565`,
`src/xdg/mod.rs:182`, `:228`), so the gem defines none, and no `Future`
on Linux; `zbus.rb` returns before it defines them, and the native layer
gates them, the home thread's futures included, on `z`.

### Descriptors on Linux

Every Linux `show` opens a D-Bus connection that the handle owns, and
the connection closes when the handle does. Rust drops a handle nobody
binds at the end of the statement, so a loop of `Notification::show()`
holds one connection at a time. A Ruby handle nobody refers to closes its
connection only when the garbage collector frees it, so a loop that shows
and drops handles runs out of descriptors first, and `show` raises
`Error::Zbus` ("failed to connect to ... Too many open files") with every
earlier notification shown.

Ruby's `IO` meets the same shortage by running the collector once and
trying again (`rb_gc_for_fd`, `TRY_WITH_GC`, Ruby 4.0.9
`io.c:1137-1160`), and the gem does the same (`descriptors.rs`): the call
that opens a connection and fails with `EMFILE` or `ENFILE` runs
`rb_gc` (`rb_gc_start` is the same call, `gc.c:4270-4282`) with the GVL
held, and runs again. It runs again once, so a process whose descriptors
something else holds gets the error, as before. Closing a connection
earlier is not open to the gem: notify-rust closes one only when its
handle drops, and a handle the program still refers to must keep it. The
retry changes nothing for a call that succeeded, and turns a call that
would have raised into one that succeeds.

The retry is safe because the failure comes before anything reaches the
notification server. zbus opens every descriptor of a connection in
`Builder::build`: first the reactor, in `default_for_build`
(`src/connection/builder.rs:774`, `src/runtime/mod.rs:80-88`), which
opens the channel a wait is broken through, then the socket
(`src/address/transport/unix.rs:42-67`), and only then the handshake with
the bus. notify-rust's `Notify` call follows the connection
(`src/xdg/zbus_rs.rs:61-63`), and a `write` or `read` on an open socket
does not fail with `EMFILE`; a `recvmsg` would only if the server sent a
descriptor, which the reply to `Notify` does not carry. The two stages
fail as two `Debug` shapes, both seen in a run with the limit lowered
and the table filled: `Zbus(InputOutput(Os { code: 24, ... }))` from the
reactor, and `Zbus(Connection(Os { code: 24, ... }, address))` from the
socket (zbus `src/error.rs:23`, `:108-113`). A run with the table full
left the notification server's count of notifications as it was after
each failed `show`. The gem reads the `Debug` text, as it does to class an
error (`error.rs`), because `ErrorKind` is private to notify-rust's
`Error`.

Where notify-rust opens a connection, and how its failure arrives:

- `show`, `show_async`, `show_async_at_bus`: `connect_and_send_notification`
  (`src/xdg/zbus_rs.rs:50-71`) opens the connection, then sends. The gem
  polls the future, and builds and polls a fresh one for the retry.
- `show_debug`: `println!` and then `show`
  (`src/notification.rs:588-601`). The retry is `show` alone, as the
  print has happened.
- `get_capabilities`, `get_server_information`: a connection and a call
  (`src/xdg/zbus_rs.rs:73-108`), which read the server and send it
  nothing. The gem retries the whole call.
- `handle_action`: `Connection::session().await.unwrap()`
  (`src/xdg/zbus_rs.rs:118`) panics, and nothing in the call sends
  anything to the notification server: it only adds a match rule to the
  bus. The panic's text, `called Result::unwrap() on an Err value:`
  followed by the same two shapes, is what the gem reads, since the gem
  catches the panic and has nothing else. The retry runs on the calling
  thread, after the thread that ran the call has ended.
- `update`, `close`, the waits, and the readers use the connection the
  handle holds, and open none.

`Native.spec_version` reads notify-rust's `SPEC_VERSION`, a lazy static
that calls `get_server_information` once and keeps 1.1 if it fails, with
no retry: a first read with no descriptor left keeps 1.1 for the
process, as it does for a Rust caller.

With dbus-rs (`d`, `d_vendored`) the same retry runs, for a failure
libdbus words differently. `Connection::get_private` opens the connection
(notify-rust `src/xdg/dbus_rs.rs:68`, `:125`, `:149`, `:166`). When
`socket` fails with `EMFILE` or `ENFILE`, libdbus's `_dbus_open_unix_socket`
sets the error `Failed to open socket: <text>` (libdbus-sys 0.2.7
`vendor/dbus/dbus/dbus-sysdeps-unix.c:253-255`), named `LimitsExceeded`
for both errnos (`dbus-sysdeps.c:620-626`). The bus daemon gives that name
to limits that have nothing to do with descriptors, such as its count of
active connections (`vendor/dbus/bus/connection.c:1719`), so the name alone
does not tell them apart. The text does. `<text>` is `strerror`'s
(`dbus-sysdeps-unix.c:3494-3503`), and no message the daemon gives the name
carries one (`bus/activation.c:1845`, `bus.c:1920`, `connection.c:1719`,
`:1736`, `:1999`, `containers.c:411`, `:793`, `:860`, `:888`,
`driver.c:1337`, `services.c:489`, `signals.c:931`).

The gem reads the C library's text at run time, from the `Display` of
`io::Error::from_raw_os_error`, which is `strerror_r`'s text followed by
` (os error N)`, and drops the addition. A run of a build with `d` alone
and the descriptor table full gave `Failed to open socket: Too many open
files` from `show`, `show_debug`, `get_capabilities`, and
`get_server_information`, the text of Ruby's `Errno::EMFILE` and of Rust's
for 24 without its addition. `ENFILE`'s is `Too many open files in
system`. A bus daemon limited to one connection answered a second with
`The maximum number of active connections has been reached`.

The gem retries when the `Debug` text of notify-rust's error is a
`LimitsExceeded` whose message is `Failed to open socket: ` followed by one
of those two texts and nothing else. The prefix guards the safety below:
a server that ran out of descriptors while it handled `Notify` could word
its error in the C library's text under the same name, and the notification
would have reached it, but it would not begin with libdbus's own words.

The retry is safe as it is for zbus, since the failure comes before
anything reaches the server. `get_private` is the first call of every path
that opens a connection (`show` and `show_debug` through the handle's
thread, `get_capabilities`, `get_server_information`, and `handle_action`),
and `dbus_bus_get_private` sends the bus `Hello` only after it connects.
`handle_action` returns the failure as an error with dbus-rs, where zbus's
call panics, so the gem retries the error too. The `show_async` calls
are refused in a build without zbus (`src/xdg/mod.rs:182-195`), and a
build with both stacks uses zbus unless `DBUSRS` is set, so
`test_handle_descriptors.rb` runs its loop a second time with it set.

### The Windows and UN handles

The Windows handle holds notify-rust's under a `Mutex` around its
`Slot`. A wait takes notify-rust's handle out, as the crate's waits take
`self`, so afterwards every call on it, the `Builder` setters included,
raises `IOError`.

The UN handle holds notify-rust's the same way, since every call borrows
it whole: a call that finds the mutex held waits for it with the GVL
released, so the holder can finish, and a call on the very thread that
holds it across a release of the GVL, as a signal trap during `update`
would make, raises `ThreadError` ("already borrowed"), as Linux's handle
does. It answers its `id`, `NotificationId::Mac` with the request's
identifier; `update` sends its notification again under that identifier,
and `update_async` does the same as a `Future`; `close` removes it from
Notification Center and returns at once, and `close_async` waits for
that. It dereferences to its notification, as Linux's and Windows' do,
so it answers every `Builder` method, which `update` then sends.

## The GVL

Showing talks to D-Bus, the notification center, or a toast, and a wait
waits for a person, so holding the GVL through either would stop every
other Ruby thread. Every such call runs with the GVL released, and never
with it held. `gvl.rs` is ferro-arboard's module with ferro-rfd's future
wait, and has three entry points:

- `without_gvl`, with no unblocking function, for a call nothing can
  cancel. Ctrl-C, `Thread#raise`, and `Thread#kill` take effect once it
  returns, and process exit waits for it.
- `wait_until`, with a waiter's unblocking function, for a wait for the
  Linux handle's lock.
- `wait`, with an unblocking function that unparks the thread, for
  polling one of notify-rust's futures: waiting is only parking until the
  future's waker unparks the thread, so an interrupt can unpark it too,
  and the caller drops the future.

`wait_until` serves a second wait: one for a thread of the gem's that
makes a call waiting for the person, Linux's `handle_action` and the
NS and Windows handles' waits ("A wait for the person on Linux", "A wait
for the person on macOS and Windows").

The work goes through `rb_thread_call_without_gvl`, which always runs it,
inside magnus's `protect` (magnus 0.9.4 `src/rb_sys.rs:186-191`,
`src/error.rs:452-513`). Ruby runs pending interrupts before releasing
the GVL and after taking it back (`thread.c:319-343`, `:1628-1638` at
Ruby v4.0.9), and one that raises jumps out with `longjmp` over only the
closure `protect` runs, which owns nothing; magnus raises it again once
the method's Rust values drop. `rb_thread_call_without_gvl2`, which
`thread.c:1694-1699` recommends, skips the work while any interrupt is
pending, and inside a user-defined `Exception#backtrace`, where a thread
runs no interrupts, one stays pending. The work would then never run, and
running it with the GVL held instead would stall every thread for as
long as a person takes to answer, so the gem does not use it.

An interrupt that arrives just after the work returned, before Ruby
takes the GVL back, raises there and discards what the work produced, as
Ruby's IO path does (`rb_thread_io_blocking_call`, `thread.c:1986-1999`):
a response a wait received, a handle `show` made (the notification is
shown all the same), an action `handle_action` saw.

The work never touches the Ruby API: callers convert every argument to
Rust values first and build Ruby values after it returns. Every future
polled across `wait`'s tries passes through `sendable`, which makes the
compiler check that it is `Send`, because under Ruby's M:N thread
scheduler a Ruby thread can resume on another native thread between
tries. No std lock guard is held across a wait; a shared turn of the
Linux handle's lock is, and it is `Send`.

Polling a Linux future between releases of the GVL works only if the
D-Bus connection's tasks progress while no thread polls it. zbus 6
runs a connection on zruntime unless a Tokio runtime is current (zbus
6.5.0 `src/connection/builder.rs:648-662`), and zruntime runs the
runtime the process shares on a helper thread, except on WASI (zruntime
0.2.4 `src/lib.rs:153`, `:754`), so the tasks progress there.

### Which waits an interrupt can end

Linux's `show`, waits, and `close` poll notify-rust's futures
(`show_async`, `wait_for_action_async`, `close_async`), which the
blocking methods only hand to `zbus::block_on`, so an interrupt ends
them. The gem ports `wait_for_action`'s mapping from a response to a
string from the blocking method (`src/xdg/mod.rs:118-127`): `"default"`,
the action's key, or `"__closed"`. Through dbus-rs, which a build without
`z` always uses, they are blocking calls on the handle's thread, and an
interrupt ends only the Ruby side's wait ("The Linux handle with
dbus-rs").

`handle_action` waits for the person with a call notify-rust cannot end,
so it runs on a thread of the gem's, as "A wait for the person on Linux"
says.

The NS and Windows handles' waits for the person run on a thread of the
gem's too, as "A wait for the person on macOS and Windows" says.

The rest cannot be cut short, and run through `without_gvl`: Linux's
`update`, `get_capabilities`, `get_server_information`, `show_debug`, and
`SPEC_VERSION`'s first read, which have no async form; every NS and
Windows send that does not wait for the person; and UN's `show`,
`update`, and waits. zbus sets no timeout on a method call unless its
builder is given one (zbus 6.5.0 `src/connection/builder.rs:116`,
`:637-646`, `:898`), and notify-rust gives none, so a server that never
answers blocks these calls, beyond an interrupt's reach, as it blocks
notify-rust's callers. An NS send that does not wait for the person
gives up within about two seconds (mac-notification-sys
`objc/notify.m:5`, `:161-181`).

### A wait for the person on Linux

`handle_action` waits for the server's `ActionInvoked` or
`NotificationClosed` signal for as long as the person takes, and
notify-rust has no call that ends the wait (`src/xdg/zbus_rs.rs:117-176`).
Run on the calling thread, it held that thread to the end: `Timeout`,
`Thread#kill`, and Ctrl-C took effect when it returned, and a process
could not exit while a thread waited there, since Ruby's exit kills every
other thread and then waits for each to finish
(`rb_thread_terminate_all`, `thread.c:484-493` at Ruby v4.0.9). Run in a
child Ruby on Linux with a notification server, `Timeout.timeout(1)`
around it never fired, and a script whose main thread ended while
another waited there ran until a 40-second limit killed it. A Rust
program whose `main` returns ends its waiting threads with it.

So the gem runs the call on a thread of its own (`wait_thread.rs`, the
same module ferro-arboard has for its write that waits, "A write that
waits" in [ferro-arboard's design](../../../arboard/docs/contributors/design.md), without the turn with a clipboard,
since `handle_action` shares nothing with another call). The calling
thread starts the thread and waits for its outcome with the GVL released,
through `wait_until`. Ruby's unblocking function sets a flag and wakes the
wait, which reads the flag under the mutex that guards the outcome, and
takes that mutex before it notifies, so a wait that read the flag just
before it was set is asleep by then and wakes. An interrupt that raises
ends the Ruby call; one that raises nothing, such as `Thread#wakeup`,
waits again for the same thread. When the process exits, Ruby kills the
waiting thread through the same function, and the gem's thread ends with
the process, as a Rust program's does.

The thread goes on after the Ruby call ends, with its connection, until
the signal comes, and drops what it saw. Ending it from outside would
stop native code at an arbitrary point, which is unsound, and nothing in
notify-rust takes it back sooner. It touches nothing of Ruby's: the call
takes the id and returns Rust values, and the outcome becomes a Ruby
value on the calling thread once it has the GVL back. A panic in the call
is caught on the thread, as any call's is, and raises `Error` in the
caller: the case "Panics" gives, with no session bus. The thread gets the
call over a channel only once it has started, so if no thread can start,
the call runs on the calling thread, as it did before the gem had such a
thread, and an interrupt then takes effect when it returns. Rust tests
in `wait_thread.rs` show each of those cases, and
`test/desktop/test_handle_action_interrupt.rb` shows `Timeout`,
`Thread#kill`, and the exit end the call in a child Ruby, against the
suite's server.

### A wait for the person on macOS and Windows

The NS and Windows handles' `wait_for_action`, `wait_for_response`, and
`on_close` wait for the person as `handle_action` does on Linux, and
nothing outside the crate ends them: Windows' wait reads a channel that
the toast's callbacks feed (`src/windows.rs:14-48`, `:109-144`), and
NS's waits on mac-notification-sys's answer
(`src/macos/nsusernotifications.rs:23-139`). Run with no unblocking
function, they kept `Timeout`, `Thread#kill`, and Ctrl-C from taking
effect, and a process from exiting while a thread waited there, until
the person acted. So each runs on a thread of the gem's through
`wait_thread.rs`, as `handle_action` does, and an interrupt or the exit
ends the Ruby call. The thread goes on until the person acts or the
process exits. Windows' channel needs no particular thread.

The tests of the interrupt cannot lean on a toast, since the wait ends
when the toast does, and Windows ends it at once on a machine with no
desktop session, as GitHub's runners are: a `Timeout` then finds the wait
already returned. `Native.hold_wait` is the same call, through the same
`wait_thread.rs`, around a wait that `Native.release_waits` ends, a hook
of the `test-hooks` feature (`held_wait.rs`), and `test/test_held_wait.rb`
interrupts it by `Timeout`, `Thread#kill`, and the exit on every system.
`test/desktop/test_handle_wait_interrupt.rb` does the same to real
handles where a session shows the toast, and accepts a wait that returned
before its `Timeout` fired.

NS needs one more step. mac-notification-sys hears the answer through
its delegate, which macOS calls on the main thread's run loop, and, off
the main thread, through a timer it adds to that loop to notice a
notification that went away by itself (`objc/notify.m:210-237`,
`:303-311`). Called on the main thread, the crate runs that loop itself,
in slices of 0.1 seconds at most, until the answer comes (`:192-209`),
with no way to stop it from outside. Called elsewhere, it waits on a
condition variable (`src/bridge.rs:123-139`) and hears the answer only
while something runs the main run loop, as notify-rust's documentation
says (`src/macos/nsusernotifications.rs:29-31`). Moved to the gem's
thread, a wait called on the main thread would leave nothing running the
loop, and the person's click would never arrive.

So the caller on the main thread runs the loop in the crate's place
(`main_run_loop.rs`): with the GVL released, it runs the main run loop
in its default mode, the mode the crate's `runUntilDate:` runs, for one
0.1 second slice at a time (`CFRunLoopRunInMode`), and between slices
takes the gem's thread's outcome if it is there and looks at the flag
Ruby's unblocking function sets. An interrupt therefore ends the call
within one slice. The unblocking function does not stop the loop with
`CFRunLoopStop`, which would stop whichever run is innermost, and so
could end a run the crate's timer makes from inside a slice
(`resolveAutoDismiss`, `objc/notify.m:62-70`) instead of the gem's.

The gem tells the main thread as `CoreFoundation` does: by
`pthread_main_np`, on the native thread that is running, inside each
release of the GVL. `CFRunLoopGetMain` is the run loop of
`pthread_main_thread_np()` and `CFRunLoopGetCurrent` that of
`pthread_self()` (Apple's CF-1153.18 `CFRunLoop.c:1482-1494`), so on
that thread the loop `CFRunLoopRunInMode` runs is the main one. Asking
Ruby whether the caller is `Thread.main` would answer for a Ruby thread,
which can move between native threads between two releases of the GVL,
as "The GVL" says of the M:N scheduler, while each run loop is a native
thread's. A caller on another native thread waits on the condition
variable, as on Windows, and the click reaches it only while the main
thread runs its run loop, as an app's event loop does.

When the main thread runs nothing else, the loop's default mode is never
empty: it carries the main dispatch queue (CF-1153.18
`CFRunLoop.c:831-838`), so a slice sleeps until something arrives or the
slice ends. A slice that returns at once, empty, as one could inside a
run loop the program already runs on that thread, is followed by a wait
of one slice on the outcome, so the caller does not spin.

Two waits at once share the one loop. Each runs on a thread of the
gem's, with an entry of its own in mac-notification-sys's table of
pending notifications, and a wait on the main thread, while it runs the
loop, delivers the other threads' answers and fires their timers too, as
the crate's loop does. A signal trap that waits on the main thread runs
between two of the outer wait's releases, once the unblocking function
has ended a slice, so the two never run the loop at once, and the outer
wait runs it again once the trap returns. `test/desktop/test_macos.rb`
shows a main-thread wait and another thread's ending together.

While a slice runs, the main run loop calls out to whatever the process
put on it, without the GVL, as the crate's loop did when the gem ran it
with the GVL released. The gem puts nothing there that touches Ruby.

The FFI is three declarations, `pthread_main_np` from libSystem and
`CFRunLoopRunInMode` and `kCFRunLoopDefaultMode` from `CoreFoundation`,
which every process that links AppKit, as mac-notification-sys does, has
loaded. A crate that wraps them, such as objc2-core-foundation or libc,
would add a dependency for those three items.

After the wait, the crate queues the timer's removal on the main queue
(`objc/notify.m:235-237`), which runs the next time anything runs the
main run loop. Until then each firing finds the notification settled and
changes nothing, since the crate answers for a notification no longer in
its table as for one already done (`src/bridge.rs:102-118`, `:158-175`).

`test/desktop/test_handle_wait_interrupt.rb` shows `Timeout`,
`Thread#kill`, and the exit end each of the three waits, on the main
thread and on another, in a child Ruby on macOS and on Windows, where
nobody answers the notification.

### Forking

A process that holds a Linux notification handle and forks has a child
whose `show` never returns. This is notify-rust's behavior with zbus,
not the gem's: a Rust program on notify-rust 4.19.0 (default features,
zbus 6.5.0 on zruntime 0.2.4) that shows a notification, keeps the
handle, forks, and calls the crate's blocking `show` in the child hangs
there. The same program whose parent closed or dropped the handle before
the fork, or never showed one, gets the child's `show` back in about 50
ms, as the gem's test (`test/desktop/test_fork.rb`) shows for Ruby.

zruntime's runtime is process-wide (`SHARED`, zruntime 0.2.4
`src/driver.rs:978`), and it runs on a helper thread that starts while a
connection has work (`ensure_helper`, `src/driver.rs:290-322`). A fork
copies the record that the helper holds the runtime's seat, but not the
thread, so in the child `ensure_helper` finds the seat taken and starts
nothing (`:308-320`), and a call that waits parks with no one to run the
connection's tasks (`:506-510`, `:634-646`). notify-rust makes a new
connection for each `show` (`src/xdg/zbus_rs.rs:61`), and the handle owns
it (`:63-68`), so that state lives as long as a handle does. Neither
zruntime nor zbus has a way to reset it in a child; `grep -i fork` over
zruntime 0.2.4 and zbus 6.5.0 finds only an error name.

The gem keeps the crate's behavior and invents no error for it. Two
things hold in the child:

- Its `show` is a wait on notify-rust's future, which `gvl::wait` ends
  with Ruby's unblocking function ("Which waits an interrupt can end").
  `Timeout`, `Thread#kill`, and Ctrl-C end it, and a child whose other
  thread is in `show` exits, since Ruby's exit kills that thread and
  waits for it. `test/desktop/test_fork.rb` runs both in a forked child.
- A caller that forks should close or drop its notification handles
  first, and then not fork for a moment. `show`'s RDoc says so. A
  helper leaves only when no task, source, or deadline is left
  (`leave_if_idle`, `src/driver.rs:689-697`), which is after the
  dropped connection's tasks end, so the thread outlives `close`. In
  150 tries on a Linux build machine it left within 0.5 ms of `close`'s
  return. In one of 300 tries, a fresh process that showed, closed the
  handle, and forked at once had a `zruntime` thread
  (`/proc/self/task/*/comm`) at the fork, and its child's `show` ran
  until `Timeout` ended it, as with a handle alive. Under 30 busy
  processes beside the test on 24 processors, the same fork failed in 33
  of 150 tries, and in each of four failures examined the parent had a
  `zruntime` thread and the child none. `test/desktop/test_fork.rb`
  waits for the thread to leave before it forks, and passed 150 of 150
  tries under the same load.

The calls that cannot be interrupted (`update`, `get_capabilities`,
`get_server_information`, `show_debug`) were not tried in such a child,
and the gem makes no promise about them there.

### macOS and the main run loop

macOS answers a notification on the main thread's run loop. On NS a
wait off the main thread finishes only while the main thread runs its
run loop, as a windowed app's event loop does, and otherwise blocks
(`src/macos/nsusernotifications.rs:29-31`); on the main thread the gem
runs the loop while it waits ("A wait for the person on macOS and
Windows"). The gem cannot tell whether something runs the loop for a
wait on another thread, so it refuses nothing,
and the RDoc says so. A fire-and-forget send that the notification
center never confirms ends within about two seconds (`objc/notify.m:5`,
`:161-202`).

On UN, notify-rust's `show`, `update`, and waits block in
mac-usernotifications's `block_on_current` (mac-usernotifications 0.3.1
`src/lib.rs:211-225`), which on the main thread runs the main run loop
and elsewhere works only while something runs it, and otherwise returns
`MainThreadNotRunning`. notify-rust passes that on in different shapes
(`src/macos/unusernotifications.rs:109-169`): `show` and `update` raise
it inside `Error::MacUserNotifications`, `wait_for_response` raises
`Error::Msg` (`failed to get notification response: Mainthread not
running`), `wait_for_action` passes `"__closed"`, and `on_close` passes
`Dismissed`. The async functions, `request_auth_blocking`, and the
settings wait on channels that the notification center's queue answers
from any thread, so the gem polls them as it polls Linux's futures, and
an interrupt ends the wait.

## Futures

notify-rust's async methods (`show_async`, `show_async_at_bus`,
`wait_for_action_async`, and `close_async` on Linux with `z`; `show_async`,
`update_async`, `close_async`, `request_auth`, and
`get_notification_settings` on UN) answer Rust futures, which do
nothing until polled. Most of them borrow the notification or the
handle, so the native layer cannot keep one in a Ruby object, and none
starts work before its first poll. So `Ferro::NotifyRust::Future` is
Ruby: it holds the work and runs it, through the interruptible native
calls, when `value` is first asked, as the first poll does.

`.await` takes a future, so the `value` that returns its result or
raises its error uses the `Future` up, and a later `value` raises
`IOError`; `dup` and `clone` raise `TypeError`. An interrupt drops the
work, as dropping a Rust future does, and a later `value` starts it
again. `show_async` and `show_async_at_bus` copy the notification when
called, since the Rust future borrows it from that moment.
`wait_for_action_async` checks for its block when it is called, not when
`value` runs, so a missing block raises before anything waits.

## Handlers

notify-rust calls its closures (`ResponseHandler`, `CloseHandler<T>`,
and Windows' `CloseHandler`, `src/response.rs:124-166`,
`src/windows.rs:171-193`) inside the wait, and Ruby code cannot run
without the GVL. So the native layer records what the closure received,
and Ruby yields it once the wait returns, with the GVL held. A wait
takes the block alone, as the closure row of
[`translation.md`](../../../../docs/contributors/design/translation.md) has it for a method that exists to
hand a value to its closure. `on_close` yields the `CloseReason`, and a
block that takes no argument ignores it, which covers both
`CloseHandler` impls.

## Values

Across the boundary each of notify-rust's enums travels as a tag: a
variant without data as its name, a Symbol, and a variant with data as
an Array, `[:Category, "email"]` (`values.rs`). The native layer builds
notify-rust's value from the tag and runs the crate's conversions,
so their rules are the crate's.

### Variants without data

`Urgency::Low`, `Timeout::Never`, `CloseReason::Expired`,
`NotificationResponse::Default`, `ActionResponse::Closed`,
`Hint::Invalid`, `DbusStack::Zbus`, and the UN enums are frozen
constants, one per variant, with `new` private. They share
`UnitVariant` (`internal/unit_variant.rb`): a copy made by `dup`, `clone`, or
`Marshal` equals its constant, and for a type that derives `Hash` hashes
as it does, and stays frozen, as Rust's `Copy` and `PartialEq` make every
copy the same value; `Timeout`'s copy is `==` and not `eql?`, since it
derives no `Hash`. Without
that, `Marshal` loaded a copy that compared unequal, so a variant
holding one compared unequal to its `Marshal` copy, and
`NotificationResponse::Default.dup.is_default_action` was false.

The types notify-rust derives `Copy` for (`Urgency`, `Timeout`,
`CloseReason`, `DbusStack`, and, from mac-usernotifications,
`InterruptionLevel`, `AuthorizationStatus`, and
`NotificationSettingStatus`) also include `CopyValue` (`internal/copy_value.rb`),
whose `dup` and `clone` answer the value itself, as the `Copy` row of
the translation table has it, and whose `clone(freeze: false)` raises
`ArgumentError`. That covers their tuple variants too
(`Timeout::Milliseconds`, `CloseReason::Other`), since a `Copy` type's
every variant is `Copy`. `Hint`, the responses, and `NotificationId`
derive `Clone` only, so their copies are new frozen values equal to the
original.

### Variants with data

notify-rust leaves its tuple variants' fields unnamed, so every variant
with data is a frozen class whose fields are positional, as the
translation table's row for tuple variants has it: `Hint`'s variants
with data, `Timeout::Milliseconds`, `NotificationId::Xdg` and `Mac`,
`CloseReason::Other`, `NotificationResponse::Action`, `Reply`, and
`Closed`, and `ActionResponse::Custom`. `new` takes the fields by
position, and `deconstruct` and `to_a` give them back, so
`in NotificationResponse::Action[key]` reads as Rust's pattern does.
`TupleVariant` (`internal/tuple_variant.rb`) holds what they share. The value and
its copies are frozen, so it stays shareable between Ractors.

The methods that read and compare the fields (`deconstruct`, `to_a`,
`==`, `eql?`, and `hash`) come from `TupleVariant`, which RDoc does not
show, and no public module can hold them: RBS parity refuses a signature
on a class for a method only an included module defines, and the public
family modules (`Hint`, `Timeout`, `CloseReason`, `NotificationResponse`)
also include unit variants, which hold no fields and answer none of the
five (`deconstruct` on a unit variant would be a Ruby invention, since
Rust's unit-variant pattern has no fields). A copy of the five methods on
each of about two dozen variant classes would repeat one set of entries
that many times. So the entries are one section, "Tuple variants", on the
`NotifyRust` module's page, as `ferro-global_hotkey` has for its errors,
and each variant's page links to it. The section says which families
derive `Hash` and `PartialEq` and which do not, as the paragraph below
records.

`new` refuses a field that Rust's type checker would refuse where the
variant is built: a String field takes a String, or what converts to
one implicitly; a `bool` field only `true` or `false`; an integer field
what magnus converts to the Rust type, raising magnus's `TypeError` or
`RangeError`; and an `Urgency`, `CloseReason`, or `Image` field only
that class. Each holds the value Rust would, a frozen String or the
Integer magnus converted, so `Hint::X.new(1.5)` holds 1, as notify-rust
sees `X(1)`.

The variants compare as the crate's derives do, by the equality rows of
the translation table. notify-rust derives `PartialEq` and `Eq` for
`Hint`, `Timeout`, `NotificationId`, `CloseReason`, and
`NotificationResponse`, and `Hash` for all of them but `Timeout`
(`src/timeout.rs:13`) and `NotificationId` (`src/notification_id.rs:19`).
`TupleVariant` and `UnitVariant` give `==`, `eql?`, and `hash` by class
and fields, and `HashByIdentity` (`internal/identity.rb`), which `Timeout` and
`NotificationId` include, gives `eql?` and `hash` back to Ruby's
identity: Ruby requires objects that are `eql?` to hash alike, and Rust
has no hash for them to agree with. `ActionResponse` derives only `Clone`
and `Debug` (`src/response.rs:110`), so it includes `ByIdentity`, which
gives all three back, and two variants with the same field, a `dup`, a
`clone`, and a `Marshal` copy differ; its RDoc says so, and that `to_a`
compares the fields.
`ActionResponse` is deprecated in its documentation only, and
`handle_action` still hands one to its closure, so it is bound and its
RDoc says it.

### Structs

`ServerInformation` is `Data.define(:name, :vendor, :version,
:spec_version)`. notify-rust has two structs of that name, the crate
root's (`src/lib.rs:246-257`) and, on Linux, the `xdg` copy that
`get_server_information` answers (`src/xdg/mod.rs:549-562`); their
derived `Debug` texts are alike, so one Ruby class stands for both.
Both derive only `Debug`, so the class includes `ByIdentity`, and `Data`'s
value equality, which the crate lacks, is not there.

On UN, notify-rust answers mac-usernotifications's
`NotificationSettings`, `AuthorizationStatus`, and
`NotificationSettingStatus` without exporting their names. Ruby needs a
name for what a method answers, so these three are named under
`Ferro::NotifyRust` with the names they have in mac-usernotifications.
`NotificationSettings` is a struct with six public fields, `Copy`,
`PartialEq`, and `Eq`, and no `Hash` (`src/settings.rs:70`), so it is a
`Data.define` of them that keeps `Data`'s `==` and includes
`HashByIdentity`. The native layer depends on
mac-usernotifications directly, at the version notify-rust locks, to
build these values for `debug`.

### Equality

Each type's `==`, `eql?`, and `hash` follow the crate's derives at the
locked versions, as the translation table's equality rows have it:

| Type | Derives | `==` | `eql?`, `hash` |
|---|---|---|---|
| `Urgency`, `CloseReason`, `NotificationResponse`, `Hint`, `Image`, and the UN enums | `PartialEq`, `Eq`, `Hash` | value | value |
| `Timeout`, `NotificationId`, `Version`, `NotificationSettings` | `PartialEq`, `Eq` | value | identity |
| UN's `MacOsError` | `PartialEq`, `Eq` | class and `debug` text | identity |
| `ActionResponse`, `ServerInformation` | none | identity | identity |

Against the crate's source, the gem's `Data.define` classes and its
`==`, `eql?`, and `hash` methods in `lib/` stand so: `Version`
(miniver's `Version`, `src/miniver.rs:4`, a hand-written `PartialEq`),
`ServerInformation` (`src/lib.rs:247`, `src/xdg/mod.rs:550`), and
`NotificationSettings` (mac-usernotifications `src/settings.rs:70`) are
the three `Data` classes, as the table has them; `TupleVariant` and
`UnitVariant` are the value equality of the first row, which the modules
above take back where a type derives less; `Image`'s `==`, `eql?`, and
`hash` call the crate's own derives (`src/image.rs:20`), and its `dup`
and `clone` call the crate's `Clone` (`src/image.rs:20`) and answer a new,
frozen `Image`, since the allocator is undefined and no `Image` changes
(`clone(freeze: false)` answers a frozen copy too, as a `Hint`'s does). The error
classes keep `Exception#==`: notify-rust derives no `PartialEq` for
`Error` or `ErrorKind`. UN's `MacOsError` is the one that compares as its
crate does, since mac-usernotifications derives `PartialEq` and `Eq` for it
(mac-usernotifications 0.3.1 `src/error.rs:2`): `==` is true for two
errors of one class with one `debug` text, as the error-equality row has
it, and `eql?` and `hash` stay Ruby's, since the crate derives no `Hash`.
`Exception#==` would also compare messages and backtraces. NS's
mac-notification-sys errors derive only `Debug` (`src/error.rs:12`, `:42`,
`:72`) and keep `Exception#==`.

### Conversions

`From`, `TryFrom`, and `FromStr` follow the translation table's `From`
and `FromStr` rows ([`translation.md`](../../../../docs/contributors/design/translation.md)).
`From<Timeout> for i32` is `Timeout#to_i`, and `Urgency#to_i` is Rust's
`as` (Low 0, Normal 1, Critical 2). `FromStr for Timeout` returns
std's `ParseIntError`, so it raises `ArgumentError` with Rust's text, as
Ruby's `Integer("x")` does. `Hint.from_key_val` returns a `String`, so
it raises `RuntimeError` with that text, as the translation table's
error rows have it. Its bool and integer reasons are the `Display` text
of std's parse errors, which notify-rust turns into a `String` before
they leave `from_key_val` (`src/hints.rs:128-144`).

`Timeout.from` picks the impl by class, as Rust picks by type. An
Integer is `From<i32>`, milliseconds, as an integer literal is an `i32`
in Rust, and any other `Numeric` is a `Duration` in seconds, through
`Float` and core's `Duration::try_from_secs_f64`. So `from(5)` and
`from(5.0)` are a thousand times apart, as `Timeout::from(5)` and
`Timeout::from(Duration::from_secs(5))` are, and the RDoc says so. A
negative, NaN, or too large count raises `ArgumentError` with the error
text of `try_from_secs_f64`, where `from_secs_f64` would panic.

On macOS `schedule` takes a Ruby `::Time`, the value for chrono's
`DateTime<Tz>`, and passes its `to_i`, as notify-rust passes
`timestamp()` (`src/notification.rs:527`). The gem depends on chrono
itself, notify-rust's version, to build the `DateTime`.

On UN, `id` takes an Integer (`From<u32>`, so `Xdg`), a String
(`From<String>` and `From<&str>`, so `Mac`), or a `NotificationId`, as
`impl Into<NotificationId>` does (`src/notification_id.rs:28-44`), and
`urgency` takes an `Urgency`, which notify-rust maps to `Passive`,
`Active`, and `TimeSensitive`, or an `InterruptionLevel`.

### SPEC_VERSION

On Linux `SPEC_VERSION` is a lazy static that calls
`get_server_information` the first time it is read, falling back to 1.1
when that fails or does not parse (`src/lib.rs:237-244`). Reading it at
`require` would talk to D-Bus. A Ruby constant can be lazy too:
`linux.rb` autoloads `spec_version.rb` the first time the constant is
named, and that file reads the crate's static through
`Native.spec_version`, with the GVL released. The gem reads the static,
not `get_server_information`, because the static is the value
notify-rust's image hints use, and it differs from that call's answer
when the call fails. On Ruby 4.0 a constant first named from another
Ractor loads on the main Ractor, and the value, a frozen `Data` of two
Integers, is shareable.

The static's type, `miniver::Version`, sits in a private module
(`src/miniver.rs`), so it is no public item of the crate, and Rust code
outside notify-rust cannot name it or call `Version::new`. It can copy
`SPEC_VERSION`, and type inference on that value reaches the type's
`FromStr` (`src/miniver.rs:17-29`), which the gem leaves unbound (see
"What the gem does not bind"). Ruby's `Version` is a
`Data` with `major` and `minor`, `Comparable` in notify-rust's `Ord`,
whose `new` and `[]` are private. `Version` is defined with the rest of
the Linux API, so naming it does not talk to D-Bus; only `SPEC_VERSION`
is autoloaded. Its `debug` comes from a copy of `SPEC_VERSION` given the
Ruby value's fields, with the GVL released, since the first read of the
static asks the server.

### Debug

Every bound type with `Debug` answers `debug`, which Rust formats from a
value of the crate's type, and `inspect` stays Ruby's. A value travels to
Rust as its tag, which builds the crate's value. A handle holds the
crate's value, so its text is the handle's, the zbus connection
included on Linux.

## Errors

`Error < StandardError` is notify-rust's `Error`, with one subclass per
`ErrorKind` variant a build compiles: `Msg`, `Parse`, `SpecVersion`,
`Conversion`, and `ImplementationMissing` everywhere, `Image` on Linux,
`Zbus` there with `z`, `Dbus` with `d`, `MacNotificationSys` on macOS, and
`MacUserNotifications` on UN (`src/error.rs:22-49`). The message is
notify-rust's `Display` text, and a class whose variant holds text
builds that text as the variant's `Display` does: `Conversion.new(reason)`
adds `Conversion Error: ` (`src/error.rs:68`). zbus's and dbus-rs's errors
are other crates' values, so `Error::Zbus` and `Error::Dbus` carry their
text and no subclasses.

`Error` keeps its kind in a private field and has no accessor
(`src/error.rs:16-19`), so the native layer reads the variant's
name from the derived `Debug` text, `Error { kind: Zbus(...) }`. Rust
tests in `error.rs` build every variant through the public
`From<ErrorKind>` and pin both that text and the `Display` text the Ruby
classes copy. `ErrorKind` is `#[non_exhaustive]` (`src/error.rs:23`), so
a variant the gem does not know raises the base class.

notify-rust implements std's `Error` for `Error` with an empty body
(`src/error.rs:80`), so the trait's defaults answer for every kind, and
the gem binds them by the translation table's row for std's `Error` on a
type the crate defines. `source` answers `nil`, even where the kind holds
another crate's error: the impl does not write it. `description` answers
std's text, `description() is deprecated; use Display`, and warns as the
gem's other deprecated methods do ("Deprecated items"): `warn` with
`category: :deprecated` and `uplevel: 1`, with std's note, `use the
Display impl or to_string()`, as the message. `cause` is Ruby's
`Exception#cause`, which the gem leaves alone. The native layer asks the
crate's value (`error_std`): an error of the kind that holds text, since the
impl is one for every kind, and the kinds that hold another crate's
value cannot be rebuilt. An impl that answered an error from `source`
or `cause` would raise `Error`, naming it, since the gem has no Ruby
value for one. A Rust test pins the defaults. Overriding
`Exception#cause` to answer `source` was weighed and lost: it would
change what every `raise` inside a `rescue` sets.

`Error.from(text)` is `From<&str> for Error` (`src/error.rs:82-88`): it
answers the `Error::Msg` that notify-rust makes of the text, a class
method as the translation table's `From` row has it. It takes a `String`,
as `Error::Msg.new` does, and a subclass inherits it and answers a `Msg`
too, since Ruby's class methods are inherited and the crate has one
`from`. `From<ErrorKind>` and `From<ParseIntError>` stay unbound as the
table below records, since neither argument has a Ruby value.

An exception raised for a value notify-rust returned keeps that value's
`Debug` text, formatted as it is raised, in `@debug`, which `debug`
answers, since `Zbus`, `Parse`, `Image`, and `CantOpen` hold another
crate's value that no Ruby value can rebuild. An exception Ruby code
makes is rebuilt where the variant holds only text or nothing (`Msg`,
`SpecVersion`, `Conversion`, `ImplementationMissing`, and `ImageError`'s
`TooBig`, `WrongDataSize`, and `CantConvert`), and otherwise answers
`nil`, as does a panic, which is no value of the crate's.

`ImageError` implements std's `Error` too, and writes `source`: `CantOpen`
answers the image crate's error it holds, and the other variants `None`
(`src/image.rs:139-146`). `description` is std's default for every variant,
`description() is deprecated; use Display`, deprecated and marked as
`Error`'s is, and `cause` is Ruby's. `CantOpen#source` is the Ruby value of
the image crate's error by the translation table's row for an error type of
another crate that the crate does not re-export: notify-rust does not
re-export `image`'s error, and no Ferro gem binds it, so no class is named
for it. An `io::Error` it wraps (the image crate's `IoError`, whose own
`source` is that `io::Error`) is what the `io::Error` rule gives, the
`SystemCallError` of its OS code or an `IOError` with its text, and any
other image error, a file that does not decode, is a `RuntimeError` with its
`Display` text. The native layer keeps that value when it raises `CantOpen`
(`@source`, `linux.rs`), since a Ruby-made `CantOpen` holds nothing to ask:
its `source` is `nil`. The tag it builds travels to `ary_new_from_values` in
an array on the stack, as the hint tags do (`hint_to_ruby`, `values.rs`),
never in a `Vec`: the String is made before the Array, whose allocation can
start a collection, and the collector scans the machine stack but not Rust's
heap (magnus 0.9.4 `README.md:458-467`). `test_image_error.rb` collects at
every allocation while it raises both branches. Binding the `image` crate's error as a class and
leaving `source` unbound were weighed and lost: the row names the built-in
classes, and the row's "impossible" case needs a value no Ruby class can
hold.

`ImageError` is an exception apart from `Error`, as it is a separate type
that `Image`'s constructors return (`src/image.rs:126-165`). Its
`Display` ends with a newline (`writeln!`), which the message keeps.

### macOS errors

notify-rust re-exports another crate's error tree on macOS as
`error::MacOsError`, and on NS also `ApplicationError` and
`NotificationError` (`src/error.rs:9-13`). The translation table's row
for a re-exported error type keeps such a tree apart, not folded into a
neighbor's, so `MacOsError < StandardError` stands apart from `Error`:

- On NS, `MacOsError` is mac-notification-sys's, with `Application` and
  `Notification`, whose one field is the error they hold, by position:
  an `ApplicationError` (`AlreadySet` or `CouldNotSet`, each holding the
  bundle identifier) or a `NotificationError` (`ScheduleInThePast`,
  `UnableToSchedule`, `UnableToDeliver`), each `< StandardError`
  (mac-notification-sys `src/error.rs:9-101`). `set_application` raises
  `MacOsError::Application`. The message is mac-notification-sys's
  `Display`, which is the inner error's.
- On UN, `MacOsError` is mac-usernotifications's `Error`, as notify-rust
  re-exports it there (`src/macos/unusernotifications.rs:10`), with
  `NoBundleIdentifier`, `NotificationRejected`,
  `ResponseDeliveryInterupted` (the crate's spelling), and
  `MainThreadNotRunning` (mac-usernotifications `src/error.rs:1-20`).
  `ResponseDeliveryInterupted` holds futures-channel's `Canceled`, a
  unit struct no Ruby value stands for, so it has no field; the native
  layer depends on futures-channel, at notify-rust's version, to build
  one for `debug`. The enum is `#[non_exhaustive]`, so a variant a later
  release adds raises `MacOsError` itself. `check_bundle`,
  `request_auth_blocking`, and `get_notification_settings_blocking`
  raise it; `show`, the waits, and `update` raise notify-rust's
  `Error::MacUserNotifications`.

`Error::MacNotificationSys` is notify-rust's variant, which wraps
mac-notification-sys's error where no Rust caller can reach it
(`src/error.rs:34-35`), so it has no leaves: `schedule` in the past
raises it, with its message and `debug`. On UN `set_application` still
returns mac-notification-sys's error, but notify-rust exports no name for
it there, since `MacOsError` is mac-usernotifications's, so the gem raises
it as `Error::MacNotificationSys`, the variant that holds exactly that
type.

mac-notification-sys declares `UnableToSchedule` and `UnableToDeliver`
and their `Display` (`src/error.rs:41-65`) and constructs neither: no
other file of the crate contains them. No input reaches them, so the gem
binds their classes, texts, and `debug`, as notify-rust exports them,
and no test can make them happen.

### Errors from Ruby's rules

A breach of Ruby's rules raises Ruby's class, as the error rule in
[`translation.md`](../../../../docs/contributors/design/translation.md) has it: `IOError` for a used-up
handle or `Future`, `TypeError` for a notification only allocated or an
argument of the wrong class, `ArgumentError` for a wait without its
block, `FrozenError` for a setter on a frozen receiver, and `ThreadError`
for a setter that would wait for itself. The class lookups in
`error.rs` that raise `TypeError` or `ArgumentError` cannot be reached
from public code, and stay as assertions.

### Panics

magnus turns a panic into Ruby's uncatchable `fatal` (magnus 0.9.4
`src/error.rs:295-299`), so every call into notify-rust runs under
`catch_unwind`, and a caught panic raises the base `Error` with
`notify-rust panicked: <message>`. Where notify-rust is known to panic:

- `exe_name` panics, as "Allocation" says, in `Notification::new` and
  `auto_icon`, which run under `capture`.
- `handle_action` unwraps the session connection
  (`src/xdg/zbus_rs.rs:118`). notify-rust has no error to refuse it
  with, so the caught panic raises `Error`.
- `wait_for_action_async` and `close_async` panic on a handle dbus-rs
  made (`src/xdg/mod.rs:187-191`, `:230-234`). The gem refuses them
  first, when the handle's `Debug` text says dbus-rs made it, with Ruby's
  `NotImplementedError` and the panic's text, `not implemented: async
  methods are not supported with the `dbus` backend`. The error rule
  lists `ArgumentError` and `RangeError` for a panic on an argument;
  this one is about the receiver, and `unimplemented!` is Rust's word for
  what Ruby's `NotImplementedError` reports. A Rust test pins the text
  against `unimplemented!`'s.
- On UN, `NotificationHandle::new` panics when delivery fails
  (`src/macos/unusernotifications.rs:36-40`), which raises
  `Error` as `notify-rust panicked: UNUserNotificationCenter: failed to
  deliver notification: ...`. Nothing the gem could check first predicts
  every refusal.
- `Image::from_raw_data` multiplies `i32`s (`src/image.rs:45`), which
  panics on overflow in a debug build and wraps in a release one. The gem
  builds release, so it behaves as notify-rust does there, and a test
  pins the wrap: a 65536 by 65536 image with no bytes is the size
  notify-rust accepts, since `2**32` is 0 as an `i32`.
- On UN, `schedule_raw` hands `Duration::from_secs_f64` the seconds from
  now to its timestamp, at least 0.1 (`src/macos/unusernotifications.rs:302-304`),
  which panics for an infinite delay or one of `2**64` seconds or more. The
  gem refuses such a timestamp first, with `ArgumentError` and core's
  text, before it asks for a bundle, and a Rust test drives the real
  panic, as `Timeout.from` does. A NaN or a negative infinity needs no
  refusal, since `f64::max` turns it into the 0.1. NS needs none: its
  `schedule_raw` hands the timestamp to Objective-C as text, and a run on
  macOS 27 with mac-notification-sys 0.6.15 returned for infinity, `1e300`,
  and `2e19`, and raised `Error::MacNotificationSys` for a NaN and a
  negative infinity, as the past, with no panic.
- `at_bus` unwraps `NotificationBus::custom`, and is not bound ("What
  the gem does not bind"). `show_async_at_bus` answers that case as
  `Error::Msg("invalid subpath")` itself.

## Deprecated items

notify-rust deprecates some items it still exports, and the gem binds
each, as the translation table's row for a deprecated item has it, in
the one way Ruby marks a deprecation:

- A deprecated method's RDoc opens with "Deprecated:" and notify-rust's
  note, and the method calls `warn(note, category: :deprecated)`, which
  Ruby prints only while `Warning[:deprecated]` is on, as it does for
  Ruby's deprecations. The note is notify-rust's, verbatim: the `actions`
  setter ("please use .action() only", `src/notification.rs:461-475`),
  which with no argument stays the field's reader; Linux's `show_debug`
  ("this was never meant to be public API", `:588-601`), which prints
  with Rust's `println!` to the process's standard output, past Ruby's
  `$stdout`, then shows the notification as `show` does; and on UN
  `set_application` and `get_bundle_identifier_or_default` ("these
  functions have no effect in this configuration",
  `src/macos/mod.rs:16-21`).
- On NS notify-rust deprecates `Urgency`'s export, not the type, which
  `Hint::Urgency` holds there (`src/lib.rs:229-233`), so the type is
  bound and the constant is `deprecate_constant`, which warns when the
  constant is named. On UN the export is not deprecated.

## The bundle swap with preview-macos-un

mac-notification-sys's `set_application` swaps `NSBundle`'s
`bundleIdentifier` for one that reports another application's identifier
for the main bundle, even when it fails (mac-notification-sys
`objc/notify.h:26-45`, `objc/notify.m:17-30`). On UN that defeats
`check_bundle`: in a plain `ruby`, after
`set_application("com.apple.Finder")` returned `Ok(())`, `check_bundle`
returned `Ok(())`, and the next call into `UNUserNotificationCenter`
aborted the process with `NSInternalInconsistencyException`,
`bundleProxyForCurrentProcess is nil` (exit 134), on macOS 27.2.1 with
notify-rust 4.19.0.

The gem refuses that with the crate's variant. Before the process's
first `set_application`, the native layer records whether `check_bundle`
failed (`UNBUNDLED_BEFORE_SWAP` in `macos_un.rs`). If it did, every later
call that reaches the center (`show`, `show_async`, `schedule`,
`schedule_raw`, `NotificationHandle.new`, `request_auth` and its blocking
form, and the settings and their blocking form) raises
`NoBundleIdentifier`, as notify-rust would have before the swap, as a
`MacOsError` or inside `Error::MacUserNotifications`, as that call
returns its errors. `check_bundle` itself answers what notify-rust
answers. Inside a bundle the swap does not reach the center, which finds
the process by its bundle's location, so nothing is refused there.

## Ractors

The extension marks itself Ractor-safe with `rb_ext_ractor_safe(true)`,
and the `SAFETY` comment on that block in `lib.rs` gives the reasons
from Ruby's `extension.rdoc`: the statics it keeps, the lock that records
Ruby threads by `object_id`, the unblocking functions another Ractor's
thread may run, and the process-wide state of mac-notification-sys and
mac-usernotifications, which each sets once.

notify-rust's `Notification` is `Send` and `Sync`, so the native
`Notification` and `Image` are frozen-shareable, as are the value
classes. The value classes' `marshal_dump` and `marshal_load`
(`TupleVariant` and `UnitVariant`) serve Marshal alone: every value is
frozen down to its fields, so another Ractor receives the object itself,
and Ruby's master, which copies a plain object field by field and asks it
for no hook, never has one to copy. A handle and a `Future` stay with
their Ractor.

An unfrozen `Notification` reaches another Ractor as a copy, as a Rust
caller hands another thread a clone (`src/notification.rs:49`). Ruby 4.0
makes that copy with `clone`. Ruby 4.1 copies a typed data object for
another Ractor only through its Marshal hooks, and otherwise raises
`Ractor::Error`, as the translation table's row for a value that
implements `Send` says. So `Notification` has a private `_dump_data`,
which answers a shareable `Snapshot` of a frozen copy that Ruby hands
the receiver by reference, and a private `_load_data`, which copies it
into the object the receiver allocated, as `initialize_copy` does,
refusing a frozen notification (`FrozenError`) and anything but a
`Snapshot` (`TypeError`). Marshal calls the same hook, and notify-rust
gives a `Notification` no serialized form, so `Snapshot#marshal_dump`
raises the `TypeError` Ruby raised before the hook existed. Ruby
4.0 never calls the hooks for a Ractor, so the tests drive them directly
on every Ruby.

`Init_` resolves magnus's lazy class lookup for each wrapped type, the
`Notification`, the `Image` on Linux, and each platform's handle, on the
main Ractor, beside the code that defines its class, so that Ractors which
each make their first object at once never race for it ([ferro-arboard's
design](../../../arboard/docs/contributors/design.md), "Ractors", has the hang). The test helper's
`ClassLookups.watch` fails a test in which magnus looks a class up, so a
wrapped type added later without the line fails the suite that wraps it.

On Windows the Ractor tests run in a child Ruby, for the Ruby 4.0.9
scheduler bug [ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ruby 4.0's Ractor barrier on
Windows", traces.

## Tests and the resources they need

The tests run against the real crate and the real notification service.
Those that show a notification on macOS or Windows live in
`test/desktop/` and run only with `FERRO_DESKTOP=1`, as
[`gate.md`](../../../../docs/contributors/design/gate.md), "The desktop tests", describes; on Linux the
suite starts a private server, so its tests run with the rest. Each
system makes the service hard to reach in a different way, and these
facts shape the helpers in `test/test_helper.rb`.

### Linux

The helper starts a private session bus (`dbus-daemon`), an Xvfb server,
and dunst on that bus, drawing on that server, so nothing touches the
user's session, and drives the server with `dunstctl`, which invokes the
default action and closes notifications. dunst offers other actions only
through a menu, so a named action arrives as the `ActionInvoked` signal
a server sends, through `dbus-send` on the same bus, and notify-rust's
wait reads it as it would dunst's. A test sends a signal only once the
waiter's match rule exists, which it reads from dbus-daemon's
`GetAllMatchRules`. A signal the test sends leaves dunst's notification
on screen, and dunst expires a notification after its ten-second
default, so a test closes dunst's notification itself first. The tests
that need the server skip, naming what is missing, where `Xvfb`,
`dbus-daemon`, `dunst`, `dunstctl`, or `dbus-send` is absent. CI
installs those, and `libdbus-1-dev` for `d`. Showing a notification is
guarded as a desktop call ([`gate.md`](../../../../docs/contributors/design/gate.md), "The tripwire"), and
the guard lets it through only while the process talks to the suite's
private bus, so a test that shows one without the server raises
`Desktop::Outside` instead of reaching the session's.

### macOS without preview-macos-un

A notification sent from a process the notification center does not
know, as a plain `ruby` is when it sends as Finder, is never confirmed
delivered, so mac-notification-sys reports it closed after its two
seconds. The macOS desktop tests rely on that path, and run their waits
in a child process that also removes the test's delivered notifications
through AppKit, by Fiddle, every half second, so a Mac that does show one
still ends the wait. `set_application` with an installed application,
such as Terminal, makes later notifications really show, so no test
sends after setting one, and the tests of `set_application` run in child
processes, since its first call holds for the process.

### macOS with preview-macos-un

`UNUserNotificationCenter` serves only a process that is part of a
signed application bundle, and asks a person before it shows anything;
mac-usernotifications says so (`src/lib.rs:4-9`: "requires that the
binary is bundled and be code-signed, an ad-hoc signature is
sufficient"). These facts were checked on macOS 27.2.1 (arm64) with
jdx/ruby's 4.1.0-preview1, a static `libruby` built
`--enable-load-relative`, against notify-rust 4.19.0:

- Outside a bundle, `check_bundle`, `get_notification_settings_blocking`,
  and `request_auth_blocking` each return `NoBundleIdentifier`, and `show`
  returns it inside `ErrorKind::MacUserNotifications`; nothing crashes,
  since every entry point calls `check_bundle` first
  (mac-usernotifications `src/auth.rs`, `src/notification.rs`).
- A bundle around Ruby needs no compiler: `<name>.app/Contents` holding an
  `Info.plist` (with `CFBundleIdentifier`, `CFBundleExecutable`,
  `CFBundlePackageType` `APPL`, and `LSUIElement`, so it shows no Dock
  icon) and `MacOS/ruby`, a copy of the Ruby executable. A load-relative
  Ruby looks for its library beside its executable's folder, removing a
  trailing `bin` only (Ruby's `ruby.c`, `rb_libpath`), so `MacOS/lib` is a
  link to the Ruby's `lib`; a Ruby with a shared `libruby` whose install
  name is relative to the executable finds it through `Contents/lib`.
  `codesign --force --sign -` signs the bundle ad hoc.
- Run directly, the bundle's executable passes `check_bundle`, but the
  center does not know it: the settings read `NotDetermined` with every
  setting `NotSupported`, `request_auth` answers `false` at once, and
  `show` returns `NotificationRejected`.
- Launched through Launch Services (`open -n`), the first `request_auth`
  shows the system's request to a person and waits. Unanswered, after 20
  seconds, the settings read `Denied`, and `show` then succeeds, answering
  a handle whose `id` is a `NotificationId::Mac` holding a UUID.
- The center keeps the answer by bundle identifier: a new bundle at
  another path, with a new ad-hoc signature and the same identifier,
  reads `Denied` from the start.
- `open -W` waits for the application and exits 0 whatever it did, and
  hands it the caller's environment; the application starts in `/`.

So `AppBundle` in the helper builds such a bundle in a temporary folder,
with the identifier `com.setdef.ferro.notify-rust-tests`, launches it
with `open -n -W`, runs a Ruby script inside it, and reads the result the
script writes to a file. Each notification has a two-second timeout,
after which notify-rust reports it as timed out
(`src/macos/unusernotifications.rs:181-193`), so no test needs a person
to answer. A person who wants the tests to see a notification appear
turns on Allow Notifications for **Ferro notify-rust tests** once, in
System Settings, Notifications, of the account whose session runs the
tests; until then macOS keeps the unanswered request as `Denied`, and the
tests pass either way. A notification center that rejects every
notification from the bundle, as GitHub's macOS runner does, makes the
tests that wait on one skip, naming the authorization status they read.
The tests outside a bundle check every entry point's
`NoBundleIdentifier` in the test process itself.

### Windows

A wait blocks until a person answers a toast, so the Windows desktop
tests show a toast and check the handle, and wait only where an
interrupt or the exit ends the wait (`test_handle_wait_interrupt.rb`).

### Test hooks

`Native.gvl_releases` counts the calls that ran with the GVL released,
for `test_gvl.rb`. It is a private singleton method of `Native` that only
a build with the `test-hooks` feature defines, as the bind-crate skill's
"Test hooks" designs, and the counter compiles only with the feature or
under `cfg(test)`.

## Cargo features and dependencies

notify-rust's features sort as [`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)
sorts every crate's:

- **Built in:** `images` with `images_no_default_features`, and
  `chrono`, an optional dependency's implicit feature, which `schedule`
  needs. The extension's dependency line names them and leaves out
  notify-rust's defaults (`default-features = false`).
- **Offered:** `z`, the default, which the extension's own `default`
  keeps, as cargo-features.md has an offered default kept;
  `preview-macos-un`, which replaces the macOS backend and its API; and
  `d` and `d_vendored`, which add dbus-rs beside zbus on Linux, or, with
  `--no-default-features`, put it in zbus's place. `z` is offered
  because it changes what a Ruby caller sees beside `d`: with it, every
  call goes through zbus unless `DBUSRS` is set, and without it, through
  dbus-rs always, with no async methods and no `Error::Zbus`
  (`src/xdg/mod.rs:410-475`, `src/notification.rs:547-565`). `z` turns
  on `async` and `serde`, which come only with it, so the gem names
  neither: `async` chooses zbus's runtime, and without `serde`
  notify-rust's zbus code does not compile, since `ServerInformation`
  derives `Deserialize` only with it (`src/xdg/mod.rs:551`,
  `src/xdg/zbus_rs.rs:93-107`). `d` links the system's `libdbus-1`, so
  it needs its headers, and `d_vendored` compiles libdbus from the
  source libdbus-sys ships, with no system library (libdbus-sys 0.2.7
  `build.rs:4-29`). That source is libdbus's, under the Academic Free
  License 2.1 or the GPL 2.0 or later (`vendor/dbus/COPYING`); only an
  install that asks for `d_vendored` compiles it into the extension, and
  the gem ships none of it, since Cargo fetches libdbus-sys at install.
  notify-rust gates `z`, `d`, and `d_vendored` to Linux and
  `preview-macos-un` to macOS (`Cargo.toml:115-157`), so elsewhere each
  builds nothing more, and `FEATURES` still lists it.
- **Dropped:** `tokio` and `z-with-tokio`, `env_logger`, and
  `debug_namespace`, for the reasons below.

`tasks/ferro_gems.rb` gives the gem five option sets: `d`,
`d_vendored`, and `preview-macos-un`, each `--features=<name>`, and
`d-only` and `d_vendored-only`, `--no-default-features` with `d` or
`d_vendored`, the dbus-rs-alone build notify-rust's README describes
(`README.md:67-69`). CI runs the four Linux sets in its `options` job on
Linux, and `preview-macos-un` on macOS. A bare `--no-default-features`
is no set: on Linux notify-rust stops a build with neither zbus nor
dbus-rs with a `compile_error!` ("you have to build with either
zbus or dbus turned on", `src/xdg/mod.rs:394-399`), so the install fails
in the crate's words, and elsewhere it changes nothing but `FEATURES`. A
Rust test checks that `FEATURES` in `lib.rs` lists exactly the features
of the extension's `[features]` table, `default` aside.

### tokio and z-with-tokio

notify-rust declares `tokio = ["zbus/tokio"]` and
`z-with-tokio = ["zbus", "serde", "tokio"]` (`Cargo.toml:68`, `:74-78`),
and no file under its `src/` or `tests/` mentions tokio, so both change
zbus alone. zbus's `tokio` chooses the runtime that runs a connection's
tasks, the Tokio runtime current on the thread that builds the
connection, or zruntime where none is (zbus 6.5.0
`src/runtime/mod.rs:57-93`); makes `zbus::block_on` run a
single-threaded Tokio runtime that zbus keeps for the process
(`src/utils.rs:139-184`); and makes the connection's async locks Tokio's
(`src/runtime/locks.rs:1-15`). Nothing a Ruby caller reaches changes:
notify-rust's API, its error kinds and their text, and the D-Bus messages
it sends are the same in either build, and the gem drives every future it
polls itself, so no Ruby code runs inside either runtime. Both are
therefore a Rust runtime, which reaches only Rust.

If a later notify-rust gave them an effect Ruby code sees, a build with
them would need the extension to build a Tokio runtime for the process
and enter it around each poll, since zbus built with `tokio` and without
zruntime refuses a connection made outside a Tokio runtime (zbus 6.5.0
`src/connection/builder.rs:648-662`),
and `show_debug` would have to send through `show_async`, since its
blocking `show` leaves the handle's connection on zbus's single-threaded
runtime, which runs only inside `zbus::block_on`.

### env_logger and debug_namespace

`env_logger` is an optional dependency (`Cargo.toml:119-121`) that
no file under `src/` uses, so it adds nothing to the crate.

`debug_namespace` switches `NOTIFICATION_DEFAULT_BUS` from
`org.freedesktop.Notifications` to `de.hoodie.Notifications`
(`src/xdg/mod.rs:41-48`), and no other line of `src/` or `tests/`
mentions the feature or that bus name, so no test of notify-rust's sets
it. Both definitions of the static are `#[doc(hidden)]`, outside the
crate's public API, and a feature whose only effect is a hidden item's
value is outside it too, as a feature that only exposes one is
([`translation.md`](../../../../docs/contributors/design/translation.md), the hidden-item row). A build
with it would send every call to `de.hoodie.Notifications`, which only a
server that owns that name answers.

### Dependencies

The extension depends on notify-rust `=4.19.0` with `images` and
`chrono`; magnus 0.9.4 with `bytes` and `rb-sys`, the latter for
`protect`; and rb-sys 0.9.130. Each further dependency is one of
notify-rust's, at the version `Cargo.lock` pins for it, named so that
the native layer can build a value notify-rust holds or answers:

| Dependency | Built | Why |
|---|---|---|
| chrono 0.4 | macOS | the `DateTime` `schedule` takes |
| mac-usernotifications 0.3.1 | `preview-macos-un` | the settings types notify-rust answers without naming them |
| futures-channel 0.3.34 | `preview-macos-un`, `d`, `d_vendored` | `Canceled`, which `ResponseDeliveryInterupted` holds; the home thread's oneshot channels |
| futures-lite 2.6.1 | `d`, `d_vendored` | the home thread's executor |
| zbus 6, a Linux dev-dependency | tests | a Rust test builds the error notify-rust wraps |

The gem carries magnus 0.9.4 in `vendor/magnus_notify_rust`, patched to
pass and read Ruby 4.1's lengths at their width on Windows, and `extconf.rb`
keeps rb_sys's Makefile from passing, on Windows, environment variables
whose names differ only in case. Every Ferro gem carries the same
change, for the reasons in [`repository.md`](../../../../docs/contributors/design/repository.md),
"Builds". `extconf.rb` also reads `--features` and
`--no-default-features`, as [`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md),
"Choosing at install", has every offering gem do.

## What the gem does not bind

The gem binds every public item of notify-rust 4.19.0 in each build, the
deprecated items included, and defers nothing as impossible. These items
are outside notify-rust's public API, or have no Ruby counterpart:

| notify-rust 4.19.0 | Citation | Why |
|---|---|---|
| `Notification::at_bus` (Linux) | `src/notification.rs:139-151` | `#[doc(hidden)]`, and deprecated as "a test only feature" |
| `NOTIFICATION_DEFAULT_BUS`, `NOTIFICATION_INTERFACE`, `NOTIFICATION_OBJECTPATH` (Linux) | `src/xdg/mod.rs:41-55` | `#[doc(hidden)]` |
| `bail!`, `ensure!` | `src/error.rs:151-179` | `#[doc(hidden)]` macros the crate's code uses |
| feature `debug_namespace` | `Cargo.toml:56` | changes only a hidden static ("env_logger and debug_namespace") |
| features `tokio`, `z-with-tokio`; `env_logger` | `Cargo.toml:68`, `:74-78`, `:119-121` | reach only Rust ("tokio and z-with-tokio", "env_logger and debug_namespace") |
| `error::Result` | `src/error.rs:7` | an alias for `Result`, which a Ruby method expresses by returning or raising |
| `TryFrom<DynamicImage>`, `TryFrom<RgbImage>`, `TryFrom<RgbaImage>` for `Image` | `src/image.rs:94-124` | conversions from the image crate's types, which no Ruby value is; `Image.open`, `from_rgb`, and `from_rgba` reach the same `Image` from a file or pixels |
| `From<Option<ToastDismissalReason>> for CloseReason` (Windows) | `src/windows.rs:160-169` | a conversion from tauri-winrt-notification's type, which no Ruby value is; notify-rust applies it inside the waits, which yield the `CloseReason` it makes |
| `From<&Hint> for (&str, zvariant::Value)` (Linux, `z`) | `src/hints.rs:176-209` | `zvariant::Value` is zbus's type for a D-Bus value, which no Ruby value is; notify-rust applies the impl inside `show` to put each hint on the bus |
| `From<(&String, &A)> for Hint`, where `A` is dbus-rs's `RefArg` (Linux, `d`) | `src/hints.rs:212-244` | `RefArg` is dbus-rs's trait for a D-Bus value read off the bus, which no Ruby value is; notify-rust itself never applies the impl, which is there for code that reads hints off the bus. `Hint.from_key_val` makes a `Hint` from a name and a String value |
| `From<mac_usernotifications::CloseReason> for CloseReason` (UN) | `src/macos/unusernotifications.rs:172-179` | a conversion from mac-usernotifications's type, which no Ruby value is; notify-rust applies it inside the waits, which yield the `CloseReason` it makes |
| `From<mac_usernotifications::NotificationResponse> for NotificationResponse` (UN) | `src/macos/unusernotifications.rs:181-193` | a conversion from mac-usernotifications's type, which no Ruby value is; notify-rust applies it inside the waits, which yield the `NotificationResponse` it makes |
| `From<&Notification> for mac_usernotifications::Notification` (UN) | `src/macos/unusernotifications.rs:225-271` | a conversion to mac-usernotifications's type, which no Ruby value is; `show` applies it, so `Notification#show` is the Ruby way to reach it |
| `From<num::ParseIntError>` and `From<ErrorKind>` for `Error` | `src/error.rs:135-141`, `:143-147` | `Error::Parse` stands for the first, whose `ParseIntError` is std's and no Ruby value. Ruby has no `ErrorKind` apart from `Error`, since each variant is a subclass of `Error`, so `new` on the subclass makes what the second makes ("Errors") |
| `From<dbus::Error>` (Linux, `d`), `From<zbus::Error>` (Linux), `From<mac_notification_sys::error::Error>` (macOS), and `From<mac_usernotifications::Error>` (UN) for `Error` | `src/error.rs:91-97`, `:100-106`, `:109-115`, `:127-133` | conversions from other crates' errors, which no Ruby value is; `Error::Dbus`, `Error::Zbus`, `Error::MacNotificationSys`, and `Error::MacUserNotifications` stand, and the gem raises each where notify-rust applies the impl ("Errors") |
| `From<ImageError> for Error` (Linux, `images`) | `src/error.rs:118-124` | `Error::Image` stands for the `Error` it makes, and the gem raises it where notify-rust applies the impl ("Errors") |
| `From<image::ImageError> for ImageError` (Linux, `images`) | `src/image.rs:197-201` | a conversion from the image crate's error, which no Ruby value is; `ImageError::CantOpen` stands, and `Image.open` raises it where notify-rust applies the impl |
| `From<Hint> for HintMessage`, `From<(&String, &A)> for HintMessage`, `From<HintMessage> for (MessageItem, MessageItem)`, `From<(&MessageItem, &MessageItem)> for HintMessage` (Linux, `d`) | `src/hints/message.rs:38-42`, `:53-84`, `:87-112`, `:117-152` | `HintMessage` is `pub(crate)` (`src/hints/message.rs:29`), so the impls are outside notify-rust's public API |
| `From<Timeout> for TimeoutMessage`, `TryFrom<&MessageItem> for TimeoutMessage` (Linux, `d`) | `src/timeout.rs:84-88`, `:100-106` | `TimeoutMessage` is `pub` in the private module `timeout` (`src/lib.rs:177`) and no item re-exports it, so no code outside notify-rust can name it |
| `From<Image> for ImageMessage`, `From<ImageMessage> for MessageItem` (Linux, `d` with `images`) | `src/image.rs:191-195`, `:213-229` | `ImageMessage` is `pub` in the private module `image` (`src/lib.rs:193`), which re-exports only `Image` and `ImageError` (`src/lib.rs:227`), so no code outside notify-rust can name it |
| `From<dbus_rs::DbusNotificationHandle>` and `From<zbus_rs::ZbusNotificationHandle>` for `NotificationHandle` and for the private `NotificationHandleInner` (Linux) | `src/xdg/mod.rs:357-361`, `:364-368`, `:371-377`, `:380-386` | the sources live in the private modules `dbus_rs` and `zbus_rs` (`src/xdg/mod.rs:20`, `:25`), so no code outside notify-rust can name them; `show` applies the impls |
| `FromStr for miniver::Version` (Linux, `images`) | `src/miniver.rs:17-29` | `Version` is `pub` in the private module `miniver` (`src/lib.rs:173`), which re-exports nothing, so it is outside the public API; `SPEC_VERSION` hands out a value of it, which `Version` answers ("SPEC_VERSION") |
| the `server` module | `src/xdg/mod.rs:32-39` | commented out, so notify-rust compiles none of it |
| `Send` and `Sync` | auto traits | translated: the extension is Ractor-safe, and the values and notifications are shareable |
