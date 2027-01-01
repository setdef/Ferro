<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-kdl are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the gem
follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for its
own API. Releases are tagged `ferro-kdl/vX.Y.Z`.

## [Unreleased]

## [0.9.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.9.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`. A `dup`, a `clone`, or a copy for another Ractor may abort the process instead, which skips every `ensure`.

## [0.8.2] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/kdl"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.8.1] - 2026-12-30

### Fixed

- `gem install` and Bundler install ferro-kdl from RubyGems.org. With 0.8.0, `gem install` stopped with "ferro-kdl requires" and the name of a gem, and Bundler raised `APIResponseMismatchError`, because the RubyGems.org index left out some of the gems that 0.8.0 requires. Install this release or a later one.

## [0.8.0] - 2026-12-30

### Added

- ferro-kdl carries kdl, with the crates only kdl uses, as a shared library beside its extension, so another Ferro gem whose Rust is built against that library uses the same copy of the crate. It takes and makes a document, a node, an entry, an identifier, or any other value or error of the gem's as the crate's, and it runs with the features you installed ferro-kdl with, `v1` and `v1-fallback` among them. Where you have since installed ferro-kdl with others, requiring that gem raises `LoadError`, which says to install it again from source.

### Changed

- **Breaking:** Requires ferro-memchr, ferro-cfg_if, ferro-once_cell, ferro-num_traits, ferro-serde_core, ferro-serde, ferro-unicode_width, and ferro-miette, each at one exact version, and loads them before its extension, beside ferro-std, ferro-rb_sys, ferro-bytes, and ferro-magnus. Each carries one Rust crate as a shared library that every Ferro gem in a process uses, where ferro-kdl's extension held a copy of each crate. A precompiled gem installs with the precompiled gems of those twelve. Update every Ferro gem in an app together, since they require each other at exact versions.
- The gem depends on serde 1.0.230, where it depended on 1.0.229.

### Fixed

- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.7.0] - 2026-12-29

### Changed

- **Breaking:** Requires ferro-std 0.1.0, ferro-rb_sys 0.1.0, ferro-bytes 0.1.0, and ferro-magnus 0.1.0, each at that exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses: Rust's standard library, rb-sys, bytes, and magnus. So installing with Bundler takes one `git` block that lists ferro-kdl and these four gems, as the README shows, and each precompiled gem installs with the precompiled gems of those four.
- **Breaking:** Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc, where any rustc from 1.95 on built the gem. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- **Breaking:** each precompiled gem holds its Ruby 4.1 extension compiled for Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), where it held one for Ruby 4.1.0-preview1 on Linux and macOS and, on Windows, one for Fledge's build of Ruby's master of 2026-12-08 (commit fa7fcd4952). RubyGems offers each precompiled gem to Ruby 4.0 and 4.1, where it offered it to no Ruby from 4.1.0 on. On a prerelease of Ruby 4.1.0 or a build of Ruby's master, `require` raises `LoadError`, which says to install from source with Bundler, as "Installation" in the README shows. On Windows, the extension passes String and Array lengths as 64-bit numbers, so use it only on Outfit's build: a Ruby 4.1 that takes 32-bit lengths, such as one compiled with GCC from Ruby's source, loads it and then reads wrong lengths.
- Installing the gem with Bundler from its git repository needs `submodules: true` on the Gemfile line, as the README's Gemfile lines show, since Bundler builds ferro-magnus against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.

### Fixed

- On a Ruby whose ABI a precompiled gem lacks an extension for, the `LoadError` that `require` raises says to install from source with Bundler, and gives the address of the README that shows how. It said to run `gem install ferro-kdl --platform ruby` or to add `force_ruby_platform: true` to the Gemfile. The gem is not on RubyGems.org, so that `gem install` doesn't find it.

## [0.6.0] - 2026-12-12

### Removed

- The precompiled gems for Linux with musl, `x86_64-linux-musl` and `aarch64-linux-musl`, are no longer built, so a release has no gem file for either. On Linux with musl, as on Alpine, install the source gem, which compiles the extension and needs Rust and libclang.

## [0.5.0] - 2026-12-11

### Changed

