<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-objc2_uniform_type_identifiers

ferro-objc2_uniform_type_identifiers binds objc2-uniform-type-identifiers,
the crate through which Rust uses Apple's file types, so that a process
holds one copy of it ([ADR 008](../../../../docs/contributors/adr/008.md),
#605). ferro-rfd's program uses it, on macOS alone, and objc2-app-kit is
built on it, so ferro-objc2_app_kit's library would otherwise contain it
too, and every program that uses that library, ferro-global_hotkey's among
them, uses this one. No other system's Ferro gems use it, so the gem has the
shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes, and is built as ferro-objc2 is
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md)):
its two crates, how dyld finds the library, and how the extension reaches
Ruby are in that document. This one holds what is
objc2-uniform-type-identifiers's: what the library holds, which features it
is built with, and what another gem's build has to match to use it.
Citations are to objc2-uniform-type-identifiers 0.3.2, rustc 1.100.1, and
Cargo 1.100.1, the versions the gem builds with.

## What the library holds

The library holds the crate's Rust methods over `UTType`'s, such as
`typeWithFilenameExtension`, which the fixture calls, and leaves the class
itself to the framework.

objc2-uniform-type-identifiers is built on objc2, block2, libc, bitflags,
dispatch2, objc2-core-foundation, and objc2-foundation, which other gems'
programs use too, and a crate can't use two shared libraries that each
contain a third (#470, "Facts"). So
`ferro_objc2_uniform_type_identifiers_dylib` depends on the library crates
of ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags, ferro-dispatch2,
ferro-objc2_core_foundation, and ferro-objc2_foundation, which `extconf.rb`
copies into `ext/` from the releases `needs.yml` lists, and
`lib/ferro/objc2_uniform_type_identifiers.rb` requires those gems first, so
that dyld answers the requests for their libraries with the copies they
loaded.

## objc2-uniform-type-identifiers's features

The library is built with `std`, the `alloc` it turns on, and `UTType`, the
three that `cargo tree -e normal,no-proc-macro` for `aarch64-apple-darwin`
lists for ferro-rfd's program in every option set. The crate's default has
seven more, among them the constants of the types Apple defines,
`UTCoreTypes`.

Cargo hashes a crate's features into the names of its symbols, so a gem that
uses the library builds objc2-uniform-type-identifiers with these, and no
feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds objc2-uniform-type-identifiers's items sorts the rest into
those the gem builds in and those it drops.

## A gem that uses ferro-objc2_uniform_type_identifiers

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-objc2_uniform_type_identifiers and without it. Such a gem does for
each of ferro-rb_sys, ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags,
ferro-dispatch2, ferro-objc2_core_foundation, and ferro-objc2_foundation
what their design documents list, and does for
objc2-uniform-type-identifiers what ferro-objc2's lists for objc2
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md),
"A gem that uses ferro-objc2"): it holds
`ferro_objc2_uniform_type_identifiers_dylib` at
`ext/ferro_objc2_uniform_type_identifiers_dylib` on every system, and
depends on it on macOS alone.

## What it doesn't do

- It doesn't bind any item of objc2-uniform-type-identifiers yet, so
  `Ferro::Objc2UniformTypeIdentifiers::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
