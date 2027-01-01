<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-dirs

ferro-dirs binds dirs 7.0.0, whose whole public API is nineteen
functions that take nothing and return `Option<PathBuf>`. This document
holds what spans the gem's files: why each call keeps the GVL, how a path
becomes a String, and what dirs panics on.
The contract a caller relies on is in `sig/`. Citations are `file:line`
in dirs 7.0.0, or in dirs-sys 0.5.0 where they start with `sys:`.

## The crates

`ext/ferro_dirs` is the extension Ruby loads, a `cdylib` with dirs
compiled into it. No other Ferro gem's program contains dirs, dirs-sys, or
option-ext, and no Rubyist reaches a type of theirs, so the gem has no
shared library ([ADR 008](../../../../docs/contributors/adr/008.md)); a
second gem that uses dirs would be the reason to add one.

The extension runs on the shared libraries of the crates it shares with
other gems: `std`, rb-sys, magnus with bytes below it, and libc, which
dirs-sys calls on Linux and macOS. ferro-dirs requires libc's gem on
Windows too, where dirs-sys doesn't use libc, since a source gem has one
list of dependencies for every system. It builds as each of those gems'
design documents lists for a gem that uses it, ferro-magnus's
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus") and ferro-libc's
([`gems/libc/docs/contributors/design.md`](../../../libc/docs/contributors/design.md),
"A gem that uses ferro-libc") among them. rustc records libc's library in
the extension on macOS alone, since the library holds no code.

windows-sys and windows-link, which dirs-sys uses on Windows, stay in the
extension. Other gems' programs contain other versions of both, which
Cargo builds as other crates. dirs-sys also uses thiserror, through
redox_users, on Redox alone.

`ext/ferro_dirs_core` holds the Rust that calls nothing in Ruby: catching
a panic and deciding what it raises. An extension that links magnus's
shared library can't build a Rust test binary, since that library leaves
Ruby's C API for the process to supply (#554), so the code whose tests are
Rust tests, those that drive dirs's panics among them, is a crate with no
magnus.

## The GVL

Each call keeps the GVL until it answers, though on Linux it can read
`user-dirs.dirs`, and on Linux and macOS it reads the password database
through `getpwuid_r` where `HOME` is unset or empty (`sys:src/lib.rs:33-70`).
The error rule keeps blocking work off the GVL
([`translation.md`](../../../../docs/contributors/design/translation.md),
"The error rule"), and names this gem's reason for keeping it: a call
that reads the process environment keeps the GVL.

dirs reads every variable through `std::env::var_os`, which takes Rust's
lock around `getenv`. Ruby's `ENV[]=` takes Ruby's VM lock around
`setenv` (Ruby v4.0.10 `hash.c:5158`, `:5436-5550`), and not Rust's, and
an extension cannot take the VM lock, which Ruby keeps in internal
headers. Rust's documentation of `set_var` says that every system but
Windows lacks a thread-safe way to read the environment while another
thread changes it (Rust 1.99.1 `library/std/src/env.rs:305-327`). With the
GVL held, no other thread of the caller's Ractor runs Ruby code, so none
can write `ENV` during the call. Ruby's `Dir.home` reads `HOME` the
same way, with the GVL held and no VM lock (`file.c:3862-3865`), and
releases the GVL only around its `getpwnam_r` and `getpwuid_r`
(`process.c:5765`, `:5864`), which dirs calls inside the same function as
its `getenv`, so the gem cannot split a call as Ruby does.

The cost is a lookup that waits on a network password database, such as
LDAP, with every other thread of the Ractor waiting too, where `HOME` is
unset or empty, and a read of a file of a few lines in the configuration folder,
which waits on a network home folder.

On Windows dirs doesn't read the environment (`src/win.rs`), and a
lookup is one call of `SHGetKnownFolderPath`. Releasing the GVL there
alone would be sound, and would take an `unsafe` call of
`rb_thread_call_without_gvl` and a test of it. The gem keeps the GVL
there too, so a call holds it on every system alike; nobody has measured
how long that lookup takes.

## Ractors

The extension is Ractor-safe: dirs keeps nothing between calls, and each
method makes
a new String. Ruby lets any Ractor write `ENV` (checked on Ruby
4.1.0-preview1), and nothing in Ruby orders a write in one Ractor against
a read in another, as nothing does for `Dir.home`. The module's
"Threads and Ractors" section in `sig/` tells callers, and the gem cannot
do more: the lock that would order them is Ruby's.

## Paths

On Unix the String holds the `PathBuf`'s bytes in Ruby's filesystem
encoding, as ferro-rfd answers paths and as `Dir.home` answers the
home folder. On Windows, where a path is UTF-16 that may hold a lone surrogate,
three answers were weighed:

- `to_string_lossy`, which writes U+FFFD in its place. It is what
  `Dir.home` does, through `WideCharToMultiByte` with no flags (Ruby
  v4.0.10 `win32/file.c:237-250`, `:264-275`), and what ferro-rfd does.
