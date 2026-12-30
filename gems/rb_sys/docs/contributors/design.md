<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-rb_sys

ferro-rb_sys binds rb-sys, the crate of bindings to Ruby's C API, so that
a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #501). It is the
first gem whose crate comes from crates.io and whose copy other gems'
extensions use; ferro-std, whose copy of `std` comes with rustc, is the
first of all. This document holds what spans its files: what the shared
library is, how it is linked, how each system's loader finds it, what
rb-sys needs exported, and what another gem's build has to match to use
it. Citations are to rb-sys 0.9.130, rb_sys 0.9.130, rustc 1.100.1, and
Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_rb_sys_dylib` is a Rust `dylib` that depends on rb-sys from
crates.io and does nothing but re-export it. rustc links rb-sys into the
library and exports rb-sys's public symbols from it, and the library
carries Rust's metadata, so a crate that depends on it compiles against
the rb-sys inside it. `ext/ferro_rb_sys` is the extension Ruby loads, a
`cdylib` that calls Ruby's C API through the library: rb_sys builds and
installs one `cdylib` (`cargo_builder.rb:206-216`), and a `cdylib`
exports nothing to another Rust crate. Loading the extension makes the
loader load the library, so it is in the process before any other Ferro
gem's extension, which finds it already loaded by its name.

The extension calls Ruby's C API through rb-sys alone, with no magnus:
magnus gets a gem of its own (#511), and a magnus linked into this
extension would be a second copy beside it.

Another way lost:

- **rb-sys itself as the dylib,** its `crate-type` changed by a patch, as
  the gems take magnus from `vendor/`. The gem would bind a crate that
  isn't the release on crates.io, and the patched crate would be a path
  package, whose path relative to its workspace's root Cargo hashes into
  the names of rb-sys's symbols, so every gem that uses the library
  would need the crate at the same path ("A gem that uses ferro-rb_sys").
  The `dylib` around rb-sys defines none of its own symbols, so Cargo's
  hash of its path is in no name another gem imports.

## How the libraries are linked

The library has to use the shared library of `std` that ferro-std
carries. rustc 1.100.1 links a `dylib` with `std`'s rlibs unless
`-C prefer-dynamic` reaches it, and the extension, which links `std` as
a shared library, then fails to build, with `cannot satisfy dependencies
so ... only shows up once` for each crate of `std` (checked on macOS
arm64). rb_sys hands the arguments after `cargo rustc --` to the
extension's crate alone (`cargo_builder.rb:68-88`), so `extconf.rb` gives
the flag to every crate through rb_sys's `extra_rustflags`, which its
Makefile exports as `RUSTFLAGS`. Cargo 1.100.1 hashes `RUSTFLAGS` into the
names of a crate's files and not into the names of its symbols: rb-sys's
crate hash in its mangled names was the same with the flag and without
it. Where there is no `--target`, the flag reaches the build scripts
too, which then link `std` as a shared library, and Cargo 1.100.1 runs
them all the same (checked on macOS arm64 and Linux x86_64).

Every other argument is ferro-std's: `extconf.rb` loads
`FerroStdToolchain` from the ferro-std that `needs.yml` lists, beside the
gem in a checkout of the repository or else installed, and builds with
its rustc check, target, and `rustc_args`, as ferro-std's design
document describes for a gem that uses ferro-std.

The extension refers to rb-sys's `ruby_abi_version`, which Ruby looks up
through the extension's handle before it initializes an extension, on a
Ruby that isn't a release (Ruby 4.1.0-preview1's `dln.c`,
`dln_load_and_init`), and which rb-sys defines in the library. Without
the reference, the extension refers to nothing in the library: rustc
links with `--as-needed` on Linux, and the linker gives a Windows DLL an
import only for what it refers to, so on both systems the extension
then didn't depend on the library, and on Linux Ruby refused it,
"undefined symbol: ruby_abi_version".

Cargo leaves the library where it leaves the extension, as
`libferro_rb_sys_dylib.so`, `libferro_rb_sys_dylib.dylib`, or
`ferro_rb_sys_dylib.dll`: Cargo leaves the hash out of the file name of
a path package's `dylib`. `make` copies it beside the extension, and `make install`
installs it where it installs the extension.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_rb_sys_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/rb_sys.rb` adds the extension's folder to the DLL
  search before it requires the extension, with ferro-std's `DllFolders`,
  which takes an extension's name and finds its folder, as ferro-std's
  Ruby does for ferro-std's extension (ferro-std's design document,
  "Where the library is found").

`std`'s shared library isn't beside them: `lib/ferro/rb_sys.rb` requires
`ferro/std` first, and each system's loader answers the extension's and
the library's request for `std` with the copy ferro-std loaded.

Two other ways for Windows lost:

