<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-runtime

ferro-runtime is how every Ferro gem's native layer shares one copy of
magnus, rb-sys, and Rust's standard library
([ADR 007](../../../../docs/contributors/adr/007.md)). It doesn't bind a crate.
This document holds what spans its files: why the build has two crates,
how the libraries are linked and found, and what rb-sys needs exported.
Citations are `file:line` in rb-sys 0.9.130 and rb_sys 0.9.130, the
versions the gem locks.

## Two crates

`ferro_runtime_core` is a Rust `dylib`, the shared library a gem's native
layer links. A `dylib` carries Rust's metadata, so a crate that depends on
it compiles against the magnus and rb-sys inside it, and it exports every
public Rust symbol of the crates it holds. It can't be the Ruby extension:
rb_sys builds and installs one `cdylib` with an `Init_` function
(`cargo_builder.rb:206-216`), and a `cdylib` exports nothing to another
Rust crate.

`ferro_runtime` is that `cdylib`. Loading it makes the loader load the
shared library and the standard library, so they are in the process
before any other Ferro gem's extension, which finds them already loaded by
name. It does one thing beyond that, defining `Ferro::Runtime::RUSTC` from
the shared library's constant, which also proves it called into it.

## One standard library

rustc links a `dylib` with Rust's standard library as a shared library,
and links every crate that depends on a `dylib` the same way, so the
extension and the shared library share one standard library with no flag
of the build's. A crate that held a copy of `std` beside them would
fail to link. Checked with rustc 1.100.1 on macOS arm64, with and without
`-C prefer-dynamic`: both libraries import `libstd-<hash>.dylib` either
way.

## How Cargo is run

rb_sys's usual command is `cargo rustc`, with the link arguments of Ruby's
own C compiler after `--`, for the extension alone. On Windows x64 that
compiler is the UCRT64 GCC, which can't link for Rust's gnullvm target, and
the arguments reach only the extension, never the shared library. So each
crate's `build.rs` sets every link argument, and `extconf.rb` sets
`use_cargo_build`. rb_sys 0.9.130 then writes a command that has neither
the manifest path nor `RB_SYS_EXTRA_CARGO_ARGS` (`mkmf.rb:168-181`), so
`extconf.rb` writes both into the Makefile's command, and fails if rb_sys
stops writing the line it replaces. A gem that links the library builds
its extension the same way, for the same reason, through the same code,
`ext/ferro_runtime/build.rb`.

## Where each library is found

`make` copies the shared library and the standard library beside the
extension, and `make install` installs all three, so the same files sit
together in a RubyGems install, in rake-compiler's copy in `lib/`, and in
a precompiled gem's folder for each Ruby ABI. Each system finds them
there in a way of its own:

- macOS: each library's install name is `@rpath/<name>`, and the
  extension and the shared library carry an rpath of `@loader_path`.
- Linux: the shared library's soname is its file name, and both carry a
  runpath of `$ORIGIN`.
- Windows: nothing in a DLL says where its dependencies are, and Windows
  doesn't search the folder of the DLL that imports one, so
  `lib/ferro/runtime.rb` adds the extension's folder to the DLL search
  before it requires the extension. RubyInstaller's Ruby searches only
  the folders `RubyInstaller::Runtime.add_dll_directory` adds; the Ruby
  4.1 that `tasks/windows_ruby.rb` builds has no RubyInstaller and
  searches `PATH`. Both were checked on a Windows x64 machine, with a
  probe built for gnullvm, on RubyInstaller 4.0.10-1 and that Ruby 4.1.

Once a library is loaded, each system's loader answers a later request
for it with the loaded one: dyld by install name, glibc by soname, and
Windows by module name. That is what lets a gem's extension that records
only those names find the runtime's copy.

## rb-sys's C fallbacks

For a Ruby newer than its Rust implementations of Ruby's inline functions,
rb-sys compiles C versions of them, `impl_*`, from
`src/stable_api/compiled.c` (`build/stable_api_config.rs:66-79, :114-121`), and its
`#[inline]` wrappers call them. A crate that inlines a wrapper calls the C
function by name, so it has to be exported from the shared library.
rustc writes a `dylib`'s export list from its Rust symbols alone, so
`build.rs` adds them:

- macOS: `-exported_symbol,_impl_*`.
- Linux: a second version script, `{ global: impl_*; };`, beside rustc's
  own. GNU ld refuses a second version script ("anonymous version tag
  cannot be combined with other version tags", checked on Linux x86_64
  with `-fuse-ld=bfd`), so the library links with the LLD rustc ships, by
  `-fuse-ld=lld` and its `gcc-ld` folder. x86_64 Linux links with that LLD
  by default; aarch64 Linux uses GNU ld by default.
