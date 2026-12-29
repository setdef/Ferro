<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-thiserror

ferro-thiserror binds thiserror 2, the crate of the `derive(Error)` macro,
so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #604). global-hotkey,
notify-rust's crates, rav1e below it among them, usage-lib, and, in
ferro-arboard's `wayland-data-control` build, wl-clipboard-rs use it. This
document holds what spans its files: why a crate with no compiled code is a
shared library, when a system loads it, which features it is built with,
and what another gem's build has to match to use it. Citations are to
thiserror 2.0.27, rustc 1.100.1, and Cargo 1.100.1, the versions the gem
builds with.

thiserror 1 is another crate to Cargo, which kdl's `v1` option sets and tao
use, and this gem doesn't hold it.

## Two crates

`ext/ferro_thiserror_dylib` is a Rust `dylib` that depends on thiserror
from crates.io and does nothing but re-export it, and `ext/ferro_thiserror`
is the extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's
design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## Why a library with no code

thiserror's derive macro is a proc macro, in thiserror-impl, which runs in
the compiler and is linked into no library. What thiserror itself defines,
the traits the expansion calls, is implemented generically or `#[inline]`
(`src/aserror.rs`, `src/display.rs`, `src/var.rs`), so the library holds no
code of thiserror's that another crate imports. It is a shared library all
the same, because rustc refuses to build a crate that uses two Rust shared
libraries which both contain thiserror, and builds it when thiserror is a
shared library of its own (#470, "Facts").

The derive expands to paths in a module named for thiserror's patch release,
`__private27` (`build.rs`), so a crate whose expansion came from another
release than the library's doesn't compile. thiserror and thiserror-impl
move together, at one release.

## Where the library is found

The extension refers to the library and imports nothing from it, so each
system's linker decides by its own rule whether the extension depends on
it, as ferro-zerofrom's design document describes
([`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"Where the library is found"): macOS records the library, by the install
name `build.rs` gives it, and the extension carries an rpath of
`@loader_path`, while on Linux and Windows nothing loads it. The other ways
it weighed lose here too.

## Reaching Ruby

The extension reaches Ruby through magnus, as ferro-percent_encoding's
does, from ferro-magnus's shared library, on the libraries of rb-sys and
bytes that ferro-rb_sys and ferro-bytes carry, and builds as
ferro-magnus's design document lists for a gem that uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of this gem's library,
so ferro-magnus doesn't need this gem.

thiserror-impl 2.0.27 is written with syn 3, a crate to Cargo other than
the syn 2 that rb-sys's build script uses, so the lock holds both. Its
proc-macro2 and quote are the releases that ferro-rb_sys's lock has below
rb-sys, since a Cargo workspace holds one release of each. Its syn 3 is the
release that ferro-serde's lock has below serde_derive, for the same reason:
a gem that uses both libraries, as ferro-usage_lib's program would, locks one
syn 3 for the two.

## thiserror's features

The library is built with `std`, its default, the union of what the crates
in Ferro's gems ask of thiserror 2 on Linux, macOS, and Windows, in every
option set. No feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).

## A gem that uses ferro-thiserror

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-thiserror and
without it. Such a gem:

- holds `ferro_thiserror_dylib` at `ext/ferro_thiserror_dylib`, the path it
  has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-thiserror it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_thiserror_dylib` and refers to it in its code, since
  rustc links a crate only where code refers to it;
- asks thiserror for no feature the library lacks;
- locks thiserror and thiserror-impl at this gem's version;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-thiserror at its exact version, and requires
  `ferro/thiserror` before its extension.

## What it doesn't do

- `Ferro::Thiserror::Native` is empty, since a derive macro has no Ruby
  counterpart.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
