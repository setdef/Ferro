<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-std

ferro-std binds Rust's standard library, `std`, the crate every Ferro
gem's Rust runs on, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #494). It is the
first gem whose copy of its crate other gems use. This document holds
what spans its files: where its copy of `std` comes from, how a build is
for another target, how the extension links it and reaches Ruby, how each system's loader finds it,
what loads the DLLs on Windows, and how another gem's extension comes to
use it. Citations are to rb_sys 0.9.130 and rustc 1.100.1, the versions
the gem builds with.

## The copy of std

ferro-std builds no `std`. Every rustc toolchain holds `std` as a shared
library for each target it has, in the folder
`rustc --print target-libdir` prints: `libstd-<hash>.so` on Linux,
`libstd-<hash>.dylib` on macOS, and `std-<hash>.dll` on Windows. That
file is the one rustc links an extension against when the extension asks
for `std` as a shared library, so it is the one the gem carries:
`extconf.rb` has `make` copy it beside the extension, and `make install`
installs it where it installs the extension. The hash stands for the
rustc build and the target, so the file's name says which rustc made it.
`rustc --print target-libdir` answers for rustc's host unless it is given
a `--target` ("Compiling for another target").

Building `std` from source would take Cargo's `-Z build-std`, which only
a nightly rustc accepts, and would give a library of another name than
the one every other gem's rustc links against.

## Compiling for another target

A build is for the target that Cargo or rb_sys was given, where that isn't
rustc's host, as when [Fledge](https://github.com/setdef/Fledge) compiles
an app's gems for another system. rb_sys then passes `--target` to Cargo,
from `CARGO_BUILD_TARGET`, `RUST_TARGET`, or `build.target` in Cargo's
configuration, so `FerroStdToolchain` asks rb_sys for its answer: it calls
`create_rust_makefile`, reads the `target` of the configuration that the
block gets, and leaves the block with `throw`, before rb_sys writes a
Makefile. The `throw` is there for the toolchain to answer before the
`extconf.rb`'s `create_rust_makefile`, whose block takes what the toolchain
says.

A release of rb_sys that keeps what it documents for an `extconf.rb` must
not stop an install, since the gems take such releases by themselves. Other
ways to take the target lost:

- **rb_sys's `CargoBuilder#target`,** the reader itself. rb_sys marks the
  class `@api private`, and any release may rename it.
- **The two variables and Cargo's configuration, read here.** It is a second
  reader, which can drift from the one that writes Cargo's command. The
  variables alone miss a target in Cargo's configuration, and the extension
  would then carry the std of another target than it is built for.
- **`r.target` in each `extconf.rb`'s block,** handed to the toolchain. The
  gems already released don't hand it over, and they build with a later
  ferro-std.

What the build is for, Linux or musl, then follows from the target's name.
Some of what the toolchain does is instead about the machine that
compiles: the folder of `ld.lld`, which runs on the host, and what musl
needs of a system that compiles on it ("Linux with musl"). A target given
that is the host counts as none.

Ruby's headers and configuration have to be the target's too, since rb-sys
reads them and rb_sys takes the linker from `RbConfig`'s `CC`. A build for
another system gets them from an `rbconfig.rb` of a Ruby for it. For
Linux, the toolchain asks that compiler what it compiles for, with
`-dumpmachine`, and refuses one for another processor or C library: a GCC
for glibc links a shared library for musl without an error, and it doesn't
load. Off Linux, a compiler for another system fails at the link, and
rustc tells Apple's which processor to compile for, so what it says of
itself is not what it compiles for.

A mingw Ruby on Windows x64 takes gnullvm whatever Windows target it is
given ("Windows x64"), as rake-compiler-dock gives the GNU one.

Comparing `RbConfig`'s `host_os` and `host_cpu` with the target lost: it
says what Ruby the build is for, and not what the compiler makes.

## How the extension links it

