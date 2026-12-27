<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-regex

ferro-regex binds regex, the crate of regular expressions, so that a process
holds one copy of it ([ADR 008](../../../../docs/contributors/adr/008.md),
#519). This document holds what spans its files: what the shared library
holds, why every system loads it, which features it is built with, why its
lockfile moves with ferro-rb_sys's, and what another gem's build has to match
to use it. Citations are to regex 1.13.2, rustc 1.100.1, and Cargo 1.100.1,
the versions the gem builds with.

## Two crates

`ext/ferro_regex_dylib` is a Rust `dylib` that depends on regex from
crates.io and re-exports it, and `ext/ferro_regex` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## What the library holds

rustc links regex and three crates below it, aho-corasick, regex-automata,
and regex-syntax, into the one library. None of the three gets a gem of its
own: no Rubyist reaches them, and ferro-regex is where Ferro holds them
(#519). A gem whose other crates use one of the three gets that crate from
this library too, so it builds the crate at the version and features this gem
does. A feature named `default` counts: this gem builds aho-corasick without
it, and an extension in whose workspace a crate asks for aho-corasick's
default features imports names the library doesn't export.

memchr, which regex, aho-corasick, and regex-automata use, is in the shared
library of ferro-memchr, since other gems' programs use it too (#499), and a
crate can't use two shared libraries that each contain it (#470, "Facts").
So `ferro_regex_dylib` depends on `ferro_memchr_dylib`, which `extconf.rb`
copies into `ext/` from the ferro-memchr that `needs.yml` lists, and
`lib/ferro/regex.rb` requires `ferro/memchr` first, so that each system's
loader answers the library's request for memchr's with the copy that gem
loaded. A gem whose crate uses memchr beside regex builds it as
ferro-memchr's design document lists
([`gems/memchr/docs/contributors/design.md`](../../../memchr/docs/contributors/design.md),
"A gem that uses ferro-memchr"). `test/fixtures/dependent` asks memchr for
`std` alone.

## Where the library is found

Most of the methods of `Regex` are marked `#[inline]`, and the crate that calls
such a method compiles it. The library holds code for the rest, such as
`Regex`'s `Debug` (`src/regex/string.rs:162-167`). So every system has to load
the library, and the extension refers to that `Debug`, since the linkers of
Linux and Windows record a library only for a symbol the extension refers to
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Two crates").

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_regex_dylib.dylib`, and the extension carries an rpath of
  `@loader_path`.
- Windows: `lib/ferro/regex.rb` adds the extension's folder to the DLL search,
  with ferro-std's `DllFolders`, before it requires the extension.

## regex's features

The library is built with the crate's default features: `std`, `perf`, and
`unicode`, with what they turn on. So a gem gets the regex a Rust program
that depends on regex gets, with the Unicode tables and the faster matching
engines. Cargo hashes a crate's features into the names of its symbols, so no
feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md),
"Built in, dropped, or offered").

The library leaves out the rest:

- `perf-dfa-full` builds full DFAs, which changes how fast a match runs and
  how much memory it takes and nothing a match finds. It is off in the
  crate's defaults.
- `logging` sends messages to Rust's `log`, which only a Rust logger reads.
- `pattern` implements a trait of Rust's standard library for `&Regex`, and
  needs a nightly rustc, and `unstable` only turns on `pattern`.
- `use_std` is another name for `std`.

## ferro-rb_sys's lockfile

rb-sys's build script uses bindgen, which uses regex, and a Cargo workspace
holds one release of regex 1.x. Cargo hashes the release of each crate below
rb-sys, its build script's among them, into the names of rb-sys's symbols
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). So the regex this gem binds is also the one
that ferro-rb_sys's `Cargo.lock`, and every gem's that uses its library, locks
below rb-sys. Moving ferro-regex to another release of regex moves all of
them, and so does a move of aho-corasick, regex-automata, or regex-syntax. `test/test_lockfile.rb` fails when they differ.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, and builds as ferro-magnus's design document lists for a gem that
uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of regex, so
ferro-magnus doesn't need this gem. `make` copies the library of regex beside
the extension, and `make install` installs it there.

## A gem that uses ferro-regex

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` copies it into a folder of its own, writes the five
library crates into it, builds it, and loads it with ferro-regex and without
it. Such a gem uses ferro-magnus and ferro-memchr too, and does for each of
ferro-rb_sys, ferro-bytes, ferro-magnus, and ferro-memchr what their design
documents list. For regex it:

- holds `ferro_regex_dylib` at `ext/ferro_regex_dylib`, the path it has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-regex it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_regex_dylib` and refers to it in its code;
- asks regex, and each crate below it that the library holds, for no feature
  the library lacks;
- locks regex and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-regex at its exact version, and requires `ferro/regex`
  before its extension.

## What it doesn't do

- It doesn't bind any item of regex yet, so `Ferro::Regex::Native` is empty.
- Its library wraps none of regex's types yet, so no value of them crosses
  between gems.
- Its extension doesn't mark itself Ractor-safe, since `Native` is all it
  defines.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's install
  that its build matches the library's.
- ferro-usage_lib links a copy of regex of its own.