- **A copy of `DllFolders` in this gem,** as a gem carries a copy of what
  several gems share in their build (`repository.md`, "Builds"). Every
  gem whose crate others use carries a library beside its extension, so
  each would carry the same class and its tests. ferro-rb_sys requires
  ferro-std at its exact version, so ferro-std's class is the one of the
  release the gem was built with.
- **Loading the library by its path before the extension.** Ruby can do
  that only through Fiddle, which ferro-std's design document records as
  the way it rejected for the same job.

## rb-sys's C fallbacks

For a Ruby newer than its Rust implementations of Ruby's inline
functions, Ruby 4.1 here, rb-sys compiles C versions of them, `impl_*`,
from `src/stable_api/compiled.c` (`build/stable_api_config.rs:66-79,
114-121`), and its `#[inline]` wrappers call them. A crate that inlines a
wrapper calls the C function by name, and rustc links none of rb-sys's
objects into a crate that takes rb-sys from the library, so the library
exports them. rustc writes a `dylib`'s export list from its Rust symbols alone,
so `ext/ferro_rb_sys_dylib/build.rs` adds them:

- macOS: `-exported_symbol,_impl_*`.
- Linux: a second version script, `{ global: impl_*; };`, beside rustc's
  own. GNU ld refuses a second version script ("anonymous version tag
  cannot be combined with other version tags", #470), so the library
  links with the LLD rustc ships, by `-fuse-ld=lld` and its `gcc-ld`
  folder, or on musl with the one on `PATH` ([ferro-std's
  design](../../../std/docs/contributors/design.md), "Linux with musl").
- Windows: LLD's MinGW driver takes names, not patterns, so
  `fallbacks.txt` lists each name for `-Xlink=-export:`, and
  `test/test_fallbacks.rb` fails when the list and the locked rb-sys's
  `compiled.c` differ. On Windows the
  library also links Ruby's DLL, which rb-sys's build script reports
  (`DEP_RB_LIB`, `DEP_RB_LIBDIR`), since rb_sys hands it to the
  extension's crate alone.

None is compiled on a Ruby rb-sys has a Rust implementation for, 4.0 and
older at 0.9.130, and naming an export that doesn't exist fails the link
on Windows, so `build.rs` exports them only for a newer Ruby, by
`DEP_RB_VERSION_GT_4_0`.

## rb-sys's features

Cargo hashes a crate's features into the names of its symbols, so every
crate that uses the library builds rb-sys with the library's features. The
library asks rb-sys for its default, `stable-api-compiled-fallback`,
and for the three features magnus 0.9.4 asks for, `bindgen-rbimpls`,
`bindgen-deprecated-types`, and `stable-api`, which every Ferro gem's
build asks for today. A build that asked rb-sys for one more feature
would import names the library doesn't export.

So no feature of rb-sys can be one an installer chooses
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md),
"Built in, dropped, or offered"): a choice at one gem's install would
change the names every other gem's extension imports. Whoever binds
rb-sys's items sorts its features into those the gem builds in and those
it drops.

## Crates that only a build uses

rb-sys's build script reaches libc and memchr through bindgen, which asks
for neither crate's default features. Cargo builds a crate once for all the
build scripts and procedural macros of a workspace, with every feature that
one of them asks for. The grammar macro below usage-lib's `validation`
feature, pest_derive, asks for the default features of both, so in that
build rb-sys's build script had libc and memchr with those features, and
rb-sys and magnus had symbols of other names than their libraries export.
`ferro_rb_sys_dylib` therefore asks for both crates' default features as
build dependencies of its own. ferro-rfd's GTK4 build brought a third:
gtk4-macros asks proc-macro2, which bindgen uses, for its `span-locations`
feature, so the crate asks for that too. Every gem on this library holds the
crate, so every gem's build has them. A gem whose macro or build script asks one of
the crates below rb-sys for another feature adds it here, and every gem's
lockfile and release moves with it.

A gem whose build comes to ask for such a feature compiles, and its extension
then imports names that the libraries don't export. So every one of the
gem's tests fails in that build, as Ruby raises `LoadError` for the
extension, and CI runs the tests of each gem in each of its option sets.

Other ways lost:

- **pest_meta patched,** in the gem that uses usage-lib, to leave memchr out.
  Each gem that uses that gem's library would hold the patched crate too, at
  one path.
- **Another of Cargo's resolvers.** Resolver 2 builds the crates of build
  scripts and macros apart from those a library links, and none builds one
  macro's crates apart from another's.

## A gem that uses ferro-rb_sys

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, in a
workspace of its own, and `test/test_sharing.rb` builds it and loads it
with ferro-rb_sys and without it, where it calls rb-sys's Rust code and,
on Ruby 4.1, a C fallback.

