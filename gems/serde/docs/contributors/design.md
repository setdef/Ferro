<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-serde

ferro-serde binds serde, the framework for serializing and deserializing
data, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #604). kdl,
notify-rust, urlpattern, usage-lib, and the crates below them use it. This
document holds what spans its files: what the shared library is, which
features it is built with, how the extension reaches Ruby, how each system's
loader finds the library, and what another gem's build has to match to use
it. Citations are to serde 1.0.230, magnus 0.10.0, rustc 1.100.1, and Cargo
1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_serde_dylib` is a Rust `dylib` that depends on serde from
crates.io and re-exports it, and `ext/ferro_serde` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

serde's traits and their implementations are serde_core's, which serde
re-exports, so serde's library holds only serde's own code, and takes
serde_core from ferro-serde_core's library, as its `needs.yml` lists. serde's
own code is what the code its derives write calls, in a hidden module named
for its release, `__private230`. On Linux and Windows the linker records the
library only where the extension refers to one of its symbols, where macOS's
records it either way (#508), so the extension refers to that module's
`content_as_str` (`src/private/de.rs:222`). The name is no part of serde's
public API, and moves with each release, so the reference has to move with
the gem's release of serde: the extension stops compiling otherwise. A
function the library defines and the crate lacks lost, since a gem adds
nothing its crate lacks, and a linker flag that records a library nothing
imports from has no counterpart on Windows
([`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"Where the library is found").

## The library of serde_core

`ferro_serde_dylib` takes `ferro_serde_core_dylib` by its path beside it, so a
gem that uses serde's library needs ferro-serde_core too, and holds its
library crate at `ext/ferro_serde_core_dylib`.

serde's own code calls none of serde_core's, so the linkers of Linux and
Windows record no dependency of serde's library on serde_core's, and macOS's
records one. An extension that uses serde_core's code records it itself, and
finds it loaded, since `lib/ferro/serde.rb` requires `ferro/serde_core`.

## serde's features

The library is built with `std`, the crate's default, and `derive`, the
union of what `cargo tree` shows the crates in Ferro's gems asking of it on
Linux, macOS, and Windows, in every option set: kdl's program asks for `std`,
and notify-rust's, urlpattern's, and usage-lib's ask for `derive` too.
`derive` turns on serde_derive, a procedural macro, which the derives a
dependent writes reach through this library. Cargo hashes a crate's features
into the names of its symbols, so a gem that uses the library builds serde
with these, and no feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
The crate also has `alloc`, which `std` covers, `rc`, and `unstable`, which
needs a nightly rustc (`Cargo.toml`, `[features]`). Whoever binds serde's
items sorts them into those the gem builds in and those it drops.

## The procedural macro's crates

serde_derive is built by syn, quote, and proc-macro2, and Cargo hashes the
release of each crate below a library's crate, those of its procedural
macros among them, into the names of its symbols. So a gem that uses the
library locks them at this gem's releases, and the gem holds syn at 3.0.10,
the release ferro-url's and ferro-urlpattern's lockfiles have.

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
`make` copies the library of serde beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, magnus, and serde_core
stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_serde_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/serde.rb` has ferro-std's `DllFolders` load the
  library from the extension's folder before it requires the extension.

`lib/ferro/serde.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
`ferro/magnus`, and `ferro/serde_core`
first, so each system's loader answers the requests for their libraries with
the copies those gems loaded.

## A gem that uses ferro-serde

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-serde and without
it. Such a gem uses ferro-rb_sys too, and does for serde what
ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For serde it:

- holds `ferro_serde_dylib` at `ext/ferro_serde_dylib`, the path it has
  here, copied from the ferro-serde it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_serde_dylib` and refers to it in its code;
- asks serde for no feature the library lacks;
- locks serde, serde_core, serde_derive, syn, quote, proc-macro2, and unicode-ident at this gem's versions;
- builds with this gem's release profile; and
- requires ferro-serde at a range of its releases, and requires `ferro/serde`
  before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of serde yet, so `Ferro::Serde::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- Nothing in it lists the gems that use it, or checks at another gem's install
  that its build matches the library's.
