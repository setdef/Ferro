<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-smallvec

ferro-smallvec binds smallvec, the crate whose `SmallVec` holds a few items
in place, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #504). idna,
`icu_normalizer` below it, and crates in other gems' programs use it. This
document holds what spans its files: what the shared library is, which
features it is built with, how the extension reaches Ruby, how each
system's loader finds the library, and what another gem's build has to match
to use it. Citations are to smallvec 1.16.6, magnus 0.9.4, rustc 1.100.1,
and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_smallvec_dylib` is a Rust `dylib` that depends on smallvec from
crates.io and re-exports it, and `ext/ferro_smallvec` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

Most of smallvec is generic, so rustc compiles it into each crate that uses
it, and the library holds little compiled code. On Linux and Windows the
linker records the library only where the extension refers to one of its
symbols, where macOS's records it either way (#508). The extension doesn't
bind any item of smallvec yet, so it refers to the `Display` of
`CollectionAllocErr` (`src/lib.rs:354`), which is neither generic nor marked
`#[inline]` and so is compiled into the library.

## smallvec's features

The library is built with `const_generics`, `const_new`, and `union`, the
union of what the crates in Ferro's gems ask for on Linux, macOS, and
Windows. idna asks for `const_generics`, and on Linux glib, below tao, and
wayland-backend, below rfd, ask for `const_new` and `union`. Cargo hashes a crate's features
into the names of its symbols, and of every crate that depends on it, so an
extension whose build asked for a feature the library lacks imports names
the libraries don't export, and fails to load: one that asked for
`const_new` and `union` beside the two that ferro-idna's library had built
failed on Linux, macOS, and Windows (#504). So a gem that uses the library
builds smallvec with these three, and no feature is one an installer can
choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).

A crate in a new gem that asks smallvec for another feature brings it into
the library, and every gem that uses the library moves with it. The crate
has `write`, `drain_filter`, `drain_keep_rest`, `serde`, `arbitrary`,
`impl_bincode`, `malloc_size_of`, and `may_dangle` and `specialization`,
which need a nightly rustc (`Cargo.toml`, `[features]`). Whoever binds
smallvec's items sorts them into those the gem builds in and those it drops.

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native layer
does ([ADR 009](../../../../docs/contributors/adr/009.md)), and takes magnus
from ferro-magnus's shared library, as ferro-percent_encoding's extension
does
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
`make` copies the library of smallvec beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and magnus
stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_smallvec_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/smallvec.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the extension.

`lib/ferro/smallvec.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
and `ferro/magnus` first, so each system's loader answers the requests for
their libraries with the copies those gems loaded.

## A gem that uses ferro-smallvec

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-smallvec and without
it. It asks smallvec for `const_generics` alone, as idna does, and still gets
the library's build. Such a gem uses ferro-rb_sys too, and does for smallvec
what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For smallvec it:

- holds `ferro_smallvec_dylib` at `ext/ferro_smallvec_dylib`, the path it has
  here, copied from the ferro-smallvec it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_smallvec_dylib` and refers to it in its code;
- asks smallvec for no feature the library lacks;
- locks smallvec at this gem's version;
- builds with this gem's release profile; and
- requires ferro-smallvec at its exact version, and requires `ferro/smallvec`
  before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of smallvec yet, so `Ferro::Smallvec::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's install
  that its build matches the library's.