- Windows: LLD's MinGW driver doesn't take a pattern, so each name is given
  with `-Xlink=-export:`. `fallbacks.txt` lists them, and
  `test/test_fallbacks.rb` fails when the list and rb-sys's `compiled.c`
  differ.

None is compiled on a Ruby rb-sys has a Rust implementation for, 4.0 and
older at 0.9.130, and naming an export that doesn't exist fails the link
on Windows. So `build.rs` exports them only for a newer Ruby, by
`DEP_RB_VERSION_GT_4_0`, and the test fails when rb-sys gains a newer
Rust implementation than the one in `build.rs`.

The shared library holds `compiled.c`'s functions only because magnus's
own code calls some of them, which makes the linker take the whole
object; `test/test_fallbacks.rb` fails if one is missing from the
exports.

## A gem that links the library

A gem whose extension links the shared library, as ferro-url's does,
compiles its crate against the library's crate, `ferro_runtime_core`. Its
extension then imports the library's symbols by the names rustc gives
them, and rustc names each with a hash that Cargo makes of the crate's
name, version, features, and source, and of the same for each crate below
it. For a path package, the source in that hash is the package's path
relative to the workspace's root, or its whole path when it lies outside
the workspace (Cargo 1.99, `SourceId::stable_hash`). So the names agree
only where the dependent builds the library's crates from the same
release, with the same features, at the same relative paths.

So the dependent's workspace holds a copy of the runtime's shared crates
at the paths they have here, `ext/ferro_runtime_core` and
`vendor/magnus_runtime` (`FerroRuntimeBuild::SHARED`), and its
`Cargo.toml` takes them by those paths, magnus by `[patch.crates-io]`.
Its `extconf.rb` finds the runtime, loads `ext/ferro_runtime/build.rb`
from it, and copies them from that runtime, so the copy is the source the
installed library was built from. It finds the runtime given as
`--with-ferro-runtime-dir`, as the packaging check and the precompiled
build give it; else beside the gem in a checkout of the repository, as
Bundler makes of a git source; else installed, at the version a constant
of the `extconf.rb` names, which Cutter writes with the runtime's version.
In the repository, the Rakefile copies them as it loads
(`FerroGem#shared`, `#takes`), and a copy that matches is left with its
files' times, so the one target folder every gem compiles into builds
the library's crates once for the runtime and its dependents.

The build of the dependent's crate is the runtime's only if every crate
below the library is the same release with the same features in both.
`ferro_runtime_core` asks magnus for the union of the features its
dependents ask of it (ADR 007, item 5), and each dependent's lockfile
locks the runtime's versions of them; the dependent's tests compare the
two builds with `cargo tree` and load its extension with every symbol
bound at once.

Other ways were weighed:

- **A path dependency on the runtime's own folder,** installed or beside
  the gem. Cargo hashes a path outside the workspace whole, so the names
  would change with where the runtime is installed.
- **The compiled crate, handed to rustc with `--extern`.** Cargo has no
  way to depend on a compiled crate, so the flag would go through
  `RUSTFLAGS`, which reaches every crate of the build, and the runtime
  would ship the metadata of every crate below the library, magnus's
  procedural macros among them, for each Ruby and rustc.
- **A copy of the runtime's crates in each dependent's package,** written
  as the gem is packaged. It would be the runtime's source at the
  dependent's commit, which need not be the release installed beside it:
  a change the runtime's CHANGELOG doesn't list keeps its version, and the
  two would load together without an error (ADR 007, "Consequences").
- **A registry for the shared crates,** so that their source is no path.
  The patched magnus inside them is a path package all the same, and each
  install would need an index of its own.

## One rustc

Rust's ABI and its symbol names change with the compiler, so the shared
library links only with crates the same rustc built. `toolchain.rb` holds
the release `mise.toml` pins, and `extconf.rb` stops a build with any
other; `Ferro::Runtime::RUSTC` is what a gem that compiles at install
compares its own rustc with. On Windows x64 the build is for
`x86_64-pc-windows-gnullvm`, whose standard library doesn't import a GCC
runtime DLL, linked by llvm-mingw's clang, and `extconf.rb` stops a build
that lacks either. A gem that links the library stops a build whose
`rustc -V` differs from `Ferro::Runtime::RUSTC` at all, its commit
included.

## Tests

`ferro_runtime_core` has no test target: Cargo gives a build script's
link arguments to every target of the package, and a test executable
can't take a library's install name. The Ruby tests check the library as
built: what it exports, that the extension fails to load without either
library beside it, and the toolchain checks, given each machine's facts
as values.

## What it doesn't do

The extension doesn't mark itself Ractor-safe, since it defines no
methods; a Ferro gem that links the shared library marks its own
extension. The runtime keeps no list of the gems that link it: each such
gem requires its exact version, and its `extconf.rb` checks the rustc.
