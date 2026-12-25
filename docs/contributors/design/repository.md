# The Repository and Its Gems

Ferro binds Rust crates to Ruby, one gem per crate, each bound one to
one by the rules in [`translation.md`](translation.md). This document
explains why the bindings live here, how crates are placed in gems, and
the choices behind how the repository builds, versions, and releases
them that no one file shows. The comments in the Rakefile, `tasks/`,
each gem's `Cargo.toml` and `extconf.rb`, and `ci.yml` explain each
mechanism where it is.

## Why the bindings live in Ferro

A binding answers to its crate: its types, errors, and edge cases. A
plugin built on the binding answers to something else: in Tokra, a Ruby
port of Tauri, a plugin answers to Tauri's commands, wire formats, and
messages. When one gem holds both, neither has a clean answer key.
Tokra's clipboard audit ([its plan
016](https://github.com/setdef/Tokra/blob/trunk/doc/contributors/plan/016.md))
found bugs in exactly that seam: a zero-size image reached arboard's
macOS backend unchecked and panicked the VM. So a Ferro gem answers to
its crate alone, and a project that builds on it carries no Rust.

## Which crates, in which gem

Ferro binds crates that add something Ruby lacks, and skips crates that
duplicate the standard library or a popular gem, such as `serde_json`. It
also binds a crate that several gems' extensions would otherwise each
contain, so that a process holds one copy of it: ferro-std binds Rust's
standard library, `std`, ferro-rb_sys binds rb-sys, ferro-bytes binds
bytes, ferro-magnus binds magnus, ferro-percent_encoding binds
percent-encoding, ferro-form_urlencoded binds form_urlencoded,
ferro-stable_deref_trait binds stable_deref_trait, ferro-writeable binds
writeable, ferro-zerofrom binds zerofrom, ferro-litemap binds litemap,
ferro-yoke binds yoke, ferro-utf8_iter binds utf8_iter, ferro-zerovec
binds zerovec, ferro-icu_properties_data binds icu_properties_data,
ferro-zerotrie binds zerotrie, ferro-tinystr binds tinystr, and
ferro-potential_utf binds potential_utf ([ADR 008](../adr/008.md)).

A gem's extension holds a copy of each crate it links. ferro-std,
ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-percent_encoding,
ferro-form_urlencoded, ferro-stable_deref_trait, ferro-writeable,
ferro-zerofrom, ferro-litemap, ferro-yoke, ferro-utf8_iter,
ferro-zerovec, ferro-icu_properties_data, ferro-zerotrie, ferro-tinystr,
and ferro-potential_utf hold their crates as Rust shared libraries beside
their extensions instead, and another gem's extension can use such a
library in place of a copy of its own: ferro-rb_sys's extension and its
library of rb-sys use ferro-std's `std`, ferro-bytes's use that `std` and
ferro-rb_sys's rb-sys, ferro-magnus's use those two and ferro-bytes's
bytes, and those of ferro-percent_encoding, ferro-writeable,
ferro-zerofrom, ferro-litemap, ferro-utf8_iter, and
ferro-icu_properties_data use those three and ferro-magnus's magnus, as
ferro-stable_deref_trait's extension does, ferro-yoke's use those four
and, for yoke's traits, the libraries of ferro-stable_deref_trait and
ferro-zerofrom, ferro-zerovec's use what ferro-yoke's use and
ferro-yoke's yoke, ferro-zerotrie's use what ferro-zerovec's use,
ferro-zerovec's zerovec, and ferro-litemap's litemap, ferro-tinystr's use
what ferro-zerovec's use and ferro-zerovec's zerovec,
ferro-potential_utf's use what ferro-zerovec's use, ferro-zerovec's
zerovec, and ferro-writeable's writeable, and ferro-form_urlencoded's use
those four and ferro-percent_encoding's percent-encoding. Every other
crate is linked into each extension that uses it, so every gem but
ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus,
ferro-percent_encoding, ferro-form_urlencoded, ferro-stable_deref_trait,
ferro-writeable, ferro-zerofrom, ferro-litemap, ferro-yoke,
ferro-utf8_iter, ferro-zerovec, ferro-icu_properties_data,
ferro-zerotrie, ferro-tinystr, and ferro-potential_utf holds its own copy
of `std`, rb-sys, and magnus. ferro-std's extension holds neither rb-sys
nor magnus, and calls Ruby's C API through declarations of its own, since
the gems that hold them need ferro-std
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"How the extension reaches Ruby"). Gems share a copy only when one rustc
builds them all ([ADR 008](../adr/008.md)), and each sharing gem's design
document says what else another gem's build has to match to use its copy
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"A gem that uses ferro-std";
[`gems/rb_sys/docs/contributors/design.md`](../../../gems/rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys";
[`gems/bytes/docs/contributors/design.md`](../../../gems/bytes/docs/contributors/design.md),
"A gem that uses ferro-bytes";
[`gems/magnus/docs/contributors/design.md`](../../../gems/magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus";
[`gems/percent_encoding/docs/contributors/design.md`](../../../gems/percent_encoding/docs/contributors/design.md),
"A gem that uses ferro-percent_encoding";
[`gems/form_urlencoded/docs/contributors/design.md`](../../../gems/form_urlencoded/docs/contributors/design.md),
"A gem that uses ferro-form_urlencoded";
[`gems/writeable/docs/contributors/design.md`](../../../gems/writeable/docs/contributors/design.md),
"A gem that uses ferro-writeable";
[`gems/zerofrom/docs/contributors/design.md`](../../../gems/zerofrom/docs/contributors/design.md),
"A gem that uses ferro-zerofrom";
[`gems/stable_deref_trait/docs/contributors/design.md`](../../../gems/stable_deref_trait/docs/contributors/design.md),
"A gem that uses ferro-stable_deref_trait";
[`gems/litemap/docs/contributors/design.md`](../../../gems/litemap/docs/contributors/design.md),
"A gem that uses ferro-litemap";
[`gems/yoke/docs/contributors/design.md`](../../../gems/yoke/docs/contributors/design.md),
"A gem that uses ferro-yoke";
[`gems/utf8_iter/docs/contributors/design.md`](../../../gems/utf8_iter/docs/contributors/design.md),
"A gem that uses ferro-utf8_iter";
[`gems/zerovec/docs/contributors/design.md`](../../../gems/zerovec/docs/contributors/design.md),
"A gem that uses ferro-zerovec";
[`gems/icu_properties_data/docs/contributors/design.md`](../../../gems/icu_properties_data/docs/contributors/design.md),
"A gem that uses ferro-icu_properties_data";
[`gems/zerotrie/docs/contributors/design.md`](../../../gems/zerotrie/docs/contributors/design.md),
"A gem that uses ferro-zerotrie";
[`gems/tinystr/docs/contributors/design.md`](../../../gems/tinystr/docs/contributors/design.md),
"A gem that uses ferro-tinystr";
[`gems/potential_utf/docs/contributors/design.md`](../../../gems/potential_utf/docs/contributors/design.md),
"A gem that uses ferro-potential_utf").

A crate with no compiled code, such as stable_deref_trait, zerofrom,
litemap, or icu_properties_data, has a shared library all the same, since
Rust refuses to build a crate that uses two shared libraries which both
contain a third (#470, "Facts"). No process on Linux or Windows loads it
([`gems/stable_deref_trait/docs/contributors/design.md`](../../../gems/stable_deref_trait/docs/contributors/design.md),
"What each system loads";
[`gems/zerofrom/docs/contributors/design.md`](../../../gems/zerofrom/docs/contributors/design.md),
"Where the library is found";
[`gems/litemap/docs/contributors/design.md`](../../../gems/litemap/docs/contributors/design.md),
"Where the library is found";
[`gems/icu_properties_data/docs/contributors/design.md`](../../../gems/icu_properties_data/docs/contributors/design.md),
"Where the library is found").

A crate's wrapped types, the Rust types magnus makes Ruby objects of, live
in the shared library that holds the crate, not in the gem's extension.
magnus takes an object as a wrapped type only by the type record of the
crate that defines the type, so with one copy of that record in a process,
every gem whose extension uses the library takes the objects the gem
makes as the crate's values, and the gem takes the objects they make
([`gems/percent_encoding/docs/contributors/design.md`](../../../gems/percent_encoding/docs/contributors/design.md),
"Wrapped types"). magnus's library runs on the libraries of `std`,
rb-sys, and bytes, so theirs can't hold a type magnus wraps.

Between gems that each hold their own copy of a crate, two technical
limits constrain what can be split between them.

1. **A Rust value cannot enter another gem's Rust API.** magnus checks
   every wrapped object against the type record of the gem that wrapped
   it, so handing one gem's wrapped object to another gem's method
   raises `TypeError` ([ADR 010](../adr/010.md)). Plain Ruby values
   cross freely.
2. **Some crates keep process-wide state.** Each extension keeps its Rust
   symbols private, so two copies of a crate never share code, but state
   the operating system keeps once per process is shared. A second copy
   of tao, tray-icon, wry before 0.54.3, or muda crashes the process,
   through fixed Objective-C class names and NSApp's one delegate; a
   second copy of global-hotkey, notify-rust on macOS, or crossterm
   misroutes events. Tokra's native layer design
   (`doc/contributors/design/native.md`, "Where each crate lives")
   records the sources. So no two gems that one app might load link such
   a crate.

So each crate gets a gem of its own, even where two crates work
together, and a gem that needs another crate's value takes it as a
plain Ruby value.

### A gem that depends on another gem

A gem depends on another Ferro gem for one of two reasons.

A crate whose own API names another crate's types has that crate's gem
as a dependency, since a Rust caller of the crate always has the other
crate. urlpattern's API takes and answers url's `Url` and `ParseError`, so
ferro-urlpattern depends on ferro-url in its gemspec, takes a
`Ferro::Url::Url` through its public interface, and answers
`Ferro::Url::ParseError`. The two native layers still share nothing, since
a wrapped value never crosses ([ADR 010](../adr/010.md)): a `Url` crosses
as its text, which url parses back exactly. The gem locks url at the
version ferro-url binds, and a test fails when the two locks differ, so
that the text means one thing on both sides.

A gem whose extension uses another gem's copy of a crate has that gem as
a dependency too, as ferro-rb_sys has ferro-std, and requires it at its
exact version, since the gem's libraries are built to match that
release's ([ADR 008](../adr/008.md)). Its Ruby requires the other gem
before it requires its extension, so the copy is in the process first.
The gem lists each such gem and its version in its extension crate's
`needs.yml`, as `ext/ferro_rb_sys/needs.yml`, which the gemspec reads to
declare the dependency and `extconf.rb` reads to find that release's
build code, beside the gem in a checkout or else installed
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"Finding the gems a gem needs"). An installed gem contains `needs.yml`
but not the gemspec, and a version written into both files would be two
lines to keep equal.

Such a gem holds each library crate it copies at the path the crate has
in the gem that owns it, `ext/ferro_<name>_dylib`, and the patched magnus
at `vendor/magnus_magnus`. Cargo hashes a path package's path within its
workspace into the names of its symbols, and a type that magnus wraps in a
library gives the library crate symbols of its own
([`gems/percent_encoding/docs/contributors/design.md`](../../../gems/percent_encoding/docs/contributors/design.md),
"Wrapped types"). With one rule for every library, a wrapped type added to
a library later doesn't move any dependent's copy. Each workspace excludes its
copies, so Clippy checks a library crate in the gem that owns it.

The dependent's README installs both gems from the dependent's own
release tag, since a tag's tree holds the dependency at the version the
release was made with, and Cutter writes only a gem's own tag into the
lines that hold it ("Releasing through Cutter"). A line that named the
dependency's own tag would stay where it was as the dependency releases,
and could install a ferro-url that the dependent's lock of url doesn't
match, or a ferro-std other than the one ferro-rb_sys requires. Cutter's
settings declare each such line under the dependent's package, and a
test fails when two tags appear in the README.

The tooling follows the dependency: a `FerroGem` names the gems it
`needs`, a change to a needed gem checks the gems that need it, the needed
gem compiles first, RBS and Steep read its signatures with the gem's own,
which can name its types, and the packaging check builds the two together
([`gate.md`](gate.md), "What a push can affect"). A gem takes a dependency
only for these two reasons: where two crates merely work together, each
gem takes the other's value as a plain Ruby value.

### Window handles between gems

A window handle reaches a gem that takes one, such as ferro-rfd
([`gems/rfd/docs/contributors/design.md`](../../../gems/rfd/docs/contributors/design.md),
"Parent windows"), as a plain Ruby value, recognized by the name of the
raw-window-handle struct its class mirrors. So a window library's
values, such as Tokra's, reach the gem with no dependency between them.
Ferro has no gem for raw-window-handle's types: the crate adds nothing
Ruby lacks, and every gem and project that passes a window along would
have to depend on one.

A handle crosses only as a value that a wrong Integer cannot turn into
memory corruption: one the system checks, such as an `HWND`, or one the
crate never follows as a pointer, such as an X11 window ID. Where the
crate would follow a pointer, the value carries a number the system
looks up instead, as an AppKit window crosses as its `windowNumber`.

## Layout

Ferro is one repository with one gem per folder under `gems/`.
Submodules would split the history without making a gem clonable on its
own, since each gem still needs the root tooling. A gem's design
document lives in the gem, so it moves with the gem, and no installed
gem ships it. A renamed gem moves in one commit with its files unchanged
but for the name, so git sees each file as renamed and `git log` over
both folders reads its whole history.

## Builds

Each gem is its own Cargo workspace with a committed `Cargo.lock`,
because an installed source gem compiles from its packaged files, not
the repository's, so `workspace = true` inheritance and a root lockfile
would not ship.

For the same reason, a gem's build, and the Ruby that loads its
extension, use another gem's code only where the gem requires that gem at
its exact version, so that the code is the release the gem was built with
("A gem that depends on another gem"). ferro-rb_sys, ferro-bytes,
ferro-magnus, ferro-percent_encoding, ferro-form_urlencoded,
ferro-stable_deref_trait, ferro-writeable, ferro-zerofrom, ferro-litemap,
ferro-yoke, ferro-utf8_iter, ferro-zerovec, ferro-icu_properties_data,
ferro-zerotrie, ferro-tinystr, and ferro-potential_utf build with
ferro-std's `FerroStdToolchain` in their `extconf.rb`, and each of them
but ferro-stable_deref_trait, ferro-zerofrom, ferro-litemap, and
ferro-icu_properties_data, whose libraries no DLL imports, adds its
extension's folder to Windows' DLL search in its Ruby with ferro-std's
`DllFolders`
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"A gem that uses ferro-std"). ferro-bytes, ferro-magnus,
ferro-percent_encoding, ferro-form_urlencoded, ferro-stable_deref_trait,
ferro-writeable, ferro-zerofrom, ferro-litemap, ferro-yoke,
ferro-utf8_iter, ferro-zerovec, ferro-icu_properties_data,
ferro-zerotrie, ferro-tinystr, and ferro-potential_utf also find the
other gems they need with ferro-std's `FerroStdNeeds`, and copy the
library crates of those gems with ferro-rb_sys's `FerroRbSysLibraryCrate`
([`gems/rb_sys/docs/contributors/design.md`](../../../gems/rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). Whatever else several gems share in
their build, each carries a copy of: the patched magnus, which the
repository holds once ("A crate patched in `vendor/`"), the changes to
`extconf.rb`, and the code that reads offered features. The `extconf.rb`
of ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-percent_encoding,
ferro-form_urlencoded, ferro-stable_deref_trait, ferro-writeable,
ferro-zerofrom, ferro-litemap, ferro-yoke, ferro-utf8_iter,
ferro-zerovec, ferro-icu_properties_data, ferro-zerotrie, ferro-tinystr,
and ferro-potential_utf contain a copy of those changes too, beside what
they take from ferro-std. A reader who sees the same copy in every gem
will want one shared file, and one can be shared only from a gem that
each of them requires at its exact version.

### Exact crate versions

Each gem's `Cargo.toml` requires the crate it binds as `=x.y.z`. Cargo
reads a bare `x.y.z` as `^x.y.z`, which admits every later compatible
release, and a gem's API mirrors one release of its crate. Moving to
another is a deliberate change that reads that release's source. The
lockfile holds the version only while the build passes `--locked`, so
without the `=`, a `cargo update`, or an install that replaces
`--locked` (`RB_SYS_EXTRA_CARGO_ARGS`, in each gem's README), would
bind a release nobody has read.

ferro-std's crate, `std`, comes with rustc, not from crates.io, so no
gem's `Cargo.toml` lists it. Its version is rustc's, and ferro-std's
`extconf.rb` refuses any rustc but `mise.toml`'s pin
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"A gem that uses ferro-std").

### A crate patched in `vendor/`

A gem that needs a change a crate has not released takes the crate,
patched, from its `vendor/` folder, with `[patch.crates-io]` or as a
path dependency. The repository holds each such crate once, as a git
submodule of the crate's repository at its release tag,
`vendor/<submodule>`, with Ferro's change beside it as
`vendor/<submodule>.patch`, so the change reads as one diff against the
release. `vendor/patched_crates.rb` writes each patched crate into the
`vendor/` folder of each gem that takes it, and its comments say how and
why each folder is named for its gem. ferro-magnus carries its patched
magnus as a shared library for other gems, and a gem that uses that
library copies the folder from ferro-magnus to the path it has there,
since Cargo hashes the path into the names of magnus's symbols
([`gems/magnus/docs/contributors/design.md`](../../../gems/magnus/docs/contributors/design.md),
"magnus's path").

Cargo reads a path package only from a folder, and an installed source
gem compiles from its packaged files, not the repository's. So whatever
builds a gem in a checkout writes the folder before Cargo runs, and
every package includes it. Each place that does, among them the Rakefile, each gem's
`extconf.rb` and gemspec, the tasks that build a gem in a worktree of
another commit, and CI's job that builds the source gems, says so in a
comment.

Other ways were weighed. A copy of the patched crate committed in each
gem's `vendor/` let a reader find the change only by diffing a copy
against the crates.io release, and twelve copies had to stay the same.
Applying the patch as a gem installs would need git or `patch` on every
machine that installs a source gem, where RubyGems needs neither.
Cargo's patch files are a nightly feature. A symlink to one shared
folder reaches Windows as a text file unless `core.symlinks` is set, and
Bundler checks a git source out with the machine's settings. Patching
Cargo's registry copy would need the network and escape `--locked`.

### magnus and rb-sys on Ruby 4.1

Ruby 4.1 types the C API's lengths as `rb_len_t`, which Outfit's Windows
builds, Ferro's Ruby 4.1 there ([`setup.md`](setup.md), "Ruby 4.1 on
Windows"), make 64 bits wide where `long` is 32. The fix has two halves:
the patched magnus passes and reads lengths as `rb_len_t`, and each gem's
`extconf.rb` keeps RbConfig's case-only duplicate keys out of the
Makefile, so bindgen binds `rb_len_t` at its true width. Each half's
comments explain it. Every gem that links magnus carries both, and they
go together there: with only the Makefile fixed, magnus does not compile,
and with only magnus fixed, a gem passes Ruby 32-bit lengths where it
reads 64. ferro-percent_encoding, ferro-form_urlencoded,
ferro-stable_deref_trait, ferro-writeable, ferro-zerofrom, ferro-litemap,
ferro-yoke, ferro-utf8_iter, ferro-zerovec, ferro-icu_properties_data,
ferro-zerotrie, ferro-tinystr, and ferro-potential_utf take the patched
magnus from ferro-magnus, and carry the Makefile's half. ferro-rb_sys and
ferro-bytes call Ruby's C API through rb-sys alone, so they carry only
the Makefile's half, which rb-sys's bindings need in every gem. ferro-std
builds neither crate, and needs neither half. Both go when magnus and
rb-sys release the fix.

### Long paths on Windows

Each gem's `extconf.rb` moves the build to a short folder when its
target folder is long, as its comment explains, because rb-sys's MinGW
archiver fails on long paths, and Windows doesn't start Cargo's build
script from one. Each gem holds a copy of the change ("Builds").

### Precompiled gems

A gem may also be built precompiled, for one platform, so it installs
with no Rust. `tasks/platform_gem.rb` explains how. Each platform's gem
is built on that platform, never cross-built, since a cross build would
be a second way to build beside the one the gate proves on each
platform. The build compiles the other Rubies it holds extensions for
from source tarballs checked against a SHA-256, because one container
has to hold every Ruby a Linux gem compiles with, and the ready-made
builds would arrive unchecked: setup-ruby downloads its builds with no
checksum, and mise checks nothing of the build `mise.toml` gives it. On
Windows the Ruby 4.1 the build runs on is Outfit's build, which mise
checks against the SHA-256 `mise.toml` pins ([`setup.md`](setup.md),
"Ruby 4.1 on Windows").

The builds of two platforms, x64 and ARM64 Windows, keep Cargo's output
between runs (the matrix's `cargo_cache`), so a run whose lockfiles are
unchanged compiles none of the crates' dependencies again; the other
three save too little for their size
([`gate.md`](gate.md), "The Actions caches"). RubyGems compiles in a
folder of the build's own, so each build starts empty;
`FERRO_CARGO_TARGET` names a folder instead, and the build gives each
gem and each Ruby a folder of its own below it
(`PlatformGem#cargo_target_for`). A Ruby has one because rb-sys's build
script binds the headers of the Ruby that compiles, so one Ruby's output
is not another's, and a gem has one because each lockfile fixes its own
crate versions. The job caches that folder under a key that holds what
the output depends on beyond Cargo's own tracking: platform, Rust, host
Ruby, the list of other Rubies, and every gem's lockfile. Neither
Windows build reads libclang from the runner image: x64's is the PyPI
wheel `bin/windows-env` points bindgen at, as on every Windows machine,
and ARM64's the one mise installs. So the image is no input, and a key
that held it would leave a second copy of the cache behind each time
GitHub updates the image. There is no
fallback key, since the nearest cache would hold the output of other
dependencies. A tag's run asks for the same key as
the trunk run of its commit, so it builds from that cache. A platform
with no cache
compiles every dependency in every run.

A gem has precompiled gems when `ci.yml`'s `choose_gems` job lists it;
nothing else declares it, since every gem's `FerroGem` already holds what
the build reads. The gate, `bundle exec rake`, builds none, so CI's run
on `trunk` builds each gem's that what changed can affect, and the
scheduled run every gem's ([`gate.md`](gate.md), "What a trunk run
checks"). A fault only a precompiled build shows then turns `trunk` red
and holds back the release of that run, where a release made from a pushed
tag would stop at the tag and use its version up.

A gem that needs another (`FerroGem#needs`), as ferro-rb_sys needs
ferro-std, requires it at its exact version ("A gem that depends on
another gem"), so its precompiled gem installs only beside the other
gem's precompiled gem, and the build checks the two together.
`package:native` of such a gem builds the needed gem's precompiled gem
first, from the same commit, as a Rake prerequisite. The build installs
that gem with each Ruby before the Ruby compiles, as RubyGems installs a
dependency before it compiles a gem, so ferro-rb_sys's `extconf.rb`
finds ferro-std's toolchain there, and it lets a Windows extension
import the DLLs that gem carries, as ferro-rb_sys's imports `std`'s.
`package:deliver` installs it with the gem, from the folder the gem is
in, and the smoke script loads both. A job builds all its gems in one
rake, so a needed gem that the run lists too builds once. `choose_gems`
lists each gem after the gems it needs, since whoever installs a gem's
precompiled gem needs theirs too.

Two other sources for the needed gem's precompiled gem lost:

- **Its release on GitHub, downloaded.** That is the very file a user
  installs beside the gem. But the build would need the network, a run
  that releases both gems has no such file yet, and ferro-rb_sys could
  have no precompiled build before ferro-std's first release.
- **A build from the release tag of the version the gem requires.** It
  would show a change to the needed gem since that release that its
  CHANGELOG leaves out. But the gate's packaging check builds the two
  from one commit, as Bundler does from the gem's release tag, the
  install its README shows, and a run that releases both has no such tag
  yet. So it would be a second way to build beside the first, for one
  kind of fault, which a test finds with no build ("A gem another gem
  requires at its exact version").

A platform whose runner and architecture a gate job already has builds
in that job, after the gate, with the setup the gate did, so the run
sets that runner up once; the gate's matrix lists such a job's platform
under `precompiled`. The platforms no gate job runs on keep a job of
their own. x86_64-linux-gnu builds in the Linux Ruby 4.0 job, after the
gate and its Wayland pass, so that the mise tools the build puts first on
`PATH` change nothing the gate used.

The precompiled extension does not depend on which macOS image builds
it: its minimum macOS is Rust's default for the target, 11.0 on arm64,
whatever macOS the machine runs, and only `MACOSX_DEPLOYMENT_TARGET`
changes it. So arm64-darwin is built on `macos-latest` with the gate,
not on an older image.

### The public API and the native layer

Ruby owns each gem's public API, with RDoc and RBS
([ADR 005](../adr/005.md)). Everything else, the `Native` module, each
module or class marked `:nodoc:`, and each internal helper, is a private
constant, and a method outside the public API is private, so a caller
who names one gets `NameError` or `NoMethodError` rather than code with
no compatibility promise.

## Versions and releases

Each gem's release tags carry its name, as `ferro-url/v0.11.4`, since
plain `v0.11.4` tags would collide between gems. Publishing to
RubyGems.org stays a human step.

### Releasing through Cutter

[Cutter](https://github.com/setdef/Cutter) releases each gem whose
CHANGELOG lists something new when a run on `trunk` passes, from the
files that run built and tested, and nobody pushes a tag. The release job
tags the commit, publishes the gem's folder of the release artifact as a
GitHub Release, and records the release in a commit that dates the
CHANGELOG. A run that left the gem out passed for it too, as of the gem's
base ([`gate.md`](gate.md), "Releasing a gem a run left out"), so it
releases the gem all the same. Cutter takes the version from the gem's
CHANGELOG by its markers alone, so judging that an entry breaks something
is the writer's job, when the entry is written. A change that is not
ready to release lands with no CHANGELOG entry, or behind a flag that is
off, since Cutter releases every commit whose run passes and whose
CHANGELOG lists something new. A gem that another gem requires at its
exact version, once released, can't hold a change to its code back that
way ("A gem another gem requires at its exact version"). A check that
holds a release back, such as a failed job, leaves its entries under
Unreleased for the next passing run, and makes no tag, so no version is
used up.

Cutter never picks 1.0.0. From a `0.X.Y` release, a breaking entry gives
`0.(X+1).0` and any other entry `0.X.(Y+1)` (Cutter's
`docs/explanation/versions.md`), so no run on `trunk` releases a gem as
1.0.0. A gem's 1.0.0 is a tag that someone pushes, which Cutter releases
when its run passes. Cutter does not check who pushed a tag
(`docs/reference/release.md`, "What a run does"); a GitHub tag ruleset
that targets a gem's 1.0.0 tag is what limits that push
(`docs/how-to/release-packages.md`, "Keep each package's 1.0.0 a
person's").

A tag's tree states the version it is tagged as, on every line that
states the gem's version: in `version.rb`, the crate's `Cargo.toml`, the
gem's entries in its `Cargo.lock` and in the root `Gemfile.lock`, each
line of the README that holds the release's tag or gem file, and, where
another gem requires it at its exact version, that gem's `needs.yml` and
the requirement in that gem's entry in `Gemfile.lock`.
Bundler installs a gem from its tag as a git source, the way each
README's install line shows, and the gem it installs reports the version
its `version.rb` states
([#290](https://github.com/setdef/Ferro/issues/290)). So
`.config/cutter.yml` lists each of those lines, and when a passing run
on `trunk` would release a version that a gem's lines don't state,
Cutter writes it into them in a separate commit, such as `chore: write
ferro-url/v0.16.0 into the version files`, and releases nothing from
that run. It starts a run on that commit itself, since a push made with
a run's token starts none, and that run releases the version: a release
waits for one more `trunk` run, the version commit's. From the version
commit until the release, the install line of `trunk`'s README holds a
tag that doesn't exist yet. The record commit only dates the CHANGELOG: a
command that raised the files after the release would write the released
version over a higher one that a later version commit wrote.

A run for a tag that someone pushes, such as a gem's 1.0.0, does only the
work the release needs: Cutter's version job, the tagged gem's
precompiled build, `package`, and `release`. The gate and the option sets
start on it, since Cutter counts a skipped job as a failed one, and pass
at once with each step skipped, on a Linux runner whatever their matrix
names, which leaves the macOS and Windows runners to `trunk`'s runs. The
precompiled job does the same
for a gem with no precompiled build. A job's runner is fixed before its
steps run, so a job before it, `choose_gems`, works out the gems to
build, and the precompiled job takes a Linux runner for each platform
when the list is empty. Cutter checks that the tagged commit is on
`trunk`, and that the other jobs of the tag's run passed, which these
jobs do whatever the commit holds (`docs/reference/release.md`, "What a
run does", steps 3 and 4). So a tag on a commit whose run on `trunk` has
not passed releases that commit unproven.

A run on `trunk` builds the files of each gem whose CHANGELOG calls for a
release, with the version Cutter's version job names, so that the release
publishes what that run built and tested. The run puts each gem's files
in a folder of the release artifact named by its tag prefix, and a tag's
run does the same, since Cutter publishes each gem's folder in that gem's
release when one run on `trunk` releases several. The version job's
`versions` output, a JSON object from tag prefix to version, is what
`choose_gems` turns into those releases. Cutter's version job, like its
release job, refuses a pull request's run and the scheduled run, so those
runs skip it, and the jobs after it say in their conditions which jobs
they wait for: GitHub skips a job below a skipped one, not only a job
that needs it, unless its condition calls a status function.

### A gem another gem requires at its exact version

The gate checks a gem against the files in the working tree of each gem
it requires at its exact version, as ferro-rb_sys requires ferro-std,
while the gem's users install that gem's release. Cutter releases a gem
only when its CHANGELOG lists something new, and in its version commit
it writes the version it releases into the `needs.yml` of each gem that
requires it, and nothing into that gem's CHANGELOG. So a change to
ferro-std that ferro-rb_sys came to rely on could land with no entry,
and ferro-rb_sys's next release would then run on the ferro-std release
before the change; and a release of ferro-std would move ferro-rb_sys's
requirement with no entry in ferro-rb_sys's CHANGELOG to say so (#546).

`test/tasks/test_needed_releases.rb` fails in three cases, each with a
message that says which entry to add (`tasks/needed_releases.rb`):

- **A gem another gem requires has changed since its latest release,**
  or its next release would require other releases than its latest did,
  and its CHANGELOG lists nothing new. Its code is its gemspec, `lib/`,
  `ext/` but `needs.yml`, its `Cargo.toml` and `Cargo.lock`, and the
  patched crates it takes; its README, CHANGELOG, signatures, and license
  texts are documents, which its release needn't wait for. A change that
  no Rubyist sees, such as one to ferro-std's `DllFolders`, needs an
  entry too, since the gems that require the gem run on it. The test
  leaves a gem with no release yet alone, since no release of it exists
  that a gem could run on in place of the working tree's.
- **A gem whose CHANGELOG lists something new would require a version
  of another gem that has no release,** and none to come, since that
  gem's CHANGELOG lists nothing new either.
- **A gem whose CHANGELOG lists something new would require another
  release of a gem than its latest release did,** and no new entry says
  so, as "Requires ferro-std 0.1.1." does.

The test takes a gem's latest release from the clone's tags, and its next
version from its CHANGELOG by Cutter's rules (Cutter's
`docs/explanation/versions.md`, "The rules"), so an entry written before
Cutter's version commit can already say which version that commit writes.
So once ferro-std's CHANGELOG lists something new, the test fails until
ferro-rb_sys's lists an entry for the move too, since ferro-bytes
requires both at their exact versions, and a ferro-rb_sys that still
required the ferro-std before would leave ferro-bytes requiring two
versions of ferro-std. A gem that no other gem requires, such as
ferro-magnus, needs an entry for the move only at its next release.

Other ways lost:

- **Building and testing a gem against the release tag of each gem it
  requires.** It would need a second build of each needed gem, a run
  that releases both gems has no such tag yet, and it is the second way
  to build that "Precompiled gems" turns down.
- **A list of what each gem uses of another,** such as `DllFolders` and
  `FerroStdToolchain`. A gem loads the whole of each gem it requires, so
  a list leaves out what nobody thought to add, and has to change with
  both gems' code.
- **Failing only once the gem that requires the changed gem would
  release.** The change would land with nothing to release it, and the
  failure would fall on whoever next writes an entry for the other gem.
- **Releasing every gem that requires a gem whenever that gem
  releases.** A gem that no other gem requires gains nothing from a
  release that changes nothing but its requirement, and the entry for the
  move can wait for its next release.
- **An entry that a record command writes into the requiring gem's
  CHANGELOG after a release.** Cutter deprecates `record-command`
  (Cutter's `docs/reference/release.md`, "`record-command`"), and a gem
  that released in the same run would release again, for an entry that
  its release in that run left out.
- **A line of the requiring gem's CHANGELOG among the needed gem's
  version files,** for Cutter to write the version into. Cutter holds the
  needed gem's release whenever that line is missing, and would write
  into the line after the requiring gem's release had dated it.
- **An entry that Cutter's version commit writes.** That is a change to
  Cutter, not to this repository.

### Watching the crates

A daily workflow keeps one issue listing each bound crate, magnus, and
rb-sys that is behind its latest release. It only reports, and opens no
pull request: binding a release is a design task with tests, not a
lockfile bump. A failed request stops the run and leaves the issue as
it was, since reading an outage as "nothing is behind" would close it.

### The gem's version

Each gem's version follows [Semantic Versioning](https://semver.org/)
for the gem's Ruby API alone. A major release of the crate that changes
nothing a Ruby caller can see is a patch release of the gem, and a patch
release of the crate that removes or changes a bound item is a breaking
change of the gem.

A change is breaking when code that worked against the previous release
can raise where it did not, or get a different answer: a narrower `==`,
a frozen value where a mutable one was, an exception class that changes,
an argument the gem used to accept and now refuses. The CHANGELOG
heading an entry sits under and a `BREAKING CHANGE:` footer do not
decide it.

### 1.0.0

A gem's README and RDoc are all a user of the installed gem has, so for
1.0.0 nothing they need sits only outside the gem's folder, and every
link that leaves the folder is absolute. A cross-reference within the
gem's reference, RDoc's `rdoc-ref:` form, shows as text in `ri`, so its
text names its target.

## Licenses

A gem's code takes the license of the crate it binds, so a binding is as
reusable as the code it binds. Code that is part of no crate, such as the
tooling in `tasks/` and its tests, is `MIT`.
Documentation follows the license of the code it documents, which is
permissive everywhere, so every document is `CC-BY-4.0`.

## Ruby versions

When a new Ruby ships, Ferro adds it and keeps the older ones until they
reach end of life; only then does the floor rise. No gem is known to
need a feature new in Ruby 4.0, so the floor could drop later: dropping
it never breaks anyone, while raising it does.