`extconf.rb` gives rustc `-C prefer-dynamic` through rb_sys's
`extra_rustc_args`, which rb_sys puts after `cargo rustc --`
(`cargo_builder.rb:68-88`), so the flag reaches the extension's crate,
which depends on no other crate, and the extension imports `std` from its
shared library. The rest of rustc's arguments are rb_sys's, but for the
linker on Windows x64 ("Windows x64") and on Linux ("The linker on
Linux").

A Rust `dylib` crate between the extension and `std` would do nothing
the flag doesn't: rustc links a `dylib` with `std` as a shared library
whatever the flags, so the `dylib` would be a second library to carry
and load, holding nothing.

## The linker on Linux

On Linux the extension has to record each shared library that it imports
a symbol from (#470). rustc puts the shared libraries of the crates a gem
uses ahead of the gem's crate on the linker's command line, and GNU ld,
told `--as-needed`, records a library only for a symbol that something
before it needs. So it leaves out a library that only the crate calls,
and the extension finds that library's symbols only because Ruby opens
every extension with `RTLD_GLOBAL`, which it doesn't where `Ruby::Box`
is on (Ruby's `dln.c`, `dln_open`). LLD records a library wherever it
stands.

On musl it asks for the `ld.lld` on `PATH` ("Linux with musl").

Which linker would run otherwise depends on the Ruby, since rb_sys gives
rustc the C compiler that Ruby was built with as its linker. On x86_64,
with rustc 1.100.1, the Ruby 4.1.0 whose compiler is `gcc` got GNU ld,
and the Ruby 4.0.10 whose compiler is `cc` got the LLD that rustc uses by
default. So `FerroStdToolchain#rustc_args` asks for LLD itself, for every
extension that builds with it: the toolchain's own `ld.lld`, in the
`gcc-ld` folder beside the host's libraries, or else an `ld.lld` on
`PATH`. rustup's toolchains for x86_64 and arm64 Linux have the folder.

Where there is neither, the arguments leave the linker alone, so the
install goes on with the C compiler's linker, and its extension may lack
a record. They do the same where the C compiler can't link with LLD, as
GCC before 9 can't, which the toolchain finds by linking an empty library
first. A distribution's rustc may come without LLD: Fedora 46's spec
builds rustc 1.100.1 with `--disable-lld` and doesn't require the `lld`
package (read in the spec; no build was run there). The arguments reach
the extension alone, so a shared library whose `build.rs` asks for LLD,
as ferro-rb_sys's does for a Ruby newer than 4.0 and ferro-usage_lib's
does, needs it all the same.

Other ways lost:

- **Asking for LLD on every Linux.** An install with a rustc without LLD
  would stop where it succeeds with GNU ld, with `collect2: fatal error:
  cannot find 'ld'`.
- **Refusing such a toolchain in `check!`, naming `lld`.** It stops the
  same installs, with a clearer message.
- **A `build.rs` in each extension that needs LLD.** Each would be a copy
  of the same code, and a gem that came to need it would show that only
  where its tests list the library.
- **Naming the libraries again at the end of GNU ld's line.** The link
  failed with `-l` flags, and each gem and option set would keep a list
  of its own.
- **A reference in the gem's code to each symbol its crate imports,** so
  that something ahead of the library needs it. It is code that does
  nothing, with dependencies the gem doesn't otherwise have, and it goes
  stale when the crate's calls change.

## Linux with musl

An install on Linux with musl, as on Alpine, needs three things that one
with glibc doesn't, each of which stops it alone. The first is about the
target, so a build for musl from another system takes it too. The other
two are about the system that compiles.

- **The C library linked as a shared one.** musl's targets have
  `crt-static` on, and Cargo then refuses to build a `cdylib` or a `dylib`
  ("cannot produce cdylib ... does not support these crate types"). Cargo
  asks rustc which crate types the target takes with the flags of
  `RUSTFLAGS`, so rb_sys's `-C target-feature=-crt-static`, which it puts
  after `cargo rustc --`, comes too late. `FerroStdToolchain#target_flags`
  puts it in `RUSTFLAGS`, for every crate of every gem.
- **A linker that reads compressed debugging sections.** The LLD that
  ships with rustc 1.100.1 is built without zlib, and Alpine's `crti.o` and
  `crtn.o` have sections compressed with it, as have the C objects that
  rb-sys compiles for a Ruby newer than 4.0 ([ferro-rb_sys's
  design](../../../rb_sys/docs/contributors/design.md), "rb-sys's C
  fallbacks"). So the toolchain links with the `ld.lld` on `PATH`, from
  Alpine's `lld` package. The extensions get it from `rustc_args`, and the
  shared libraries whose `build.rs` asks for LLD from the
  `--cfg ferro_system_lld` in `target_flags`, which Cargo shows a build
  script as `CARGO_CFG_FERRO_SYSTEM_LLD`. So the rule for which system
  takes which LLD is in the toolchain alone.
- **clang, for bindgen.** With libclang alone, from the `clang-libclang`
  package, bindgen didn't find clang's headers, and rb-sys's build failed
  on Ruby 4.0 with `'stdckdint.h' file not found`. With `clang-dev` it
  found them.

An app that runs there needs one thing more, an unwinder ("The unwinder on
musl").

Alpine's `rust` package can't build the gem, though its rustc may be the
pinned release: it has std's rlibs and no shared library of std. rustup's
toolchain for musl has one.

`check!` refuses a musl system that lacks `ld.lld`, `clang`, or libclang,
and names the packages. ferro-std itself builds without them, but every
other gem needs them, and ferro-std builds first, so the refusal comes
before anything builds.

Other ways lost:

- **Saying that Ferro doesn't install with musl.** RubyGems offers the
  source gem there, and the gems work once built.
- **The reader setting `RUSTFLAGS` and replacing the toolchain's
  `ld.lld`.** It needs no code, and it changes a file of the reader's
  toolchain, which every other build with it then uses, until the next
  install of the toolchain undoes it.
- **rustc's own copies of the C runtime's objects,** with
  `-C link-self-contained=yes`, in place of Alpine's compressed ones. The
  build scripts it linked crashed as they started.
- **Decompressing the sections of Alpine's objects, or `CFLAGS=-gz=none`.**
  The first changes the system's files. Neither got ferro-rb_sys built on
  Ruby 4.1.
- **GNU ld for the extensions.** ferro-rb_sys's library still needs LLD
  for its second version script, and GNU ld leaves some shared libraries
  out of an extension's records ("The linker on Linux").

## The unwinder on musl

An unwinder takes a Rust panic up the stack, running destructors, to where a
gem catches it. On musl, `std`'s library calls one in `libgcc_s.so.1`, GCC's,
and so does each library and extension with a destructor to run. A Linux with
musl need not have that library: Alpine installs it with a package of its own
([#307](https://github.com/setdef/Ferro/issues/307)).

So ferro-std carries LLVM's unwinder, under GCC's file name, by which musl's
loader knows a library. `FerroStdUnwinder` links it from `libunwind.a`, which
rustup's toolchains for musl have beside their libraries. Its version script
gives each function the version that GCC's library has it at. musl's loader
passes over versions, but Alpine's GNU ld, which links the build scripts, looks
for the ones that `std` asks for.

**GCC's library comes first where the system has it.** `std.rb` requires an
extension of a few lines of C, `ferro_std_system_unwinder.so`, before
ferro-std's. It opens `libgcc_s.so.1` by its name alone, as the loader would for
any gem. Where that finds one, the process has it, and the loader gives it to
`std`. Where it doesn't, the loader looks for what `std` needs in the folder that
ferro-std's extension gives as its search path, and finds LLVM's. Without that
extension, the folder would come before the system's. A C++ gem that Ruby loads
later would then get LLVM's library by GCC's name, which lacks the other
functions that GCC's has.

**Every file calls one unwinder.** An unwinder keeps its state in the panic's
record, in a layout of its own, so a panic that LLVM's raises and a static copy
of GCC's resumes crashes the process. Fledge puts such a copy in what it
compiles on musl: a linker script named `libgcc_s.a`, in the folder of Ruby's
library, where the linker finds it before GCC's shared library. rb_sys gives
rustc that folder ahead of any that a gem can add. So `target_flags` has rustc
link each crate with the library under a name that only ferro-std uses, with
`-l`, which rustc puts ahead of the libraries `std` asks for. The calls are then
that library's before the linker reads GCC's copy, and it takes nothing from the
copy. Each gem's `extconf.rb` links the library again in its build folder, from
the same toolchain, since the folder that ferro-std was built in may be gone.
The copy, about 88 KB, stays in the gem's `ext` folder after an install, as the
copy of each gem's library does.

An extension that was compiled before its ferro-std had the library may have a
copy of GCC's unwinder all the same. It runs as it did where the system has
GCC's, which it needed then too.

ferro-std carries no unwinder where the toolchain has no `libunwind.a`, since
that toolchain's `std` may be built on another one.

Other ways lost:

- **GCC's library, copied from the system that compiles.** It is under
  GPL-3.0-or-later with the GCC Runtime Library Exception, which covers the
  runtime in a program compiled with GCC and not the library by itself. GCC's
  static libraries can't be made into a shared one, since they hide the
  functions.
- **No shared `std` on musl.** Each gem would have a copy of `std` and of every
  crate below it ([ADR 008](../../../../docs/contributors/adr/008.md)).
- **The library in each app's runtime, or a package to install.** Whoever builds
  or installs the app would have to know of it, and an app that no tool packs has
  no runtime to put it in.
- **LLVM's library under another name,** with the name changed in `std`'s file
  and in each gem's. It takes patchelf on each computer that compiles, and
  `std`'s library would no longer be the toolchain's.
- **The folder of the library given to rustc with `-L` alone.** The linker
  searches rb_sys's folder first, and takes GCC's copy from there.
- **LLVM's static library in each file.** It is the same mix of two unwinders
  where the system has GCC's.

## How the extension reaches Ruby

The extension declares the two functions of Ruby's C API it calls,
`rb_define_module` and `rb_define_module_under`, with `extern "C"`, as
Ruby's headers declare them, and defines `ruby_abi_version`, which a Ruby
that isn't a release asks every extension for before it initializes it.
Every other Ferro gem's extension reaches Ruby through rb-sys, most of them
through magnus too, and rb-sys defines `ruby_abi_version` for each.
ferro-std can use neither: ferro-rb_sys's library of rb-sys, and
ferro-magnus's of magnus, run on the `std` that ferro-std carries and build
with its toolchain, and both gems require ferro-std. And a copy of either
crate inside this extension would be a second one in a process that loads
those gems (#547).

`extconf.rb` reads the ABI version from the `config.h` of the Ruby it
builds for, where Ruby's `configure` writes it on a Ruby that isn't a
release, and the extension answers 0 where it finds none, as `abi.h`'s
function does. `RbConfig`'s `ruby_version` holds the ABI version too,
but only for a Ruby configured with the default
`--with-ruby-version=full`. Ruby on Windows doesn't ask for it.

Other ways lost:

- **rb-sys's declarations, from a copy of rb-sys linked into the
  extension.** It is still a copy of rb-sys in the gem, which Cargo
  lists, and rb-sys's build script runs bindgen, which needs libclang.
- **ferro-rb_sys's library.** ferro-std would need ferro-rb_sys, which
  needs ferro-std: the library can't build before ferro-std, and Bundler
  refuses a bundle whose gems depend on each other
  (`Bundler::CyclicDependencyError`).
- **An extension that calls nothing in Ruby,** with no `Native` module.
  It declares nothing, but it leaves ferro-std the one gem whose
  extension has no `Native` module
  ([ADR 005](../../../../docs/contributors/adr/005.md)), and the first
  item of `std` the gem binds would need the declarations all the same.
- **A C extension,** which takes the declarations and `ruby_abi_version`
  from Ruby's headers. A Windows DLL imports a library only for a symbol
  it refers to, and C can refer to one of `std`'s symbols only by its
  mangled name, which holds a hash of the rustc build. The items of `std`
  the gem binds would be Rust all the same.

## Where the library is found

`make install` puts the library beside the extension in every place a
build lands: a RubyGems install, the repository's `lib/`, and the folder
of each Ruby ABI in a precompiled gem. Each system's loader finds it
there by a rule of its own:

- Linux: the extension carries a run-time search path of `$ORIGIN`, the
  folder it is in, which `build.rs` gives it.
- macOS: the library's install name is `@rpath/libstd-<hash>.dylib`, and
  the extension carries an rpath of `@loader_path`, which `build.rs`
  gives it.
- Windows: nothing in a DLL says where its imports are, and Windows
  doesn't look for them in the folder of an extension that Ruby loads. It
  does take a DLL that the process already holds, by its name. So
  `lib/ferro/std.rb` has `DllFolders` load each DLL in the extension's
  folder by its full path before it requires the extension.

Where Windows looks for a DLL by its name differs by process. Outfit's
ruby.exe has it search `PATH`. RubyInstaller's has it search only the
folders that `RubyInstaller::Runtime.add_dll_directory` adds, and a program
that holds Ruby may have called `SetDefaultDllDirectories`, as an app built
with [Fledge](https://github.com/setdef/Fledge) has, to keep other programs'
DLLs out (#805). A full path works in each of them, and adds nothing to where
the process looks.

Other ways for Windows lost:

- **Adding the folder to the search,** with RubyInstaller's method where
  there is one and on `PATH` elsewhere. Windows doesn't search `PATH` in a
  process that has limited its search, so there the extension didn't load.
- **`AddDllDirectory`.** It has no effect in a process that hasn't limited
  its search, so on Outfit's ruby.exe `PATH` would change as well.
- **Loading the DLLs with Fiddle.** Fiddle is a bundled gem from Ruby 4.0
  on, so every Ferro gem would need it at run time, for one call.

The first two were tried on x64 Windows with the precompiled gems, on
Outfit's Ruby 4.1.0 and RubyInstaller 4.0.10-1 (#805).

The folder is found beside `lib/ferro/std.rb` first, and through
`$LOAD_PATH` only after: a file required by its full path, before
RubyGems activates the gem, as a precompiled gem's delivery check
requires each file, leaves the gem off `$LOAD_PATH`.

## The extension that loads DLLs

Ruby has no method that loads a DLL by its path, and ferro-std's extension
can't define one, since it imports the DLL to load. So on Windows the build
makes a second extension, `ferro_std_load_library.so`, from
`ext/ferro_std/load_library.c`, which defines `Native.load_library`. `make
install` puts it beside ferro-std's extension, so RubyGems and a precompiled
gem carry it as they carry std's DLL, and `DllFolders.require_loaders`
requires it from there. The gems that use `DllFolders` don't carry one.

It imports only Ruby's DLL, `KERNEL32.dll`, and the UCRT's API sets, and
doesn't hold a copy of any of std ([ADR
008](../../../../docs/contributors/adr/008.md)). It is C, compiled with the
compiler that links ferro-std's extension, llvm-mingw's clang on x64 and the
compiler Ruby was built with on ARM64, so a source install needs nothing
more for it. It takes its declarations from Ruby's and Windows' headers.

A `no_std` Rust crate lost. One loaded DLLs as well as the C does, on x64
Windows with Ruby 4.0 and 4.1, and imported the same DLLs. But it declared by
hand seven functions of Ruby's C API and three of Windows', and called them
in `unsafe` code, where the compiler checks the C against the headers. It
also needed a panic handler and `-C panic=abort`. And whatever it used of
`core`, which std's DLL holds, would be a second copy of that.

## Precompiled gems

A precompiled gem carries `std`'s shared library beside the extension of
each Ruby ABI it holds, where the build's `make install` put it, so each
extension finds it by the rules of "Where the library is found". The
library is the same file for both ABIs, and the gem holds a copy for
each: about 5.6 MB on Windows, and 1.5 MB on macOS. Keeping one copy in
`lib/ferro/std` instead would take a search path of `$ORIGIN/..` or
`@loader_path/..` in each extension, and a second folder for `DllFolders`
to load from, to save that much disk space.

`tasks/platform_gem.rb` takes every shared library `make install` puts
beside the extension, whatever its name, and holds each to the rule a
Windows extension's imports follow, so a DLL the gem carries may
be imported and may not itself import GCC's runtime. A gem that carries
`std` also carries Rust's notices for it: the toolchain's
`COPYRIGHT-library.html`, as `LICENSE-RUST-STANDARD-LIBRARY.html`, which
lists each part of the library and each crate it is built from with its
license and notices, and the texts of the two licenses it lists beyond
Rust's own, Unicode-3.0 and LLVM-exception, from the same toolchain.
Copying the toolchain's file keeps the notices in step with the rustc
that built the library, where a list of the repository's would have to
be redone for every rustc.

## License notices

Whoever ships an app with a compiled gem passes on what the licenses of the
crates in it ask for. An install from source therefore puts a `licenses`
folder beside each gem's extension, with what a precompiled gem has at its
root and in its `LICENSES` folder: the list of the crates with their licenses
and notices, and the text of each license that the gem's own files aren't
under ([#848](https://github.com/setdef/Ferro/issues/848)). The same classes
write both (`FerroStdCrates`, `FerroStdNotices`), so the two can't come apart.
In ferro-std, which links no crate but `std`, the folder has the toolchain's
notices for the library, as a precompiled ferro-std has (`FerroStdStdNotices`),
and on musl the unwinder's license.

**No gem's `extconf.rb` calls for it.** `toolchain.rb` gives the main object a
`create_rust_makefile` that calls rb_sys's and then gathers the notices, and
each gem calls that method after it loads the toolchain. So every release of
every gem that compiles with this ferro-std has its notices, and a gem that is
added can't go without them. The choice of features comes from the
configuration that rb_sys gives the block in `extconf.rb`.

**They are gathered before the gem compiles.** Cargo downloads the crates then
in place of a few seconds later, for the same target and features, and finds
them downloaded as it compiles.

**The folder is beside the extension,** and not at the gem's root, since it is
about one build. Bundler's global gem cache restores a compiled extension and
what was installed with it, and nothing in the gem's folder.

**An install that can't gather them goes on.** Where Cargo doesn't answer, or
no crate has the text of a license that it is under, the list says so, since
RubyGems shows what an install printed only when it fails. The build of a
precompiled gem fails there instead, so CI shows a default build's fault
before the release.

Every crate that the gem's build links is listed, those that the libraries of
other gems hold among them. Their generic and inline code is compiled into each
gem that uses it.

Other ways lost:

- **A call in each `extconf.rb`.** It is plainer to read, but it takes a release
  of each of the 77 gems, and reaches no other release of them.
- **A hook as `extconf.rb` ends,** with `at_exit`. It also runs for an
  `extconf.rb` that refuses the toolchain, where an earlier build's Makefile may
  lie, and for any other program that loads the toolchain.
- **A RubyGems plugin in ferro-std,** which would see each install. It would run
  in every `gem install` on the computer, whatever the gem.
- **A program that `make` runs once the gem has compiled.** Every crate would be
  there, with no question of a download. But a Makefile names the Ruby of
  `rbconfig.rb`, which in a build for another system doesn't run on the computer
  that compiles, and the features would come from variables of rb_sys's Makefile
  that it doesn't document.
- **A list in each source gem,** written as the gem is packaged. It would have to
  hold the crates of every system and every choice of features, and an app would
  pass on notices for code that it doesn't have.

## A gem that uses ferro-std

Another gem's extension uses ferro-std's copy when rustc 1.100.1 links
it with `-C prefer-dynamic` for the same target, and the gem's Ruby
requires `ferro/std` before the extension. The extension then imports
`std`'s library by its file name, with no search path to it. Once
ferro-std is loaded, each system's loader answers a request for a
library it already holds with that one: dyld by install name, glibc by
soname, and Windows by module name. `test/test_sharing.rb` builds such an
extension from `test/fixtures/dependent` and loads it in a child Ruby,
with ferro-std and without it.

An extension that another rustc built imports a library of another
hash, and fails to load with `LoadError` even after ferro-std. So the
rustc check is what keeps an install from building something that can't
load: ferro-std's `extconf.rb` refuses any rustc but
`FerroStdToolchain::RUST`, which a test holds to `mise.toml`'s pin and to
the gemspec's `std_version`.

A Ferro gem that uses ferro-std takes code from the release of it that is
installed: its `extconf.rb` loads
`ext/ferro_std/toolchain.rb` from that ferro-std and builds with
`FerroStdToolchain`. Where a DLL imports a library that the gem carries
beside its extension, the gem's Ruby asks `DllFolders` for its
extension's folder, by the extension's name, and has it load the DLLs
there, once the gems whose libraries they import are loaded. Where a gem
needs others besides ferro-std, its `extconf.rb` finds them with
`FerroStdNeeds` ("Finding the gems a gem needs"). ferro-rb_sys is the first
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md)).
A gem whose library is built with features its installer chooses, and each
gem that uses that library, take `LibraryFeatures` the same way ("The
features a library was built with"). So a change to any of the four is a
change to the gems that use it, those already released among them, and has to
keep what they call until ferro-std's next breaking release
([`repository.md`](../../../../docs/contributors/design/repository.md), "The
version of a gem that only holds a library"). The gate checks each gem that
needs ferro-std when ferro-std changes (`FerroGem#needs`).

A crate that compiles to no machine code of its own leaves its gem's
library with nothing to import, so no DLL and no Linux extension imports
it. Such a gem, as ferro-zerofrom is, doesn't call
`DllFolders`, and its `build.rs` files give its library no Linux soname
and its extension no run-time search path of `$ORIGIN`.

Other ways for a gem to find the library lost:

- **A run-time search path into ferro-std's installed folder.** The
  folder isn't known when a precompiled gem is built, it moves with
  `GEM_HOME` and every new version, and Windows has no such path.
- **Loading the library by its path from Ruby on every system,** and no
  extension in ferro-std that imports it. ferro-std binds `std`'s items as
  other gems need them, which takes an extension (ADR 009).

## Finding the gems a gem needs

A gem's `extconf.rb` builds with code from the gems its `needs.yml`
lists, each at a release that meets the requirement listed there, an exact
version or a range: beside the gem when the gem is in a checkout of the
repository, as Bundler makes of a git source, or else installed, as
RubyGems installs a dependency before the gem that needs it.
`FerroStdNeeds`, in `ext/ferro_std/needs.rb`, finds each one that way, and
raises an error that says what to install where a gem is neither beside nor
installed.

Of several installed releases in a range, it takes the newest. Bundler
doesn't tell `extconf.rb` which release it locked: on RubyGems and Bundler
4.1.4, with two releases in the range installed and the older one locked,
`find_by_name` in an `extconf.rb` that `bundle install` ran answered the
newer, and the app then ran with the older. That is safe since the libraries
of every release in a range have the same names
([`repository.md`](../../../../docs/contributors/design/repository.md), "The
version of a gem that only holds a library").

The class can't find itself, so each `extconf.rb` that uses it finds
ferro-std first, with three lines that follow the same rule,
and then loads `FerroStdToolchain` and `FerroStdNeeds` from that
ferro-std. Those lines are where the rule is written outside the class,
and a change to how ferro-std is found is a change to each of them.
Without the class, each `extconf.rb` would need them all the same, since
every gem that needs another builds with ferro-std's toolchain.
ferro-rb_sys needs only ferro-std, so its `extconf.rb` has the three
lines and doesn't load the class. Where ferro-std is neither beside the
gem nor installed at a release that meets the requirement in `needs.yml`,
`extconf.rb` stops with RubyGems' `Gem::MissingSpecError`, whose message
says which gem and requirement RubyGems looked for.

Other places for the class lost:

- **ferro-rb_sys,** beside `FerroRbSysLibraryCrate`, which the same gems
  load. Each `extconf.rb` would then find two gems by the rule before it
  could load the class, ferro-std for the toolchain and ferro-rb_sys for
  the class, where it finds one here.
- **Each gem's package, written there from one file in the repository,**
  as `vendor/patched_crates.rb` writes each patched crate. `extconf.rb`
  would load the class from the gem's folder, or from the root of the
  checkout, without finding a gem first. But each gem's package would
  carry the repository's tooling beside the crate's code, under that
  file's license where a gem's code takes its crate's, and each gem would
  need the file in its gemspec, `.gitignore`, and packaging check.
- **A gem for the build code alone.** Each Ferro gem binds one crate
  (CONTRIBUTING.md, "What the project is"), and this one would bind none.

## The features a library was built with

A gem whose library holds a crate with features that the installer chooses,
as ferro-time's holds time with `large-dates` or without, builds the
library with that choice. Cargo hashes a crate's features into the names of
its symbols, so a gem that uses the library has to build it with the same
choice, or its extension imports names the library may not export. So the
gem records the choice, and `LibraryFeatures`
(`lib/ferro/std/internal/library_features.rb`) writes the record, reads it,
and compares two:

- The gem's `extconf.rb` writes the record, and `make` installs it beside the
  extension, where it stays with the build it describes: in the folder
  RubyGems installs extensions to, in a checkout's `lib/`, or in the folder
  that a precompiled gem has for a Ruby ABI.
- A gem that uses the library reads the record in its `extconf.rb`, hands
  each feature to Cargo as `ferro_<name>_dylib/<feature>`, and records them
  beside its extension.
- As that gem is required, it compares its record with the `FEATURES` of the
  gem that holds the library, before it requires its extension. Where that
  gem has since been installed with another choice, `check!` raises
  `LoadError`, which gives both choices and says to install the gem again
  from source, since a precompiled gem holds the build with the default
  features alone.

A build needs the class before any Ferro gem is loaded, and a process needs
it with no build at hand. So it is a file of `lib/`, which an `extconf.rb`
loads alone, by its path in the ferro-std that `needs.yml` lists. It is a private constant, outside
ferro-std's public API, as `DllFolders` is, so another gem's Ruby reaches it
with `const_get`.

Two other places for the record lost. The library crate's folder, which a
dependent copies, is in the installed gem's folder, and a compiled extension
that Bundler's global gem cache restores doesn't rewrite that folder.
Loading the gem from the dependent's `extconf.rb` to read `FEATURES` would
load every gem it needs into the build.

Two other places for the class lost:

- **Each gem whose library has such features.** Each would carry the same
  class and its tests, and a dependent of two would load both.
- **ferro-rb_sys,** beside `FerroRbSysLibraryCrate`. That class is needed
  only in a build, so it is a file of `ext/`. ferro-rb_sys's `lib/` holds
  nothing but its loader, where ferro-std's has `DllFolders`, the class other
  gems already use as they load.

## Windows x64

On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm`
target, where every gem that doesn't use ferro-std builds for
`x86_64-pc-windows-gnu`. The GNU target's `std-<hash>.dll` imports
`libgcc_s_seh-1.dll`, GCC's runtime, under GPL-3.0-or-later with the GCC Runtime Library Exception,
and `msvcrt.dll`, where Ruby's x64 builds use the UCRT; the gnullvm
target's imports only Windows' DLLs and the UCRT's API sets (both
checked with `objdump -p` on rustc 1.100.1's libraries). Windows has no
`libgcc_s_seh-1.dll`, and neither has RubyInstaller 4.0.10-1, whose
`ruby_builtin_dlls` folder holds `libgmp-10.dll` and
`libwinpthread-1.dll`, so a gem built for the GNU target would have to
carry GCC's runtime. On ARM64, rb-sys already picks gnullvm, Rust's only
MinGW target there.

The C compiler Ruby was built with on Windows x64, the UCRT64 GCC that
rb_sys passes to rustc as the linker, can't link for gnullvm, and
[llvm-mingw](https://github.com/mstorsjo/llvm-mingw)'s clang can, so
`mise.toml` pins llvm-mingw and the extension's rustc arguments end with
`-C linker=x86_64-w64-mingw32-clang`. rustc runs the last linker it is
given, and clang takes the arguments rb_sys writes for GCC, so rb_sys's
`cargo rustc` command stays as it is. Two other ways lost:

- **rb_sys's `cargo build` mode, with a build script that sets every link
  argument.** It works, but rb_sys then writes a `cargo build` command
  without the manifest's path or `RB_SYS_EXTRA_CARGO_ARGS`
  (`mkmf.rb:167-182`), which `extconf.rb` would have to write back into
  the Makefile, and the build script would carry what rb_sys already
  works out.
- **MSYS2's CLANG64 packages** in place of llvm-mingw. They take about
  eight pins, each unpacked by a task of the repository's, where
  llvm-mingw's release is one archive with clang, LLD, and a UCRT
  mingw-w64.

A gem that uses ferro-std on Windows x64 builds for gnullvm with
llvm-mingw too, since the GNU target's `std` is another file with another
name.

## What it doesn't do

- It doesn't bind any item of `std` yet, so `Ferro::Std::Native` is empty
  but for `load_library` on Windows. A gem whose crate takes a type of
  `std` has the gem bind it when it needs it (#494).
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it. Each such gem requires it.
- It doesn't stop another gem from holding a copy of `std` inside its
  extension, as every gem built before ferro-std does.
