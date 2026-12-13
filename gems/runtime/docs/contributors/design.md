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
stops writing the line it replaces.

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

## One rustc

Rust's ABI and its symbol names change with the compiler, so the shared
library links only with crates the same rustc built. `toolchain.rb` holds
the release `mise.toml` pins, and `extconf.rb` stops a build with any
other; `Ferro::Runtime::RUSTC` is what a gem that compiles at install
compares its own rustc with. On Windows x64 the build is for
`x86_64-pc-windows-gnullvm`, whose standard library doesn't import a GCC
runtime DLL, linked by llvm-mingw's clang, and `extconf.rb` stops a build
that lacks either.

## Tests

`ferro_runtime_core` has no test target: Cargo gives a build script's
link arguments to every target of the package, and a test executable
can't take a library's install name. The Ruby tests check the library as
built: what it exports, that the extension fails to load without either
library beside it, and the toolchain checks, given each machine's facts
as values.

## What it doesn't do

The extension doesn't mark itself Ractor-safe, since it defines no
methods; a
Ferro gem that links the shared library marks its own extension. Nothing
here keeps a gem from linking a runtime another rustc built: that is the
dependent gem's exact version requirement and its own `extconf.rb` check.
