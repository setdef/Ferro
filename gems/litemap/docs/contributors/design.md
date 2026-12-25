<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-litemap

ferro-litemap binds litemap, the crate of `LiteMap`, a key-value map kept
in one sorted vector, which ICU4X's crates use
([ADR 008](../../../../docs/contributors/adr/008.md), #498). This document
holds what spans its files: why a crate with no machine code has a shared
library, how the extension reaches Ruby, which systems load the library,
and what another gem's build has to match to use it. Citations are to
litemap 0.8.3, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the
versions the gem builds with.

## Two crates

`ext/ferro_litemap_dylib` is a Rust `dylib` that depends on litemap from
crates.io and re-exports it, and `ext/ferro_litemap` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives
for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

litemap compiles to no machine code of its own: its items are generic,
which the crate that uses them compiles, or small enough to be inlined
there. The rlib of litemap built alone defines no symbol, and a dylib that
re-exports it exports only Rust's metadata (checked on macOS arm64). So
there is no code and no state of litemap's to share, and the library looks
like something to delete. It stays because rustc refuses to build a crate
that uses two shared libraries which both contain litemap
(`cannot satisfy dependencies so ... only shows up once`, #470). A Ferro
library whose crate uses litemap, such as one of ICU4X's, takes litemap
from this one, so that an extension can use that library and another like
it.

## Where the library is found

The extension refers to the library with `use ferro_litemap_dylib as _`,
since rustc links a crate only where code refers to it, and imports nothing
from it, since the library holds no code to import. So each system's linker
decides by its own rule whether the extension depends on the library:

- macOS records the library in every extension or library that was built
  against it, imports or none, by its install name,
  `@rpath/libferro_litemap_dylib.dylib`, which `build.rs` gives it. The
  extension carries an rpath of `@loader_path`, and Ruby can't load it
  without the library beside it. Loading ferro-litemap puts the library in
  the process for another gem's extension, which has no search path to it.
- On Linux, where rustc links with `--as-needed`, the linker leaves out a
  library that nothing is imported from, and a Windows DLL imports another
  only for a symbol it refers to. So no process loads the library there.
  Neither `build.rs` gives a soname or an `$ORIGIN` path, and the gem's
  Ruby adds no folder to Windows' DLL search.

The gem carries the library on all three, so that one `extconf.rb` builds
it on each. The tests of loading expect what each system does,
`RECORDS_UNUSED_LIBRARY`, and none is skipped. An item that compiles code
into the library, such as a type magnus wraps there, would make the
extension import it, and then Linux and Windows need what
ferro-percent_encoding does for them
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Where the library is found").

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 003](../../../../docs/contributors/adr/003.md)), and
takes magnus from ferro-magnus's shared library, as
ferro-percent_encoding's extension does
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Reaching Ruby"). It is a gem that uses ferro-magnus, and builds as
ferro-magnus's design document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus").

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of litemap beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and
magnus stay in their gems.

## litemap's features

The library builds litemap with its default feature, `alloc`, which adds
the `Vec` that holds a map by default. ICU4X's crates ask for litemap
without it, and a workspace that depends on `ferro_litemap_dylib` builds
litemap with it all the same, since Cargo unifies the features of a crate.
The features `databake`, `serde`, and `yoke` implement other crates'
traits, which only Rust code can reach, so they are dropped
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds litemap's items sorts `testing`, whose functions check a
caller's own store, into built in or dropped. No feature is one an
installer can choose.

## A gem that uses ferro-litemap

Another gem's extension or library uses this library when its build matches
the library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-litemap and
without it. For litemap such a gem:

- holds `ferro_litemap_dylib` at `ext/ferro_litemap_dylib`, the path it has
  here, copied from the ferro-litemap it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_litemap_dylib` and refers to it in its code;
- locks litemap at this gem's version; and
- requires ferro-litemap at its exact version, and requires `ferro/litemap`
  before its extension.

The path matters once the library holds a wrapped type, whose symbols'
names Cargo hashes with that path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate there from the start.

## What it doesn't do

- It doesn't bind any item of litemap yet, so `Ferro::Litemap::Native` is
  empty.
- Its library wraps none of litemap's types yet, so no value of them
  crosses between gems.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of litemap
  of their own (#527, #528, #529).
