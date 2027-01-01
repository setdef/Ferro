<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-magnus

ferro-magnus binds magnus, the crate through which every Ferro gem's Rust
reaches Ruby, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #511). It is the
first gem whose shared library holds a crate that Ferro patches. This
document holds what spans its files: what the shared library is, why
magnus has to be at one path in every workspace that builds it, how each
system's loader finds the library, and what another gem's build has to
match to use it. Citations are to magnus 0.10.0, rustc 1.100.1, and Cargo
1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_magnus_dylib` is a Rust `dylib` that depends on magnus and
does nothing but re-export it, and `ext/ferro_magnus` is the extension
Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design document
gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

The extension defines its modules with magnus's `Ruby::define_module`,
which is neither generic nor marked `#[inline]` (`src/global.rs:252`, at
the 0.10.0 tag), so it is compiled into the library alone, and the
extension refers to the library through it. So this extension, unlike
ferro-rb_sys's and ferro-bytes's, doesn't need a reference made only to
keep the library among its dependencies. It doesn't refer to rb-sys's `ruby_abi_version`
either. On Ruby 4.1.0-preview1, on macOS arm64 and Linux x86_64, Ruby
looks the function up through the extension's handle, and found it in
rb-sys's library, which the library of magnus depends on; on Windows x64,
the extension loaded on Ruby 4.1.0-preview2 too.

Another way lost:

- **The patched magnus itself as the dylib,** its `crate-type` set by
  Ferro's patch. Every gem that holds its own magnus takes it from the
  same patch (`repository.md`, "A crate patched in `vendor/`"), so each
  would build a library it doesn't load, and the patch, which holds a
  fix for Ruby 4.1, would hold the library's install name and soname
  too.

## magnus's crates

