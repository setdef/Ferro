<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-proc_macro2

ferro-proc_macro2 binds proc-macro2, the crate that reads and writes Rust
tokens outside a procedural macro, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #565). The patched
time-macros that ferro-time runs uses it, and so does a crate in
ferro-notify_rust's program. This document holds what spans its files: what
the shared library is, which crates it holds, how the extension reaches
Ruby, how each system's loader finds the library, and what another gem's
build has to match to use it. Citations are to proc-macro2 1.0.112,
unicode-ident 1.0.27, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the
versions the gem builds with.

## Two crates

`ext/ferro_proc_macro2_dylib` is a Rust `dylib` that depends on proc-macro2
from crates.io and re-exports it, and `ext/ferro_proc_macro2` is the
extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design
document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

On Linux and Windows the linker records the library only where the
extension refers to one of its symbols, where macOS's records it either way
(#508). The extension doesn't bind any item of proc-macro2 yet, so it
refers to `TokenStream`'s `FromStr::from_str`, which is neither generic nor
marked `#[inline]` and so is compiled into the library.

## unicode-ident

proc-macro2 depends on unicode-ident, which another crate in Ferro's gems
also uses, so it is a shared library in a gem of its own, ferro-unicode_ident.
The library here takes it from that one: rustc refuses to build a crate that
uses two shared libraries which both contain it. `ext/ferro_proc_macro2_dylib`
depends on `ferro_unicode_ident_dylib`, which `extconf.rb` copies into `ext/`
from the ferro-unicode_ident that `needs.yml` lists, and names it with
`use`, since rustc reads a dependency only where the code names it.
`lib/ferro/proc_macro2.rb` requires `ferro/unicode_ident` before the
extension.

## proc-macro2's features

The crate has `proc-macro`, its default, which lets its types wrap the
compiler's inside a procedural macro, and `span-locations`. The library is
built with `proc-macro`, which a crate in ferro-notify_rust's program asks
for; the patched time-macros asks for neither. Outside a procedural macro,
which a Ruby process always is, proc-macro2 uses its own lexer whatever the
feature. Cargo hashes a crate's features into the names of its symbols, so
no feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)),
and whoever binds proc-macro2's items sorts `span-locations` into those the
gem builds in and those it drops.

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 009](../../../../docs/contributors/adr/009.md)), and takes
magnus from ferro-magnus's shared library, as ferro-percent_encoding's
extension does
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Reaching Ruby"). It is a gem that uses ferro-magnus, and builds as
ferro-magnus's design document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of this gem's
library, so ferro-magnus doesn't need this gem: the copy of proc-macro2 below magnus-macros is compiled for the
build, not linked into magnus's library.

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of proc-macro2 beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and
magnus stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_proc_macro2_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/proc_macro2.rb` adds the extension's folder to the
  DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

`lib/ferro/proc_macro2.rb` requires `ferro/std`, `ferro/rb_sys`,
`ferro/bytes`, `ferro/magnus`, and `ferro/unicode_ident` first, so each
system's loader answers the requests for their libraries with the copies those gems loaded.

## A gem that uses ferro-proc_macro2

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-proc_macro2 and
without it. Such a gem uses ferro-rb_sys and ferro-unicode_ident too, and
does for proc-macro2 what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For proc-macro2 it:

- holds `ferro_proc_macro2_dylib` at `ext/ferro_proc_macro2_dylib`, the
  path it has here, copied from the ferro-proc_macro2 it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_proc_macro2_dylib` and refers to it in its code;
- locks proc-macro2 and unicode-ident at this gem's versions;
- builds with this gem's release profile; and
- requires ferro-proc_macro2 at its exact version, and requires
  `ferro/proc_macro2` before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of proc-macro2 yet, so
  `Ferro::ProcMacro2::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
