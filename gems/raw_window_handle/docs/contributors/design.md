<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-raw_window_handle

ferro-raw_window_handle binds raw-window-handle 0.6.2, the crate through
which Rust's windowing crates tell other crates which window is theirs, so
that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #596).
[`repository.md`](../../../../docs/contributors/design/repository.md),
"Window handles between gems", says what a handle does between two gems.
This document holds what spans the gem's files: its crates, how a handle
crosses between Ruby and Rust and why it holds numbers, how a macOS window
is looked up, and what another gem's build has to match. Citations are to
raw-window-handle 0.6.2 unless they give another crate.

## Three crates

`ext/ferro_raw_window_handle_dylib` is a Rust `dylib` that depends on
raw-window-handle from crates.io, re-exports it, and holds the conversions
between its handles and Ruby's. `ext/ferro_raw_window_handle` is the
extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design
document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_raw_window_handle_core` holds the Rust that calls
nothing in Ruby, so that its tests are Rust tests: a library that links
magnus's can't build a test binary (#554). The library links the core, and
rustc has the extension take it from there.

The library runs on the shared libraries of `std`, rb-sys, and magnus, with
bytes below magnus. On macOS the core asks AppKit for windows through objc2,
and reaches the main thread through dispatch2, so there it also runs on the
libraries of those two and of block2, libc, and bitflags, which dispatch2
uses. The five have no extension on a system whose Ferro gems don't use
their crates, and the gem requires them on every system all the same
([`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use").

raw-window-handle's code is constructors and derived traits. The
extension calls the library's conversions, which are compiled into it alone,
so the linker records the library on every system.

## Numbers, and the lookup

A Ruby handle is a frozen `Data` of Integers, which anyone can write, and
which outlives the window it stands for. raw-window-handle draws a line that
fits this: nothing guarantees the pointers of a `RawWindowHandle`, and those of
a `WindowHandle` are good for as long as it is borrowed
(`src/borrowed.rs:202-252`). So a handle from Ruby is raw, and only a lookup
gives Rust something to borrow from:

- `WindowNumbers` and `DisplayNumbers` (`numbers.rs`) hold a handle's fields
  as numbers. They can cross to another thread, which a raw handle can't.
  `raw` answers the crate's raw handle, for a crate that doesn't follow its
  pointers.
- `look_up` (`held.rs`) answers a `HeldWindow` or a `HeldDisplay`, which has
  the crate's `HasWindowHandle` or `HasDisplayHandle`. It looks an AppKit
  window up, takes a handle with no pointer in it as it is, and refuses any
  other, since nothing can say whether a number is a live object's address.

A gem whose crate takes a borrowed handle can therefore give it an unchecked
pointer only by writing `unsafe`, whose `SAFETY` comment has to say why the
crate doesn't follow it. A way to look another kind of pointer up would go in
`look_up`, and no gem's code would change.

Other ways lost:

- **An address that each gem trusts,** the shape of the crate's fields. Any
  wrong Integer is then followed.
- **A wrapped Rust value inside each Ruby handle,** and no number. A
  project's own handle classes, which hold only numbers, would need a second
  path into every gem, and a copy made by `with` or `Marshal` would lose the
  window.
- **A table of the windows that Ferro's gems have open,** in the library,
  which would look a Wayland surface up. No Ferro gem opens a window, and
  such a table would say that a window is open at the moment of the lookup,
  where a crate needs it for as long as it uses the handle.

### How a handle crosses

`RubyValue` (`values.rs`) gives the numbers `from_ruby` and `into_ruby`, as
ferro-global_hotkey's library gives its crate's values
([`gems/global_hotkey/docs/contributors/design.md`](../../../global_hotkey/docs/contributors/design.md),
"Plain Ruby objects"). `from_ruby` takes a `WindowHandle`, a
`RawWindowHandle`, or one of the handle classes. It knows the last by the
name of the class or of its nearest ancestor, without the namespace, so a
project's own class with the name and the fields of the crate's struct works
in every gem with no dependency on this one. The kind can't come from the
fields alone, since Xlib's and XCB's windows both have `window` and
`visual_id`. Safety doesn't rest on the class: whatever class a number comes
from, it is only a number until it is looked up.

A class that lacks a field raises `NoMethodError` as the field is read. One
name needs a check for that: every object has Ruby's `Kernel#display`, which
prints the object and answers `nil`, a display's pointer not given. So the
library refuses to call a `display` that is written in C and takes a port,
which is Kernel's or a copy of it, such as the one `Delegator` carries.

The two tables in `numbers.rs` list each struct with its fields and their
types, and a macro makes each conversion from them, so that an audit reads
one line against each struct of the crate's.

## AppKit windows by number

raw-window-handle's `AppKitWindowHandle` is a pointer to an `NSView`, and no
Ruby value can keep a view alive. AppKit finds a window by its
`windowNumber`, so the Ruby class holds that. `appkit.rs` looks it up as the
handle is used, not as it is made, and keeps the window and its content view
retained until the work with them is done. The lookup, the work, and the
release run in one closure on the main thread (`with_held`), which alone may
use AppKit's windows. A window closed in between has no number any more, and
its handle is refused.

The other way, `window_into_ruby` takes any type with the crate's
`HasWindowHandle` and asks its view for its window's number. A view that isn't
its window's content view is refused: the number would lead back to another
view, and a crate that draws would draw in the wrong place.