magnus calls Ruby's C API through rb-sys and converts bytes's types, so the
library has to use the copies of rb-sys and bytes that ferro-rb_sys and
ferro-bytes carry: a dylib that held its own copy of either would put a
second one in the process, and an extension that used both libraries would
fail to build (#470, "Facts"). So `ferro_magnus_dylib` depends on the
library crates of both gems, which `extconf.rb` copies into `ext/` with
ferro-rb_sys's `FerroRbSysLibraryCrate`, from releases `needs.yml` allows,
as ferro-bytes's `extconf.rb` copies ferro-rb_sys's. Every gem whose Rust
uses magnus's library uses ferro-rb_sys's too, so the class is one each such
gem can load at the release it was built with.

It also depends on rb-sys by name, with the features ferro-rb_sys's
library asks for. Cargo hands rb-sys's report of Ruby's library
(`DEP_RB_LIB`, `DEP_RB_LIBDIR`) only to the build script of a crate that
depends on rb-sys itself, and on Windows the linker resolves every symbol
of a DLL as it links one, so the library links Ruby's DLL, as
ferro-rb_sys's library does. On macOS it leaves Ruby's C API for the
process to supply, as every extension there does.

## magnus's path

Ferro takes magnus from its `vendor/`, patched for Ruby 4.1
([`repository.md`](../../../../docs/contributors/design/repository.md),
"magnus and rb-sys on Ruby 4.1"), so magnus is a path package, and Cargo
hashes a path package's path relative to its workspace's root into the
names of its symbols (#470, "Facts"). An extension built in a workspace
that held magnus at another path imports names the library doesn't
export: on macOS arm64, a fixture built with magnus at
`vendor/magnus_elsewhere` failed to load after ferro-magnus, with
"Symbol not found" for magnus's `Ruby::define_module`, where the same
fixture with magnus at `vendor/magnus_magnus` loaded. So `vendor/magnus_magnus`, where `vendor/patched_crates.rb`
writes the patched magnus for this gem as for every gem, is the path at
which every gem that uses the library holds it, and the gem ships the
folder for those gems to copy, beside `ext/ferro_magnus_dylib`. magnus
0.10.0 takes magnus-macros from a folder of the same repository, so the
same holds for `vendor/magnus_magnus/magnus-macros`.

Each copy keeps its files' times, so in the repository, where every gem
compiles into one target folder, the gems that hold magnus at
`vendor/magnus_magnus` share one unit there, and each finds it fresh. The
copies of ferro-rb_sys's and
ferro-bytes's library crates are shared the same way, with each other and
with the gems that own them.

The times are enough only for a crate whose build script prints a
`rerun-if` line. Cargo runs a build script that prints none again
whenever the newest file time in its package differs from the last
run's, and a gem keeps a copy whose files match ferro-magnus's though
their times differ (`FerroRbSysLibraryCrate#write`). magnus 0.10.0's build
script prints none, since rb-sys-env's `activate` leaves those lines
out, so Ferro's patch adds one (`vendor/magnus.patch`). Without it, on
Linux, with two gems' copies at other times than
ferro-magnus's, a rake that compiled ferro-percent_encoding and
ferro-form_urlencoded with nothing changed compiled magnus 4 times and
took 15 s, against 7.5 s with it.

Other ways lost:

- **A copy of the patched magnus in each gem's package,** from the
  repository's `vendor/`, as every gem that holds its own magnus ships
  one. Each gem would then build the library's magnus from its own
  copy, and nothing would hold that copy to the release of ferro-magnus
  the gem requires.
- **A path from a gem's `Cargo.toml` to ferro-magnus's folder.** The
  path is outside the gem's workspace, where Cargo hashes the whole path,
  and an installed gem's folder has its version in its name.
- **magnus from crates.io.** magnus 0.10.0 reads a String's and an
  Array's length through rb-sys, whose compiled C returns it as `long`,
  so on Outfit's Ruby 4.1 for Windows a String of 2 GiB or more would
  lose its length (ADR 009).

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of magnus beside the extension, and
`make install` installs it there. The libraries of rb-sys and bytes stay
in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_magnus_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/magnus.rb` has ferro-std's `DllFolders` load the
  library from the extension's folder before it requires the extension.

`lib/ferro/magnus.rb` requires `ferro/std`, `ferro/rb_sys`, and
`ferro/bytes` first, so each system's loader answers the library's
requests for theirs with the copies those gems loaded.

## magnus's features

Cargo hashes a crate's features into the names of its symbols, so every
crate that uses the library builds magnus with the library's features,
and no feature of magnus can be one an installer chooses, as with
rb-sys's. The library builds magnus with its default features, one for
each part of magnus that a build may leave out, such as `typed_data` and
`io`, and with `bytes` and `rb-sys`, the features Ferro's gems ask for.
Whoever binds magnus's items sorts the rest, `chrono`, `embed`, `gvl`,
`jiff`, `jiff-zoned`, and `non-fatal-panic`, into those the gem builds in
and those it drops.

## A gem that uses ferro-magnus

Another gem's extension uses this library when its build matches the
library's, as ferro-percent_encoding's does. `test/fixtures/dependent`
stands for such an extension, and
`test/test_sharing.rb` copies it into a folder of its own, writes the
four library crates into its `vendor/`, builds it, and loads it with
ferro-magnus and without it. Such a gem uses ferro-rb_sys and ferro-bytes
too, and does for each what their design documents list. For magnus it:

- holds the patched magnus at `vendor/magnus_magnus` and
  `ferro_magnus_dylib` at `ext/ferro_magnus_dylib`, each copied from
  the ferro-magnus it requires with `FerroRbSysLibraryCrate`, and takes
  magnus by name with `[patch.crates-io]` from that path;
- depends on `ferro_magnus_dylib` and refers to it in its code;
- asks magnus for no feature the library lacks;
- locks magnus and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-magnus at a range of its releases, and requires
  `ferro/magnus` before its extension.

`vendor/patched_crates.rb` writes a gem a patched magnus of its own,
`vendor/magnus_<gem>`, only where the gem's Cargo manifests list that
folder as a path. The manifests of a gem that uses this library list
`vendor/magnus_magnus` instead, so the script writes it none.

## What it doesn't do

- It doesn't bind any item of magnus yet, so `Ferro::Magnus::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
