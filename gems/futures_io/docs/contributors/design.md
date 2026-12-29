<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-futures_io

ferro-futures_io binds futures-io, the crate of the traits of asynchronous
input and output, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #606). Crates in the
programs of ferro-notify_rust, ferro-tao, and, with `gtk4`, ferro-rfd use it, among them futures-lite, gio, and
zruntime. This document holds what spans its files: what the shared library
is, which systems and features it is built for, how each loader finds it,
and what another gem's build has to match to use it. Citations are to
futures-io 0.3.34, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the
versions the gem builds with.

## Two crates

`ext/ferro_futures_io_dylib` is a Rust `dylib` that depends on futures-io from
crates.io and re-exports it, and `ext/ferro_futures_io` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## What the library holds

futures-io's items are the traits `AsyncRead`, `AsyncWrite`, `AsyncSeek`,
and `AsyncBufRead`, and implementations of them. Most are generic, which
rustc compiles into each crate that uses them; those for `&[u8]` and
`Vec<u8>` are compiled into the library (`src/lib.rs:373`, `:471`). Linux's
linker records the library only where the extension refers to one of its
symbols (#508), and the extension doesn't bind any item yet, so it refers
to the `poll_read` of `&[u8]`.

## Systems

The Linux programs of ferro-notify_rust, ferro-tao, and, with `gtk4`,
ferro-rfd contain it, and on macOS ferro-notify_rust's does with
`preview-macos-un`. No Windows program does, so the gem builds on Linux and
macOS alone.

The gem has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes: elsewhere `extconf.rb` writes
no Makefile, and `lib/ferro/futures_io.rb` defines the module and loads
nothing.

## futures-io's features

The library is built with `std`, the default (`Cargo.toml`, `[features]`),
which `cargo tree -e normal,no-proc-macro` lists for futures-io in every
program that contains it, in its default build and in every option set, for
Linux on x86_64 and arm64 and for macOS on arm64. Cargo hashes a crate's
features into the names of its symbols, so a gem that uses the library
builds futures-io with it, and no feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
The other feature, `unstable`, changes nothing in the crate.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, on the libraries of rb-sys and bytes that ferro-rb_sys and
ferro-bytes carry, and builds as ferro-magnus's design document lists for a
gem that uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of this gem's library,
so ferro-magnus doesn't need this gem.

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of futures-io beside the extension, and
`make install` installs it there. The libraries of the other gems stay in
their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_futures_io_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.

`lib/ferro/futures_io.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
and `ferro/magnus` first, so each system's loader answers the requests for
their libraries with the copies those gems loaded.

## A gem that uses ferro-futures_io

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-futures_io and without it. Such a gem uses ferro-rb_sys too, and does for
futures-io what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys").
For futures-io it:

- holds `ferro_futures_io_dylib` at `ext/ferro_futures_io_dylib`, the path it has
  here, on every system, copied from the ferro-futures_io it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_futures_io_dylib` under
  `[target.'cfg(any(target_os = "linux", target_os = "macos"))'.dependencies]`, and refers to it in code
  under the same `cfg`;
- asks futures-io for no feature the library lacks;
- locks futures-io at the version this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-futures_io at its exact version, and requires `ferro/futures_io`
  before its extension, on every system.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## Precompiled gems

The gem has none. ferro-notify_rust, ferro-rfd, and ferro-tao,
whose programs use futures-io, ship none either; a gem that does and
comes to require this one needs them first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- It doesn't bind any item of futures-io yet, so `Ferro::FuturesIo::Native`
  is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
