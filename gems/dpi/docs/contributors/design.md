<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-dpi

ferro-dpi binds dpi 0.1.2, the crate of pixel positions and sizes that tao,
muda, and tray-icon share, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #595). This document
holds what spans the gem's files: its crates, how a value crosses between
Ruby and Rust, how the Ruby classes model dpi's generic types, what panics,
and what another gem's build has to match.
[`translation.md`](../../../../docs/contributors/design/translation.md)
holds the rules the gem follows. Citations are `file:line` in dpi 0.1.2.

## Three crates

`ext/ferro_dpi_dylib` is a Rust `dylib` that depends on dpi from crates.io,
re-exports it, and holds the conversions between its values and Ruby's, and
the exceptions its panics become. `ext/ferro_dpi` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_dpi_core` holds the Rust that calls nothing in
Ruby, so that its tests are Rust tests: a library that links magnus's can't
build a test binary (#554). The library links the core, and rustc has the
extension take it from there.

The library runs on the shared libraries of `std`, rb-sys, and magnus, with
bytes below magnus. dpi's functions are generic or marked `#[inline]`, so
they are compiled into each crate that calls them, and the linker records
the library only for its conversions, which the extension calls.

## The pixel type is the class of the fields

dpi's structs are generic over a pixel type `P`, which dpi implements
`Pixel` for on six integer types and two floating-point ones
(`src/lib.rs:80-126`). A Ruby value holds Integers or Floats, all of one
class, and that class stands for `P`. Every method of dpi reads a value
through `Into<f64>` before it does anything else, as `to_physical`,
`to_logical`, and `cast` do (`src/lib.rs:176-184`, `:410-421`), and every
integer a pixel type holds, and every `f32`, is exact as an `f64`. So
which integer type `P` is changes no result, and the extension builds
each value with `f64` fields. Where a Rust call writes out a pixel type that
no argument carries, the target of `cast::<X>()` or the `Self` of
`from_physical`, the Ruby method takes it first, as the const-generic row
of `translation.md` has it, spelled as serde's data model spells the same
types (`:u32`, `:f64`).

These lost:

- **`P` as a value each object holds,** given at `new` or by a keyword.
  Rust code compares `size == PhysicalSize::new(800, 600)`, and Rust
  infers the literals' type from `size`'s; a Ruby value holding a
  default type would answer `false` for the same comparison. The held
  type would change only the range check and the `Debug` text, which
  the class of the fields already gives.
- **A class for each pixel type,** such as `PhysicalSizeU32`: a name dpi
  doesn't have.
- **Any Numeric, unchecked:** a Rational, or an Integer past `u32`, is a
  value no `P` holds, and has no `Debug` text dpi would print.

dpi derives `Eq`, `Hash`, and `Ord` for every `P` that has them
(`src/lib.rs:148`), so the integer types have them and the floats have
only `PartialEq` and `PartialOrd`. A value of Integers therefore has
`eql?`, `hash`, `max`, `min`, and `clamp`, and a value of Floats has
Ruby's identity for the first two and none of the rest: `respond_to?`
answers `false` for them and a call raises `NoMethodError`, as
ferro-urlpattern does for a method Rust gives only some parameters.
`<=>` and the four operators follow `PartialOrd` for both, without
`Comparable`, whose `<` raises where Rust's `lt` answers `false`.

## How a value crosses

Each struct is a `Data` class, but for the two units, and each enum a class
with a subclass for each variant, all written in Ruby. None has a type
record of magnus's for the library to hold, so the library holds their
conversions instead, as ferro-global_hotkey's holds its crate's plain values
([`gems/global_hotkey/docs/contributors/design.md`](../../../global_hotkey/docs/contributors/design.md),
"Plain Ruby objects"), where `RubyValue` is explained. Two things differ
from that gem:

- A struct's conversion is generic over `P`, and `RubyPixel` says which
  class of number holds it. A field of the other class raises `TypeError`,
  and an Integer outside `P` raises magnus's `RangeError`, so a gem's Rust
  takes a value with the pixel type its crate asks for and no other.
- dpi converts each enum from either of its structs (`From`), so a crate
  whose parameter is `impl Into<Size>` also takes a `PhysicalSize` or a
  `LogicalSize`. `RubyInto` is that parameter's conversion. It reads the
  struct with a private pixel type that takes either class of number, and
  lets dpi's `From` cast it, so the casting is dpi's, not the gem's.