Cargo hashes into the names of rb-sys's symbols the crate's version,
source, and features, the release profile, and the crates below it,
those of its build script among them, with their versions and features.
With rb-sys's version, features, and profile the same, two workspaces
that locked `regex` 1.13.1 and 1.13.2, which rb-sys's build script
compiles with, gave rb-sys's symbols different names (checked on macOS
arm64). So such a gem's build:

- depends on `ferro_rb_sys_dylib`, and its code refers to the crate
  (`use ferro_rb_sys_dylib as _;`), since rustc reads a dependency only
  where the code refers to it, and otherwise links rb-sys into the
  extension;
- asks rb-sys for no feature the library lacks;
- locks rb-sys and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- has this gem's release profile;
- gives every crate `-C prefer-dynamic`, as `extconf.rb` does, and uses
  ferro-std's toolchain;
- on macOS, links its extension with `-bind_at_load`; and
- requires ferro-rb_sys at its exact version, and requires
  `ferro/rb_sys` before its extension.

The dylib crate's path is in no name such a gem imports: Cargo hashes it
into the crate's own symbols, and the crate defines none. Such a gem holds
the crate at `ext/ferro_rb_sys_dylib` all the same, the path it has here
([`repository.md`](../../../../docs/contributors/design/repository.md),
"A gem that depends on another gem"). The fixture takes it from another
path, as `test/fixtures/dependent/Cargo.toml` says.

A build that misses one of these still compiles, and its extension then
imports names the library doesn't export. On Linux, where rustc links
with immediate binding, and on Windows, where the loader resolves a DLL's
imports as it loads it, Ruby's `require` of such an extension raises
`LoadError`. On macOS, `-undefined dynamic_lookup`, which leaves Ruby's
C API for the process to supply, has the linker bind every other symbol
when it is first called, and a missing one crashed Ruby with a
segmentation fault at that call; with `-bind_at_load`, dyld binds them
all as Ruby loads the extension, and a missing one raises `LoadError`.
Each was checked with a fixture that asked rb-sys for one feature more
than the library has.

A Ruby that isn't a release also has to find rb-sys's `ruby_abi_version`
through such a gem's extension ("How the libraries are linked"). The
function is in the library, so what the extension needs differs by
system:

- Linux: the extension has to depend on the library, directly or through
  a library that depends on it, as ferro-magnus's library of magnus does.
  rustc links with `--as-needed`, so the linker records a library as one
  of the extension's dependencies only where the extension refers to a
  symbol that the library defines, such as `rb_sys::ruby_abi_version`. A
  call into Ruby's C API through rb-sys's declarations doesn't count,
  since Ruby defines those functions. An extension whose only calls are
  such ones compiles, and Ruby refuses it with `undefined symbol:
  ruby_abi_version`.
- macOS: the `use` of the crate is enough. The linker records the library
  even where the extension refers to none of its symbols, and Ruby finds
  the function in it.
- Windows: the extension needs nothing for this, since Ruby doesn't look
  the function up there (Ruby 4.1.0-preview1's
  `include/ruby/internal/abi.h`).

Cargo compiles such a gem against the dylib crate's source, which this
gem ships in `ext/ferro_rb_sys_dylib`. The gem's `extconf.rb` copies it
into the gem's `ext/ferro_rb_sys_dylib` with `FerroRbSysLibraryCrate`,
from `library_crate.rb` in this gem, found beside it in a checkout or else
installed, so the gem's `Cargo.toml` gives one path for both. The copy
keeps each file's time and is left alone while it matches, so that Cargo
compiles it again only when it changes. ferro-bytes is the first such
gem, and its design document records the other ways that lost
([`gems/bytes/docs/contributors/design.md`](../../../bytes/docs/contributors/design.md),
"Reaching Ruby").

Every gem whose Rust uses another Ferro gem's shared library uses this
one too, since its Rust reaches Ruby through rb-sys, so it requires
ferro-rb_sys at its exact version. So `FerroRbSysLibraryCrate` copies the
crate of any such library, given the crate's folder and the folder it
goes to, and no gem carries a copy of the class. In the repository,
`FerroGem#library_crates` lists the crates each gem carries for others,
from which the Rakefile and the packaging check copy them as `extconf.rb`
does in an installed gem.

## Precompiled gems

A precompiled gem carries rb-sys's library beside the extension of each
Ruby ABI it holds, where the build's `make install` put it, as
ferro-std's carries `std`'s. It carries no `std`: it depends on
ferro-std's precompiled gem at its exact version, and runs on the `std`
that gem carries, so the build compiles it with ferro-std's precompiled
gem installed and checks the two together
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems"). ferro-std's precompiled gem carries Rust's notices
for `std`, and this gem's `LICENSE-DEPENDENCIES.md` lists the crates its
extension and library link.

## What it doesn't do

- It doesn't bind any item of rb-sys yet, so `Ferro::RbSys::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