- The path's WTF-8 bytes in a String marked UTF-8. Ruby's file methods
  convert a UTF-8 String to UTF-16 to call Windows, so such a String
  fails to open the file there either, and it is invalid UTF-8 that a caller's
  `encode` or regular expression raises on.
- `EncodingError`. dirs answers a folder, and Ruby code that joins a file
  name to it and fails to open the file has a better error than a lookup
  that raised.

The first won: it matches what Ruby answers for the home folder, and it
raises nowhere.

## Inputs dirs panics on

magnus turns a panic into Ruby's uncatchable `fatal`, so every call runs
under `catch_unwind`. dirs-sys reads `user-dirs.dirs` on every Unix but
macOS (`sys:src/lib.rs:101-134`) and slices two lines without a check. It
reads the file from the top to the line it uses for the folder, skipping a
line for the folder that has an unquoted value, `"$HOME/"`, or a value
neither under `$HOME/` nor absolute (`sys:src/xdg_user_dirs.rs:26-88`). So
a line raises when the crate reads it: before the line it uses, anywhere in
the file where no line qualifies, and never after the used line:

| Line | Where Rust panics | Ruby raises |
|---|---|---|
| a name of exactly `XDG_DIR`, in any line the crate reads | `&key[4..key.len()-4]`, `sys:src/xdg_user_dirs.rs:34-35` | `RangeError`, "slice index starts at 4 but ends at 3" |
| a line for the folder with a value of one `"`, after blanks are trimmed, that the crate reads | `&value[1..value.len()-1]`, `sys:src/xdg_user_dirs.rs:52-54` | `RangeError`, "slice index starts at 1 but ends at 0" |

No check before the call can see the line dirs-sys reads: the file is the
user's, its folder depends on `XDG_CONFIG_HOME`, `HOME`, and the password
database, and it can change between a check and the read. So the gem
recognizes the panics by their whole text (`SLICE_PANICS`), as the error rule
allows, and raises `RangeError`, as Ruby's `String#[]=` does for a range
it cannot cut. A Rust test pins the texts against Rust's slicing, and a
Linux-only Rust test and Ruby test drive dirs into each. A Rust release
that rewords them turns the first test red; an installed gem compiled
with such a Rust raises `RuntimeError` for them instead.

Any other panic raises `RuntimeError`, "dirs panicked: ...". dirs has no
error type, and the error rule gives a crate with none no class the gem
defines, so the gem has no `Error`.

### Test hooks

A Ruby test can't reach two cases from outside, so each has a hook, a
private singleton method of `Native` gated by the `test-hooks` feature,
which [global-hotkey's design
document](../../../global_hotkey/docs/contributors/design.md), "Test
hooks", traces through `Cargo.toml`, `extconf.rb`, and `tasks/ferro_gems.rb`.
The smoke script of the package check fails the package when
`Native::TEST_HOOKS` is defined.

- `panic_in_dirs` is a call of `located` that panics where dirs's
  functions run, with a text `SLICE_PANICS` doesn't hold. No input
  reachable from Ruby makes dirs panic that way, so without it no test
  reaches the catch-all.
- `path_from_utf16`, on Windows, takes UTF-16 code units and answers the
  String `path_to_ruby` makes of that path. Windows allows a lone
  surrogate in a path, and no Known Folder of a test machine holds one.
  It is the one place the extension converts a Ruby value into Rust,
  which magnus's `RArray::to_vec` does with no feature of magnus's.

## Dependencies

The extension depends on dirs `=7.0.0`, and on the library crates of
ferro-magnus, ferro-rb_sys, and ferro-libc: magnus 0.10.0, rb-sys 0.9.130,
for `rb_ext_ractor_safe`, which magnus does not wrap, and libc 0.2.192.
dirs depends on dirs-sys 0.5.0, and dirs-sys on option-ext 0.2.0, whose
license is MPL-2.0, on libc on Unix, and on windows-sys on Windows. Cargo
resolves dirs-sys's `windows-sys = ">= 0.59.0"` to 0.101.0.

### Cargo features

dirs 7.0.0 and dirs-sys 0.5.0 declare no features, so the gem has none
to build in, drop, or offer.

## What the gem does not bind

The gem binds all nineteen of dirs's public functions, and defers
nothing. These items are outside dirs's public API:

| dirs 7.0.0 | Citation | Why |
|---|---|---|
| the functions of the private modules `lin`, `mac`, `win`, and `wasm` | `src/lib.rs:18-44` | `pub` in modules dirs does not export; each public function calls the one for its target |
| dirs-sys's functions | `sys:src/lib.rs` | a dependency dirs does not re-export |

Every public item of dirs exists on every platform. Its private `wasm` module answers
`None` for every function on `wasm32`, where no Ruby extension is built.
