<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-usage_lib

ferro-usage_lib binds usage-lib, the library behind usage
(https://usage.jdx.dev), by the rules of
[`translation.md`](../../../../docs/contributors/design/translation.md).
The contract is in the RDoc in `sig/`, and each mechanism is explained
in the comment of the file that holds it: `lib.rs` for the rules every
native function keeps, `held.rs` and `stack.rs` for how a value is held
and recursed over, `gvl.rs` for the calls that release the GVL. This
document holds what no one file can: how the native layer is divided, what
another gem's Rust needs to use usage-lib from this one, why the spec model is built on owned values, how the gem sorts usage-lib's
Cargo features, and what it leaves unbound. Citations are `file:line` under `src/` in the usage-lib that
`Cargo.lock` pins, unless they name another crate.

## The crates

`ext/ferro_usage_lib_dylib` is a Rust `dylib` that depends on usage-lib from
crates.io, re-exports it, and holds what another gem's Rust needs to use it as
this gem does: the native objects that hold usage's values, the conversions of
its values to and from Ruby's, the exceptions for its errors, and the call that
runs usage without the GVL. `ext/ferro_usage_lib` is the extension Ruby loads,
a `cdylib`, for the reasons ferro-rb_sys's design document gives for the same
pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_usage_lib_core` holds the Rust that calls nothing in
Ruby: catching a panic, where a value is held, the large stack, the walk that
finds an include cycle, the parse, and the errors and reports as plain data.
The library links the core, and rustc has the extension take it from there. A
file of one name in two crates holds the halves of one part, and this document
names a file without its crate.

The library holds the native objects, so a process has one type record for
each class, and every gem's extension that uses the library takes the objects
this gem makes ([ADR 010](../../../../docs/contributors/adr/010.md)). Their
methods are the extension's. Other divisions lost:

- **usage-lib alone in the library,** with the wrapped types in the
  extension. A second gem's extension would have type records of its own, and
  Ruby would refuse a `Spec` that this gem made.
- **The methods in the library too,** with an extension that only starts it.
  Each gem that uses the library compiles its source, and would compile about
  4,400 lines of readers, writers, and registrations that only this gem calls,
  and a fix to one method would be a change to the library.
- **A library for the wrapped types beside one for usage-lib.** Every gem that
  takes a wrapped value would build, carry, and load both.

A Windows DLL can export at most 65,535 names, and no division comes near it.
On x64, usage-lib's library exports 1,522 names with the default features and
1,887 with `validation` (`llvm-readobj --coff-exports`).

The extension and the library run on the shared libraries of `std`, rb-sys,
and magnus, with bytes below magnus, and build as each of those gems' design
documents lists for a gem that uses it, ferro-magnus's among them
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). usage-lib takes regex, with memchr below it,
either, log, num-traits, serde, with serde_core below it, thiserror, winnow,
and miette, with cfg-if and unicode-width 0.1 below it, from the libraries of
their gems, and bitflags in a build with `markdown` and libc in one with
`validation`. `needs.yml` lists the gems of every build, since a gemspec has
one list of dependencies, so every install brings ferro-bitflags and
ferro-libc.

usage-lib's `validation` reaches libc through pest_stack_guard, which
depends on psm and stacker for the targets its manifest lists, Linux's and
macOS's among them. Neither of Windows' `gnullvm` targets is there, so a
build on Windows contains neither crate, nor the windows-sys that stacker
uses, and pest then doesn't check how much stack is left
(pest_stack_guard 1.0.1, `Cargo.toml` and `src/lib.rs`).

rustc links the crates that only usage-lib uses into the library:
itertools 0.15 and unicode-width 0.2, releases that no other gem's program
contains, indexmap, tera, pulldown-cmark, roff, semver, usage-argv, and those
below `validation`.

An extension or library that links magnus's shared library can't build a Rust
test binary, since that library leaves Ruby's C API for the process to supply
(#554). The core has no magnus, so its unit tests, those that drive
usage-lib's panics among them, stay Rust tests. Test hooks, the other way
to keep them, would put a native function and a Ruby test behind each.

The hooks the gem does have, which count and hold the calls made without the
GVL, are in the extension, around its calls into the library. A feature of the
library that turned them on would change the names of its symbols, and an
extension built as another gem's is wouldn't find them.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`. The library
  links with the LLD that rustc ships, so that it records each shared library
  it imports from (`ext/ferro_usage_lib_dylib/build.rs` says how GNU ld leaves
  some out). On musl it is the LLD on `PATH`
  ([ferro-std's design](../../../std/docs/contributors/design.md), "Linux
  with musl").
- macOS: the library's install name is
  `@rpath/libferro_usage_lib_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/usage_lib.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the extension.

Beside a library it wasn't built against, the extension imports names the
library lacks, and Ruby raises `LoadError` as it requires the gem, on every
system: on macOS because `build.rs` links the extension with
`-bind_at_load`.

## Values in another gem

`RubyValue` (`values.rs`) gives each of usage's types `from_ruby` and
`into_ruby`, which carry every field across, as ferro-global_hotkey's does
([`gems/global_hotkey/docs/contributors/design.md`](../../../global_hotkey/docs/contributors/design.md),
"Plain Ruby objects", has the ways that lost). It rests on `FromRuby` and
`ToRuby`, by which the extension's readers and writers convert a field, so the
gem's tests are tests of the conversions too. A reader answers a frozen copy,
where `into_ruby` answers an object that is the caller's.

- **A value that a Ruby object holds** crosses as a copy, or as an `Arc` of the
  value itself, which copies nothing, and in which a parse's flag keeps the
  identity that `is_mounted_flag` compares. usage's `Clone` and `Drop` recurse
  once for each level of commands, so a gem that only reads a spec calls
  `Lent::read`, which lends it where it is, without the GVL and on the large
  stack.
- **A `ParseOutput` has no `Clone`,** so `output_into_ruby` gives Ruby one, and
  `Lent::read` lends one that Ruby holds.
- **A `Parser` crosses as `Parsing`,** the spec and the options that usage's
  `Parser<'a>` borrows and keeps to itself, whose `parser` answers usage's.
- **A renderer crosses as the core's `Rendering`,** which knows how deeply the
  spec that the renderer hides nests, and so drops it without overflowing the
  stack.
- **A `KdlError` and a `TeraError` keep the crate's error,** in a private native
  object, since each holds a value only usage makes. tera's error has no
  `Clone`, so a gem takes any `UsageErr` as an `Arc<UsageErr>`. A Marshal copy of such an exception keeps what Ruby reads of it and
  no error of usage's, so it doesn't cross.
- **An error that isn't usage's, boxed in a `Miette::Error`,** crosses by its
  text: to Ruby with its message and `Debug` text, and from Ruby with the
  messages of the exception and its causes, as Rust's `source` chain.

Any other call that another gem makes into usage goes through `gvl::deep`, which
releases the GVL, runs usage on the large stack, and raises a panic as
`Ferro::UsageLib::Error`. usage's errors raise with `Raise::into_error`, as the
exceptions this gem raises for them.

## A gem that uses ferro-usage_lib

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-usage_lib and without
it. Such a gem uses every gem `needs.yml` lists, and does for each what its
design document lists. For usage-lib it:

- holds `ferro_usage_lib_dylib` at `ext/ferro_usage_lib_dylib` and
  `ferro_usage_lib_core` at `ext/ferro_usage_lib_core`, the paths they have
  here, since Cargo hashes a path into the names of their symbols, both copied
  from the ferro-usage_lib it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_usage_lib_dylib` and refers to it in its code;
- takes, makes, and raises usage's values and errors, and calls usage, as
  "Values in another gem" says;
- asks usage-lib for no feature the library lacks;
- has a feature for each of the library's, which turns that one on, since its
  `Cargo.lock` lists only the crates its features can reach;
- locks usage-lib and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain;
- builds with the features the installed ferro-usage_lib was built with, and
  records them ("Cargo features");
- requires ferro-usage_lib at its exact version, and requires
  `ferro/usage_lib` before its extension; and
- checks its record against `Ferro::UsageLib::FEATURES` before it requires its
  extension.

## Owned values

Most of usage-lib's spec model is `#[non_exhaustive]`, and usage-lib takes
the values back (`Parser::new`, `render_help`, `merge`), so each type is a
class that wraps the native value, by the translation table's row for such
a struct. Rust code changes a nested value through a place,
`spec.cmd.help = Some(..)`, and a Ruby method call cannot name a place: it
answers an object. So each Ruby object owns its Rust value, as a Rust
binding owns one. A reader answers a frozen copy, deeply; a writer stores
a copy of its argument; and a caller changes a nested value by copying it,
changing the copy, and writing it back. `held.rs` holds each value behind
an `Arc`, so a copy costs a pointer until one side is written.

Three other designs lost:

- Frozen values changed with `with` would add a method usage-lib lacks: no
  code outside the crate can update a non-exhaustive struct functionally.
- Views that write through to their parent need a proxy for every `Array`
  and `Hash` method that changes its receiver. A view that outlives
  `spec.cmd = other` writes to a value the spec no longer holds, a case
  Rust's borrow checker refuses and Ruby would have to invent an answer
  for.
- A tree of Ruby objects whose readers answer the same child each time lets
  two parents hold one child, an aliasing Rust's moves and clones never
  allow, and usage-lib's `&mut self` methods (`restamp`, `merge`) would
  change the Rust tree under every Ruby child.

Owned values add no method usage-lib lacks, nothing aliases, and a
`&mut self` method changes its receiver with nothing to copy back. The
cost is that reading a large subtree in a loop copies it each time, which
the RDoc's "Cost" section tells callers.

## Cargo features

usage-lib's features, sorted as
[`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)
sorts them:

- **Built in:** `miette`, whose `Diagnostic` and `SourceCode` impls the gem
  binds, and which excludes nothing.
- **Dropped:** `clap`, which converts clap's `Command`, a value only Rust
  code holds.
- **Offered:** `validation`, `unstable_choices_env`, and the default,
  `docs`, with `markdown`, `manpage`, `roff`, and `cli-help` under it.
  Each changes what a parse accepts or answers, or which renderers exist.

The defaults are offered as four option sets: `--no-default-features`,
and `--no-default-features` with `--features=cli-help`,
`--features=markdown`, or `--features=manpage`. `markdown` and `manpage`
each turn on `cli-help`, so a build can drop both renderers and keep the
help pages, or keep one renderer with them, and no build has a renderer
without them.

`roff` has no option set. usage-lib declares `roff = ["manpage"]`
(`Cargo.toml:62`), and no `cfg` in its `src/` tests the feature, so
`--no-default-features --features=roff` builds the code of the `manpage`
set, and the two builds differ only in `FEATURES`, which lists `roff` in
the one. The default build lists it too, since `docs` turns it on. A set
for it would compile and test the gem once more on three systems to
check one edge of the gem's `[features]` table, that `roff` turns on
`manpage`, and `TestGem` reads the table for that.

The library is built with the installer's choice, so a process's one usage-lib
has it. A gem that uses the library builds with the same choice, from the
record that `extconf.rb` keeps with ferro-std's `LibraryFeatures`, and raises
`LoadError` once ferro-usage_lib has been installed with another
([`gems/std/docs/contributors/design.md`](../../../std/docs/contributors/design.md),
"The features a library was built with"). A precompiled gem holds the default
build, so whoever installs ferro-usage_lib with another choice installs each
gem that uses its library from source.

Other ways to serve the builds lost:

- **One library with every feature,** and only the Ruby methods left out of the
  builds without one. `validation` changes what a parse answers: without it, a
  parse refuses every value of an argument that has a `validate=`.
- **A library for each choice,** under file names of their own. A gem built for
  one, beside a ferro-usage_lib of another, would put two copies of usage-lib
  and of its type records in a process, and each gem would refuse the other's
  specs.
- **No choice,** the rule for a crate that gems share. Whoever installs the gem
  with `validation`, or without the renderers, would lose the choice.

## Dependencies

The gem's crates depend on usage-lib, magnus, and rb-sys, and on two crates
usage-lib already uses. The library depends on indexmap, since usage-lib keys
subcommands, views, and parse values by `IndexMap` without re-exporting it
and the conversions build one. The core depends on miette, whose traits
usage-lib's `miette` feature implements without re-exporting them, so the core
imports them to call their methods.

magnus's `bytes` feature brings bytes, which only magnus depends on. The gem
turns the feature on for `RString::to_bytes`, which `Native.binary_copy` calls
(see its comment in `lib.rs` for why).

## What the gem does not bind

The gem binds usage-lib's whole public API but for the items below.
usage-lib has no `#[cfg(target_os)]` item in its API, so the gem has no
platform signature file.

### Outside the public API

These are `#[doc(hidden)]` or cannot be used outside usage-lib, so the
translation table's hidden-item row leaves them unbound. None is a
deferral.

| usage-lib 7.6.0 | Citation | Why |
|---|---|---|
| the `kdl` module | `src/lib.rs:34-35` | `#[doc(hidden)]` |
| the `shell_words` module | `src/lib.rs:52-53` | `#[doc(hidden)]` |
| `Spec::multicall_set` | `src/spec/mod.rs:185-187` | a `#[doc(hidden)]` field |
| `__spec_flag_attr!`, `__spec_arg_attr!`, `__spec_cmd_attr!` | `src/macros.rs:129`, `:207`, `:279` | `#[doc(hidden)]` helpers of the macros |
| `spec::helpers::NodeHelper` | `src/spec/helpers.rs:119-203` | its fields and methods are `pub(crate)`, and its constructor takes the private `ParsingContext` |
| `Diagnostic` and std's `Error` for the `kdl` module's `KdlError` and `KdlDiagnostic`, and `Error` for `shell_words::ParseError` | `src/kdl/error.rs:52-63`, `:91-118` | impls on `#[doc(hidden)]` types; what they answer reaches Ruby through `UsageErr#related` |
| `From<KdlError> for UsageErr` | `src/error.rs:92-93` | `#[from]` on a field of the `#[doc(hidden)]` `kdl` module's type, so no Ruby value is a source; `UsageErr::KdlError`, the variant, is bound, and only usage-lib makes one |
| the model types' `From` impls `for KdlNode` | `src/spec/cmd.rs:1249`, `src/spec/flag.rs:975`, `src/spec/arg.rs:593`, and beside each type | they convert into the hidden `kdl` module's type |

### Rust machinery

These have no meaning in Ruby, so nothing in Ruby stands for them:

| usage-lib 7.6.0 | Citation | Why |
|---|---|---|
| `Serialize` on the spec types, and `Deserialize` on `SpecChoices`, `SpecChoice`, `SpecChoiceAlias`, and `SpecComplete` | `src/spec/mod.rs:49`, `src/spec/choices.rs:10`, `:57`, `:68`, `src/spec/complete.rs:9` | serde's traits, which only Rust code that holds a serializer reaches |
| `usage::Result`, `usage::error::Result`, `miette::Result` | `src/error.rs:170`, `src/lib.rs:43`, `src/miette.rs:123` | type aliases; `Report`, also an alias, is the same class as `Miette::Error` |
| `IntoDiagnostic` | `src/miette.rs:178-189` | a trait on Rust's `Result`; Ruby code wraps an exception with `Miette::Error.new` |
| `Send` and `Sync` on every type | auto traits | translated: the extension is Ractor-safe (`lib.rs`) |
| the `clap` feature's conversions | `src/spec/mod.rs:1663-1694`, `src/spec/cmd.rs:1553` | they read clap's types, which only Rust reaches ("Cargo features") |

### Impossible

| usage-lib 7.6.0 | Citation | Why |
|---|---|---|
| `ParseValue::try_as_bool_mut`, `try_as_string_mut`, `try_as_multi_bool_mut`, `try_as_multi_string_mut` | `src/parse.rs:548-614` | each answers a place inside an enum variant's payload, which the translation table's row for such a method calls impossible; Ruby code writes a new `ParseValue` into the output instead |
| `From<tera::Error> for UsageErr` | `src/error.rs:88-90` | with usage-lib's `tera` feature (which `cli-help` turns on), `#[from]` on a field of tera's `Error`, a type of another crate that usage-lib does not re-export and no Ferro gem binds, so the translation table's row for such an impl calls it impossible; `UsageErr::TeraError`, the variant, is bound and holds `nil`, and only usage-lib makes one |
