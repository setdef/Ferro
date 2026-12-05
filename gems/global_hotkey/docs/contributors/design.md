<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-global_hotkey

ferro-global_hotkey binds global-hotkey, the Tauri project's crate for
system-wide keyboard shortcuts, to Ruby as `Ferro::GlobalHotkey`.
global-hotkey registers a hotkey as a Carbon hot key on macOS, with
`RegisterHotKey` on a hidden window on Windows, and as a key grab on an
X11 server on Linux and the BSDs, and it reports each press and release
on a crossbeam channel or to a handler. This document explains the gem to
the people who change it: how its Ruby and Rust halves divide the work,
why each translation from Rust is the one it is, where the traps are, and
what the gem leaves unbound. The rules every gem follows are in
[`translation.md`](../../../../docs/contributors/design/translation.md); this document records how
ferro-global_hotkey applies them and the cases they leave to the gem.

## Sources

The gem binds global-hotkey 0.11.0, the latest release. Its dependency
line in `ext/ferro_global_hotkey/Cargo.toml` is `=0.11.0`, so moving to
another release is a deliberate change of the binding. The API also
reaches three crates global-hotkey depends on, at the versions
`gems/global_hotkey/Cargo.lock` pins: keyboard-types 0.8.3, whose `Code`
and `Modifiers` global-hotkey re-exports; bitflags 2.13.2, which
generates `Modifiers`' methods; and crossbeam-channel 0.5.17, whose
`Receiver` is the event channel. The X11 backend talks to the server
through x11rb 0.13.2. magnus 0.9.4 and rb-sys 0.9.130 are the versions
every Ferro gem locks. Run `cargo metadata --format-version 1` in
`gems/global_hotkey` and open the directory of each crate's
`manifest_path` to read the source the lockfile pins.

Citations are `file:line` in global-hotkey 0.11.0 unless they name
another crate. The backends live under `src/platform_impl/`, cited here
as `macos/mod.rs`, `windows/mod.rs`, and `x11/mod.rs`. Ruby's source is
cited at a tag, `v4.0.9` or `v4.1.0-preview1`; Apple's Carbon headers at
the macOS 27.2 SDK's `HIToolbox.framework`; Win32 at Microsoft's
documentation.

global-hotkey is `Apache-2.0 OR MIT`, "Copyright (c) 2022-2022 Tauri
Programme within The Commons Conservancy" (its `LICENSE-MIT`), so the
gem's code is too. keyboard-types is `MIT OR Apache-2.0`, "Copyright (c)
2017 Pyfisch", and crossbeam-channel `MIT OR Apache-2.0`, "Copyright (c)
2019 The Crossbeam Project Developers". Prose or code taken from any of
them sits between SPDX snippet comments with that crate's license and
line.

## One copy per process

global-hotkey keeps state the operating system holds once per process,
so no other library loaded into the same process may link it
([`repository.md`](../../../../docs/contributors/design/repository.md), "Which crates, in which gem"). On
macOS each copy installs a Carbon handler on the application's event
target (`macos/mod.rs:69-76`), and the handler of an earlier release answers `noErr` for every
hot key event, so Carbon gives no earlier handler the event: such a copy
that installed its handler last takes every hotkey. The handler of
0.11.0 answers only the ids its manager holds (`macos/mod.rs:332-386`). That is why
ferro-global_hotkey is global-hotkey's only home, and why the README
tells users that no other library in their process may link it.

A process may hold several managers on macOS. global-hotkey passes each
manager's state to `InstallEventHandler` as the handler's data
(`macos/mod.rs:69-76`), so a second install is not the same handler and
Carbon takes it, and the handler answers only the ids its own manager
holds (`macos/mod.rs:365-367`). When `InstallEventHandler` does refuse,
global-hotkey returns `Error::OsError` with
`std::io::Error::last_os_error()` (`macos/mod.rs:78-80`). That reads
`errno`, not the `OSStatus` Carbon returned, so the error's text does
not say why.

## How the halves divide the work

Ruby holds the public API: every class, constant, RDoc, and RBS
signature. The extension defines one private module,
`Ferro::GlobalHotkey::Native`, with a function per crate call, and one
wrapped type, `Native::Manager`, which owns global-hotkey's manager. Ruby
checks each argument's type before it calls a native function, so a
wrong argument raises Ruby's `TypeError` before anything reaches the
crate.

Values cross as their parts. A `HotKey` crosses as its four public
fields, `(mods bits, key name, repeat, id)`, and the native layer
rebuilds the Rust literal `HotKey { mods, key, repeat, id }` for every call
(`ext/ferro_global_hotkey/src/hotkey.rs`), so a `HotKey` built by hand
behaves as the same Rust literal would. A `Code` crosses as its name,
keyboard-types' `Display` text, a `Modifiers` as its bits, and a
`HotKeyState` as its variant's name.

A native function that can fail answers `[:ok, value]` or
`[:error, path, message, field]`, and `GlobalHotkey.settle` raises the
class at `path` under `Ferro::GlobalHotkey`. Building the exception in
Ruby keeps its constructor, its field, and its RDoc in one place. The
message is the source crate's `Display` text, and `field` is the value a
tuple variant carries, tagged by kind
(`ext/ferro_global_hotkey/src/error.rs`, `Field`).

global-hotkey's public module `hotkey` (`src/lib.rs:57`) is
`Ferro::GlobalHotkey::Hotkey`. The crate does not re-export `HotKey`,
`Code`, or `Modifiers` at its root, so neither does the gem: Rust code
writes `global_hotkey::hotkey::HotKey`, and Ruby code writes
`Ferro::GlobalHotkey::Hotkey::HotKey`.

## The manager

### What a host runs

global-hotkey's crate documentation states a contract the gem passes on:
on Windows a Win32 event loop must run on the thread that made the
manager, and on macOS an event loop must run on the main thread, which
must make the manager (`src/lib.rs:15-18`). Carbon calls the hot key
handler only while the main thread dispatches events, as an
`NSApplication` loop or Carbon's `RunCurrentEventLoop` does, and
`WM_HOTKEY` reaches the hidden window only while its thread runs
`GetMessage` and `DispatchMessage`. Without that loop, registering works
and no event ever arrives. On Linux global-hotkey starts an X11 thread
for each manager, so events arrive with no loop, but only from an X server
("Linux and the X server").

The gem refuses no manager made off the main thread, since global-hotkey
refuses none. The module's RDoc, the manager's, and the README say what
happens instead.

### Dropping a manager

A Rust manager cleans up when it goes out of scope. On macOS its `Drop`
unregisters every hot key and removes the Carbon handler
(`macos/mod.rs:312-330`); on Windows it destroys the hidden window, and
with it every hotkey registered to it (`windows/mod.rs:29-33`); on Linux
it tells the X11 thread to stop (`x11/mod.rs:95-99`). Ruby has no
scope-based drop. The garbage collector frees the manager at some later
point, so the RDoc and README say to call `unregister_all` when you are
done.

The collector frees an object on whichever thread sweeps it, and runs the
drop right there. Neither the macOS drop nor the Windows one belongs in a
sweep, for different reasons, so `Native::Manager` holds global-hotkey's
manager in an `Owned` (`ext/ferro_global_hotkey/src/owned.rs`), which
moves it to a graveyard when it is dropped where it must not run, and
drops it at the next `exhume` that is due: `GlobalHotKeyManager.new` or any
manager method. Until then the hotkeys stay registered, the price of
never running the drop in the sweep. Every drop runs under
`catch_unwind`, since a panic in a garbage collection sweep would abort
the process. Each platform's manager has a `Binding` (`manager.rs`,
`BINDING`).

On macOS a manager is bound to no thread. Its `Drop` takes Carbon's lock
(`carbon.rs`), which another Ractor's call may hold for as long as Carbon
takes, and a sweep that waited for it would wait with the GVL held and
stop every other thread in its Ractor ("Carbon's lock"). The native calls
wait for that lock with the GVL released, and `exhume` runs inside that
region, so the drop waits there instead. The `Drop` needs no particular
thread: Apple marks `UnregisterEventHotKey` and `RemoveEventHandler` "Not
thread safe" (HIToolbox `CarbonEvents.h` and `CarbonEventsCore.h`),
meaning not for two threads at once, where a function that may run
anywhere says "Thread safe", and the lock gives them one caller at a
time. The crate's request that the manager be made on the main thread
(`src/lib.rs:15-18`) is about the event loop that delivers events, which a
dropped manager does not need. So the next `exhume` on any thread drops a
macOS manager the collector freed, on whichever thread freed it and
whether its maker still runs or not. That matters because global-hotkey
installs its Carbon handler on the application's event target, for the
whole process (`macos/mod.rs:69-80`), and removes it only in its `Drop`
(`macos/mod.rs:312-330`). A manager never dropped would keep the handler
and its hotkeys: the handler would go on answering the ids its manager
held, and another manager could not register those hotkeys, which Carbon
reports as `AlreadyRegistered`. A second manager can be made either way
("One copy per process"). Waiting for the maker to end would not do: under M:N scheduling, which
every thread of a non-main Ractor runs under, a Ruby thread's end leaves
its native thread in a pool, so no sign of an end ever comes. Tests of an
M:N thread and of a Ractor free a manager and make a new one
(`test/desktop/test_manager_owner_thread_mn.rb`).

On Windows the drop must run on the thread that made the manager: Win32's
`DestroyWindow` cannot destroy a window another thread made, so run
elsewhere the drop would fail without a word and leave the window and its
hotkeys registered, still delivering events, for as long as the window's
thread lives. `Owned` records the thread that made the manager. Dropped
on that thread, it drops the manager at once; dropped on another, it
moves the manager to the graveyard, and the owner drops it on its next
native manager call. The window ends with its thread, and with it every
hotkey registered to it, so the manager of a thread that has ended stays
in the graveyard and is never dropped. A `ThreadId` is never reused, so
nothing calls into a stale handle.

Posting `WM_CLOSE` to the window from the sweeping thread would close it
without waiting for the owner, but global-hotkey keeps its `HWND`
private (`windows/mod.rs:25-27`). The gem would have to find the window
by enumerating the thread's windows, and a reused handle could close
another program's window. The graveyard follows Tokra's `ThreadBound`
(Tokra `ext/tokra/src/thread_bound.rs`), which forgets a value dropped
off its thread where `Owned` defers the drop.