The gem's own `Size.clamp` takes its three sizes through `RubyInto`, so the
gem's tests exercise the conversions another gem's extension uses.

## Enums are classes

dpi's `PixelUnit`, `Position`, `Size`, and `Insets` each have a `new`
that picks the variant for a struct (`src/lib.rs:348`, `:695`, `:750`,
`:894`). So each is a class whose `new` answers a variant, and each
variant a subclass with a `new` of its own. A module would do as well in
Ruby, but RBS parity checks a `self.new` only on a class.

## One copy of the shared methods

The eight structs share their checks and comparisons, and the four enums
their variants' methods. RBS parity fails a public method that the
class whose signature documents it doesn't own, and RDoc publishes only
what a public class's signature declares, so `internal/record.rb` writes
each shared method once and `Shared.define` defines it on every class
that uses it, as `Data.define` defines readers on its class. Writing the
methods into each class would have repeated about a hundred of them.

## What would panic

dpi asserts `validate_scale_factor` in every scale conversion
(`src/lib.rs:177`), `Size::clamp` panics where `f64::clamp` does
(`src/lib.rs:713-724`), and the derived `Ord::clamp` panics for a `min`
above its `max`. The gem refuses each first with `ArgumentError` and the
panic's text, and the core's tests drive each real panic to pin the text.

Another gem's extension calls dpi's functions itself, so it can't rely on
those checks. It wraps each call in the library's `caught`, which raises
`ArgumentError` for the three panics above, known by their messages, and
`RuntimeError` as "dpi panicked: ..." for any other, since dpi has no error
type.

## dpi's features

The library is built with dpi's default feature, `std`, the only one tao,
muda, and tray-icon ask for on Linux, macOS, and Windows. Cargo hashes a
crate's features into the names of its symbols, so a gem that uses the
library builds dpi with these, and no feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
`serde` and `mint` are dropped, since they reach only Rust: they implement
another crate's traits and conversions, and no Ferro gem binds either crate.

## License

dpi's manifest says `Apache-2.0 AND MIT`, and the gem says `Apache-2.0`.
The MIT terms are those of `src/libm.rs`, which dpi compiles only without
`std`; with `std` dpi can be used under Apache-2.0 alone (dpi 0.1.2
`README.md`, "License"). A build without `std` would come under both, so a
gem that offered one would have to say both.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is `@rpath/libferro_dpi_dylib.dylib`,
  and the extension carries an rpath of `@loader_path`.
- Windows: `lib/ferro/dpi.rb` adds the extension's folder to the DLL search,
  with ferro-std's `DllFolders`, before it requires the extension.

## A gem that uses ferro-dpi

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-dpi and without it.
Such a gem uses every gem `needs.yml` lists, and does for each what its
design document lists. For dpi it:

- holds `ferro_dpi_dylib` and `ferro_dpi_core` at the paths they have here,
  `ext/ferro_dpi_dylib` and `ext/ferro_dpi_core`, since Cargo hashes a path
  into the names of their symbols, both copied from the ferro-dpi it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_dpi_dylib` and refers to it in its code;
- takes a value from Ruby with `RubyValue::from_ruby`, or, for a parameter
  `impl Into<T>`, with `RubyInto::from_ruby_into`, and gives Ruby one with
  `into_ruby`;
- calls dpi's conversions and clamps through `caught`;
- locks dpi at the version this gem's `Cargo.lock` locks, and asks it for no
  feature the library lacks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-dpi at its exact version, and requires `ferro/dpi` before
  its extension.

## What the gem does not bind

One item that Ruby could match is not bound: a `Pixel` type of a caller's
own. dpi's `Pixel` is a public trait, so a Rust caller can implement it and
cast to that type, where the Ruby methods take only the Symbols of the eight
types dpi implements it for. The gem binds every other public item of dpi
0.1.2, but for these.

| dpi 0.1.2 | Citation | Why |
|---|---|---|
| the features `serde` and `mint`, and their impls | `Cargo.toml` `[features]`; `src/lib.rs` | dropped ("dpi's features") |
| `From<mint::Point2<P>>`, `From<mint::Vector2<P>>`, and their reverses | `src/lib.rs` | exist only with `mint` |
| `Send`, `Sync`, `Copy`, and `Clone` | auto traits and derives | translated: every value is frozen and shareable, and `dup` answers it |
