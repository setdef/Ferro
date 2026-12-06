<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

# The Repository and Its Gems

Ferro binds Rust crates to Ruby, one gem per crate. Every crate Ferro
binds is its own gem, bound one to one by the rules in
[`translation.md`](translation.md) and judged by the 1.0.0 test in
"Versions and releases", with no shared gem and no module per crate.
This document says which crates Ferro binds and in which gem, and how
the repository builds, versions, releases, and licenses those gems. Read
it before you add a gem, change how gems build or ship, or release one.
AGENTS.md has the commands that carry these out.

## Why the bindings live in Ferro

A binding answers to its crate: its types, errors, and edge cases. A
plugin or a runtime built on the binding answers to something else. In
Tokra, a Ruby port of Tauri, a plugin answers to Tauri's commands, wire
formats, and messages. When one gem holds both, neither has a clean
answer key. Tokra's clipboard audit ([its plan
016](https://github.com/setdef/Tokra/blob/trunk/doc/contributors/plan/016.md))
found bugs in exactly that seam: a zero-size image reached arboard's
macOS backend unchecked and panicked the VM.

So each layer has one answer key. A Ferro gem answers to its crate, and
a reviewer checks it against the crate's source at the locked version
and nothing else. A project that builds on a gem, such as a Tokra
plugin, answers to its source and carries no Rust of its own. Because a
binding stands alone, a Rubyist can use it without Tokra, such as
arboard in a command-line tool.

A gem holds none of the behavior of a project built on it. What such a
project needs beyond a crate's API, such as Tokra's run loop or Tauri's
platform callbacks, is that project's to build.

## Which crates, in which gem

Ferro binds crates that add something Ruby lacks. It skips crates that
duplicate the standard library or a popular gem, such as `serde_json`.

Two technical limits decide what can be split between gems.

1. **A Rust value cannot enter another gem's Rust API.** magnus checks
   every wrapped object against the type record of the gem that wrapped
   it, so handing one gem's wrapped object to another gem's method
   raises `TypeError` (magnus `r_typed_data.rs:380-400`). Plain Ruby
   values and byte strings cross freely, and so do raw window handles
   passed as Integers, which several crates take by design (wry and rfd
   take any `HasWindowHandle`; muda takes an `isize` HWND or a GTK
   window). A raw handle is unsafe, though: nothing tracks the window's
   lifetime, and it works only on the thread that owns the window.
2. **Some crates keep process-wide state.** Each extension keeps its Rust
   symbols private (rustc exports only `Init_*` and `ruby_abi_version`),
   so two copies of a crate never share code. The danger is state the
   operating system keeps once per process:

   | Crate | A second copy in the process |
   |---|---|
   | tao, every version | crashes: fixed Objective-C class names, and NSApp's one delegate |
   | tray-icon, every version | crashes: the fixed `TaoTrayTarget` class |
   | wry before 0.54.3 | crashes: fixed class names |
   | muda, with objc2 0.6.3 in either lockfile | crashes; on Windows, menu IDs also clash on a shared window |
   | global-hotkey | misroutes: on macOS the last copy swallows every hotkey |
   | notify-rust (macOS) | misroutes: each copy undoes the other's bundle hook and steals its delegate |
   | crossterm | misroutes: two copies race on stdin and terminal mode |

   arboard, rfd, open, os_info, sys-locale, auto-launch, keyring, image,
   dirs, url, idna, and time keep no such state. A second copy of them,
   even at another version, is harmless.

The sources for the table are in Tokra's native layer design
(`docs/contributors/design/native.md`, "Where each crate lives"), at the
versions it read, which are not the versions the gems bind
(ferro-global_hotkey binds global-hotkey 0.11.0): objc2 0.6.3 and 0.6.5
(`define_class.rs`), tao 0.37.2, wry 0.54.1 and 0.57.1 (commit 40a7032,
"fix(macOS): panic when loading multiple dylibs"), muda 0.21.2,
tray-icon 0.26.1, global-hotkey 0.9.0, mac-notification-sys 0.6.15, and
crossterm 0.29.0.

A crate in the table gets exactly one native home: no two gems that one
app might load link it. Those crates are tao, tray-icon, wry, muda,
global-hotkey, notify-rust, and crossterm. global-hotkey and notify-rust
have theirs in Ferro, because nothing else links them.

Two pairs of crates work together: tray-icon takes muda's menu objects,
and ratatui takes crossterm's backend and shares its terminal state.
Each crate is still its own gem. How a gem takes a value of the other
crate across the gem boundary, given the first limit, is decided when
the gem that needs it is built. RatatuiRuby links both crossterm and
ratatui, so a Ferro gem for them waits until RatatuiRuby can build on it
instead. muda's keyboard accelerators on Windows also need the loop that
owns the window to call `TranslateAcceleratorW`.

tao, wry, muda, tray-icon, and window-vibrancy would each be a gem of its
own. In Rust each is used on its own, apart from tray-icon's use of
muda's menus. wry, muda, and window-vibrancy take a window through
raw-window-handle or a native handle (wry 0.54.1
`WebViewBuilder::build<W: HasWindowHandle>`, `src/lib.rs:1438`; muda
0.17.1 `init_for_hwnd`, `src/menu.rs:226`; window-vibrancy 0.6.0
`apply_blur`, `src/lib.rs:50`), and tao depends on none of them.

### Window handles between gems

A window handle crosses from one gem to another as a plain Ruby value,
since by the first limit a wrapped Rust value cannot. ferro-rfd is the
one gem that takes a window ([`gems/rfd/docs/contributors/design.md`](../../../gems/rfd/docs/contributors/design.md), "Parent
windows"), and two parts of its design concern any gem or project that
hands it one.

ferro-rfd reads a handle by its kind, the name of the raw-window-handle
struct the value mirrors, which it takes from the last segment of the
name of the value's class or nearest named ancestor, and reads the
fields by raw-window-handle's names. So a window library's handle
values, such as Tokra's, reach ferro-rfd as they are, with no copy into
ferro-rfd's classes and no dependency on ferro-rfd. Ferro has no gem for
raw-window-handle's types: the crate adds nothing Ruby lacks, so such a
gem would bind it only to share a namespace, and every gem and project
that passes a window along would depend on it.

A handle crosses only as values that a wrong Integer cannot turn into
memory corruption: a handle the system checks, such as an `HWND`, or one
the crate never follows as a pointer, such as an X11 window ID. Where
the crate would follow a pointer, the value carries a number the system
looks up instead: an AppKit window crosses as its `windowNumber`, not as
its content view's address, so a window library's AppKit value reaches
ferro-rfd only if it answers `window_number`. A pointer with no such
number, a Wayland surface with its display, is refused where the crate
would read through it.

## Layout

Ferro is one repository with one gem per folder under `gems/`.
Submodules would split the history without making a gem clonable on its
own, since each gem still needs the root tooling. Scoped Conventional
Commits, such as `fix(arboard): ...`, keep `git log -- gems/arboard`
reading as the gem's history.

A gem's design document lives in the gem, at
`gems/<name>/docs/contributors/design.md`, so it moves, and is renamed,
with the gem. The gemspec's `packaged` list leaves `docs/` out, and the
packaging check fails a gem that ships it, so an installed gem holds no
design document.

A renamed gem moves to the folder of its new name in one commit, and
its files keep their contents across the move but for the name, so git
sees each file as renamed. Its commits from before the move keep the
former folder and scope: `git log -- gems/global_hotkey
gems/global-hotkey` reads the whole history of ferro-global_hotkey, and
`git log --follow` reads one file's.

## Builds

### One Cargo workspace per gem

Each gem is its own Cargo workspace with a committed `Cargo.lock`, built
with `--locked`. An installed source gem compiles from its packaged
files alone, so `workspace = true` inheritance and a root lockfile would
not ship.

During development the root Rakefile points every gem at one shared
target directory through `RB_SYS_CARGO_TARGET_DIR`, which rb-sys's
generated Makefile honors, so a dependency compiles once. The compile
task leaves `RB_SYS_CARGO_MANIFEST_DIR` unset, because each Makefile
already holds its gem's crate, and setting it would build the wrong one:
rb_sys's `rb_sys:env:default` task, which every extension task shares,
sets it once per rake run to the first gem's crate (rb_sys 0.9.130
`extensiontask.rb:106-110`), and each Makefile assigns it with `?=`
(`mkmf.rb:77`), so the environment would win, and every gem after the
first would build the first gem's crate.

A root check (`tasks/pin_check.rb`) fails the gate when two gems pin
different magnus or rb-sys versions, the two crates every gem's native
layer is built on ([ADR 003](../adr/003.md) says why).

Each gem's workspace root sets `[profile.release]` with `debug = false`
and `strip = false`, since Cargo reads profiles only there. With the
symbols kept, a crash or panic backtrace from an installed gem shows
each frame's function. Full debug info would add little to that and
grow the extension: Tokra measured its Linux extension at 6 MB without
it and 94 MB with it.

### A crate patched in `vendor/`

A gem that needs a change a crate has not released carries the crate,
patched, in the gem's `vendor/` folder, takes it with
`[patch.crates-io]`, leaves the folder out of its workspace, and ships
it, since an installed gem holds only its own files. `vendor/REUSE.toml`
declares the crate's license for the folder, so the package passes
`reuse lint` alone.

Each gem holds a copy, and none links one at the root: Git for Windows
checks a symlink out as a text file unless `core.symlinks` is set, and
Bundler checks a git source out, as Tokra takes Ferro's gems, with the
machine's settings. A copy made at build time would have to be made
first by every path that builds a gem, and patching Cargo's registry
copy would need the network and would escape `--locked`. The pin check
takes a path copy as agreeing with the same version from crates.io, and
still fails a copy of another version.

The copies are one patched crate, so the pin check also compares them
file for file, as git tracks them, and fails on the first path where two
differ, missing, extra, or changed. Nothing within a copy may differ from
one gem to the next: only the folder's name does, and the
`vendor/REUSE.toml` beside it, which names that folder.

Each gem's copy sits in a folder named for the gem, as
`vendor/magnus_url` in ferro-url, so that no two gems hold a path
package at the same path. In the shared target directory, Cargo names
each package's build by a hash of its source, and for a path package
that is its path relative to the workspace root (Cargo 1.99,
`SourceId::stable_hash` in `src/workspace/source_id.rs`), whichever gem
it sits in. Two gems' copies at one path, with the same features, would
be one build there. magnus's build script prints no `rerun-if-changed`
line, so Cargo fingerprints it by the newest modification time among the
copy's files, which differs from one checkout of a copy to the next, and
each gem's compile would leave the build stale for the next gem: a whole
`rake compile` with nothing changed rebuilt magnus and five gems' crates
in about 23 seconds on Linux that way, and takes about 2 with the
folders named apart. A target directory for each gem would also avoid
it, but then every crate the gems share compiles once per gem: 112
seconds from an empty directory against 86, and 2.9 GB against 1.6.

A crate that cannot be linked as it ships, such as a procedural-macro
crate, whose code runs only inside rustc, is carried the same way, in a
folder named for the crate and the gem, but as a separate package that
the extension depends on by path, not as a `[patch.crates-io]`, since
the crate that uses it, such as time, still needs it as rustc runs it.
The folder holds the crate's files,
patched only as the gem's design document records, beside the gem's
files ([`gems/time/docs/contributors/design.md`](../../../gems/time/docs/contributors/design.md), "Macros").

### magnus and rb-sys on Ruby 4.1

Every gem carries magnus 0.9.4, patched this way, for Ruby 4.1 on
Windows. Ruby 4.1 types the C API's String, Array, and MatchData lengths
and indices as `rb_len_t`, which is `int64_t` where Ruby is built with
`SIZEOF_RB_LEN_T` wider than `long`, and `long` elsewhere (Ruby's
`include/ruby/internal/value.h`). RubyInstaller's 4.1 builds put
`-DSIZEOF_RB_LEN_T=8` in `RbConfig::CONFIG["CPPFLAGS"]`, where `long` is
32 bits. magnus 0.9.4 casts each length `as c_long`, so the copy adds a
crate-private alias, `Len`, which is `rb_sys::rb_len_t` from Ruby 4.1 on
and `c_long` before, and casts to it; where `rb_len_t` is `long`,
nothing changes.

Each gem's `extconf.rb` makes the other half of the fix. rb_sys's
Makefile hands rb-sys's build script every RbConfig entry as an
`RBCONFIG_<key>` variable (rb_sys 0.9.130 `cargo_builder.rb`,
`rb_config_env`), and Windows compares environment variable names
without case, so RbConfig's `CPPFLAGS` and its empty `cppflags` reached
bindgen as one empty variable, and bindgen bound `rb_len_t` as 32 bits.
On Windows, `extconf.rb` leaves every key that differs from another only
in case out of the Makefile, and rb-sys reads those from RbConfig, as
plain `cargo` does. On RubyInstaller's Ruby 4.0 the same fix hands bindgen
the `CPPFLAGS` Ruby builds its bundled extensions with.

The two halves go together: with only the Makefile fixed, magnus 0.9.4
does not compile, and with only magnus fixed, a gem install passes Ruby
32-bit lengths where it reads 64. The copy, its `[patch]`, and the
`extconf.rb` change go when magnus and rb_sys release the fix.

rb-sys 0.9.130 has Rust versions of Ruby's inline C helpers only up to
Ruby 4.0, so on 4.1 it compiles the C helpers through
`stable-api-compiled-fallback`, one of its default features, which every
gem keeps.

Those C helpers return a String's and an Array's length as `long`
(rb-sys 0.9.130 `src/stable_api/compiled.c:23-26` and `:34-37`), so on
Windows a String of 2 GiB or more came back as a negative length, and
one of 4 GiB and N bytes as N bytes. On Ruby 4.1 the copy of magnus
therefore reads both lengths from Ruby's structures, as Ruby's inline
`RSTRING_LEN` and `rb_array_len` do, and as rb-sys's Rust helpers for
Ruby 4.0 do: a String's from the `rb_len_t` field of its `struct
RString`, an Array's from its flags when Ruby keeps it inside the object
and from its `rb_len_t` field when it does not. No other helper rb-sys
compiles returns a length as `long`. A patched rb-sys would be a second
vendored crate, with a build script, for the same two reads, and a check
in each gem could not reach the Strings magnus converts to a method's
Rust arguments. The reads go when rb-sys returns these lengths as
`rb_len_t`.

### Long paths on Windows

A gem built under a deep folder fails to compile on Windows, though Git
and Rust handle the same path. `gcc-ar`, the archiver of the MinGW
toolchain that builds Ruby's gems there, fails on a path of 260
characters or more, and rb-sys's build script archives with it the C
helpers it compiles (see "magnus and rb-sys on Ruby 4.1"). The archive is
`target/release/build/rb-sys-<16 hex digits>/out/cc/libcompiled-<number>.a`,
where the number has up to 20 digits: 86 characters below the extension's
folder, `ext/<crate>`, and 79 below `target`. Cargo and rustc write longer
paths without trouble (the same build wrote one of 298 characters), so
that archive alone limits the folder.

Bundler builds a git source in
`<BUNDLE_PATH>/ruby/<version>/bundler/gems/Ferro-<12 hex digits>/gems/<name>/ext/<crate>`,
and RubyGems builds a source gem in
`<GEM_HOME>/gems/<name>-<version>/ext/<crate>`, so a long `BUNDLE_PATH`,
`GEM_HOME`, or application folder reaches the limit. The build then
stops with `ar.exe: unable to copy file '<path>'; reason: No such file or
directory`, followed by rb-sys's `Failed to setup stable API` (issue 300).
With RubyInstaller's Ruby 4.1.0+6 and rb_sys 0.9.130, a git source of
ferro-usage_lib whose archive path was 259 characters built, one of 266
failed, and a source gem installed with an archive path of 265 failed.

rb_sys's Makefile builds in `target`, a folder of the extension's folder,
unless `RB_SYS_CARGO_TARGET_DIR` sets another (rb_sys 0.9.130,
`mkmf.rb:90`), and `--target-dir` always follows that variable
(`mkmf.rb:221`). Each gem's `extconf.rb` therefore changes it, on Windows
only. When `target` in the build folder is more than 100 characters long
and the installer set no `RB_SYS_CARGO_TARGET_DIR`, `extconf.rb` writes
`ferro-<8 hex digits>` in the temporary folder into the Makefile as that
variable, where the digits come from a SHA-256 of the build folder, and
adds the folder to `rubygems_clean_dirs`. Cargo then builds there, and the
Makefile's install rule removes the folder after it installs the
extension (`mkmf.rb:110` and `:147`).

The threshold is 100 because the archive is 79 characters below `target`:
a `target` of 100 characters leaves room for 158, twice what rb-sys needs,
for a build script of another crate that archives C code, which no
measurement covers. A shallower folder builds as it did, and so does a
build on another system.

The folder's name is a function of the build folder, so two builds in
different folders, as two gems always are, never share one, and a build
repeated in the same folder reuses the folder it made. A build that
fails leaves the folder behind, since only an install that succeeds
removes it. `extconf.rb` leaves `target` where it is, though deep, when
the temporary folder with the name added is more than 100 characters, or
holds a character other than a letter, digit, or one of `_ : / . ~ -`,
since make passes the folder to Cargo unquoted. An installer who needs
another folder sets `RB_SYS_CARGO_TARGET_DIR`.

The change is a copy in each gem's `extconf.rb`, since an installed gem
holds only the gem's files.

### Precompiled gems

A gem may also be built precompiled, for one platform, so it installs
with no Rust. Such a gem holds one extension for each Ruby that
`tasks/precompiled_rubies.yml` lists for its platform ("One extension for
each Ruby"). `PlatformGem` (`tasks/platform_gem.rb`) builds it from the
source gem, not from the repository. It compiles the packaged extension
as RubyGems would, once with each of those Rubies:

- with `extconf.rb` given no options, so the test hooks the repository's
  compiles turn on stay off;
- with `RB_SYS_CARGO_TARGET_DIR`, `CARGO_TARGET_DIR`, and
  `RB_SYS_CARGO_PROFILE` unset, so it builds in a separate folder in
  rb-sys's release profile;
- then with `make` and `make install`, whose rule sets a Mac extension's
  install name to its file name instead of the path Cargo linked it at.

Each of those commands runs through `CargoOutput`, which the gate's
compile uses too, so the build fails on any rustc, Clippy, or Cargo
warning in a command's output as well as on a non-zero exit: `make` and
rb-sys's Makefile exit zero after a warning. The environment passes
through as it is, less the three variables above, so a `RUSTFLAGS` that
a CI job sets reaches Cargo.

Each Ruby runs `extconf.rb` with the bundle's `rb_sys` on its load path
and none of Bundler's environment, since the bundle belongs to the Ruby
that runs the build.

It packs the source gem's files with the installed extensions and their
loader added, no extension to compile, and no `rb_sys` dependency.

MIT, BSD, and Apache-2.0 ask that a crate's notices travel with a
binary, so the precompiled gem carries them, quoted from each crate's
package and never supplied:

- the text of each license that a crate the extension links carries and
  the source gem does not ship, such as ICU4X's Unicode-3.0, from that
  crate's license file;
- `LICENSE-DEPENDENCIES.md`, named as Nokogiri's precompiled gems name
  theirs, which lists every crate the extension links for that platform
  with its license, authors, and repository, the copyright lines of its
  license files, its NOTICE files, and the license files it holds below
  its top level (a `third-party/` folder, or a file named in its NOTICE,
  which carry the text of a license that code the crate derives from is
  taken under). The list comes from `cargo metadata --filter-platform`,
  narrowed to what `cargo tree --edges normal` prints for the platform,
  less proc macros and build dependencies.

A precompiled gem's own files must be permissive, as a source gem's are:
the build and `package:deliver` both fail a gem that holds a file only a
share-alike or copyleft license lets it ship. Both run the check the
source gem passes, `PackageCheck.verify_licensing` (`reuse lint` on the
unpacked gem, then the copyleft test of each file's license expression),
on a copy of the gem less its compiled extension and
`LICENSE-DEPENDENCIES.md`, which no file of the gem's own is. That is how
the gem's files are told from the dependency notices: the extension and
the notices file are named, and the license texts the build adds for the
crates the extension links are not removed, since `reuse lint` lists the
texts in `LICENSES/` apart from the files. It tolerates one finding, an
unused license text, one that no file of the gem names, which is how the
added texts look to the lint. Anything else it finds fails the gem, as it
does the source gem. A gem's own texts are all used, because the source
gem passed the same lint.

The check judges the gem's files, never a crate's license. A crate under
MPL-2.0 or another copyleft license keeps it, its text and notices ship
as that license asks, and the check leaves it to them.

The check runs the REUSE tool, so every place a precompiled gem is built
or delivered has it, at the version `Setup::REUSE` pins. CI's precompiled
job installs it as the gate's job does, with `setup-python` and `pip`,
for the macOS and Windows gems. The Linux gems are built inside
containers, which cannot see the runner's Python, so `manylinux-gem.sh`
and `musl-gem.sh` each install it inside, with `pip` into a virtual
environment: the manylinux image's own Python of the version `mise.toml`
pins, and Alpine's `python3`. Both scripts read the version from
`tasks/setup.rb`, so the pin has no copy of theirs.

Each platform builds its own, natively, since a cross build would be a
second way to build beside the one the gate proves on each platform. A
Linux extension needs at least the glibc it was linked against, so the
Linux gems are built in PyPA's `manylinux_2_28` image (glibc 2.28), the
image Fledge builds its glibc runtimes in, and the build fails if the
extension needs a newer symbol (`.github/scripts/manylinux-gem.sh`).

The musl gems are built the same way, natively, in the Alpine image
Fledge builds its musl apps in (`ruby:4.1.0-preview1-alpine3.24`, by the
digest of Fledge's `images.alpine-ruby`), whose Ruby is the one
`mise.toml` pins, so the build runs on that Ruby. CI runs the image with
`docker run` on a runner of each
architecture, and not as a job container, since GitHub's JavaScript
actions cannot run in an Alpine container on an ARM runner. The image
has no compiler, so `.github/scripts/musl-gem.sh` installs Alpine's
build packages and libclang for bindgen, and the Rust `mise.toml` pins
through the rustup-init for the musl host, checked against a SHA-256 the
script holds. rb-sys links such an extension against the dynamic libc
(`-C target-feature=-crt-static`), but rustup's musl toolchains link C
statically by default, and Cargo stops with "cannot produce cdylib" for
such a target unless `RUSTFLAGS` carries the flag too, so the script
sets it there. The container's home, with its rustup and Cargo's
downloads, is a folder of the checkout's (`tmp/musl-home-<cpu>`), never
the machine's own, since a musl rustup in the machine's `~/.cargo` would
replace the Rust that its other steps run. Where manylinux checks a glibc floor, the musl build
checks that the gem installs and loads in a second container of the same
image that holds no compiler, no Rust, and no git, as a user on Alpine
installs it. The script takes its container tool from `CONTAINER`
(docker unless set), so a machine with only rootless Podman builds the
gem as CI does. Alpine's packages are not pinned by version, since the
digest fixes the branch they come from and Alpine serves each package's
newest build only.

The ARM64 Windows gems (`aarch64-mingw-ucrt`) are built natively on
GitHub's `windows-11-arm` runner, with an ARM64 Ruby, as the x64 ones
are on `windows-latest`. `jdx/mise-action` installs the head build
`mise.toml` pins, from the same day and commit as the x64 archive, with
the MSYS2 that compiles for it (CLANGARM64, where x64's is UCRT64), and
`.config/mise/windows-arm64.env` gives the job what `ridk enable` sets
for it. That Ruby needs no libgcc DLL beside zlib's, so the job installs
only zlib's MSYS2 package. Rust has no `aarch64-pc-windows-gnu` target:
its MinGW target for ARM64 is `aarch64-pc-windows-gnullvm`, the one
rb-sys picks for this Ruby, so the job installs the pinned Rust's host
toolchain for it, and Cargo links with CLANGARM64's `clang`. bindgen
takes its libclang from the same MSYS2, with that tree as its sysroot
and `aarch64-w64-mingw32` as its target; the x64 job's LLVM and AVX-512
defines have no part in it. rb_sys passes `-static-libgcc` when it links
any MinGW extension, so that the extension needs no GCC runtime DLL
beside it (rb_sys 0.9.130, `cargo_builder.rb`,
`platform_specific_rustc_args`). Here the linker is `clang`, which has
no libgcc to link and ignores the argument with a warning, and rustc's
`linker_messages` lint prints that warning through Cargo. The gate
allows no warning, so the job sets `RUSTFLAGS` to `-C
link-arg=-Wno-unused-command-line-argument`, which silences that one
diagnostic and leaves the linker's other messages. No ARM64 Windows
machine runs the gate, so `tasks/setup.rb` and `tasks/windows_env.rb`
know only x64.

A gem has precompiled gems when the precompiled job's `Choose the gems`
step in `.github/workflows/ci.yml` lists it, as it lists url, usage_lib,
and kdl. Nothing else declares it: every gem's `FerroGem` already holds
what the build and the check read (`extension`, `packaged`, and
`smoke`), and `test/tasks/test_ci_release.rb` fails when the list names
a gem that has none. CI's precompiled job builds the listed gems for
`arm64-darwin`, `x86_64-linux-gnu`, `aarch64-linux-gnu`,
`x86_64-linux-musl`, `aarch64-linux-musl`, `x64-mingw-ucrt`, and
`aarch64-mingw-ucrt`. A precompiled gem's platform has no darwin
version, and has glibc on Linux. A run for trunk
builds every listed gem, and a run for a release tag builds the tagged
gem alone, with the tag's version, for its release
("Releasing through Cutter"). After each build, `rake
package:deliver:<gem>` fails if the gem lacks its loader or the
extension of a Ruby the list gives its platform. Then, with each of those
Rubies, it installs the gem into an empty `GEM_HOME` with no `cargo` or
`rustc` on `PATH`, fails if RubyGems compiled anything, and runs the
gem's smoke script against the installed gem, whose code requires the
extension through the loader. The gate builds
no precompiled gem, so trunk's runs build them: a fault only a
precompiled build shows, such as a glibc symbol past 2.28, then turns
trunk red, where at a tag it would stop the release and use its version
up.

#### One extension for each Ruby

An extension runs only on the Ruby ABI it was compiled for, so a gem
needs one extension for each Ruby its users run. RubyGems resolves one
gem for a name, a version, and a platform, so a separate gem for each
Ruby would never install beside the others. So each precompiled gem
carries every Ruby's extension, in a folder named for that Ruby's ABI
beside where the source gem's extension goes (`lib/ferro/kdl/4.0.0/` and
`lib/ferro/kdl/4.1.0+5/` for `lib/ferro/kdl/ferro_kdl`), as
rake-compiler's fat gems keep one for each Ruby minor version.

A Ruby's ABI is `RbConfig::CONFIG["ruby_version"]`: `X.Y.0` for every
release of X.Y, whose teeny versions keep its ABI, and `X.Y.Z+N` for a
preview or a build of Ruby's master, where N is that build's
`RUBY_ABI_VERSION` (Ruby's `include/ruby/internal/abi.h`, and
`RUBY_LIB_VERSION` in its `version.h`). RubyGems keys an installed gem's
extensions by the same value (`Gem.ruby_api_version`). Ruby 4.0.10
reports `4.0.0` on macOS, Linux, and Windows, 4.1.0-preview1 `4.1.0+5`
on macOS, and RubyInstaller's head build of 2026-11-10 `4.1.0+6` on
Windows. The
version would not do: 4.1.0-preview1 and a build of master both have
`RUBY_VERSION` 4.1.0, and their ABIs differ. Off Windows, Ruby refuses an
extension built for another ABI (`dln.c`, `dln_load_and_init`); on
Windows it checks nothing, and an extension built on one of
RubyInstaller's head builds failed on a later one with `LoadError: 127:
The specified procedure could not be found` (issue 308). There the
folder is the only
thing that keeps an extension from a Ruby it was not built for.

In the extension's place, the gem holds a loader, a Ruby file of the
extension's name (`lib/ferro/kdl/ferro_kdl.rb`), which the gem's
`require` of its extension finds. It requires the extension in the
folder of the running Ruby's ABI. On a Ruby whose ABI the gem holds no
extension for, it raises `LoadError`, the class Ruby raises for an
extension it cannot load, with a message that lists the ABIs the gem
holds and the source gem's two install lines (`gem install ferro-kdl
--platform ruby`, and `force_ruby_platform: true` in a Gemfile).
`PlatformGem::LOADER` holds its text, under MIT-0, so each gem's loader
takes that gem's license.

The build writes the loader into the gem, and no gem's code changes. A
loader in each gem's `lib` would have carried code that only a
precompiled gem runs, and a gem would then have needed that code before
CI's list of gems with precompiled gems could name it.

A gem's requirement runs from the lowest Ruby one of its extensions
serves to below the highest. A release serves every Ruby of its minor
version, so 4.0.10's extension serves `>= 4.0, < 4.1.dev`, as
rake-compiler bounds its native gems. A prerelease serves every
prerelease of its release and not the release, so 4.1.0-preview1's
serves `>= 4.1.0.a, < 4.1.0`. A gem that holds both requires `>= 4.0,
< 4.1.0`: Ruby 4.0 installs it, and 4.1.0 refuses it, since it holds no
extension for 4.1.0. Bundler writes a platform's gem into a lockfile only
when the Ruby that locks satisfies the gem's requirement, and every
platform's gem admits every 4.1.0 prerelease, so one lockfile can hold
every platform's gem. A prerelease the gem holds no extension for, such
as a later preview, installs it, and its loader raises.

#### Each Ruby a gem holds

The build runs on the Ruby `mise.toml` pins (on musl, the Alpine image's
Ruby of that version), with the bundle, and
`tasks/precompiled_rubies.rb` installs the list's other Rubies into
`tmp/rubies` before it. On macOS and Linux it builds each from its
source tarball, checked against the SHA-256 the list holds
(ruby-lang.org's for 4.0.10), and on Linux it does so inside the image
the gem is built in, so the Ruby runs on that image's C library. It
configures each Ruby with `--enable-load-relative`, so the folder can
move, as from a CI cache, with no documentation and no JIT, which an
extension's build does not use, with psych's libyaml compiled in, and
with an OpenSSL linked statically into its openssl extension, each from
its pinned source, so RubyGems on that Ruby reads and installs a gem on
a machine with neither library. A stamp of the entry's pins in each
Ruby's folder makes a changed pin build it again. On Windows it unpacks
RubyInstaller's archive of the Ruby, checked against the SHA-256 the
list holds, with the `tar` Windows ships, whose libarchive reads 7-Zip
archives, and that Ruby compiles with the MSYS2 `mise.toml` pins, as the
head build does. CI keeps `tmp/rubies` in its cache, keyed by the list,
the script, the platform, and the image.

On macOS and Linux each Ruby comes from its source rather than a
ready-made build, for two reasons. One container holds every Ruby a
Linux gem compiles with, since the build runs one bundle on one Ruby and
hands the others `extconf.rb`, and a Ruby from a second image does not
run in the first. And the ready-made builds would arrive unchecked:
setup-ruby downloads its builds with no checksum (its `common.js`,
`download`), and mise checks nothing of the jdx/ruby build at the URL
`mise.toml` gives it.

CI builds each Ruby once for each platform and image, and takes it from
the cache after that, until the list or the script changes. Every run
then pays one more compile of each gem's extension, and one more install
and smoke run, for each Ruby beyond the host, since each Ruby compiles
the whole extension in a separate build folder.

### The public API and the native layer

Ruby owns each gem's public API, with RDoc and RBS, since Steep and
RDoc read Ruby and RBS, not Rust ([ADR 005](../adr/005.md)). The native
layer defines the wrapped types and the methods that reach the crate,
private except where a gem defines a public method in Rust, as
ferro-usage_lib does for its spec model's readers. Each public item's
doc comment, a method defined in Rust's included, is a Markdown comment
on its declaration in the gem's `sig/`, and the gemspec lists the
signature files for the RDoc RubyGems builds ([`gate.md`](gate.md), "Doc
comments in sig/").

A gem exposes only its public API. Its extension's `Native` module, each
module and class marked `:nodoc:`, and each helper such as `Arguments`
are private constants (`private_constant`), those written in Ruby each
defined in a file under `lib/ferro/<name>/internal/`, which the gemspec
leaves out of the RDoc RubyGems builds, and a method that is not
public API is private, so a caller who names one from outside gets
Ruby's `NameError` or `NoMethodError` where it would otherwise get code
with no compatibility promise. The gem's unqualified references keep
working, and `Module#constants` leaves a private constant out, though
`const_get` still reaches it, as Ruby allows. The signature files
`native.rbs` and `internal.rbs` declare exactly these
([`gate.md`](gate.md), "Doc comments in sig/"), and `rbs:parity:<name>`
fails a gem when a module or class that only those files declare is a
public constant.

## Versions and releases

A gem's README and gemspec metadata name the crate version it binds.
Release tags carry the gem name: `ferro-arboard/v0.1.0`. A tag keeps the
name the gem had when the tag was made, so a renamed gem's earlier releases
stay under their old tags, as ferro-global_hotkey's 0.6.0 is
`ferro-global-hotkey/v0.6.0`, and its CHANGELOG links them by those. A
root release task replaces `bundler/gem_tasks`, whose `v0.1.0` tags would
collide between gems. A gem's README has its latest release's tag and
gem files on its install lines. Publishing to RubyGems.org stays
a human step; AGENTS.md says who runs each release task.

### Releasing through Cutter

A release is a tag on a `trunk` commit whose CI run passed, and
[Cutter](https://github.com/setdef/Cutter)'s release workflow publishes
it from the tag's CI run. No commit has to land before the tag, since
Cutter tags nothing and commits nothing before the release, so a
release waits on no commit, wherever `trunk` has moved.

CI's last job, `release`, calls Cutter's workflow, pinned by commit,
with one line per gem in its `packages` input: the gem's tag prefix,
`ferro-url/`, and its CHANGELOG. One job lists every gem because Cutter
releases a tag only when every other job of its run passed, a skipped
job counting as failed: a release job for each gem would stop every
release, and an `if:` that skipped the others would too.
The job needs every other job, and holds `issues: write` for the issue
Cutter files when it stops a release. It runs unless the run was
cancelled (`if: ${{ !cancelled() }}`), since GitHub skips a job that needs
a failed one, and a skipped job would leave a tag's stopped release with
no issue: with it, Cutter's own check of the run's jobs stops the release
and files the issue. Cutter stops on a pull request's event, so that run
skips the job. The job sets `release-without-tag:
false`, so a run for `trunk` only previews and only a pushed tag releases.

Cutter takes the version from the gem's CHANGELOG at the tagged commit,
by the rules of "The gem's version": before 1.0.0, an entry marked
`**Breaking:**`, or any entry under `### Removed`, raises the minor
version, and anything else the patch. It counts only the markers, so the
judgment that an entry breaks something is the writer's, made when the
entry is written. A run for `trunk` publishes nothing, and its summary
says which version each gem would release as. Cutter stops a tag whose
version is not that one, and a tag never moves, so a stopped tag uses
its version up and the next release takes the one after it. Cutter
files an issue labeled `cutter` that says why it stopped, and the run
passes, so the job's `published` output says whether a release went
out, not the run's conclusion. `rake
release:<name>:tag[X.Y.Z,COMMIT]` therefore refuses, before it tags, a
version that is not three numbers (Cutter makes no prerelease), one
below a tag of the gem here or on origin, a commit off origin's
`trunk`, and a CHANGELOG at the commit with nothing under Unreleased.
Which version the CHANGELOG calls for, the task leaves to Cutter's
summary rather than work it out a second way that could disagree.

The tagged commit's files hold the version of the release before it,
since nothing changed them, so a tag's run writes the tag's version into
its gem before it builds anything: `ruby tasks/version_files.rb
ferro-url/v0.11.4` rewrites the five files that hold it (the gem's
`version.rb`, its crate's `Cargo.toml` and its `Cargo.lock`, the
root `Gemfile.lock`, and the README's install lines), so the gem, its
lockfiles, and the README it ships agree. The precompiled job builds
that gem's precompiled gems, if it has any, and the package job builds
its source gem and puts every file into the one artifact, `release`,
that Cutter publishes, with a `SHA256SUMS` it writes. The gate's jobs
test the commit as it is.

Once Cutter has published the GitHub Release, it records the release
on `trunk` in one commit: it moves the gem's released Unreleased
entries under a dated `## [X.Y.Z]` heading, links that heading to the
release's page and compares `[Unreleased]` from the release's tag, as
the CHANGELOGs' links already read, and runs the record command, the
same `tasks/version_files.rb`, which raises the version files to the
released version. The command runs on Cutter's runner, which has Ruby
and no bundle, so the script needs only Ruby's standard library. Cutter
then starts CI on that commit, since a push made with a run's token
starts no workflow. A record that stops after the release is published
warns and passes the job, since the release is published whatever the
record does, and the next run for `trunk` records it, as does running
the tag run's job again. A run for `trunk` gives the record command the
release's `CUTTER_VERSION` and `CUTTER_TAG_PREFIX`, as the tag's run
does.

A tag's run has its tag for its concurrency group, so that no push to
`trunk` replaces it while it waits.

A gem's tags before its rename have another prefix, and Cutter counts
only the tags with the prefix on the gem's line, as it counts no dotted
`0.1.0.pre.N` tag. Every gem has a release tagged with the name it has
now, so Cutter finds each gem's last release.

### The crate version a gem binds

Every gem binds its crate's latest release, and moves to each new
release of the crate as it ships. A project that uses a gem does not
change which release the gem binds. Where Tokra ports a Tauri component
that asks for an older release of a crate, Tokra records the difference
as a deviation in Tokra, and the Ferro gem stays on the latest.

### Watching the crates

A gem binds its crate's latest release, and nothing in a gem's build
says when a newer one ships. The crate watch
(`.github/workflows/crate-watch.yml`, which runs `tasks/crate_watch.rb`)
asks crates.io once a day for the `max_stable_version` of each gem's
bound crate, of magnus, and of rb-sys, and compares each with what the
gems' `Cargo.lock` files pin. It keeps one open issue, found by its
exact title, that lists each crate behind with the gem, the pinned
version, and the latest, and closes it when none is. A gem's bound crate
is the package in its lockfile whose name matches the gem's folder, with
hyphens as underscores (`global-hotkey` for `global_hotkey`), so a new gem needs no
entry. For magnus the lockfile's path package is the vendored copy, so
its version is the copy's.

The watch only reports. Binding a release is a design task with tests of
its own (`.agents/skills/bind-crate`), not a lockfile bump a schedule could
open a pull request for. The watch writes to nothing but the issue, with a
token that holds `issues: write` and nothing else. It is not part of the gate, whose
tests never reach the internet.

For magnus and rb-sys the body adds what the latest release's source
says, read from the `.crate` file crates.io serves, since the question
that a new release answers is whether the patch in "magnus and rb-sys on
Ruby 4.1" can go. For rb-sys it gives the return type of
`impl_rstring_len` in `src/stable_api/compiled.c` and whether
`src/stable_api/ruby_4_1.rs` exists, and for magnus whether
`src/r_string.rs` and `src/r_array.rs` still call `RSTRING_LEN` and
`RARRAY_LEN` (comments aside). These are the places the patch works
around, not a proof that it can go: a reader still compares the release
with the patch before removing it. The watch reads the source only for a
crate that is behind, since the issue exists only for one.

A request that fails, or an answer that lacks a stable release, stops
the run with an error and leaves the issue as it was: reading a crates.io
outage as "nothing is behind" would close the issue. The requests wait a
second between one another, as crates.io asks of its clients, and each
has a time limit and is announced on standard error first
(CONTRIBUTING.md, "Security").

### The gem's version

Each gem's version follows [Semantic Versioning](https://semver.org/)
for the gem's Ruby API alone, and the crate's version number plays no
part in it. A gem release is a patch, minor, or major release by what
changed in the gem's API: a major release of the crate that changes
nothing a Ruby caller can see is a patch release of the gem, and a patch
release of the crate that removes or changes a bound item is a breaking
change of the gem. Before 1.0.0, a breaking change raises the minor
version, and anything else the patch version.

A change is breaking when code that worked against the previous release
can raise where it did not, or get a different answer. That covers a
narrower `==`, a frozen value where a mutable one was, an exception
class that changes, and an argument the gem used to accept and now
refuses. The heading an entry sits under in the CHANGELOG (Added,
Changed, Fixed) and a `BREAKING CHANGE:` footer on the commit do not
decide it. Before a release, read every Unreleased entry and every
commit since the last tag against this test, and choose the level from
what you find. The CHANGELOG marks each entry that passes the test
**Breaking:**, as the gems' earlier releases do.

A release lists at least one entry under Unreleased: Cutter refuses a
tag with none, and so does the tag task. The CHANGELOG lists only what a
user of the gem can observe, so a fix to the README or the RDoc alone
reaches users with the gem's next release that has an entry, and no
entry is written to make a release of it.

### 1.0.0

A gem becomes 1.0.0 when it is complete for its crate's latest release
and the maintainer approves the release. Complete means:

- every public item of the crate is bound, translated, or deferred in
  the gem's design document, and a deferral is allowed only for an item
  impossible to bind in Ruby, documented as such; a deferral for any
  other reason (cost, a missing test resource, an unsettled upstream
  API, no user needing it yet) is unfinished work, which may stand in a
  0.x release but fails the test (`CONTRIBUTING.md`, "What the project
  is");
- an audit against the crate's source (the audit-parity skill) finds
  nothing left that Ruby could match;
- the gem's user documentation, its README and its RDoc, follows best
  practices for developer docs and READMEs, read in the gem's folder
  alone, since that folder is all a user of the installed gem has:
  nothing it needs to make sense or to be true sits only outside the
  gem's folder, and every link it gives is absolute and works for a
  reader of the installed gem, such as a link to the crate's published
  source or to this repository's issue tracker. The clause governs the
  links that leave the gem's folder. A cross-reference within the gem's
  own reference, RDoc's `rdoc-ref:` form, is how RDoc links one entry to
  another: it works in the HTML reference, and `ri` and an editor show
  it as text, so its text names its target, class and section ("the
  Exceptions section of Ferro::Url"), and a reader of `ri` looks that up
  by name;
- the definition of done in `AGENTS.md` holds on every system and every
  Ruby that CI covers.

Whether another project uses the gem is not part of the test, and no
project's scope delays a gem that meets it. Until then, each gem
releases 0.x versions as GitHub Releases, and the maintainer may name
the last of them its release candidate. From 1.0.0 on, SemVer's
contract holds: a breaking change of the gem's API is a major release,
whether or not the crate's number changed.

A gem's README declares how the gem was made, at the [Total
level](https://declare-ai.org/1.0.0/total.html) of declare-ai.org: the
gem is rushed until the maintainer's 1.0.0 review of it, and requested
from then on.

A gem at 1.0.0 or later releases as every gem does, by a tag on a
`trunk` commit CI passed. Cutter never calls for 1.0.0: it releases the
tag `ferro-<name>/v1.0.0` on a commit whose CHANGELOG lists something new,
and the tag task tags it, but neither stands in for the maintainer's
approval of a gem's 1.0.0; that approval stays the gate.
No gem gets a release branch ahead of need. A release branch is cut from
a released version's tag only when that version needs a fix that
`trunk` cannot ship as a new release, and the fix lands on `trunk`
first.

## Licenses

A gem's Ruby and Rust code takes the license of the crate it binds:
`ferro-arboard` is `MIT OR Apache-2.0` because arboard is. That keeps a
binding as reusable as the code it binds.

Code that is part of no crate follows RatatuiRuby's split. Shared code
that apps link at runtime is `LGPL-3.0-or-later`, so an app may use it
without taking on copyleft; Ferro has none. Tooling that apps never
link, such as the root Rakefile, the gate's tasks, and any devtools gem,
is `AGPL-3.0-or-later`. Documentation follows the license of the code it
documents: permissive code gets `CC-BY-4.0` documentation, and copyleft
code gets `CC-BY-SA-4.0`. So each gem's README, CHANGELOG, and design
document are `CC-BY-4.0`, and everything outside a gem's folder, `docs/`
included, documents the `AGPL-3.0-or-later` tooling and is
`CC-BY-SA-4.0`. Code snippets in docs are `MIT-0` so readers can paste
them freely, and lockfiles are `CC0-1.0`. The packaging check reads each
unpacked gem's licenses from REUSE and fails a gem that ships a file
only a share-alike or copyleft license lets it ship, since a permissive
gem's package holds none. The precompiled gems pass through the same
check ("Precompiled gems").

Tokra stays `AGPL-3.0-or-later` and depends on Ferro gems the way it
depends on any permissively licensed library.

## Ruby versions

Ferro gems require Ruby 4.0 or later, and CI runs on each supported
release and on the Ruby Fledge builds with, which Tokra apps run on:
4.1.0-preview1 on Linux and macOS, and RubyInstaller's build of Ruby's
master on Windows. `mise.toml` pins that one, so the gate and the
pre-push hook run on it, and the precompiled gems' build runs on it
([`setup.md`](setup.md), "The Ruby pins"). A precompiled gem holds an
extension for each Ruby `tasks/precompiled_rubies.yml` lists for its
platform ("Precompiled gems"). When a new Ruby ships, Ferro
adds it and keeps the older ones until they reach end of life. Only then
does the floor rise. No gem is known to need a feature new in Ruby 4.0,
so the floor could drop to 3.x later; dropping it never breaks anyone,
while raising it does.