Linux's drop only sends a message to the X11 thread, which any thread may
do, and takes no lock, so Linux's managers drop in the sweep at once, or, while a call on a thread
of the gem's still holds the crate's manager, when that call ends
("Manager calls on Linux").

Ruby never allocates a `Native::Manager`: the class has no allocator,
and `Native.manager_new` makes one, so a panic in global-hotkey's `new`
is caught like any other.

### The Windows manager and Send

magnus requires every wrapped type to be `Send`. Windows' manager holds
an `HWND`, a raw pointer (`windows/mod.rs:25-27`), so it is not, and the
wrapper, `Platform` in `manager.rs`, asserts `Send` on Windows with a
`SAFETY` comment. Another thread can do two things with the handle. It
can call `register`, `unregister`, or their `_all` forms, which pass it
to Win32: Microsoft documents that `RegisterHotKey` cannot associate a
hot key with a window another thread created, so the call fails and
global-hotkey returns `Error::OsError`, error 1408. `UnregisterHotKey`
from another thread fails the same way, as `Error::FailedToUnRegister`,
which Microsoft's documentation does not say. Tests show both, and that
the hotkey stays registered after either
(`test/desktop/test_windows_manager.rb`). And it can drop the handle,
which `Owned` defers to the owner; a test frees a real manager on a
second thread and shows its hotkey registered until the owner's next
native call, and released after it. Neither touches the window.

Clippy's `non_send_fields_in_send_ty` flags the same `HWND` field, so the
impl carries an approved exception in `clippy_exceptions.rb`. The
deferred drop does not remove the need: the wrapper still has to be
`Send` for magnus.

Keeping each Windows manager in a table owned by the thread that made it,
with the Ruby object holding only a key, would need no `unsafe impl Send`
and no Clippy exception. It lost for two reasons. A call from another
thread would find no manager under the key, so the gem would raise an
error global-hotkey never returns, where today the call reaches Win32 and
fails with the crate's own `Error::OsError` or `Error::FailedToUnRegister`
(`test/desktop/test_windows_manager.rb`). And the collector frees the
Ruby object on any thread, so the table would still have to hand a
manager it frees to the thread that made it to drop, as `Owned` does.

## The GVL

### Waiting for an event

`recv`, `recv_timeout`, `recv_deadline`, `iter`, and the handler thread
wait for a person to press a key, so each wait runs with Ruby's global VM
lock released, through `ext/ferro_global_hotkey/src/gvl.rs`. Holding the
lock through the wait would stop every other Ruby thread until someone
pressed a hotkey.

crossbeam cannot cancel a `recv` from outside, so the wait is a
crossbeam `Select` over the event channel and a one-slot cancel channel,
and the wait's unblocking function fills the cancel channel. The wait
only learns that a channel is ready (`Select::ready_deadline`) and takes
nothing, so Ruby's interrupt checks come between the wait and the
event's removal from the channel ("An interrupt leaves the event"). Ctrl-C,
`Thread#raise`, `Thread#kill`, and `Timeout` end the wait. An interrupt
that raises nothing, such as a trap handler that returns or
`Thread#wakeup`, starts the wait again with a new cancel channel and the
same deadline.

The wait goes through `rb_thread_call_without_gvl`, which always runs it,
inside magnus's public `protect` (magnus 0.9.4 `src/rb_sys.rs:186-191`,
`src/error.rs:452-513`, behind magnus's `rb-sys` feature, which adds no
crate). Ruby runs pending interrupts before it releases the lock and
again after it takes the lock back (`thread.c:319-343`, `:1636-1638` at
v4.0.9). An interrupt that raises leaves with `longjmp`, which `protect`
catches and returns as an `Err` for magnus to raise once the method's
Rust values are dropped. The jump skips only the closure `protect` runs,
which owns nothing, as magnus's `thread_check_ints` jumps over its
closure (magnus 0.9.4 `src/thread.rs:404-410`).

`rb_thread_call_without_gvl2` is the wrong call here, though Ruby's
comment recommends it for work that must not lose its result
(`thread.c:1685-1699` at v4.0.9). It skips the work while any interrupt
is pending (`thread.c:320-327`), and an interrupt Ruby holds back stays
pending. Ruby holds interrupts back inside a user-defined
`Exception#backtrace`, since it calls that method with the thread marked
as raising (`eval.c:542-543`, `error.c:1929`), and a thread so marked
runs no interrupts (`thread.c:2625`). A wait built on
`rb_thread_call_without_gvl2` needs a fallback for the skipped work, and
a fallback that polls the channel with the lock held stalls every other
thread until an event comes.
`test_a_wait_begun_while_raising_with_an_interrupt_pending_releases_the_gvl`
and
`test_a_recv_begun_while_raising_with_an_interrupt_pending_returns_the_event`
begin a wait inside `Exception#backtrace` with `Thread#wakeup` pending,
and pin the choice.

