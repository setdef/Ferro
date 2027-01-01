<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-log

ferro-log binds log, the crate through which Rust libraries log to
whatever logger the program sets, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #604). arboard, rfd,
notify-rust, tao, usage-lib, and crates below them use it. This document
holds what spans its files: what the shared library is, which features it
is built with, how the extension reaches Ruby, how each system's loader
finds the library, and what another gem's build has to match to use it.
Citations are to log 0.4.35, magnus 0.10.0, rustc 1.100.1, and Cargo
1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_log_dylib` is a Rust `dylib` that depends on log from
crates.io and re-exports it, and `ext/ferro_log` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## One logger in a process

log keeps its logger and its maximum level in statics (`src/lib.rs`,
`LOGGER`, `STATE`, and `MAX_LOG_LEVEL_FILTER`), which a second copy of the
crate would double: a logger set through one copy would get nothing that
another copy logs. The library holds the statics, so every extension that
uses it reads and sets the same ones, and `set_logger` fails for the second
caller in a process as it does in a Rust program. A gem that still holds its
own copy of log doesn't share them.

The statics are in the library, and most of log is macros and `#[inline]`
functions, which rustc compiles into each crate that uses them. On Linux and
Windows the linker records the library only where the extension refers to
one of its symbols, where macOS's records it either way (#508). The
extension doesn't bind any item of log yet, so it refers to `log::logger`,
which is neither generic nor marked `#[inline]` and so is compiled into the
library.

## log's features

The library is built with none of log's features, the union of what the
crates in Ferro's gems ask of log on Linux, macOS, and Windows, in every
option set. Cargo hashes a crate's features into the names of its symbols,
so a gem that uses the library builds log with none, and no feature is one
an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
So the library lacks what `std` and `alloc` add, `set_boxed_logger` among
it, and `kv`'s key-value logging. A crate in a new gem that asks for a
feature brings it into the library, and every gem that uses the library
moves with it. `max_level_*` and `release_max_level_*` fix a maximum level
at compile time for the whole program, and `serde`, `sval`, and `value-bag`
implement other crates' traits.

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 009](../../../../docs/contributors/adr/009.md)), and takes
magnus from ferro-magnus's shared library, as ferro-percent_encoding's
extension does
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Reaching Ruby"). It is a gem that uses ferro-magnus, and builds as
ferro-magnus's design document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of this gem's library,
so ferro-magnus doesn't need this gem.

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of log beside the extension, and
`make install` installs it there.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_log_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/log.rb` has ferro-std's `DllFolders` load the
  library from the extension's folder before it requires the extension.

`lib/ferro/log.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
`ferro/magnus` first, so each system's loader answers the requests
for their libraries with the copies those gems loaded.

## A gem that uses ferro-log

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-log and
without it. It sets a logger and logs through the library's statics. Such a gem uses ferro-rb_sys too, and does for log
what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For log it:

- holds `ferro_log_dylib` at `ext/ferro_log_dylib`, the path it
  has here, copied from the ferro-log it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_log_dylib` and refers to it in its code;
- asks log for no feature the library lacks;
- locks log at this gem's version;
- builds with this gem's release profile; and
- requires ferro-log at a range of its releases, and requires
  `ferro/log` before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of log yet, so `Ferro::Log::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
