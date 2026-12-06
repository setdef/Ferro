<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

# The Repository and Its Gems

Ferro binds Rust crates to Ruby, one gem per crate, each bound one to
one by the rules in [`translation.md`](translation.md). This document
explains why the bindings live here, how crates are placed in gems, and why the repository builds, versions, releases, and
licenses the gems as it does. AGENTS.md has the commands that carry
these out.

## Why the bindings live in Ferro

A binding answers to its crate: its types, errors, and edge cases. A
plugin built on the binding answers to something else: in Tokra, a Ruby
port of Tauri, a plugin answers to Tauri's commands, wire formats, and
messages. When one gem holds both, neither has a clean answer key.
Tokra's clipboard audit ([its plan
016](https://github.com/setdef/Tokra/blob/trunk/doc/contributors/plan/016.md))
found bugs in exactly that seam: a zero-size image reached arboard's
macOS backend unchecked and panicked the VM.

So each layer has one answer key. A Ferro gem answers to its crate, and
a reviewer checks it against the crate's source and nothing else. A
project that builds on a gem answers to its source, carries no Rust, and builds whatever it needs beyond the crate's API itself.
Because a binding stands alone, a Rubyist can use it without Tokra.

## Which crates, in which gem

Ferro binds crates that add something Ruby lacks, and skips crates that
duplicate the standard library or a popular gem, such as `serde_json`.
Two technical limits decide what can be split between gems.

1. **A Rust value cannot enter another gem's Rust API.** magnus checks
   every wrapped object against the type record of the gem that wrapped
   it, so handing one gem's wrapped object to another gem's method
   raises `TypeError` ([ADR 003](../adr/003.md)). Plain Ruby values
   cross freely, and so do raw window handles passed as Integers, which
   several crates take by design.
2. **Some crates keep process-wide state.** Each extension keeps its Rust
   symbols private, so two copies of a crate never share code, but state
   the operating system keeps once per process is shared. A second copy
   of tao, tray-icon, wry before 0.54.3, or muda crashes the process,
   through fixed Objective-C class names and NSApp's one delegate; a
   second copy of global-hotkey, notify-rust on macOS, or crossterm
   misroutes events. Tokra's native layer design
   (`docs/contributors/design/native.md`, "Where each crate lives")
   records the sources. So no two gems that one app might load link such
   a crate. arboard, rfd, url, idna, time, and the other crates the gems
   bind keep no such state, and a second copy of them is harmless.

So each crate gets a gem of its own, even where two crates work together, and
a gem that needs another crate's value takes it as a plain Ruby value.

### Window handles between gems

ferro-rfd is the gem that takes a window
([`gems/rfd/docs/contributors/design.md`](../../../gems/rfd/docs/contributors/design.md),
"Parent windows"), and by the first limit a handle reaches it as a plain
Ruby value. ferro-rfd reads a handle by its kind, the name of the
raw-window-handle struct the value mirrors, taken from the last segment
of the name of the value's class or nearest named ancestor, and reads
the fields by raw-window-handle's names. So a window library's handle
values, such as Tokra's, reach ferro-rfd as they are, with no dependency
on ferro-rfd. Ferro has no gem for raw-window-handle's types, since the
crate adds nothing Ruby lacks, and every gem and project that passes a
window along would have to depend on one.

A handle crosses only as values that a wrong Integer cannot turn into
memory corruption: a handle the system checks, such as an `HWND`, or one
the crate never follows as a pointer, such as an X11 window ID. Where
the crate would follow a pointer, the value carries a number the system
looks up instead: an AppKit window crosses as its `windowNumber`, not as
a view's address. A pointer with no such number, a Wayland surface with
its display, is refused where the crate would read through it.

## Layout

Ferro is one repository with one gem per folder under `gems/`.
Submodules would split the history without making a gem clonable on its
own, since each gem still needs the root tooling. Scoped Conventional
Commits keep `git log -- gems/<name>` reading as the gem's history.

A gem's design document lives in the gem, at
`gems/<name>/docs/contributors/design.md`, so it moves and is renamed
with the gem. No installed gem ships it.

A renamed gem moves to the folder of its new name in one commit, with
its files unchanged but for the name, so git sees each file as renamed.
Its earlier commits keep the former folder and scope, so
`git log -- gems/global_hotkey gems/global-hotkey` reads the whole
history of ferro-global_hotkey.

## Builds

### One Cargo workspace per gem

Each gem is its own Cargo workspace with a committed `Cargo.lock`, built
with `--locked`, because an installed source gem compiles from its
packaged files alone, so `workspace = true` inheritance and a root
lockfile would not ship.

During development the Rakefile points every gem at one shared target
directory, so a dependency compiles once. It leaves
`RB_SYS_CARGO_MANIFEST_DIR` unset, because rb_sys's shared
`rb_sys:env:default` task sets it once per rake run to the first gem's
crate, and each Makefile lets the environment win, so every gem after
the first would build the first gem's crate.

The pin check fails the gate when two gems lock different magnus or
rb-sys versions, the two crates every gem's native layer is built on
([ADR 003](../adr/003.md)).

Each gem's release profile keeps symbols and drops debug info, so a
crash or panic backtrace from an installed gem shows each frame's function without the extension growing many times over.

### A crate patched in `vendor/`

A gem that needs a change a crate has not released carries the crate,
patched, in the gem's `vendor/` folder, takes it with
`[patch.crates-io]`, and ships it, since an installed gem holds only the gem's files.

Each gem holds a copy; none links one at the root. Git for Windows
checks a symlink out as a text file unless `core.symlinks` is set, and
Bundler checks a git source out, as Tokra takes Ferro's gems, with the
machine's settings. A copy made at build time would have to be made by
every path that builds a gem, and patching Cargo's registry copy would
need the network and escape `--locked`. Since the copies are one patched
crate, the pin check fails when any two differ in any file.

Each copy sits in a folder named for its gem, as `vendor/magnus_url` in
ferro-url. Cargo names a path package's build in the shared target
directory by its path relative to the workspace root, whichever gem it
sits in, so two gems' copies at one path would share one build. magnus's
build script prints no `rerun-if-changed` line, so Cargo fingerprints it
by its files' modification times, which differ between the copies, and
each gem's compile would leave the build stale for the next: a whole
`rake compile` with nothing changed rebuilt magnus and five gems' crates
that way. A target directory per gem would avoid it too, at the cost of
compiling every shared crate once per gem.

A crate that cannot be linked as it ships, such as a procedural-macro
crate, is carried the same way but as a separate package the extension
depends on by path, since the crate that uses it still needs it as
rustc runs it
([`gems/time/docs/contributors/design.md`](../../../gems/time/docs/contributors/design.md),
"Macros").

### magnus and rb-sys on Ruby 4.1

Every gem carries a patched magnus 0.9.4, for Ruby 4.1 on Windows. Ruby
4.1 types the C API's String, Array, and MatchData lengths as
`rb_len_t`, which RubyInstaller's 4.1 builds make 64 bits wide where
`long` is 32. magnus 0.9.4 casts each length to `c_long`; the copy casts
to `rb_len_t` from Ruby 4.1 on, and nothing changes where `rb_len_t` is
`long`.

Each gem's `extconf.rb` makes the other half of the fix. rb_sys's
Makefile hands rb-sys's build script every RbConfig entry as an
environment variable, and Windows compares variable names without case,
so RbConfig's `CPPFLAGS` and its empty `cppflags` reached bindgen as one
empty variable, and bindgen bound `rb_len_t` as 32 bits. On Windows,
`extconf.rb` leaves every key that differs from another only in case out
of the Makefile, and rb-sys reads those from RbConfig itself. With only
the Makefile fixed magnus does not compile, and with only magnus fixed a
gem passes Ruby 32-bit lengths where it reads 64, so the two go
together, and go when magnus and rb_sys release the fix.

rb-sys 0.9.130 has Rust versions of Ruby's inline C helpers only up to
Ruby 4.0, so on 4.1 it compiles the C helpers, which return a String's
and an Array's length as `long`: on Windows a String of 2 GiB or more
came back as a negative length. So on Ruby 4.1 the copy of magnus reads
both lengths from Ruby's structures, as Ruby's inline `RSTRING_LEN` and
`rb_array_len` do. A patched rb-sys would be a second vendored crate for
the same two reads. The reads go when rb-sys returns these lengths as
`rb_len_t`.

### Long paths on Windows

`gcc-ar`, the MinGW archiver that builds Ruby's gems on Windows, fails on
a path of 260 characters or more, and rb-sys's build script archives
the C helpers it compiles with it, deep under the target folder. Cargo
and rustc handle longer paths, so that archive alone limits how deep a
gem can be built. Bundler and RubyGems build under `BUNDLE_PATH`,
`GEM_HOME`, or the application's folder, so a long one of those fails
the install with `ar.exe: unable to copy file`.

So on Windows only, when the build folder's `target` is more than 100
characters long and the installer set no `RB_SYS_CARGO_TARGET_DIR`,
each gem's `extconf.rb` builds in a short folder in the temporary folder
instead, named from a hash of the build folder, and the Makefile's
install rule removes it once the extension is installed. 100 leaves
room for twice the depth rb-sys needs, for another crate's build script
that archives C code. A name made from the build folder means two gems
never share a folder and a repeated build reuses its folder. `extconf.rb`
leaves `target` where it is when the short folder's path is itself long
or holds a character make would pass to Cargo unquoted. Each gem holds
a copy of the change, since an installed gem holds only the gem's files.

### Precompiled gems

A gem may also be built precompiled, for one platform, so it installs
with no Rust. `PlatformGem` (`tasks/platform_gem.rb`) builds it from the
source gem, not from the repository, compiling the packaged extension as
RubyGems would, so it builds what a user who installed the source gem
would get. Each platform's gem is built on that platform, since a cross build
would be a second way to build beside the one the gate proves on each
platform. A Linux extension needs at least the glibc it was linked
against, so the glibc gems are built in PyPA's `manylinux_2_28` image,
and the musl gems in the Alpine image Fledge builds its musl apps in.

MIT, BSD, and Apache-2.0 ask that a crate's notices travel with a
binary, so a precompiled gem carries `LICENSE-DEPENDENCIES.md`, quoted
from each linked crate's package, and the text of each license those
crates carry that the source gem does not. The gem's files must
still be permissive, as a source gem's are, so the build runs the source
gem's license check on the gem less its extension and that notices
file. The check judges the gem's files, never a crate's license: a crate
under a copyleft license keeps it, and its text and notices ship as that
license asks.

A gem has precompiled gems when the precompiled job in `ci.yml` lists
it; nothing else declares it, since every gem's `FerroGem` already holds
what the build reads. The gate builds no precompiled gem, so trunk's CI
runs build them, and a fault only a precompiled build shows turns
`trunk` red, where at a tag it would stop the release and use its
version up.

#### One extension for each Ruby

An extension runs only on the Ruby ABI it was compiled for, and
RubyGems resolves one gem for a name, a version, and a platform, so a
separate gem for each Ruby would never install beside the others. So
each precompiled gem carries every Ruby's extension, in a folder named
for that Ruby's ABI, `RbConfig::CONFIG["ruby_version"]`, as
rake-compiler's fat gems keep one for each minor version. The version
would not do: 4.1.0-preview1 and a build of Ruby's master both have
`RUBY_VERSION` 4.1.0, and their ABIs differ. Off Windows, Ruby refuses
an extension built for another ABI; on Windows it checks nothing, and
an extension built on one of RubyInstaller's head builds failed on a
later one with `LoadError: 127`. There the folder is the only thing
that keeps an extension from a Ruby it was not built for.

In the extension's place, the gem holds a loader of the extension's name,
which requires the extension for the running Ruby's ABI, and raises
`LoadError` naming the ABIs it holds and how to install the source gem
when it has none. The build writes the loader, and no gem's code
changes, so no gem carries code that only a precompiled gem runs.

A gem's Ruby requirement runs from the lowest Ruby one of its
extensions serves to below the highest, as rake-compiler bounds its
native gems, and every platform's gem admits every prerelease of the
next Ruby, so one lockfile can hold every platform's gem.

The build compiles the other Rubies the list in
`tasks/precompiled_rubies.yml` gives from their source tarballs, checked
against the SHA-256 the list holds, and on Linux inside the image the
gem is built in. One container has to hold every Ruby a Linux gem
compiles with, since one bundle on one Ruby drives the build, and a Ruby
from another image does not run there. And the ready-made builds would
arrive unchecked: setup-ruby downloads its builds with no checksum, and
mise checks nothing of the build `mise.toml` gives it.

### The public API and the native layer

Ruby owns each gem's public API, with RDoc and RBS
([ADR 005](../adr/005.md)). A gem exposes only that API: its `Native`
module, each module and class marked `:nodoc:`, and each internal helper
are private constants, and a method that is not public API is private,
so a caller who names one from outside gets Ruby's `NameError` or
`NoMethodError` where it would otherwise get code with no compatibility
promise ([`gate.md`](gate.md), "Doc comments in sig/").

## Versions and releases

Release tags carry the gem name, `ferro-arboard/v0.1.0`, since
`bundler/gem_tasks`' `v0.1.0` tags would collide between gems. A tag
keeps the name the gem had when it was made, so a renamed gem's earlier
releases stay under their old tags. Publishing to RubyGems.org stays a
human step.

### Releasing through Cutter

A release is a tag on a `trunk` commit whose CI run passed, and
[Cutter](https://github.com/setdef/Cutter)'s release workflow publishes
it from the tag's CI run. Nothing commits before the tag, so a release
waits on no commit, wherever `trunk` has moved.

CI's last job, `release`, calls Cutter once for every gem, because
Cutter releases a tag only when every other job of its run passed, a
skipped job counting as failed, so a release job per gem would stop
every release.

Cutter takes the version from the gem's CHANGELOG at the tagged commit,
by its markers alone, so the judgment that an entry breaks something is
the writer's, made when the entry is written. A tag never moves, so a
tag Cutter stops uses its version up. The tag task therefore refuses,
before it tags, what it can tell will be stopped, and leaves the
version the CHANGELOG calls for to Cutter's summary rather than work it
out a second way that could disagree.

The tagged commit's files hold the previous release's version, so a
tag's run writes the tag's version into the gem's version files before
it builds. Once the release is published, Cutter records it on `trunk`
in one commit, dating the CHANGELOG's entries and raising the version
files with the same script, which needs only Ruby's standard library
because Cutter's runner has no bundle.

### The crate version a gem binds

Every gem binds its crate's latest release, and moves to each new
release as it ships. Where Tokra ports a Tauri component that asks for
an older release of a crate, Tokra records the difference, and the
Ferro gem stays on the latest.

### Watching the crates

Nothing in a gem's build says when its crate releases a newer version,
so a daily workflow compares each gem's bound crate, magnus, and rb-sys
with crates.io and keeps one issue listing each that is behind. It only
reports: binding a release is a design task with tests, not a
lockfile bump a schedule could open a pull request for. For magnus and
rb-sys it adds what the latest release's source says at the places the
patch in "magnus and rb-sys on Ruby 4.1" works around, since that is
the question a new release answers. A failed request stops the run and
leaves the issue as it was, since reading an outage as "nothing is
behind" would close it.

### The gem's version

Each gem's version follows [Semantic Versioning](https://semver.org/)
for the gem's Ruby API alone, and the crate's version number plays no
part in it: a major release of the crate that changes nothing a Ruby
caller can see is a patch release of the gem, and a patch release of
the crate that removes or changes a bound item is a breaking change of
the gem.

A change is breaking when code that worked against the previous release
can raise where it did not, or get a different answer: a narrower `==`,
a frozen value where a mutable one was, an exception class that changes,
an argument the gem used to accept and now refuses. The CHANGELOG
heading an entry sits under and a `BREAKING CHANGE:` footer do not
decide it.

### 1.0.0

A gem's README and RDoc are all a user of the installed gem has, so for
1.0.0 nothing they need sits only outside the gem's folder, and every
link that leaves the folder is absolute and works for that reader. A
cross-reference within the gem's reference, RDoc's `rdoc-ref:` form,
works in the HTML and shows as text in `ri`, so its text gives its target.

## Licenses

A gem's code takes the license of the crate it binds, so a binding is as
reusable as the code it binds. Code that is part of no crate follows
RatatuiRuby's split: shared code apps link at runtime would be
`LGPL-3.0-or-later`, so an app could use it without taking on copyleft,
and Ferro has none; tooling apps never link is `AGPL-3.0-or-later`.
Documentation follows the license of the code it documents, so a gem's
documents are `CC-BY-4.0` and everything outside a gem's folder is
`CC-BY-SA-4.0`. Tokra stays `AGPL-3.0-or-later` and depends on Ferro
gems as on any permissively licensed library.

## Ruby versions

Ferro gems require Ruby 4.0 or later, and CI runs every supported
release and the Ruby Fledge builds with ([`setup.md`](setup.md), "The
Ruby pins"). When a new Ruby ships, Ferro adds it and keeps the older
ones until they reach end of life; only then does the floor rise. No
gem is known to need a feature new in Ruby 4.0, so the floor could drop
later: dropping it never breaks anyone, while raising it does.