`with_held` releases the GVL, since the main thread may be a Ruby thread
that waits for it (`gvl.rs`). Nothing cancels the wait for the main thread,
which AppKit has no way to do.

The lookup sends five messages through objc2's `msg_send!` on `AnyObject`.
objc2-app-kit's typed classes would add four gems to what this one requires,
for the same messages.

## Choices the translation table leaves open

- **The classes of an enum's variants hold their struct,** as the row for a
  tuple variant has it, though a class for each struct could have stood for
  its variant too. `RawWindowHandle::Win32(handle)` reads the same in both
  languages, and the crate's `Debug` texts of the two differ.
- **Every handle is shareable between Ractors.** The crate keeps a handle
  with a pointer from other threads. A Ruby handle holds a number, and the
  thread that a lookup needs is checked there.
- **A handle's class checks its fields as it is made,** in `new` and `with`,
  so that no handle of the gem's holds what the crate's struct can't, as no
  value of the crate's does. The check is the conversion by which a gem reads
  the handle (`internal/checked.rb`), so the fields' types are listed once, in
  `numbers.rs`. A copy that `Marshal` loads, and a handle of a project's own
  class, skip `initialize`, and are checked as a gem reads them. A check in
  Ruby would be a second list of the types.
- **A field is an Integer,** not an object with `to_int`, which magnus's
  conversions would take, and by which a Float would be truncated into another
  window's number.
- **The deprecated `HasRawWindowHandle` and `HasRawDisplayHandle` are
  refinements of `BasicObject`,** by the row of the translation table for an
  extension trait ([`translation.md`](../../../../docs/contributors/design/translation.md),
  "Core Ruby classes"), so that every object with the handle method has the
  trait's after `using`, as every such type has in Rust, and no program that
  only loads the gem sees a method on its objects. `WindowHandle` and
  `DisplayHandle` have the method without `using`.
- **Every call into the crate runs under `catch_unwind`,** its traits'
  methods as a caller implements them among them (`caught`, `error.rs`). The
  crate's constructors and derived traits don't panic, so only a caller's
  method can show it.
- **`with_held` and `caught` raise `RuntimeError` for a panic,** since
  raw-window-handle has no error type for one. A gem that has an error class of its own for its
  crate's panics catches them in the work it gives.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_raw_window_handle_dylib.dylib`, and the extension carries
  an rpath of `@loader_path`.
- Windows: `lib/ferro/raw_window_handle.rb` adds the extension's folder to
  the DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

## raw-window-handle's features

The library is built with `std`, which turns on `alloc`: `cargo tree -e
normal,no-proc-macro` lists both in ferro-tao's program and neither in
ferro-rfd's. Cargo hashes a crate's features into the names of its symbols,
so a gem that uses the library builds raw-window-handle with these, and no
feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
`wasm-bindgen-0-2` is dropped, and with it `wasm-bindgen`, the feature that
Cargo makes of its optional dependency, since both reach only WebAssembly,
where no Ruby extension runs.

## A gem that uses ferro-raw_window_handle

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-raw_window_handle
and without it. Such a gem uses every gem `needs.yml` lists, and does for
each what its design document lists. For raw-window-handle it:

- holds `ferro_raw_window_handle_dylib` and `ferro_raw_window_handle_core`
  at the paths they have here, `ext/ferro_raw_window_handle_dylib` and
  `ext/ferro_raw_window_handle_core`, since Cargo hashes a path into the
  names of their symbols, both copied from the ferro-raw_window_handle it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_raw_window_handle_dylib` and refers to it in its code;
- takes a handle from Ruby with `with_held`, which lends its crate the
  borrowed handle, or, for a crate that needs its own order of steps, with
  `WindowNumbers::from_ruby`, `look_up`, and `where_looked_up`;
- gives Ruby a handle with `window_into_ruby` or `display_into_ruby`;
- locks raw-window-handle at the version this gem's `Cargo.lock` locks, and
  asks it for no feature the library lacks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-raw_window_handle at its exact version, and requires
  `ferro/raw_window_handle` before its extension.

## What the gem does not bind

The gem binds every other public item of raw-window-handle 0.6.2.

| raw-window-handle 0.6.2 | Citation | Why |
|---|---|---|
| `WebCanvasWindowHandle` and `WebOffscreenCanvasWindowHandle`'s `from_wasm_bindgen_0_2` and `as_wasm_bindgen_0_2`, and the features `wasm-bindgen-0-2` and `wasm-bindgen` | `src/web.rs:125-149`, `:194-218` | compiled for WebAssembly alone, where Ruby's extensions don't run |
| `AppKitWindowHandle`'s `ns_view` | `src/appkit.rs:87-91` | translated to `window_number`, since no Ruby value can keep a view alive ("AppKit windows by number") |
| `debug` of an `AppKitWindowHandle` off macOS | `src/appkit.rs:87` | the text shows `ns_view`, and only AppKit leads from a window's number to its view |
| the impls of `HasWindowHandle` and `HasDisplayHandle` for `&H`, `&mut H`, `Box<H>`, `Rc<H>`, and `Arc<H>` | `src/borrowed.rs:38-72`, `:166-200` | translated: a Ruby variable is a reference to the object that has the method |
| `Send` and `Sync` | auto traits | translated ("Choices the translation table leaves open") |
