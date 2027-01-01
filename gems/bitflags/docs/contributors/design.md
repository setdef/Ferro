<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-bitflags

ferro-bitflags binds bitflags, the crate that generates types whose values
are sets of named bits, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #604). Crates in the
programs of ferro-arboard, ferro-global_hotkey, ferro-notify_rust,
ferro-rfd, ferro-tao, and ferro-usage_lib use it, among them objc2's
crates, rustix, and tao. This document holds what spans its files: which
release it binds, what the shared library is, which features it is built
with, how the extension reaches Ruby, how each system's loader finds the
library, and what another gem's build has to match to use it. Citations are
to bitflags 2.13.2, magnus 0.10.0, rustc 1.100.1, and Cargo 1.100.1, the
versions the gem builds with.

## The release it binds

bitflags 2.13.2 is not the crate's latest release, 2.13.3 is, and the gem
stays below 1.0.0 until it binds the latest. rb-sys's build script uses
bindgen, which uses bitflags, and a Cargo workspace holds one release of
bitflags 2, so this gem's lock has one release below rb-sys and in its
library. Cargo hashes the release of each crate below rb-sys into the names
of rb-sys's symbols
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"), so a library built with another release
than ferro-rb_sys's can't load beside it. ferro-rb_sys 0.1.0 is built with
2.13.2. The gem therefore binds the newest release that the gems sharing
it can load with, as #603 decides for such a crate.

A later release moves together: this gem's `=` requirement, its library,
its fixture, and its `bitflags_version`; the `Cargo.lock` of ferro-rb_sys,
of every gem that uses its library, and of their fixtures; and a breaking
release of each of those gems that only holds a library, and a release of each
other, since their libraries then have other names.
`test/test_lockfile.rb` fails when this gem's lock and ferro-rb_sys's
differ.

## Two crates

`ext/ferro_bitflags_dylib` is a Rust `dylib` that depends on bitflags from
crates.io and re-exports it, and `ext/ferro_bitflags` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

Most of bitflags is the `bitflags!` macro and generic code over the flags
types it makes, which rustc compiles into each crate that uses them, so the
library holds little compiled code. On Linux and Windows the linker records
the library only where the extension refers to one of its symbols, where
macOS's records it either way (#508). The extension doesn't bind any item
of bitflags yet, so it refers to the `Display` of `parser::ParseError`
(`src/parser.rs`), which is neither generic nor marked `#[inline]` and so is
compiled into the library.

A flags type a crate makes is that crate's type, not bitflags's, so this
library doesn't share it: whichever library holds the crate that makes the
type holds its code.

## bitflags's features

The library is built with `std`, the union of what the crates in Ferro's
gems ask of bitflags on Linux, macOS, and Windows: on Linux and macOS some
ask for it, and on Windows none does. It implements `std::error::Error` for
`ParseError`. Cargo hashes a crate's features into the names of its
symbols, so a gem that uses the library builds bitflags with it, and no
feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
`serde`, `bytemuck`, and `arbitrary` implement other crates' traits, and
`example_generated` only shows rustdoc what the macro makes.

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
`make` copies the library of bitflags beside the extension, and
`make install` installs it there.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_bitflags_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/bitflags.rb` has ferro-std's `DllFolders` load the
  library from the extension's folder before it requires the extension.

`lib/ferro/bitflags.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
and `ferro/magnus` first, so each system's loader answers the requests for
their libraries with the copies those gems loaded.

## A gem that uses ferro-bitflags

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-bitflags and
without it. It asks bitflags for no feature, as the crates in Ferro's gems
do on Windows, and still gets the library's build. Such a gem uses
ferro-rb_sys too, and does for bitflags what ferro-rb_sys's design document
lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For bitflags it:

- holds `ferro_bitflags_dylib` at `ext/ferro_bitflags_dylib`, the path it
  has here, copied from the ferro-bitflags it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_bitflags_dylib` and refers to it in its code;
- asks bitflags for no feature the library lacks;
- locks bitflags at this gem's version;
- builds with this gem's release profile; and
- requires ferro-bitflags at a range of its releases, and requires
  `ferro/bitflags` before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of bitflags yet, so `Ferro::Bitflags::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
