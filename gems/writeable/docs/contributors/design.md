<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-writeable

ferro-writeable binds writeable, the crate whose `Writeable` trait writes
a value as text and gives a hint of the text's length, which ICU4X's
crates use, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #507). This document
holds what spans its files: what the shared library is, how the extension
reaches Ruby, how each system's loader finds the library, and what another
gem's build has to match to use it. Citations are to writeable 0.6.4,
magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the versions the gem
builds with.

## Two crates

`ext/ferro_writeable_dylib` is a Rust `dylib` that depends on writeable
from crates.io and re-exports it, and `ext/ferro_writeable` is the
extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design
document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library,
so it is in the process before any other Ferro gem's extension that uses
it.

On Linux and Windows the linker records the library only where the
extension refers to one of its symbols, where macOS's records it either
way (#508). The extension doesn't bind any item of writeable yet, so it
refers to `writeable_length_hint` of `Writeable for i128`, which is neither
generic nor marked `#[inline]` (`src/impls.rs`, at 0.6.4) and so is
compiled into the library. Much of the rest of the crate is generic or
marked `#[inline]`, and a reference to such a function compiles a copy into
the extension, which on those two systems leaves the library out.

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 009](../../../../docs/contributors/adr/009.md)), and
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
`make` copies the library of writeable beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and
magnus stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_writeable_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/writeable.rb` adds the extension's folder to the
  DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

`lib/ferro/writeable.rb` requires `ferro/std`, `ferro/rb_sys`,
`ferro/bytes`, and `ferro/magnus` first, so each system's loader answers
the requests for their libraries with the copies those gems loaded.

## writeable's features

The library builds writeable with its default feature, `alloc`, which
adds the items that allocate, such as `Writeable::write_to_string`. ICU4X's
crates ask for writeable without it, and a workspace that depends on
`ferro_writeable_dylib` builds writeable with it all the same, since Cargo
unifies the features of a crate. The other feature, `either`, implements
the crate's traits for `either::Either`, a type of another crate that only
Rust code can name, so it is dropped
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Cargo hashes a crate's features into the names of its symbols, so a gem
whose crates ask for `either` would import names the library doesn't
export. None of the crates ferro-idna, ferro-url, and ferro-urlpattern
build asks for it.

## A gem that uses ferro-writeable

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-writeable and
without it. Such a gem uses ferro-rb_sys too, and does for writeable what
ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For writeable it:

- holds `ferro_writeable_dylib` at `ext/ferro_writeable_dylib`, the path it
  has here, copied from the ferro-writeable it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_writeable_dylib` and refers to it in its code;
- locks writeable at this gem's version;
- builds with this gem's release profile; and
- requires ferro-writeable at its exact version, and requires
  `ferro/writeable` before its extension.

The library only re-exports writeable, so the symbols a gem imports from it
are writeable's, and the path of the library crate is in none of their
names. A type magnus wraps in the library would add symbols whose names
hold that path: magnus takes a Ruby object as a type only by the record of
the crate that defines the type, and Cargo hashes that crate's path into
the record's name
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"). So a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of writeable yet, so `Ferro::Writeable::Native`
  is empty.
- Its library wraps none of writeable's types yet, so no value of them
  crosses between gems.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of
  writeable of their own (#527, #528, #529).