The design is ferro-rfd's and ferro-arboard's
([ferro-arboard's design](../../../arboard/docs/contributors/design.md), "The GVL and the clipboard's lock").

### An interrupt leaves the event

An interrupt that raises after the wait found an event ready leaves the
event in global-hotkey's channel. The released wait takes nothing: it
returns ready, then Ruby takes the lock back and runs its pending
interrupts, and only after they have passed does the native layer take
the event with `try_recv`, holding the lock. An interrupt that raises
leaves with the exception before `try_recv` runs, so the event waits for
the next read. That holds when the interrupt arrives after the event and
before Ruby's check as it takes the lock back, and when both are ready
together and `Select` picks the event, since it picks one of two ready
channels at random.

Ready can be spurious (crossbeam's `Select::ready` says so), and another
reader of the one channel can take the event first, so `try_recv` that
finds the channel empty waits again, with the same deadline. A closed
channel is ready too, and `try_recv` reports it. A message queued when
the deadline passes is still taken, as `recv_timeout` takes it
(`gvl.rs`, `a_message_queued_before_a_passed_deadline_is_ready`).

Ruby's IO does not do this: `rb_thread_io_blocking_call` checks
interrupts after a read returns (`thread.c:1986-1999` at v4.0.9), and one
that raises there discards what the read took. Taking the event
inside the wait, with `select!`, loses it to that check, since
global-hotkey keeps its sender private (`src/lib.rs:87-88`) and nothing
can put the event back. A Rust test pins the choice: it ends
the read with an interrupt after the wait has run, and finds the event
still in the channel
(`an_interrupt_that_raises_after_the_wait_leaves_the_event_in_the_channel`).

### Manager calls on Linux

On Linux `register`, `unregister`, `register_all`, and `unregister_all`
send their work to global-hotkey's X11 thread and wait for its answer on
a channel that is local to the crate's method (`x11/mod.rs:42-92`). The
thread looks at its queue every 50 ms (`x11/mod.rs:298`, `:328`) and then
waits for the X server's replies, so a call takes up to about 50 ms, and
has no limit when the X server stops answering. A forked child has no
limit either, as "Forking" says. The work touches no Ruby object: the
hotkeys are Rust values before it starts, and the result becomes Ruby
values after (`manager.rs`, `Manager::with`).

Nothing outside the crate's method can end that wait. Run on the calling
thread with the GVL released, it could not be cut short: `Timeout`,
`Thread#kill`, `Thread#raise`, and Ctrl-C took effect once it returned,
and a process could not exit while a thread waited there, since Ruby's
exit kills every other thread and waits for each to finish
(`rb_thread_terminate_all`, `thread.c:484-493` at v4.0.9). A Rust program
whose `main` returns ends its waiting threads with it.

So the gem makes the crate's call on a thread of the gem's
(`wait_thread.rs`), the module ferro-notify_rust has for its waits for the
person and ferro-arboard for its write that waits ([ferro-notify_rust's design](../../../notify_rust/docs/contributors/design.md),
"A wait for the person on Linux"; [ferro-arboard's design](../../../arboard/docs/contributors/design.md), "A write
that waits"), copied, not shared, as each gem builds from its own source. The
calling thread starts the thread and waits for its outcome with the GVL
released, through `gvl.rs`'s `wait_until`. Ruby's unblocking function sets
a flag and wakes the wait, which reads the flag under the mutex that
guards the outcome, and takes that mutex before it notifies, so a wait
that read the flag just before it was set is asleep by then and wakes. An
interrupt that raises ends the Ruby call; one that raises nothing, such as
a trap that returns or `Thread#wakeup`, waits again for the same thread.
When the process exits, Ruby kills the waiting thread through the same
function, and the gem's thread ends with the process, as a Rust
program's does.

The thread goes on after the Ruby call ends, until the crate's call gets
its answer, and drops what it got. Ending it from outside would stop
native code at an arbitrary point, which is unsound, and global-hotkey
offers nothing that takes the call back. So an interrupted call is not an
undone call: once the thread has started, the X11 thread gets the work and
the hotkey is registered or unregistered all the same, as `IO#write`
writes though an interrupt raises after it. An interrupt that raises before
the thread starts leaves the hotkey as it was. The RDoc says that after an
interrupt the hotkey may be either. Each call an interrupt
abandons while the X server does not answer leaves one thread of the gem's
blocked until it does; a caller that retries a hung call piles them up,
and the gem does not cap them, since the crate would not either.

The thread needs the crate's manager for as long as its call runs, which
can be longer than the Ruby object lives, so on Linux `Platform` holds it
in an `Arc` and the thread holds a second handle. The crate's manager
drops when the last handle does, on whichever thread that is, which it
allows, since its `Drop` only sends the X11 thread a message
(`x11/mod.rs:95-99`). The manager is shared between threads and Ractors,
which Rust allows only for a `Sync` type. Linux's is: global-hotkey's
holds a crossbeam `Sender` (`x11/mod.rs:26-28`), and the X11 thread runs
the work one call at a time. A compile-time check in `manager.rs` fails
the build if it stops being `Sync`.

The thread gets the call over a channel only once it has started, so if
no thread can start, the call runs on the calling thread, as it did before
the gem had such a thread, and an interrupt then takes effect when it
returns. A panic in the call is caught on the thread, as any call's is,
and raises `Error` in the caller ("Panics"). Rust tests in
`wait_thread.rs` show each of those cases, and
`test/test_linux_interrupt.rb` shows `Timeout`, `Thread#kill`,
`Thread#raise`, a signal's handler, and the exit end a call that waits for
a stopped X server, in a child Ruby, and that the manager answers again
once the server does.

### Forking

A child of `fork` that uses a manager it inherited waits forever on
Linux. `fork` copies only the thread that calls it, so the child has no
X11 thread, and the crate's channel to it, which the child's copy of the
manager still holds, never closes and never answers (`x11/mod.rs:42-52`).
A Rust program that forks and calls `register` in the child deadlocks the
same way, so this is the crate's behavior, not the gem's. A Rust process
in that state still ends on SIGINT, and the gem's call, which could not
be interrupted, did not.

The gem keeps the crate's behavior and invents no error for it. Two
things hold in the child:

- Its call is the wait that "Manager calls on Linux" describes, which
  Ruby's interrupts end. `Timeout`, `Thread#kill`, and a signal end it,
  and Ctrl-C and SIGTERM end the child.
  `test_a_forked_child_waiting_in_a_call_ends_on_a_signal` runs both
  signals against a forked child.
- A child makes a new manager, and does not use one it inherited. The
  manager's RDoc says so.

### Carbon's lock

On macOS each manager call reaches Carbon on the calling thread:
`RegisterEventHotKey` (`macos/mod.rs:127`), `UnregisterEventHotKey`
(`:196`), `InstallEventHandler` in `new` (`:59`), `RemoveEventHandler` in
the manager's `Drop` (`:304`), and Core Graphics' event tap for media
keys. Apple documents `RegisterEventHotKey` as not thread safe
(`CarbonEvents.h`). global-hotkey calls it before it takes the mutex that
guards its table of hotkeys (`:118`, `:142-145`), and a register on one
thread and an unregister on another do not wait for each other, though
the crate asserts `Sync` for its manager (`:41-42`). A Rust program that
shares the manager between threads reaches Carbon from several at once.

Ruby's lock kept those calls one at a time until a frozen manager became
shareable between Ractors ("Ractors"). Each Ractor has a separate GVL, so
two Ractors that share one manager can be inside Carbon together.
`carbon.rs` closes that with one process-wide lock that every native
call reaching Carbon takes: the manager's four methods and `new`
(`manager.rs`, `Manager::with` and `manager_new`), and the `Drop` of
`Platform`, which the graveyard runs (`owned.rs`). A Ractor that finds it held waits its turn, as Ruby's
`Mutex` makes a second thread wait, and as the error rule of
[`translation.md`](../../../../docs/contributors/design/translation.md) asks of anything the gem adds.
The crate has no such lock, and the gem adds one: in Rust you choose where
to share the manager, and in Ruby one call to `Ractor.make_shareable` makes
it reachable from every Ractor.

The lock is one atomic flag, not a `Mutex`, and a caller that finds it
held tries again every millisecond (`carbon.rs`, `acquire`). A call
makes two released stretches, each through `gvl.rs`. The wait for the
flag runs in `wait_until`, with an unblocking function that records Ruby's
request, which the retry sees within a millisecond, so `Timeout`,
`Thread#kill`, `Thread#raise`, a signal's handler, and the process's exit
end it as they end a Linux call ("Manager calls on Linux"), and the call
then does nothing. An interrupt that raises nothing, a trap that returns
or `Thread#wakeup`, waits again. Once the caller holds the flag, the call
into Carbon runs in `call`, which has no unblocking function: nothing
cancels a call in Carbon, so an interrupt that arrives there takes effect
when it returns, and the hotkey is registered all the same. The work
touches no Ruby object, so releasing the GVL is as sound as it is on
Linux. A `Mutex` would have been simpler, but a thread cannot leave its
wait, which is the hang of a forked child ("Forking on macOS"), and a
retry costs a caller that finds the lock held a millisecond at most, where
a Carbon call takes far less and Ractors contend only when they share a
manager.

`exhume` runs before the lock is taken (it runs inside the wait, with
the GVL released), since the drop of a manager it frees takes the lock too,
and the lock is not reentrant. That drop waits for the lock without
giving up, since no interrupt reaches the collector's drop. Windows keeps the
GVL: its manager holds an `HWND`, is not `Sync`, and cannot be shared
between Ractors, so only Ruby's threads reach Win32, and the GVL keeps
those one at a time, since each call waits for nothing.

A test build's probe shows the lock holds ("Test hooks"): a test on macOS
has two Ractors share one frozen manager and register and unregister
different hotkeys at once, and the probe counts every call inside the
lock and the most there were at once. Without the lock the peak is 2. A
Rust test drives the lock with threads and no Carbon.

### Forking on macOS

A child of `fork` must not use a manager it inherited on macOS, nor make
one, before it calls `exec`. Apple's `fork(2)` says, under CAVEATS, that
"All APIs, including global data symbols, in any framework or library
should be assumed to be unsafe after a fork() unless explicitly documented
to be safe or async-signal safe. If you need to use these frameworks in
the child process, you must exec." Carbon is one of them, so a child that
uses it has no support from the gem, which invents no error, as
ferro-arboard does for its clipboard ([ferro-arboard's design](../../../arboard/docs/contributors/design.md), "A clipboard's lifetime"). The manager's RDoc says it.

The gem's lock adds a hang the crate lacks, and the gem ends it. `fork`
copies the flag as it is, so a child forked while another thread of the
parent was inside a call inherits the lock held, with no thread to release
it, and the child's call waits for it. With a `Mutex` and no unblocking
function that wait had no end: on a macOS build machine, with one thread
looping `register` and `unregister` while the main thread forked children
that each called `register`, 2 of 40 and 1 of 100 children hung past
`Timeout`, and 4 of 100 past SIGINT. That the children waited for the gem's
lock, and not inside Carbon, follows from the fix: the same children end
once only the wait for the lock can be interrupted. The wait is now the interruptible one above, so
`Timeout`, `Thread#kill`, a signal, and the exit end it, as in a forked
child on Linux ("Forking"). Ending the wait is all the gem does. It does
not reset the lock in the child, since that would make one step of
something macOS does not support less likely to hang while Carbon stays
unsafe in the child, and it does not look for a fork, which would need
`pthread_atfork` or a process id to compare, for no promise the gem could
keep.

`test/desktop/test_macos_fork.rb` forks a child while the parent holds the
lock through the test build's `carbon_hold` ("Test hooks"), so that the
child inherits it held every time, where the loop of calls that found the
hang forks a child that way only now and then. It runs `register` in the
child and shows that `Timeout`, SIGINT, `Thread#kill`, and the child's exit
end the call.

### Timeouts and deadlines

`recv_timeout` takes seconds as any `Numeric`, Ruby's measure of time,
converted with `Duration::try_from_secs_f64`. A negative, NaN, or
too-large timeout raises `ArgumentError` with the text
`Duration::from_secs_f64` would panic with, which a Rust test pins by
driving the real panic (`events.rs`, `a_bad_timeout_has_the_panics_text`).
A timeout that fits a `Duration` but is too long for an `Instant` waits
until an event or an interrupt, as crossbeam's `recv_timeout` does
(crossbeam-channel `src/channel.rs:884-889`); the native layer computes
the deadline with `checked_add`, since `+` would panic.

`recv_deadline` takes std's `Instant` as the translation table's row has
it: a `Numeric` reading of
`Process.clock_gettime(Process::CLOCK_MONOTONIC)`. Rust's `Instant` and
Ruby's clock read the same system clock but share no epoch Ruby can hand
over, so Ruby subtracts the clock's current reading and the native layer
adds what is left to `Instant::now()`, as ferro-arboard's `wait_until`
does. A deadline already past is `Instant::now()`: the wait takes an
event already queued, as crossbeam's does, and otherwise raises
`RecvTimeoutError::Timeout` at once. A NaN or infinite deadline, or one
no `Instant` holds, raises `RangeError` with the text Rust panics with
for it. That differs from `recv_timeout` on purpose: crossbeam turns a
too-long `Duration` into a wait forever, but `recv_deadline` takes its
`Instant` as given (crossbeam-channel `src/channel.rs:932`), so nothing
in the crate answers for a deadline no `Instant` can be.

## Events

### The receiver

global-hotkey's channel is a process-wide static whose sender never
drops (`src/lib.rs:87-88`), so `GlobalHotKeyEvent.receiver` always reads
the same channel. `GlobalHotKeyEventReceiver` is therefore a frozen Ruby
object with no state, and every native call reads the static channel.
So crossbeam's `Clone` needs no state either: `dup` answers another frozen
receiver, so a copy is shareable too, and `clone` keeps the receiver
frozen as Ruby's `clone` does. `same_channel` is true for any two
receivers, `capacity` is `nil` (the channel is unbounded), `is_full` is
false, and a receiver is shareable between Ractors, as crossbeam's
`Receiver` is `Sync`. The `Disconnected` errors exist because crossbeam's
error types have them, and no read can raise one.

crossbeam's `Select`, which waits on several receivers at once, is not
bound. A Rust caller reaches it only through crossbeam-channel, which
global-hotkey does not re-export, so a Rust program that selects over the
receiver adds crossbeam-channel to its dependencies. A gem adds nothing
its crate lacks, so the receiver has no such method. The gem's wait uses
`Select` inside the native layer.

Rust's `iter` and `try_iter` answer crossbeam's `Iter` and `TryIter`,
and Ruby's answer Enumerators of those names, lazy as Rust's are: `iter`
waits for each event and never ends, and `try_iter` ends at the first
empty read. `IntoIterator` is `each`, which answers an `IntoIter` without
a block, crossbeam's type for a receiver a `for` loop takes by value.
Each of the three is a subclass of `Enumerator` with nothing but `debug`
added, crossbeam's `Debug` text, which Rust formats from a real iterator
of the kind (`events.rs`, `receiver_iter_debug`). A subclass keeps every
Enumerator method a caller had, where a new class with Rust's
`next` would trade `peek`, `rewind`, and `StopIteration` for nothing the
crate has. Only the receiver makes one: crossbeam's fields are private,
so `new` is private. crossbeam derives neither `Copy` nor `Clone` for any
of them (`src/channel.rs:1241-1243`, `:1293-1295`, `:1339-1341`), so no
Rust caller can copy one, and `dup` and `clone` of each raise `TypeError`,
as the translation table's row for a type with neither has it:
Enumerator's copy would be a second iterator.

crossbeam implements `FusedIterator` for `Iter` and `IntoIter`
(`src/channel.rs:1245`, `:1343`) and not for `TryIter`
(`src/channel.rs:1297-1309`), whose `next` calls `try_recv` again after
a `None`, so a Rust program can keep one `TryIter` and poll it between
frames. An Enumerator's `next` cannot: once it raises `StopIteration`
it raises it on every later call until `rewind`, whatever the channel
holds. Ruby can do what Rust does here, so `TryIter` does: it stays an
`Enumerator` subclass, as the translation table's iterator rows have it,
and overrides `next` and `peek` to read the channel afresh on each call,
`StopIteration` when nothing waits and the event when one has arrived
since. `next_values` and `peek_values` are overridden too, each answering
the Array of one that `next` or `peek` answers: Enumerator's run the
generator through the same external iteration, so they stay ended after
the first `StopIteration`, with no error, as its `next` does. `peek`,
which Rust's iterator lacks, takes an event out and keeps it for the
`next` that follows, so none is lost, and `rewind` leaves it. `each` and
`to_a` stay the Enumerator's, walking what waits when they start, after
the kept event. The generator and the four overrides read through the
receiver's `try_recv`, so one read path makes the crate call. The RDoc of
`TryIter` says so. Two kinds of test pin the overrides. Tests in
`test_receiver.rb` use a subclass of the receiver whose `try_recv` reads a
Ruby Array, so they fill the "channel" between reads and cover each
method and the kept event with no desktop. Tests that drive
global-hotkey's real channel keep one `TryIter`, read `StopIteration`
from it on the empty channel, have the crate deliver an event, and read
that event from the same `TryIter` by `next`, by `peek` then `next`, and
by `next_values` and `peek_values`. On Linux the event is a key press
that xdotool sends the private X server (`test_linux_events.rb`), on
macOS a Carbon hot key event that the child dispatches to the
application's event target (`test/desktop/test_macos_events.rb`), and on
Windows a `WM_HOTKEY` the child posts to the manager's window and
dispatches from its message loop (`test/desktop/test_windows_events.rb`).
Each fails when the overrides are removed. The
receiver does not include `Enumerable`: the Enumerator `each` answers
already has it, and the receiver is not an iterator.

### The event handler

global-hotkey calls its handler on whatever thread saw the key: its X11
thread on Linux (`x11/mod.rs:258-296`), the main thread inside the run
loop on macOS (`macos/mod.rs:332-386`), and on Windows the window's
thread for the press and a thread the crate spawns for the release
(`windows/mod.rs:161-227`). Ruby code cannot run on a thread Ruby did
not start, or on a Ruby thread without the lock, so the handler the gem
installs runs no Ruby. It sends each event to a second static channel
(`events.rs`, `HANDLER`), and `set_event_handler` starts one Ruby thread,
named `ferro-global_hotkey handler`, that waits on that channel with the
lock released and calls the Ruby handler with each event. The handler
runs on that thread once it can take the lock, not on the thread that
saw the key.

global-hotkey keeps its handler in a `OnceCell` (`src/lib.rs:89`,
`:118-124`), and the Ruby side follows the cell: the first call sets the
handler for the life of the process, and later calls change nothing.
Once global-hotkey has sent any event, the cell holds "no handler"
(`src/lib.rs:127`), so a call after that changes nothing either; if it
is the first call, the handler thread it starts never gets an event.
`set_event_handler(nil)`, or a call with neither a handler nor a block,
is Rust's `None`, and events keep going to the receiver. The handler is
a block or any object that answers `call`, not both, as the translation
table's closure row has it, and it is `nil`-able because Rust's argument
is an `Option`.

The handler's state lives on the `GlobalHotKeyEvent` class, so
`set_event_handler` works from the main Ractor only, and Ruby raises
`Ractor::IsolationError` from another.

### A handler that raises

An exception the handler raises ends the handler thread, and Ruby reports
it as it reports any thread's. The thread's `ensure` calls
`Native.handler_close`, which stops forwarding and drops what waits in
the channel, so later events are dropped rather than kept in memory
nobody reads: global-hotkey sends them to the handler, never back to the
receiver. The thread loops with `while true`, not `Kernel#loop`, which
would rescue a `StopIteration` the handler raises and end the thread
without a report.

A Rust handler that panics fares differently on each platform. On Linux
the panic unwinds global-hotkey's X11 thread, which drops its X
connection, so the X server releases every grab, and later `register`
calls return `Ok` because the thread no longer answers
(`x11/mod.rs:48-52`). On macOS it unwinds out of an `extern "C"`
callback (`macos/mod.rs:332`), which aborts the process. On Windows the
press and the release both come from the window procedure, the press
from `WM_HOTKEY` (`windows/mod.rs:187-204`) and the release from a 10 ms
`WM_TIMER` (`:205-221`), so a panic on either aborts. The gem ends delivery and keeps the process and
the grabs: keeping delivery alive would be resilience the crate lacks,
and ending the process for a Ruby exception would be no Ruby behavior.
The handler's RDoc says so.

## Linux and the X server

global-hotkey's X11 thread connects when the manager is made
(`x11/mod.rs:31-40`, `:232-233`). Without an X server, as under Wayland
with no XWayland, the thread cannot connect and stops, and every later
call returns as if it had worked, since a call that gets no answer
answers `Ok(())` (`x11/mod.rs:48-52`). global-hotkey's `tracing` feature
would log why the thread stopped (`x11/mod.rs:34-37`), and the gem does
not build it ("What the gem does not bind"), so the manager's RDoc and
the README describe the failure instead.

A manager holds its X11 connection, and a file descriptor, from `new`
until Ruby frees the manager, which can be long after its last use. The
crate's thread opens the connection and keeps it until the manager drops
(`x11/mod.rs:31-40`, `:229-233`, `:95-99`), and the garbage collector frees
the manager whenever it next runs. When the connection fails, the thread returns an error that
nobody reads (global-hotkey logs it only with the `tracing` feature), and
every later call sends to a thread that has ended and answers `Ok(())`
(`x11/mod.rs:42-91`). That includes the failure to open a descriptor: on
Linux under Xvfb with `RLIMIT_NOFILE` at 40, the 34th and later managers
made after the descriptors ran out each reported a successful `register`
of a hotkey another manager held, as the crate's does for a Rust caller.
No such error reaches the gem, so it has none to tell apart and retry on,
and a check that predicted a shortage of descriptors before `new` would
guess at a failure the gem cannot see. The gem keeps the crate's behavior,
and the RDoc of `GlobalHotKeyManager.new` says it.

`register_all` and `unregister_all` go on through the rest of their
hotkeys after one fails and answer the first error
(`x11/mod.rs:303-321`), where macOS and Windows stop at the failure. The
RDoc of each says so.

`unregister` returns before the X server lets go of the keys.
global-hotkey sends its ungrabs with `ignore_error` and waits for no
answer (`x11/mod.rs:211-215`), and x11rb keeps a request in its write
buffer until a request that waits for a reply flushes it, which its event
poll never does (x11rb 0.13.2 `src/rust_connection/mod.rs`,
`poll_for_raw_event_with_sequence` and `flush_impl`). The keys stay
grabbed until that manager's next `register`, which waits for the
keyboard mapping, or until the manager is freed and its connection
closes; meanwhile another client's grab of them is `AlreadyRegistered`.
That is global-hotkey's behavior, so the gem keeps it, and its RDoc
says it, and
`test_linux_an_unregister_reaches_the_x_server_with_the_next_register`
pins it. A test that grabs a combination another manager in the same
process just unregistered meets the unflushed ungrab, so a test that
checks a grab runs its managers in a child Ruby, or uses a combination
no other test in its process grabs.

## Errors

### Classes and messages

`Error < StandardError` is global-hotkey's `Error` (`src/error.rs:9-25`),
with a subclass per variant: `OsError`, `HotKeyParseError`,
`FailedToRegister`, `FailedToUnRegister`, `AlreadyRegistered`, and
`FailedToWatchMediaKeyEvent`. Each message is the crate's `Display`
text. The enum is `#[non_exhaustive]` (`src/error.rs:10`), so a variant
the gem does not know raises `Error` itself with the crate's message,
and a panic inside global-hotkey raises `Error` with
`global-hotkey panicked: ...`. `Error` itself is no variant, so it has
no `debug`.

global-hotkey never builds `Error::HotKeyParseError`: `HotKey::from_str`
returns `hotkey::HotKeyParseError` (`src/hotkey.rs:179-184`). The class
exists because the enum has the variant, so Ruby code can wrap a parse
error as Rust code can. `Hotkey::HotKeyParseError` is a separate class,
as the crate's are separate types, with `UnsupportedKey`, `EmptyToken`,
and `InvalidFormat` (`src/hotkey.rs:38-46`). keyboard-types'
`UnrecognizedCodeError`, which `Code.from_str` raises, sits beside `Code`
in `Hotkey`; global-hotkey does not re-export the type, but its
`FromStr` answers it. crossbeam's receive errors sit under
`GlobalHotKeyEventReceiver`, the class whose methods raise them, each with
crossbeam's text, `from(RecvError)` for crossbeam's `From` impls, and
crossbeam's predicates (`is_empty`, `is_timeout`, `is_disconnected`).

Neither global-hotkey's `Error` nor `HotKeyParseError` derives
`PartialEq` (`src/error.rs:11`, `src/hotkey.rs:38`), so the errors keep
Ruby's `Exception#==`.

crossbeam's `RecvError`, `TryRecvError`, and `RecvTimeoutError` derive
`PartialEq` and `Eq` (`src/err.rs:53`, `:59`, `:74`, crossbeam-channel
0.5.17) and no `Hash`, and none has a field. So `==` answers whether the
other object is an instance of the same variant class. `eql?` and `hash`
stay Ruby's: Ruby requires objects that are `eql?` to hash alike, and
crossbeam derives no `Hash` for `eql?` to agree with, so `Eq` alone
moves neither. Ruby's `Exception#==` would also compare messages and
backtraces, so a raised `Empty` would differ from a fresh one where
Rust's `err == TryRecvError::Empty` is true.

### Tuple variants

Each variant with a field takes it as Rust's constructor does:
`Error::FailedToRegister.new("F24")` builds what Rust's
`Error::FailedToRegister("F24".into())` builds, and its message is the
crate's `Display` text, which Rust formats from a value it rebuilds from
the field (`Native.error_display`), as `debug` formats the `Debug` text,
so neither can drift from the crate
(`lib/ferro/global_hotkey/internal/tuple_variant.rb`).
`raise Error::FailedToRegister, "F24"` passes the field the same way,
since `Exception.exception` calls `new`. The field is required, as Rust
has no such value without one, and a field of the wrong type raises
`TypeError` where the error is built, as Rust's type checker would
refuse it.

| Variant | Field |
|---|---|
| `Error::FailedToRegister`, the three `Hotkey::HotKeyParseError` variants | a String, kept frozen |
| `Error::FailedToUnRegister`, `Error::AlreadyRegistered` | a `Hotkey::HotKey` |
| `Error::HotKeyParseError` | one of `Hotkey::HotKeyParseError`'s variants, not the class itself |
| `Error::OsError` | a `SystemCallError` or an `IOError` ("OsError") |

The field has no name in Rust, so Ruby gives it none: `deconstruct` and
`to_a` answer it in a one-element Array, and
`in Error::AlreadyRegistered[hotkey]` reads as Rust's pattern does, as
the translation table's tuple variant row has it. The unit variant
`FailedToWatchMediaKeyEvent` keeps `new(message = nil)`, as every gem's
unit variants do, and so do crossbeam's receive errors and
`UnrecognizedCodeError`. An exception cannot be frozen, since `raise`
sets its backtrace.

`new`, `to_a`, `deconstruct`, and `debug` come from the private
`TupleVariant`, which RDoc does not show, so their entries are two
sections instead of a copy on each of eight classes: "Methods of a
variant with a field" on `Error` and "Methods of each variant" on
`Hotkey::HotKeyParseError`, which each variant's page links to. No public
module can hold the methods: `Error` is the class its variants subclass,
and `FailedToWatchMediaKeyEvent` and `Error` itself hold no field, so a
`deconstruct` there would be one Rust's unit variant lacks; and RBS
parity refuses a signature on a class for a method only an included
module defines. The variants add no `==`, `eql?`, or `hash` to
`Exception`'s, since the crate derives no `PartialEq` for its error types,
and the sections say so.

global-hotkey's `Debug` text for a `HotKey` appears verbatim in the
messages of `FailedToUnRegister` and `AlreadyRegistered`
(`src/error.rs:19-22`), which is one reason `HotKey#debug` exists.

### OsError

`Error::OsError` is `#[error(transparent)]` over a `std::io::Error`
(`src/error.rs:13-14`). Its field is the Ruby value of that error: on
Unix, the `SystemCallError` (an `Errno` class) of its OS error code;
otherwise, and for an error with no code, an `IOError` with Rust's text,
as ferro-rfd and ferro-url give theirs. The error sets no `cause`, since
the variant is transparent, and its `source` is `nil`. A Windows `IOError` carries no error code, so
`OsError` keeps the code the native layer handed over, and `debug`
rebuilds the `io::Error` from it, or from the text when there is none.
`OsError.new` takes a `SystemCallError` or an `IOError`, as Rust's
`Error::OsError(io_error)` does. The `#[from]` on the variant also
derives `From<io::Error>` for `Error` (`src/error.rs:13-14`), which is
`Error.from(io_error)`, as the translation table's `From` row has it. It
answers what `OsError.new` answers, and the subclasses inherit it, as
crossbeam's `From` impls are inherited by the subclasses of
`TryRecvError` and `RecvTimeoutError`.

### std's Error

global-hotkey's two error types, `Error` and `hotkey::HotKeyParseError`,
derive `thiserror::Error` (`src/error.rs:11`, `src/hotkey.rs:38`), which
implements std's `Error` and writes only `source`: `OsError` is transparent
to its `io::Error` and forwards that error's `source`, and no other
variant has a field that thiserror reads as a source (none is named
`source`, and none has `#[source]` or `#[from]`). So `description` is
std's default text and `cause` is `source()`. The gem binds them by the
translation table's row for std's `Error` on a type the crate defines, on
the two base classes, which every variant inherits: `source` answers
`nil`; `description` answers std's text, `description() is deprecated; use
Display`, and warns as the gem's other deprecated items do ("Deprecated
items"): `warn` with `uplevel: 1` and `category: :deprecated`, with
std's note after the name; and `cause` is Ruby's `Exception#cause`, which
the gem leaves alone. The native layer rebuilds the crate's value from the
error's field, as `debug` does (`error_std`), and calls the three methods
on it. `Error` and `Hotkey::HotKeyParseError` themselves stand for no
variant, since a panic or a later variant raises the base, and answer as a
variant does, because thiserror derives the same for every one. An impl
that answered an error from `source` or `cause` would raise the gem's base
`Error`, naming it, since the gem has no Ruby value for one. A Rust test
pins the defaults for each variant. Overriding `Exception#cause` to answer
`source` was weighed and lost: it would change what every `raise` inside a
`rescue` sets.

keyboard-types' `UnrecognizedCodeError` and crossbeam's receive errors,
which sit in this gem's tree, are other crates' types, so their methods
belong to the gems that would bind those crates, and the gem adds none.

### Panics

magnus turns a panic into Ruby's uncatchable `fatal` (magnus 0.9.4
`src/error.rs:295-299`), so every call into global-hotkey,
keyboard-types, bitflags, or crossbeam-channel runs under
`catch_unwind`, the derived `Debug` and `Display` impls and the first
read of a static channel included. A function that answers
`[:ok, value]` or `[:error, ...]` wraps its work in `guarded`, and one
that answers its value itself wraps it in `shielded`, which raises
`Error` from Rust; both are in `lib.rs`. `Manager#with` in `manager.rs`
wraps the manager's calls. `catch_unwind` also covers each drop in
`owned.rs`; the work `gvl.rs` runs without the lock, which cannot unwind
out of the `extern "C"` function Ruby calls; the making and dropping of
each wait's cancel channel; and the handler global-hotkey calls on the
thread that saw the key, where a panic would abort the process on macOS.
`CMD_OR_CTRL`'s bits and the number of codes are constants the compiler
evaluates, so no crate code runs when Ruby reads them.

No input reachable from Ruby is known to panic global-hotkey. The
`Mutex` unwraps in the macOS backend panic only on a lock an earlier
panic poisoned; `HotKey::new` shifts a `u32` left by 16
(`src/hotkey.rs:131`), which drops high bits rather than panicking; and
integers convert through magnus, which raises `RangeError` outside a
`u32`. The panics the gem refuses first are Rust's: the `Duration`
and `Instant` conversions of "Timeouts and deadlines".

## Values

### HotKey

global-hotkey's `HotKey` has four public fields (`src/hotkey.rs:52-62`),
so a Rust struct literal can set any `id`. Ruby's counterpart is a
`Data.define(:mods, :key, :repeat, :id)`, in the crate's field order, and
`HotKey.new` takes both of Rust's ways to make one. With an `id`,
positional or keyword as Data's constructor takes it, it is the struct
literal, and it keeps every field as given. Without one, it is
`HotKey::new_with_repeat(mods, key, repeat)` (`src/hotkey.rs:118-134`),
which `HotKey::new(mods, key)` calls with `false` (`:106-108`): it turns
the deprecated `SUPER` into `META` and computes the id,
`mods.bits() << 16 | key as u32`. Fields given both positionally and by
keyword raise `ArgumentError`, and so does a call with fewer than two
positional arguments and no keyword, as `HotKey::new` takes two and Rust
refuses a call with the wrong count, or with more than four. Ruby's own
arity check cannot say that: the two forms of `new` have different
arities, so `new(...)` passes its arguments to a private `construct`
that counts them. Each path checks its fields: `mods` is a `Modifiers`
(or `nil` without an `id`), `key` a `Code`, `repeat` `true` or `false`,
and `id` a `u32`, and anything else raises `TypeError` or `RangeError`,
as a Rust literal of the wrong types would not compile. An `id` is an
`Integer` or the call raises: magnus's `u32` conversion would cut a
`Float` to an `Integer`, and take anything that answers `to_int`, where
a Rust literal takes no number of another type, so `GlobalHotkey.u32`
checks the class before it reaches the conversion, and `Modifiers`'s
bits take the same check. `repeat` gets the same treatment: magnus's
`bool` conversion takes any Ruby value by its truthiness, where a Rust
literal takes only a `bool`, so `construct` and `literal` check for
`true` or `false` first, and the message is Ruby's wording of a wrong
argument type, `wrong argument type Integer (expected true or false)`.

`repeat` is the constructor's third positional argument, where the
struct literal's field order puts it, and the literal's `id` is the
fourth. Three other layouts were weighed and left. Keeping `id` third
and adding `repeat` as a fourth positional argument would have made
`new` disagree with `Data`'s own member order, which `to_h`,
`deconstruct`, and `inspect` follow, and with the struct literal Rust
writes. Making `repeat` keyword-only would have kept the old positional
form working, and left the member out of the positional forms of a
`Data` class. Dropping the positional `id` would have broken more for
no gain. The gem is below 1.0.0 with no users, so the layout that has
one order everywhere won, and the CHANGELOG marks the change breaking.
A `repeat` left out, positionally or by keyword, is `false`, as
`HotKey::new` makes it, where the literal would need it written, the
same latitude the gem already gives `id`.

`HotKey.new_with_repeat(mods, key, repeat)` is a class method that makes
a value, so it answers an instance of its receiver, as `new` does
(`translation.md`'s row for that case): it passes its arguments to
`construct`, and a subclass's call builds a subclass instance.

The override is `HotKey.new` itself, not `initialize`, since Steep
mis-checks an `initialize` override on a Data class, and it builds the
value through Data's `initialize` (`literal`). `with` is Rust's struct
update syntax, which the compiler type-checks, so the gem overrides Data's
`with` to check each field as the literal path does: a wrong one raises
`TypeError`, and an id outside a `u32` `RangeError`, in `with`, not at the
next method that reaches global-hotkey. Data's `with` does the rest
(unknown keywords and positional arguments raise `ArgumentError`, and no
field answers the receiver), and the override checks the copy it answers
through the same `literal` as `new`. Every method that reaches
global-hotkey still checks the fields again (`GlobalHotkey.parts`).

`HotKey` is `Copy`, so `into_string` leaves it usable, as in Rust. Its
copies are Data's: `dup` and `clone` answer an equal, frozen, shareable
object that is not the receiver, and `clone(freeze: false)` answers a
frozen one, where the translation table's row for a `Copy` value answers
the value itself and raises. ferro-time's `Data.define` classes leave
Data's copies as they are too, and so does `GlobalHotKeyEvent`.

### A field and a method of one name

`HotKey` has a public field `id` and a method `HotKey::id(&self)`
(`src/hotkey.rs:60-61`, `:135-139`), and `GlobalHotKeyEvent` has public
fields `id` and `state` and methods of those names (`src/lib.rs:77-80`,
`:91-100`). In each pair both take no argument, which Ruby cannot hold
under one name. The translation table's row for that case applies as
written: the field keeps the name on the instance (`hotkey.id`,
`event.state`), and the method is a class method that takes the receiver,
as Rust's fully qualified call spells it: `HotKey.id(hotkey)`,
`GlobalHotKeyEvent.id(event)`, and `GlobalHotKeyEvent.state(event)`. A
class method that answers what the instance reader answers looks
redundant, and here it is: each method only reads its field, and both
values are frozen, so the two never differ. The table makes no exception
for a method that only reads its field, and a method the crate has stays
bound. Each class method raises `TypeError` for an argument of another
class, as every method of the gem that takes a value of its types does.

### Equality

Each `Data.define` class and each custom `==`, `eql?`, or `hash` in
`lib/` follows the derives of global-hotkey 0.11.0, keyboard-types
0.8.3, and bitflags 2.13.2. `HotKey` writes `PartialEq`, `Eq`, and
`Hash` by hand over `mods`, `key`, and `id`, and leaves `repeat` out
(`src/hotkey.rs:64-80`; it derives only `Debug` and `Clone`, `Copy`, `:51`).
Data's three methods compare every member, so `HotKey` defines `==`,
`eql?`, and `hash` over those three, and `Data`'s are not the crate's.
`==` and `eql?` are `false` for an object of another class, a subclass
included, as Data's are and as Rust's `PartialEq` for one type is, and
`hash` includes the class, so equal hotkeys of one class hash alike and a
subclass's do not match its parent's. `eql?` asks `eql?` of each field,
as Data's does.
`Code` and `Modifiers` derive all of them (keyboard-types
`src/code.rs:22`, `src/modifiers.rs:13`), and `Modifiers` defines `eql?`
and `hash` by its bits. `GlobalHotKeyEvent` and `HotKeyState` derive
`PartialEq`, `Eq`, `Ord`, and no `Hash` (`src/lib.rs:63`, `:74`), so the
event, a `Data` class, includes `HashByIdentity` (`internal/identity.rb`), which
gives `eql?` and `hash` back to Ruby's identity, and the state's
constants have none of their own. bitflags derives only `Debug` for
`Flag` (`src/traits.rs:13`), so `Modifiers::Flag` includes `ByIdentity`,
which gives all three back. The receive errors, which derive `PartialEq`
and `Eq` and no `Hash`, are in "Classes and messages".

### Code

keyboard-types' `Code` has 216 variants, three of them deprecated
(keyboard-types `src/code.rs:13-489`). Each is a frozen constant of
`Hotkey::Code`, the only instances, with `new` private.
`tasks/keyboard_types_codes.rb` (`rake codes:global_hotkey`) generates
`lib/ferro/global_hotkey/hotkey/code.rb` and its signatures,
`sig/ferro/global_hotkey/hotkey/code.rbs`, from the `src/code.rs` that
the gem's `Cargo.lock` pins, each constant's declaration with its rustdoc
as Markdown, and a tooling test
(`test/tasks/test_keyboard_types_codes.rb`) fails when either committed
file is not what the generator writes. Run the task when the
lock moves keyboard-types. Only the constants and their docs sit inside
the keyboard-types snippet; the class's prose and methods are Ferro's.

A code's order is its discriminant, which `to_i` answers and `<=>`
compares, as keyboard-types derives `Ord`. global-hotkey puts it in the
low bits of every id (`src/hotkey.rs:131`), and a test checks `to_i`
against `HotKey::new(None, code).id` for all 216 codes. A Marshal dump
holds a code's name and loads as the same constant, so a copy from a
child process keeps its identity, order, and hash.

`Code` is `Copy` (keyboard-types `src/code.rs:22`), so `dup` and `clone`
answer the code itself, and `clone(freeze: false)` raises
`ArgumentError`, as the translation table has it. Without them,
`Object#dup` makes a second, unfrozen object that is not the constant and
is no key of a Hash the constant is a key of. The generator writes both
methods.

### HotKeyState and GlobalHotKeyEvent

`HotKeyState::Pressed` and `Released` are frozen constants of a class
with `new` private, `Comparable` in declaration order as global-hotkey
derives `Ord` (`src/lib.rs:63-71`), with `to_i` for the fieldless
enum's integer value and the same Marshal round trip as `Code`.
`HotKeyState` is `Copy` (`src/lib.rs:63`), so it answers `dup` and
`clone` as `Code` does.
`GlobalHotKeyEvent` is a `Data.define(:id, :state)`, ordered by `id`
then `state` (`src/lib.rs:73-81`). Its two fields are public in Rust, so a
literal of other types does not compile, and `new` and `with` check them
as `HotKey.new` checks its own: `state` a `HotKeyState` and `id` an
`Integer`, else `TypeError`, and an `id` outside a `u32` `RangeError`. The
override is `new`, not `initialize`, for the reason `HotKey`'s is.

### Modifiers

keyboard-types' `Modifiers` is a bitflags type over a `u32`
(keyboard-types `src/modifiers.rs:8-33`). Ruby's is a frozen value
holding `bits`, with a constant per flag; a test checks the constants
against bitflags' flag table. bitflags' methods keep their names and
meanings (bitflags 2.13.2 `src/public.rs`, `src/traits.rs`):
`from_bits` answers `nil` when a bit is unknown, `from_bits_truncate`
drops unknown bits, `from_bits_retain` keeps them, `complement`
truncates, and `difference` is `self & !other`. Rust's operators are
Ruby's `|`, `&`, `^`, and `-`, and `Not` is `~`, Ruby's bitwise
complement, since Ruby's `!` answers true or false. `eql?` and `hash`
go by bits, so equal values are one Hash key.

`Modifiers` is `Copy` (keyboard-types `src/modifiers.rs:13`), so `dup`
and `clone` answer the value itself, and `clone(freeze: false)` raises
`ArgumentError`, as for `Code`. Changing one in place in Rust changes only
that variable. A Ruby value is shared by reference, so a mutating method
would change every holder, and Ruby's value is frozen instead. The
methods that take `&mut self` (`insert`, `remove`, `toggle`, `set`, and
the `Flags` trait's `truncate` and `clear`) are translated to the
operators and constructors that answer the same result as a new value:
`|`, `-`, `^`, `from_bits_truncate`, and `empty`. The `*Assign`
operators need nothing: Ruby rewrites `mods |= SHIFT` to
`mods = mods | SHIFT`, which is what Rust's does to a `Copy` value.
`Extend` takes `&mut self` too, so it is `mods | Modifiers.from_iter(list)`.
`FromIterator` takes no receiver and answers a new value, so Ruby matches
it as a class method, `Modifiers.from_iter`, as the gem binds crossbeam's
`From` impls as `from` on the receive errors. It takes anything that answers `each`, as Rust's takes
any `IntoIterator`, a `Modifiers` included. The `Binary`, `Octal`,
`LowerHex`, and `UpperHex` formatters are `bits.to_s(2)`, `to_s(8)`, and
`to_s(16)`, since an Integer formats itself.

bitflags' `Flags` trait reaches a Rust caller only with bitflags in
scope, and the gem binds its items all the same. `Modifiers::FLAGS` is
`Flags::FLAGS`, a frozen Array of `Modifiers::Flag` values in declaration
order (bitflags `src/traits.rs:13-62`, `:134`), with `known_bits`,
`unknown_bits`, `contains_unknown_bits`, `all_named`,
`Modifiers.iter_defined_names`, and `Modifiers#iter_equal_names`
(bitflags `src/traits.rs:243-255`, `src/iter.rs:153-214`). Those are
written in Ruby over `FLAGS`, and tests compare them with Rust's through
the same table. `iter`, `iter_names`, `iter_defined_names`, and
`iter_equal_names` answer bitflags' `Iter`, `IterNames`, `IterDefinedNames`,
and `IterEqualNames`, each an `Enumerator` subclass of that name under
`Modifiers`; `each` is `IntoIterator`, without a block answering `iter`'s
Enumerator. bitflags derives neither `Copy` nor `Clone` for any of them
(`src/iter.rs:13-16`, `:67-72`, `:153-156`, `:187-190`), so `dup` and
`clone` of each raise `TypeError`, as the translation table's row for a
type with neither has it, and the three with no inherent method and no
`Debug` are subclasses that add nothing for that reason alone.
`Modifiers` does not include `Enumerable`, for the receiver's reason.

bitflags' `IterNames` has an inherent method, `remaining`, the bits it
has not yielded yet (bitflags `src/iter.rs:97-104`), so `iter_names`
answers `Modifiers::IterNames`, an `Enumerator` subclass, for the
receiver's iterators' reason, whose generator ports `IterNames::next`
(`src/iter.rs:107-138`) and updates `remaining` before it yields each
pair. A walk with `each` or `next` leaves it where Rust's would be after
the same steps; a second walk starts again from the whole value, as a
new Rust iterator would. `iter` walks an `IterNames` and then yields its
`remaining`, as bitflags' `Iter` wraps one (`src/iter.rs:7-59`).
Neither `Iter` nor `IterNames` has a `Debug`, so neither has `debug`.

`Flag` has two private fields and one constructor, `Flag::new(name:
&'static str, value: B)` (bitflags `src/traits.rs:14-28`), with a getter
for each field, and Rust's type checker takes no other types. It is a
`Data.define(:name, :value)` all the same, as `HotKey` and
`GlobalHotKeyEvent` are, so that keyword construction, `to_h`, and
`with` work on the values of this gem alike; Rust code cannot use those
on a `Flag`, which is the cost of the choice, and `ByIdentity`
("Equality") keeps the equality bitflags does not give it. A `Data` class checks no
field, so `Flag.new` and `with` check them as `HotKey.new` checks its
fields (`TypeError` for a `name` that is not a `String` or a `value` that
is not a `Modifiers`), and raise where the wrong field is given, not at
the next call that reads it, as a Rust call of other types would not
compile. The name is frozen, as a `&'static str` is constant: `new`
builds the value, checks it, and builds it again from a frozen copy of
the name when the one given was not frozen, so the caller's String stays
as it was. `with` builds its copy through `new` for the same checks. The
override is `new`, not `initialize`, for the reason `HotKey`'s is.

### Deprecated items

keyboard-types deprecates `Code::Hyper`, `Super`, and `Turbo` and
`Modifiers::HYPER` and `SUPER` (keyboard-types `src/code.rs:342-347`,
`src/modifiers.rs:28-31`). They are bound, as the translation table's
row for a deprecated item has it, and marked with `deprecate_constant`,
so naming one warns when `Warning[:deprecated]` is on. Their RDoc
shows each one with its deprecation and the warning Ruby gives, which the
code generator writes for the three codes.
global-hotkey's parser answers the deprecated codes for `"HYPER"`,
`"SUPER"`, and `"TURBO"` (`src/hotkey.rs:406-408`), and Tauri's
global-shortcut plugin re-exports `Code` and `Modifiers` whole. Code
inside the gem never refers to a deprecated constant, so parsing
`"Super"` does not warn.

### Debug and inspect

`HotKey#debug` shows `repeat` between `key` and `id`, as the derived `Debug`
does (`src/hotkey.rs:51`), and so do the messages of the two errors that
hold a hotkey, which print it with `{:?}`.

Every bound type that derives or implements `Debug` has a `debug` method
whose text Rust formats from a value it rebuilds, and `inspect` stays
Ruby's, as the translation table has it: `Code`, `HotKeyState`,
`GlobalHotKeyEvent`, `HotKey`, `Modifiers`, `Modifiers::Flag`, the
receiver (`Receiver { .. }`, crossbeam-channel
`src/channel.rs:1189-1193`), its three iterators (`Iter { .. }`,
`TryIter { .. }`, `IntoIter { .. }`, `src/channel.rs:1255-1259`,
`:1305-1309`, `:1353-1357`), each error variant,
`UnrecognizedCodeError`, and crossbeam's receive errors.

bitflags' `Flag::new` takes a `&'static str`, which a name from Ruby is
not, so `flag_debug` writes the derive's `debug_struct` calls itself. A
Rust test compares it with `format!("{flag:?}")` for every flag of the
real table, and reading that table needs bitflags' `Flags` trait in
scope, which neither keyboard-types nor global-hotkey re-exports. So
bitflags `=2.13.2`, the version keyboard-types locks, is a
dev-dependency, for that test alone.

An error built by hand without a valid field has no Rust value, so its
`debug` raises `TypeError`.

## Ractors

The extension marks itself Ractor-safe with `rb_ext_ractor_safe(true)`,
and the `SAFETY` comment on that block in
`ext/ferro_global_hotkey/src/lib.rs` gives the reasons from Ruby's
`extension.rdoc`: the extension keeps no Ruby value in a static besides
magnus's class lookups; its statics are crossbeam channels,
global-hotkey's and the extension's, and an atomic flag, all `Sync`;
global-hotkey's manager takes `&self` and uses a `Mutex` (macOS), a
channel (Linux), or Win32 calls that fail off the window's thread
(Windows); and the unblocking function, which may run on another
Ractor's thread, touches only the wait's cancel channel, or on macOS the
wait's flag, or on Linux the wait's flag, mutex, and condition variable.

`Init_` resolves magnus's lazy class lookup for the one wrapped type,
`Native::Manager`, on the main Ractor, so that Ractors which each make their
first manager at once never race for it ([ferro-arboard's
design](../../../arboard/docs/contributors/design.md), "Ractors", has the hang). The test helper's
`ClassLookups.watch` fails a test in which magnus looks a class up, so a
wrapped type added later without the line fails the suite that wraps it.

`HotKey`, `Modifiers`, `Code`, `HotKeyState`, `GlobalHotKeyEvent`, and
the receiver are frozen and shareable, so another Ractor receives the
object itself. `HotKeyState` and `Code` answer `_dump` and `_load` for
Marshal alone, to load a constant as the same object. Their constants are
their only instances, and no copy of one could differ from it.

What a manager does when sent follows from whether global-hotkey's type
is `Send` and `Sync` on the platform, which differs:

| Platform | The crate's manager | A frozen one | An unfrozen one |
|---|---|---|---|
| Linux | `Send` and `Sync`, since it holds a crossbeam `Sender` (`x11/mod.rs:26-28`) | shareable; another Ractor gets the object itself | refused |
| macOS | `Send` and `Sync`, by the crate's `unsafe impl`s (`macos/mod.rs:47-48`) | shareable; another Ractor gets the object itself | refused |
| Windows | neither: it holds an `HWND`, a raw pointer (`windows/mod.rs:25-27`; `HWND` is `*mut c_void` in windows-sys 0.59) | none exists: `Ractor.make_shareable` raises `Ractor::Error` | refused |

The manager is not `Clone` (`src/lib.rs:135-137`), so no Rust caller can
copy one, and the gem gives it no Marshal hooks, as the translation
table's row for a `Send` value without `Clone` has it: Ruby 4.0 refuses
to copy an unfrozen one with `TypeError`, since `Native::Manager` has no
allocator, and Ruby 4.1 with `Ractor::Error`. Ruby moves no typed
object, so a move, which Rust's `Send` allows on Linux and macOS, raises
too, a limit of Ruby's that the gem cannot lift. A frozen one that Ruby
can share is not copied. `Native::Manager` is declared `frozen_shareable`
to Ruby on Linux and macOS, where `manager.rs` asserts `Sync` when
compiling, so a crate release that took `Sync` away fails the build, and
it is not declared so on Windows, where Ruby then refuses to make a manager
shareable and the translation table's row for a value that is not `Send`
applies.

Sharing a manager between Ractors on macOS would let two calls reach
Carbon at once, so the gem serializes them with a lock the crate lacks
("Carbon's lock").

Since no copy can exist, `GlobalHotKeyManager#dup` and `#clone` raise
`TypeError`, worded as Ruby words it for a class with no allocator, as
ferro-arboard's `Clipboard` and ferro-rfd's `Future` do. Without that,
`Object#dup` would answer a second Ruby manager holding the same
`Native::Manager`, two managers over one of global-hotkey's, which no
Rust caller can make.

On Windows the Ractor tests run in a child Ruby, for Ruby 4.0.9's
scheduler bug that [ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ruby 4.0's Ractor
barrier on Windows", traces.

## Builds and dependencies

The extension depends on global-hotkey `=0.11.0` with no features;
crossbeam-channel `0.5`, the channel crate global-hotkey already uses,
for the wait's `Select` and cancel channel and for the handler's
channel; magnus 0.9.4, with its `rb-sys` feature for `protect`; and
rb-sys 0.9.130. bitflags is a dev-dependency ("Debug and inspect").
global-hotkey 0.11.0's macOS backend adds block2 0.6 and objc2-foundation
0.3 for its repeat timer (`src/platform_impl/macos/mod.rs:463-492`), which
the lock resolves to block2 0.6.2 and the objc2-foundation 0.3.2 the
backend already had; the gem adds no dependency of its own for them.

The gem carries magnus 0.9.4 in `vendor/magnus_global_hotkey`, patched
to pass and read Ruby 4.1's lengths at their width on Windows, and `extconf.rb`
keeps rb_sys's Makefile from passing, on Windows, environment variables
whose names differ only in case. Every Ferro gem carries the same
change, for the reasons in [`repository.md`](../../../../docs/contributors/design/repository.md),
"Builds", and the comments in `Cargo.toml` and `extconf.rb` say when
each goes.

With the workspace's release profile, Cargo keeps symbols and leaves out
debug information, so a backtrace from an installed gem lists Ferro's and
global-hotkey's functions.

### Test hooks

The handler tests need a probe inside the native layer, and
global-hotkey has no such method, so the hooks exist only in the
repository's build, the design the `bind-crate` skill ("Test hooks")
gives every gem. The extension declares an empty Cargo feature,
`test-hooks`, and gates the hooks behind
`#[cfg(feature = "test-hooks")]` as private singleton methods of
`Native`, so `rbs:parity`, which checks public methods, and the shipped
signatures never see them. `extconf.rb` adds the feature when mkmf's
`enable_config("test-hooks", false)` is true, that is, when given
`--enable-test-hooks`. rb_sys 0.9.130 passes `--features` only when its
list is not empty (`cargo_builder.rb:77`), so the Make variable alone
cannot add one. `tasks/ferro_gems.rb` gives the gem `test_hooks: true`,
so the compile tasks pass the option through rake-compiler's
`config_options`, Clippy runs with and without the feature, and the Rust
tests run with it.

RubyGems passes the option only when the person installing the gem
gives it, which only the repository's build does, so an installed gem
lacks the hooks. A build with the hooks defines
`Native::TEST_HOOKS`. The packaging check compiles the extension again
from the unpacked package with no options, as RubyGems does, and the
gem's smoke script aborts if `TEST_HOOKS` is defined.

The hooks are `handler_forward(id, state)`, which hands an event to the
very function the installed handler calls, and `handler_pending`, the
length of the handler's channel. With them the handler-thread tests run
on every platform without a key press, through the real native wait, and
prove that a handler that ended drops later events rather than piling
them up (`test/test_event.rb`).

On macOS the hooks also include `carbon_probe`, which answers how many
calls entered Carbon's lock since `carbon_probe_reset` and the most that
were inside it at once. Each call stays inside the lock for a millisecond
in a build with the hooks, so a second caller that the lock failed to
stop arrives before the first leaves (`carbon.rs`,
`test/desktop/test_manager.rb`). `carbon_hold(seconds)` holds the lock in a
call that waits for it, as a manager's does, so that a test can fork while
it is held ("Forking on macOS").

## Tests

Registering a hotkey takes it from every other program while it is
registered, so the tests that register one use combinations nobody uses,
Control, Alt (Option), Shift, and Meta (Command, Windows) with F17, F18,
F19, or F24, and always unregister them. A manager registers with the
session on macOS and Windows, so only the desktop tests, in
`test/desktop/`, make one in the test process. global-hotkey's handler is
set once per process, so the tests that deliver events run in child
processes (`test_helper.rb`, `in_child`).

On Linux every test that talks to X runs against a private Xvfb server
the suite starts with `-displayfd`, never the desktop's display, so
synthesized keys and keymap changes reach nothing of the user's. Xvfb's
default keymap stops at F12, so the suite maps F17 to F19 and F24 to
spare keycodes, and it starts the server with `-noreset`, since an X
server that resets when its last client leaves forgets the mapping. The
server needs Xvfb and xmodmap; only the tests that press keys need
xdotool as well (`require_x_server(press: true)`), so without xdotool
the manager tests still run and only the event tests skip, naming it.
Two tests of repeat hold a key down through XTEST, with one `xdotool`
command that presses it, sleeps, and releases it, so the server sees one
key held and repeats it (`test/test_linux_events.rb`). global-hotkey asks
the server for detectable auto-repeat (`x11/mod.rs:240-251`), so a repeat
arrives as another `KeyPress` with no `KeyRelease` before it, and its
thread sends a `Pressed` for it only when the hotkey's `repeat` is true
(`x11/mod.rs:261-294`). The private Xvfb server repeats a held key after
660 ms (`xset q` reports a delay of 660 and a rate of 25), and a probe
measured one repeat every 50 ms after that: a 1.5 s hold gave 23 `Pressed`
events, the first repeat at 0.70 s, and one `Released`. The tests hold
for 1.5 s, which leaves 0.84 s beyond the delay for a loaded machine to
schedule the server, and they leave the server's repeat settings alone,
since every test shares the server. A repeating hotkey sends more than
one `Pressed` and then exactly one `Released`, last. A hotkey that does
not repeat sends one of each, though the server repeats the key all the
same. Each test fails when the native layer rebuilds the `HotKey` with the
other `repeat`. Both grab Control, Alt, Shift, and F19, a combination no
other Linux test grabs.
The GVL test for Linux manager calls stops the private server with
`SIGSTOP`, so a `register` waits for it, and resumes it from a second
thread; it resumes the server again in an `ensure`. The tests of
interrupts do the same, and also fork a child, which has no X11 thread to
answer (`test/test_linux_interrupt.rb`).

On Windows a child registers its hotkey on its main thread, presses it
with `SendInput`, and pumps its message queue through Fiddle
(`test/desktop/test_windows_events.rb`). The test skips when `SendInput`
injects fewer inputs than it was given, which means no interactive
desktop, and when it injects them all but no `WM_HOTKEY` arrives within
ten seconds, since no event at all says more about the runner's desktop
than about the binding. A press without its release fails. A skip there
is not a pass.

On a private desktop, posted messages arrive but `SendInput` fails, so
the other Windows tests need no key press. They post
`WM_HOTKEY` to the manager's hidden window, which they find by the class
name `global_hotkey_app` (`windows/mod.rs:37`), and dispatch it from the
message loop of the thread that made the manager. The crate's window
procedure sends the press, and its release timer sends the release,
which comes at once because `GetAsyncKeyState` reports F24 up
(`windows/mod.rs:161-227`). The manager tests
(`test/desktop/test_windows_manager.rb`) ask Win32 whether a window still
holds a hotkey by calling `RegisterHotKey` with no window, which Windows
refuses with error 1409 while another window holds the same key and
modifiers. A fiber makes the manager the collector frees, since a
manager made in the main body can stay reachable from a stale stack slot,
and a `WeakMap` shows the collector freed it.

On macOS the delivery tests start where the event is already Carbon's.
A key posted with `CGEventPost` did not fire a hotkey on GitHub's macOS
26 runners, though the process there may post events, and Apple
documents no rule for when a posted key reaches the table
`RegisterEventHotKey` fills (`CGEvent.h`, `CGEventTypes.h`; the macOS 27
SDK's HIToolbox headers declare none of the hot key functions). So a
child builds the `kEventClassKeyboard` event that global-hotkey's
handler reads (`macos/mod.rs:332-386`, codes from `macos/ffi.rs:63-81`)
with `CreateEvent` and `SetEventParameter`, through Fiddle, and
dispatches it with `SendEventToEventTarget`. The crate's handler and the
gem's receiver and handler paths run for real, synchronously, with no
permission. The dispatch's status is part of each assertion: `noErr`
when a handler took the event, and `eventNotHandledErr` (-9874) in the
test that makes no manager and in the one that dispatches an id nobody
registered. global-hotkey 0.11.0's handler answers only the id of a hotkey
the manager holds, and skips a press while the hotkey is already pressed
(`macos/mod.rs:365-372`), so the tests register their hotkey first. The
repeat tests register a second, repeating hotkey, press it, and run the
main thread's run loop through CoreFoundation's `CFRunLoopRunInMode` in
short slices: with the loop running the press repeats, a release ends the
repeats, and with the loop not running the press is the only event, which
is the condition the RDoc names. A freed manager's drop shows the same
way: after the collector frees a manager and the next call into the gem
drops it, its hotkey's events go unhandled, where the stale handler
would have answered them, and another manager can register the hotkey.
These tests, like the other desktop
tests, run only under the gate. `handler_forward` is the other way in, but
it skips the crate's handler and `send`, which the Carbon event runs.

No test covers what needs a person or a permission:

- a held key's repeats on Windows (`windows/mod.rs:82`), which need the
  system's own key repeat: the Windows tests post one press, and the
  registration's `MOD_NOREPEAT` is the crate's;
- the macOS media-key swallow (`macos/mod.rs:441-444`), which needs the
  event tap and so the Input Monitoring permission;
- the window server's match of a pressed key against a registered hot
  key on macOS;
- a media key's event tap once the process has the Accessibility or
  Input Monitoring permission (`macos/mod.rs:218-258`); without it, a
  test checks `FailedToWatchMediaKeyEvent`, skipping where the process
  may watch input, since the tap would then take the session's media
  keys;
- a macOS manager made off the main thread.

To check the first by hand, register Control-Option-Shift-Command-F19 on
the main thread, run Carbon's `RunCurrentEventLoop` there through Fiddle
in short slices, read the receiver with `try_iter` between them, and
press the combination.

## What the gem does not bind

The gem binds every public item of global-hotkey 0.11.0 and defers
nothing. global-hotkey has no `#[doc(hidden)]` item and no `#[deprecated]`
item; its `#[allow(deprecated)]` lines silence keyboard-types'
deprecations ("Deprecated items"). Its three backends sit behind one
private `platform_impl` (`src/platform_impl/mod.rs:5-33`), so it has no
platform-only public item, and the gem has no platform signature file.
Only `CMD_OR_CTRL` (`src/hotkey.rs:33-36`), which is `META` on macOS and
`CONTROL` elsewhere, `CmdOrCtrl` in a parsed hotkey, and the backends'
behavior differ by platform. On a target with none of the three
backends, global-hotkey compiles a private no-op backend whose every
call answers `Ok` (`src/platform_impl/no-op.rs`), and `PLATFORM` reads
`:linux` there, since the extension tells only macOS and Windows apart
(`ext/ferro_global_hotkey/src/lib.rs`, `PLATFORM`).

These have no Ruby counterpart:

| global-hotkey 0.11.0 | Citation | Why |
|---|---|---|
| `Result<T>` | `src/error.rs:27-28` | an alias for a `Result`, which a Ruby method expresses by answering or raising |
| feature `serde`: `Serialize` and `Deserialize` for `HotKey`, `HotKeyState`, `GlobalHotKeyEvent` | `Cargo.toml` `[features]`; `src/hotkey.rs:80-101`, `src/lib.rs:65`, `:75` | dropped ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)): it reaches only Rust's serde, and a Ruby program serializes with Ruby's tools; the text serde writes for a `HotKey` is `HotKey#to_s`, and `HotKey.from_str` reads it |
| feature `tracing` | `Cargo.toml` `[features]`; `x11/mod.rs:34-37` | dropped ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)): it logs only why the X11 thread stopped, to a tracing subscriber a Ruby process never has ("Linux and the X server") |
| `Send` and `Sync` on every type | auto traits | translated: the extension is Ractor-safe, the values are shareable, and a manager is shareable where the crate's is `Sync` ("Ractors") |
| `UnwindSafe` and `RefUnwindSafe` for the receiver | `crossbeam-channel src/channel.rs:739-740` | dropped: unwind safety is a Rust compiler's check on a value that crosses `catch_unwind`, and has no Ruby meaning |

global-hotkey's `GlobalHotKeyEventHandler`, its two statics, and
`GlobalHotKeyEvent::send` are private (`src/lib.rs:85-89`, `:126`), and
are no part of its API. `hotkey` re-exports only `Code` and `Modifiers`
from keyboard-types (`src/hotkey.rs:30`), so the rest of keyboard-types
is no part of global-hotkey's API either.

bitflags' `parser` module holds free functions generic over `Flags`:
`to_writer` and `from_str`, with their `_truncate` and `_strict` forms
(bitflags 2.13.2 `src/parser.rs:42`, `:99`, `:142`, `:155`, `:165`,
`:189`), beside `ParseError`, `WriteHex`, and `ParseHex` (`:227`, `:235`,
`:244`). They are bitflags' functions, not methods global-hotkey or
keyboard-types gives `Modifiers`, and a Rust caller reaches them only by
depending on bitflags and naming `bitflags::parser`, so they are outside
global-hotkey's public API, and the gem leaves them unbound.

bitflags marks three more items `#[doc(hidden)]` that `Modifiers` and its
iterators carry, so they are outside the public API too, as the
translation table has it for a hidden item, and the gem leaves them
unbound:

- `Iter::__private_const_new` and `IterNames::__private_const_new`, which
  bitflags' macro calls to build the iterators in a `const fn` (bitflags
  2.13.2 `src/iter.rs:27-36`, `:85-96`).
- The `BitFlags` trait, which bitflags implements for every `Flags` type
  and re-exports at its root (`src/traits.rs:460-474`,
  `src/lib.rs:296-297`). It is `#[deprecated]` as well, with the note
  "use the `Flags` trait instead", but the table's row for a hidden item
  applies: it binds a deprecated item and leaves a hidden one unbound,
  since the authors tell its users not to call it. `Flags`, the trait it
  points to, is bound ("Modifiers").
