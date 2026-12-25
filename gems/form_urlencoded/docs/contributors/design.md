<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-form_urlencoded

ferro-form_urlencoded binds form_urlencoded, the crate that parses and
writes the `application/x-www-form-urlencoded` syntax, which url and
urlpattern use, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #510). This document
holds what spans its files: what the shared library is, how it takes
percent-encoding from another library, how the extension reaches Ruby, how
each system's loader finds the library, and what another gem's build has to
match to use it. Citations are to form_urlencoded 1.2.3, magnus 0.9.4,
rustc 1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_form_urlencoded_dylib` is a Rust `dylib` that depends on
form_urlencoded from crates.io and re-exports it, and
`ext/ferro_form_urlencoded` is the extension Ruby loads, a `cdylib`, for
the reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library,
so it is in the process before any other Ferro gem's extension that uses
it.

On Linux and Windows the linker records the library only where the
extension refers to one of its symbols, where macOS's records it either
way (#508). The extension doesn't bind any item of form_urlencoded yet, so
it refers to `ByteSerialize`'s `Iterator::next`, which is neither generic
nor marked `#[inline]` (`src/lib.rs`, at 1.2.3) and so is compiled into the
library. `parse` is marked `#[inline]`, and a reference to such a function
compiles a copy into the extension, which on those two systems leaves the
library out.

## percent-encoding

form_urlencoded depends on percent-encoding, which ferro-percent_encoding
holds as a shared library. So `ferro_form_urlencoded_dylib` depends on that
gem's library crate, `ferro_percent_encoding_dylib`, beside form_urlencoded,
and refers to it in its code. rustc then links form_urlencoded's calls into
percent-encoding against that library. Without the dependency, rustc would
link a copy of percent-encoding into form_urlencoded's library, and would
refuse to build an extension that used both libraries, since each would
contain percent-encoding (#470, "Facts"). `test/test_sharing.rb` builds such
an extension. The gem requires ferro-percent_encoding at its exact version,
and `lib/ferro/form_urlencoded.rb` requires `ferro/percent_encoding` before
the extension, so each system's loader answers the request for that library
with the copy ferro-percent_encoding loaded.

The extension doesn't depend on `ferro_percent_encoding_dylib` itself,
since it calls nothing of percent-encoding, and rustc finds that library
through form_urlencoded's.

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
`make` copies the library of form_urlencoded beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, magnus,
and percent-encoding stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_form_urlencoded_dylib.dylib`, and the extension carries
  an rpath of `@loader_path`.
- Windows: `lib/ferro/form_urlencoded.rb` adds the extension's folder to
  the DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

`lib/ferro/form_urlencoded.rb` requires `ferro/std`, `ferro/rb_sys`,
`ferro/bytes`, `ferro/magnus`, and `ferro/percent_encoding` first, so each
system's loader answers the requests for their libraries with the copies
those gems loaded.

## form_urlencoded's features

The crate has `std`, its default, which turns on `alloc`. The library is
built with the default, so both are built in: the crate doesn't compile
without `alloc` (`src/lib.rs`, its `compile_error!`), and `std` turns on
percent-encoding's `std`, which ferro-percent_encoding's library builds
with already. Cargo hashes a crate's features into the names of its
symbols, so no feature of form_urlencoded can be one an installer chooses,
as with rb-sys's. A workspace that depends on `ferro_form_urlencoded_dylib`
builds form_urlencoded with these features even where its other crates ask
for fewer, as urlpattern asks for `alloc` without the default.

## A gem that uses ferro-form_urlencoded

Another gem's extension or library uses this library when its build matches
the library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` copies it into a folder of its own, writes the six
library crates into it, builds it, and loads it with ferro-form_urlencoded
and without it. Such a gem uses ferro-magnus and ferro-percent_encoding
too, and does for each of ferro-rb_sys, ferro-bytes, ferro-magnus, and
ferro-percent_encoding what their design documents list. For
form_urlencoded it:

- holds `ferro_form_urlencoded_dylib` at `ext/ferro_form_urlencoded_dylib`,
  the path it has here, copied from the ferro-form_urlencoded it requires
  with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_form_urlencoded_dylib` and refers to it in its code;
- locks form_urlencoded and percent-encoding at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-form_urlencoded at its exact version, and requires
  `ferro/form_urlencoded` before its extension.

The path matters once the library holds a wrapped type, whose symbols'
names Cargo hashes with that path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate there from the start.

## What it doesn't do

- It doesn't bind any item of form_urlencoded yet, so
  `Ferro::FormUrlencoded::Native` is empty. ferro-url binds the crate as
  `Ferro::Url::FormUrlencoded`, with a copy of its own.
- Its library wraps none of form_urlencoded's types yet, so no value of
  them crosses between gems.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-url and ferro-urlpattern still link copies of form_urlencoded of
  their own (#528, #529).