- **Breaking:** on Windows, each precompiled gem holds its Ruby 4.1 extension compiled for Fledge's build of Ruby's master of 2026-12-08 (commit fa7fcd4952), the Ruby Fledge's Windows apps run on, where it held one for RubyInstaller's head build of 2026-11-10. On that head build, requiring the gem raises `LoadError`, where it loaded. There, install the source gem, which compiles its extension for the Ruby that installs it: `gem install ferro-kdl --platform ruby`, or in a Gemfile, `gem "ferro-kdl", force_ruby_platform: true`.

### Fixed

- On Ruby 4.0, Ractors that read structs with `De.from_str(type, text)` at once could crash the process with a segmentation fault in the garbage collector.
- On ARM64 Windows, the precompiled gem's extension no longer imports `libunwind.dll`, a DLL Windows doesn't have, so requiring the gem works on a computer without one, where it raised `LoadError`.

## [0.4.0] - 2026-12-06

### Added

- `De.from_str(type, text)`, `Se.to_string(type, value)`, and `Se.to_document(type, value)`, which take the type a Rust caller names, described in serde's data model, so the crate's special field names (`#0`, `#args`, `#rest`, `#@name`, `#name`, `#type`), enum variants, tuples, structs, and integer widths reach Ruby: a struct is a `Data` class, a unit variant a Symbol, and a variant that holds a value a Hash of one pair. A type may hold itself as a Rust type can, and a document the crate would read round it without end, or a value `Se` would walk round it without end, raises `ArgumentError`, naming the cycle. A name that holds a NUL byte, a `Data` class's included, raises `ArgumentError`.
- std's `Error` on `KdlError`, `KdlDiagnostic`, `De::Error`, and `Se::Error`: `source`, which answers `nil`, and `description`, which answers std's default text and warns as deprecated. `KdlDiagnostic#cause`, which answers what `source` does, warns as deprecated too; on the three exceptions `cause` stays Ruby's `Exception#cause`.
- Every precompiled gem holds an extension compiled for Ruby 4.0 beside the one for the 4.1 prerelease it held (4.1.0-preview1 on macOS and Linux, RubyInstaller's head build of 2026-11-10 on Windows), and requires Ruby `>= 4.0, < 4.1.0`, so Ruby 4.0 installs and loads it where it compiled the source gem.

### Changed

- **Breaking:** `KdlNode#iter_mut` and `#iter_children_mut` yield the crate's mutable iterator, `EntryIterMut` or `ChildrenIterMut`, to the block once, instead of each entry or child in turn, and answer what the block answers instead of the node. Its `next`, `peek`, and `each` lend each item as a copy of your own and store it once it stops being the current one, the last when the block ends; `debug` answers the crate's `Debug` text; `rewind`, `dup`, and `clone` raise `TypeError`; and once the block ends, every method raises `IOError`.
- **Breaking:** `EntryIter` and `ChildrenIter`, which `KdlNode#iter` and `#iter_children` answer, are `Ferro::Kdl::EntryIter` and `Ferro::Kdl::ChildrenIter`, where kdl re-exports them at its root, instead of `Ferro::Kdl::KdlNode::EntryIter` and `Ferro::Kdl::KdlNode::ChildrenIter`. The old paths are gone.
- A precompiled gem keeps its compiled extension in a folder named for the Ruby ABI it was compiled for (`RbConfig::CONFIG["ruby_version"]`). On a Ruby whose ABI it holds no extension for, requiring the gem raises `LoadError`, which says to install the source gem (`force_ruby_platform: true`), where loading the extension failed (on Windows, with `127: The specified procedure could not be found`).

### Fixed

- Two Ractors that made the first instances of a `Data` class of the gem at once could fail with `TypeError` ("corrupted struct") on Ruby 4.1.0-preview1; the gem now reads the members of each when it loads.
- `Se.to_string` and `Se.to_document` raise `ArgumentError` for data nested more deeply than the crate's serializer can recurse on the gem's 256 MiB stack (on macOS, past about 225,000 levels of nested Hashes), where the process ended.

## [0.3.0] - 2026-12-05

### Added

- Precompiled gem for Windows on arm64 (`aarch64-mingw-ucrt`), which installs with no Rust.
- `De.from_str`, the crate's `de::from_str`, which reads a document as Hashes, Arrays, Strings, Integers, Floats, `true`, `false`, and `nil`, and `De::Error`, with its `span`, `diagnostic`, `debug`, and `De::Error.from`.
- `De::Error.missing_field`, `.duplicate_field`, `.unknown_field`, `.unknown_variant`, `.invalid_length`, `.invalid_type`, and `.invalid_value`, serde's provided constructors of `de::Error`, which answer an error that holds serde's message alone. The last two take serde's `Unexpected` as a Symbol for a variant that holds nothing (`:Seq`) or a one-pair Hash for one that holds a value (`{Bool: true}`).
- The crate's `serde` feature is built in, and the gem depends on serde 1.0.229.
- `Se.to_string` and `Se.to_document`, the crate's `se::to_string` and `se::to_document`, which write Hashes, Arrays, Strings, Integers, Floats, `true`, `false`, and `nil` as KDL, and `Se::Error`, with its `debug`; a Hash or an Array that holds itself raises `ArgumentError`.
- The crate's `v1` feature, offered at install (`gem install ferro-kdl -- --features=v1`), which links kdl 4.7.1 and its dependencies (miette 5, thiserror 1, and once_cell): `parse_v1` on `KdlDocument`, `KdlNode`, `KdlEntry`, and `KdlIdentifier`, defined only in that build, and `Ferro::Kdl::FEATURES`, which lists what the build has. Precompiled gems carry the defaults, without it. A KDL 1 parse's memory grows with the square of the nesting depth, about 0.5 KB times the depth squared. In that build, `KdlEntry#autoformat` rewrites an entry that `keep_format` marked as KDL 2, as `ensure_v2` does, so a String a bare identifier can write loses its quotes.
- `KdlDocument.v1_to_v2` and `KdlDocument.v2_to_v1`, which convert a document's text between KDL 1 and KDL 2, and `ensure_v1` on `KdlDocument`, `KdlNode`, and `KdlEntry`, which rewrites a tree in KDL 1's syntax in place, answering `nil`; each exists only in a build with `v1`. `ensure_v1` cuts an Integer in an entry with no format to 64 bits, as the crate does.
- miette's `Diagnostic` trait, which the crate implements for `KdlError`, `KdlDiagnostic`, and `De::Error`: `code`, `severity`, `help`, `url`, `source_code`, `labels`, `related`, and `diagnostic_source` on each, where on `KdlDiagnostic` the trait's `help` and `severity` are the class methods `KdlDiagnostic.help` and `.severity`, since its fields have those names. A labeled span is a Hash of `label`, `span`, and `primary`.
- The crate's `v1-fallback` feature, offered at install (`gem install ferro-kdl -- --features=v1-fallback`), which implies `v1`: `parse` on `KdlDocument`, `KdlNode`, `KdlEntry`, and `KdlIdentifier` reads KDL 1 where KDL 2 fails, and so does `from_str` on all of them but `KdlNode`, as in the crate, and `De.from_str`, which reads KDL 1 text as data. `Ferro::Kdl::FEATURES` lists `"v1-fallback"` in that build. Precompiled gems carry the defaults, without it, and a KDL 1 parse, `De.from_str`'s included, costs the memory `parse_v1` does.

### Fixed

- `KdlError.new`, `KdlDiagnostic.new`, and the three format classes' `new` raise `TypeError` at once for a field of the wrong class, where `KdlError.new(input: 5, diagnostics: [])` kept `-5` and `diagnostics: "abc"` failed later with `NoMethodError`.
- `KdlIdentifier.from` and `KdlEntry.from`, called on a subclass with an instance of the base class, answer an instance of the subclass, a copy for an entry, as every other constructor does, where they answered the instance given.
- `KdlDocument#to_s`, `#len`, and `#is_empty`, and `KdlNode#to_s`, raise `RangeError` ("Formatting argument out of range") instead of `Error` ("kdl panicked: ...") for a node without format data 16,385 levels below the one printed.
- On Windows, installing from a git source or from the packaged gem under a deep folder (a path past 260 characters) no longer fails to compile with "unable to copy file" from `gcc-ar`: the build uses a short folder of the temporary folder.

### Changed

- **Breaking:** `KdlNode#iter_mut` and `#iter_children_mut` yield the crate's mutable iterator, `KdlNode::EntryIterMut` or `KdlNode::ChildrenIterMut`, to the block once, instead of each entry or child in turn, and answer what the block answers instead of the node. Its `next`, `peek`, and `each` lend each item as a copy of your own and store it once it stops being the current one, the last when the block ends; `debug` answers the crate's `Debug` text; `rewind`, `dup`, and `clone` raise `TypeError`; and once the block ends, every method raises `IOError`.
- The README and CHANGELOG are CC-BY-4.0 instead of CC-BY-SA-4.0, as the gem's code is permissive.

## [0.2.0] - 2026-12-04

### Added

- `KdlDocument.new` and `.default`, `KdlNode.new`, `KdlEntry.new`, and `KdlEntry.new_prop`, the crate's constructors.
- `FormatConfig` and `FormatConfigBuilder`, the crate's formatting configuration and its builder.
- `KdlDocument#autoformat_config` and `KdlNode#autoformat_config`, which format by a `FormatConfig`; an `indent_level` the crate cannot add one to raises `RangeError` instead of panicking or wrapping.
- `KdlError#debug` and `KdlDiagnostic#debug`, the crate's derived `Debug`.

### Changed

- **Breaking:** `KdlNode#sort_by` reads its block's answer as `Array#sort` does, so a Float, a Rational, or any object that compares with 0 sorts, and `nil` raises `ArgumentError` where release 0.1.4 raised `TypeError`; `#sort_by` and `#sort_by_key` raise in `Array#sort`'s words.

### Fixed

- A change refused while its receiver lends a place, or because the receiver is frozen, no longer raises `SystemStackError` on a thread other than the main one when its argument or the block's copy nests deeply.
- A `KdlNode#sort_by` or `#sort_by_key` called from inside another sort's block no longer makes the outer sort print a panic to standard error when it raises `ArgumentError` for a comparison that is not a total order.
- `KdlNode#iter_mut` and `#iter_children_mut` lend the node for the whole call, so a change from another thread between two items raises `RuntimeError` instead of moving the items, which lent one twice or skipped one.
- An exception raised while a `&mut` accessor, `retain`, or a sort stores its block's result, or one another thread raises as the loan starts, no longer leaves the lender refusing every later change with `RuntimeError`.
- A `&mut` accessor, `retain`, or a sort whose block freezes the lender raises `FrozenError` and stores nothing, as `Array#map!` does, instead of changing the frozen value.
- A copy that a store refuses with `TypeError` is left unfrozen, with any object of the caller's in a lent Array.

## [0.1.4] - 2026-12-04

### Added

- `KdlDocument#set_span`, `#set_format`, `#clear_format`, `#clear_format_recursive`, `#autoformat`, `#autoformat_no_comments`, and `#ensure_v2`, which change the document in place and answer `nil`.
- `KdlNode#set_name`, `#set_ty`, `#set_span`, `#set_children`, `#clear_children`, `#set_format`, `#clear_format`, `#clear_format_recursive`, `#autoformat`, `#autoformat_no_comments`, `#ensure_v2`, and `#clear`, which change the node in place and answer `nil`.
- `KdlEntry#set_name`, `#set_value`, `#set_ty`, `#set_span`, `#set_format`, `#clear_format`, `#keep_format`, `#autoformat`, and `#ensure_v2`, which change the entry in place and answer `nil`.
- `KdlNode#name_mut`, `#ty_mut`, `#entries_mut`, `#entry_mut`, `#get_mut`, `#children_mut`, `#ensure_children`, and `#format_mut`, and `KdlEntry#name_mut`, `#value_mut`, `#ty_mut`, and `#format_mut`, which lend the place to a block and store what it changed or answered, and answer a frozen copy without one.
- `KdlDocument#get_mut`, `#get_arg_mut`, `#nodes_mut`, and `#format_mut`, which lend the place to a block and store what it changed or answered, and answer a frozen copy without one.
- `KdlNode#iter_mut` and `#iter_children_mut`, which lend each entry or child to a block in turn and store it when that call ends, and answer what `#iter` and `#iter_children` answer without one.
- A change to a document, a node, or an entry while one of its `&mut` accessors' blocks runs raises `RuntimeError`.
- `KdlNode#push`, `#insert`, `#remove`, `#retain`, `#sort_by`, `#sort_by_key`, and `#[]=`, which raise `ArgumentError` or `IndexError` with the crate's text where the crate panics, and `KdlEntry.from`.
- Precompiled gems for Linux on x86_64 and arm64 with musl (`x86_64-linux-musl` and `aarch64-linux-musl`), which install with no Rust.

## [0.1.3] - 2026-12-04

### Fixed

- Ractors that each make their first `KdlDocument`, `KdlNode`, `KdlEntry`, or `KdlIdentifier` at once no longer hang the process.

### Added

- Precompiled gems for macOS on arm64, Linux on x86_64 and arm64 (glibc 2.28 or newer), and Windows on x64, which install with no Rust and carry `NOTICE` and `LICENSE-DEPENDENCIES.md`.

## [0.1.2] - 2026-12-03

### Added

- `KdlValue`, the crate's value type: the classes `KdlValue::String`, `::Integer` (128 bits), `::Float`, and `::Bool`, and the constant `KdlValue::Null`, with `is_*`, `as_*`, `to_s`, `debug`, `==`, `eql?`, `hash`, `<=>`, `<`, `<=`, `>`, `>=`, and `KdlValue.from`.
- `KdlIdentifier`, the crate's identifier type: `from`, `parse`, `from_str`, `value`, `set_value`, `repr`, `set_repr`, `span`, `set_span`, `len`, `is_empty`, `clear_format`, `autoformat`, `to_s`, `debug`, `==`, `eql?`, and `hash`.
- `NodeKey`, the crate's key of a node's entry: `NodeKey::Key`, `NodeKey::Index`, `NodeKey.from`, `debug`, and `==`.
- `KdlDocument` readers, each answering a frozen copy: `nodes`, `get`, `get_arg`, `iter_args`, `iter_dash_args`, `span`, `format`, `len`, and `is_empty`.
- `KdlNode`, the crate's node: `parse`, `from_str`, `name`, `ty`, `span`, `entries`, `entry`, `get`, `children`, `format`, `len`, `is_empty`, `to_s`, `debug`, `==`, `eql?`, and `hash`, and `[]`, which raises `IndexError` or `KeyError` where the crate's `Index` panics.
- `KdlNode#iter` and `#iter_children`, answering `KdlNode::EntryIter` and `KdlNode::ChildrenIter`, Enumerator subclasses with `debug`, and `KdlDocument#each`, which yields copies of the nodes and leaves the document as it was.
- `KdlEntry`, the crate's entry: `parse`, `from_str`, `name`, `ty`, `value`, `span`, `format`, `len`, `is_empty`, `to_s`, `debug`, `==`, `eql?`, and `hash`.
- `KdlDocumentFormat`, `KdlNodeFormat`, and `KdlEntryFormat`, the formatting a document, a node, and an entry were read with, as `Data` classes with `default` and `debug`.

## [0.1.1] - 2026-12-02

### Fixed

- A document nested up to about 41,000 levels, or with a block comment of up to about 500,000 characters, parses, prints, compares, hashes, and is freed on any Ruby thread, where 160 to 1,300 levels raised `SystemStackError`, hung the thread, or ended the process. Parsing now starts a thread with a 256 MiB stack, and so do the other calls on a document nested more than 64 levels.

## [0.1.0] - 2026-12-01

### Added

- `Ferro::Kdl::KdlDocument` binding kdl 6.7.1: `parse`, `parse_v2`, and `from_str` read a KDL version 2 document, `to_s` prints it with the comments, spacing, and number formats it was read with, and `debug`, `==`, `eql?`, `hash`, `dup`, and `clone` follow the crate's impls. Parsing and printing run with Ruby's global VM lock released. The rest of the crate (the document's nodes, `KdlNode`, `KdlEntry`, `KdlIdentifier`, `KdlValue`, the formatting types, `serde`, `v1`, and `v1-fallback`) is not bound yet.
- `KdlError`, an exception with the text and the `KdlDiagnostic` of each fault, and `KdlDiagnostic`, a `Data` value with the crate's fields. A diagnostic's `span` is a Range of byte offsets that `String#byteslice` reads, and its `severity` is a Symbol. A panic inside kdl raises `Ferro::Kdl::Error` instead of ending the process.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-kdl/v0.9.1...HEAD
[0.9.1]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.9.1
[0.9.0]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.9.0
[0.8.2]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.8.2
[0.8.1]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.8.1
[0.8.0]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.8.0
[0.7.0]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.7.0
[0.6.0]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.6.0
[0.5.0]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.5.0
[0.4.0]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.4.0
[0.3.0]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.3.0
[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.2.0
[0.1.4]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.1.4
[0.1.3]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.1.3
[0.1.2]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.1.2
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-kdl/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/commit/98f5c393691103cf7b9760b6537447f9fb54cb01
