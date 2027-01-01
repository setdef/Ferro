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
contain, so that a process holds one copy of it, as ferro-std binds Rust's
standard library, `std`, and ferro-magnus binds magnus ([ADR
008](../adr/008.md)).

A gem's extension holds a copy of each crate it links, unless a gem it
needs holds that crate as a Rust shared library beside its extension,
which the extension then uses in place of a copy. ferro-std holds `std`
as such a library, and each gem whose `FerroGem`, in
`tasks/ferro_gems.rb`, lists `library_crates` holds its crate as one,
built on the libraries of the gems it needs: ferro-rb_sys's library of
rb-sys on ferro-std's `std`, and ferro-magnus's of magnus on that `std`,
ferro-rb_sys's rb-sys, and ferro-bytes's bytes. The `needs.yml` beside
a gem's extension crate lists the Ferro gems it requires, among them those
whose libraries it uses ("A gem that depends on another gem"). Every gem but
ferro-std lists ferro-std there.
ferro-std's extension holds neither rb-sys nor magnus, and calls Ruby's C
API through declarations of its own, since the gems that hold them need
ferro-std
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"How the extension reaches Ruby"). Gems share a copy only when one rustc
builds them all ([ADR 008](../adr/008.md)), and the design document of
each gem that holds a library says, under "A gem that uses" and the gem's
name, what else another gem's build has to match to use its copy, as
ferro-std's does
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"A gem that uses ferro-std").

A crate with no compiled code, such as zerofrom, has a shared library
all the same, since Rust refuses to build a crate that uses two shared
libraries which both contain a third (#470, "Facts"). No process on Linux
or Windows loads it
([`gems/zerofrom/docs/contributors/design.md`](../../../gems/zerofrom/docs/contributors/design.md),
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

A crate's value that Ruby holds as a plain object, such as a `Data` value,
has no type record. The library of its gem holds the conversions both ways
instead, and the gem's extension uses them too, so another gem's author
writes none
([`gems/global_hotkey/docs/contributors/design.md`](../../../gems/global_hotkey/docs/contributors/design.md),
"Plain Ruby objects").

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
`Ferro::Url::ParseError`. ferro-urlpattern's library uses ferro-url's
library of url, so a `Url` crosses from one native layer to the other as
url's `Url` ([ADR 010](../adr/010.md)). A crate that re-exports another
crate has that crate's gem as a dependency too: tao re-exports dpi, so
ferro-tao requires ferro-dpi, and `Ferro::Tao::Dpi` names its module, as
`Ferro::Url::FormUrlencoded` names ferro-form_urlencoded's.

A gem whose extension uses another gem's copy of a crate has that gem as
a dependency too, as ferro-rb_sys has ferro-std. Its Ruby requires the other
gem before it requires its extension, so the copy is in the process first.
Which releases of the other gem it accepts follows from what that gem's
version is about ([ADR 011](../adr/011.md)):

- **Of a gem that only holds a library, a range,** as `"~> 0.1.3"`: that
  release and every later one up to the next breaking one, each of which the
  extension runs with ("The version of a gem that only holds a library").
- **Of a gem with a Ruby API, its exact version.** Its libraries hold the
  crate's wrapped types and conversions, which may change in any of its
  releases, and its version says only what changes for Ruby.

The gem lists each such gem with that requirement in its extension crate's
`needs.yml`, as `ext/ferro_rb_sys/needs.yml`, which the gemspec reads to
declare the dependency and `extconf.rb` reads to find the build code of a
release that meets it, beside the gem in a checkout or else installed
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"Finding the gems a gem needs"). An installed gem contains `needs.yml`
but not the gemspec, and a requirement written into both files would be two
lines to keep equal. `rake pins:check` fails for a requirement of the wrong
kind, or one that the gem in the repository doesn't meet.

Nobody raises the start of a range for a new release of the library. An app
would then have to update the library to get a fix in a gem on it. The start
moves in two cases:

- **The library has a breaking release.** As Cutter writes its version,
  `tasks/accept_breaking_release.rb`, Cutter's `record-command`, writes the
  range that the release begins in each `needs.yml` and in `Gemfile.lock`.
  The dependents build on the library in the repository, so from that commit
  on, that is the range they run with. Cutter itself writes the exact
  versions.
- **The gem comes to call Ruby that a later release added,** as one that
  calls a new method of `DllFolders` does. Whoever makes that change raises
  the start to the first release that has it, which has to be out by then,
  since the gem in the repository has to meet the requirement. CI loads each
  gem that it releases with the oldest releases that the gem accepts, so a
  start that is too low fails there.

Such a gem holds each library crate it copies at the path the crate has
in the gem that owns it, `ext/ferro_<name>_dylib`, and the patched magnus
at `vendor/magnus_magnus`. Cargo hashes a path package's path within its
workspace into the names of its symbols, and a type that magnus wraps in a
library gives the library crate symbols of its own
([`gems/percent_encoding/docs/contributors/design.md`](../../../gems/percent_encoding/docs/contributors/design.md),
"Wrapped types"). With one rule for every library, a wrapped type added to
a library later doesn't move any dependent's copy. Each workspace excludes its
copies, so Clippy checks a library crate in the gem that owns it.

A gem declares every Ferro gem that it uses itself, though another gem that
it declares would bring that one in: a release of the gem between them may
drop it. A gem loads and builds all the same without the declaration, so the
packaging check, of a source gem and of a precompiled one, reads each
package for what it uses: each gem that its `lib/` requires or whose module
it names, and each that `needs.yml` lists for its build (`tasks/gem_uses.rb`).
Running the package with only its declared gems in reach lost, since those
bring theirs along. The check reads no manifest of Cargo's: Rust reaches
another gem's library only through the crates that `extconf.rb` copies, and
`FerroStdNeeds` finds an installed gem to copy from only by what `needs.yml`
lists, so a build outside a checkout fails for one that it lacks.

The tooling follows the dependency: a `FerroGem` names the gems it
`needs`, a change to a needed gem's code checks the gems that need it, the needed
gem compiles first, RBS and Steep read its signatures with the gem's own,
which can name its types, and the packaging check builds the two together
([`gate.md`](gate.md), "What a push can affect"). A gem takes a dependency
only for these two reasons: where two crates merely work together, each
gem takes the other's value as a plain Ruby value.

### A crate that only some systems use

objc2 reaches Objective-C's runtime, and only the programs of macOS's Ferro
gems contain it. ferro-objc2 has to install and load on Linux and Windows
all the same: RubyGems and Bundler install a gem's dependencies whatever the
system, and a gemspec's list of them is fixed when the gem is built. So on a
system whose Ferro gems don't use its crate, such a gem installs with
nothing to compile, and requiring it defines the gem's module and loads no
extension. A gem that uses the crate then doesn't need a condition in its gemspec
or its Ruby. ferro-objc2 is the first such gem.

- **`extconf.rb` ends before it loads or checks anything** where the host
  isn't one the crate is for, without writing a Makefile. RubyGems skips make
  for an extension with no Makefile (`Gem::Ext::Builder::NoMakefileError`,
  which RubyGems 4.0.20 and 4.1.4 both rescue), so the install doesn't
  need Rust, libclang, make, or another gem's code.
- **The gem's Ruby requires nothing there,** not even the gems whose
  libraries the extension runs on. A gem that uses those libraries requires
  them itself ("A gem that depends on another gem").
- **The gem's library crate is in every package,** though only some systems
  compile it. A dependent's extension crate depends on it under
  `[target.'cfg(…)'.dependencies]`, with the `cfg` under which its own
  crate depends on the bound crate, and its Rust names it under the same
  `cfg`. Cargo reads the manifest of every path dependency to resolve a
  lockfile, whatever the target, so without the folder the dependent's
  build would stop on each other system. The dependent's `extconf.rb` copies
  the crate in on every system, as it copies any other. Each such gem's
  `test/fixtures/dependent` has such a manifest, and its tests build it on
  every system.
- **The gem has a precompiled gem for every platform,** and those for the
  other systems hold the source gem's files alone. A gem's precompiled gem
  installs only beside those of the gems it needs ("Precompiled gems").

`FerroGem#built_on` lists the systems, and the tasks that compile, lint
compiled code, or look for an extension read it. A gem's other checks run
everywhere, its tests among them: what `extconf.rb` and the gem's Ruby do on
another system follows from `RbConfig`'s `host_os`, so a test gives them
one, and any system shows it.

The gem still requires ferro-std and the others its extension needs, on
every system, since the gemspec can't tell them apart. An install from
source of the gem by itself on Linux compiles those four. A gem that uses
the crate needs them there anyway.

Other ways lost:

- **An empty library on the other systems,** from a library crate whose code
  and dependency are under a `cfg`. A dependent's manifest would need no
  `cfg`, but the install would need Rust to compile nothing, and each
  dependent would carry one more library to compile and link.
- **`spec.extensions` chosen as the gemspec loads.** It works for a git
  source, whose gemspec Bundler loads on the machine that installs. A
  packaged gem has the list of the machine that built it, and CI builds
  every source gem on Linux.
- **Two source gems for a release,** one for every platform with no
  extension and one for `universal-darwin` that has it. Each release would
  have a second source gem to build, check, and publish, and a git source
  would still need one gemspec for both.
- **A Makefile whose targets do nothing.** It works, but the install then
  needs `make`, which a Windows machine without RubyInstaller's DevKit
  doesn't have.
- **A class in ferro-std for the check of the system,** as
  `FerroStdToolchain` is for rustc's. `extconf.rb` would have to find
  ferro-std before it could tell that it needs nothing, to share one
  comparison.
- **A condition in each dependent,** such as a `require` under a check of
  the system. The gem would still have to install everywhere, and each
  dependent would repeat the list of systems that this gem already has.

### Window handles between gems

A gem that opens a window and a gem that needs one, as ferro-rfd needs a
dialog's parent
([`gems/rfd/docs/contributors/design.md`](../../../gems/rfd/docs/contributors/design.md),
"Parent windows"), agree on raw-window-handle's types, as their crates do.
ferro-raw_window_handle binds the crate, with a Ruby class for each of its
handles. A window library's object answers `window_handle` and
`display_handle`, the methods of the crate's traits, and a gem that needs a
window calls them.

A handle holds numbers, and no gem follows a number from Ruby as a pointer.
Some are numbers the system checks, such as an `HWND` or an X11 window ID.
Where the crate's handle is a pointer, the Ruby class holds a number that the
system can look up, if it has one, as an AppKit window's holds its
`windowNumber`; any other pointer, such as a Wayland surface's, is refused
where a gem's crate would follow it. ferro-raw_window_handle's library does
the lookup and the refusal for every gem, and gives a crate a handle to
borrow only after it
([`gems/raw_window_handle/docs/contributors/design.md`](../../../gems/raw_window_handle/docs/contributors/design.md),
"Numbers, and the lookup").

A handle's class is known by the name of the crate's struct, so a project,
such as Tokra, can pass a handle of a class of its own without depending on a
Ferro gem.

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

For the same reason, a gem's build, and the Ruby that loads its extension,
use another gem's code only where the gem requires that gem, in a range of
releases that all have that code ("A gem that depends on another gem"). Each
gem whose `needs.yml` lists ferro-std
builds with ferro-std's `FerroStdToolchain` in its `extconf.rb`, and on
Windows has ferro-std's `DllFolders` load the DLL beside its extension
before its Ruby requires the extension, unless its crate compiles to no
code, so that no DLL imports its library, or doesn't build on Windows
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"A gem that uses ferro-std"). Each whose `needs.yml` lists ferro-std and
gems besides it also finds those with ferro-std's `FerroStdNeeds`, and copies the
library crates of those gems with ferro-rb_sys's `FerroRbSysLibraryCrate`
([`gems/rb_sys/docs/contributors/design.md`](../../../gems/rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). A gem whose shared library is built with
features the installer chooses, and each gem that uses that library, record
and compare those features with ferro-std's `LibraryFeatures`
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"The features a library was built with"). Whatever else several gems share in
their build, each carries a copy of: the patched magnus, which the repository
holds once ("A crate patched in `vendor/`"), the changes to `extconf.rb`,
and the code that reads offered features. The `extconf.rb` of each gem
whose `needs.yml` lists ferro-std contains a copy of those changes too, beside what it
takes from ferro-std. A reader who sees the same copy in every gem will
want one shared file, and one can be shared only from a gem that each of
them requires. Adding one there takes a release of that gem first, and then
one of each gem that comes to use the file, which has to require that release
or a later one. And a released gem goes on using the file as it was, so a
change to what it answers is a breaking release ("The version of a gem that
only holds a library").

### Features of a build script's crates

Cargo builds a crate once for all the build scripts and macros of a build,
with every feature any of them asks for, and hashes those features into the
names of the symbols of each crate above it. So a gem whose own macros ask
for one more feature below a library it uses imports names that the library
doesn't export, and fails as it loads. tao's macros for GTK and futures ask
syn 3 for `full`, and syn 3 is below ICU's derives, so url's library and
every library below it had other names in tao's build.

Every library over syn 3 therefore has the features of syn 3 that any Ferro
gem's build asks for: the lowest library of each chain, which reaches syn 3
through no other Ferro library, asks for them as a build dependency, as
ferro-zerofrom's, ferro-serde's, and ferro-thiserror's do. The libraries
above them get the features through them. A gem whose build asks syn 3 for
another feature adds it to each of those, or it fails as it loads in its
own tests. ferro-rb_sys's library does the same for the crates below rb-sys, libc,
memchr, and proc-macro2
([`gems/rb_sys/docs/contributors/design.md`](../../../gems/rb_sys/docs/contributors/design.md),
"Crates that only a build uses").

Another way lost: ferro-rb_sys's library asking for syn 3's features. Every
gem would then compile syn 3, and most gems have no macro that uses it, where
a source install already compiles much
([#652](https://github.com/setdef/Ferro/issues/652)).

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
the patched magnus reads a String's and an Array's length as `rb_len_t`,
where magnus as released reads them through rb-sys as `long`, and each
gem's `extconf.rb` keeps RbConfig's case-only duplicate keys out of the
Makefile, so bindgen binds `rb_len_t` at its true width. Each half's
comments explain it. Every gem that links magnus carries both, and they go
together there: with only the Makefile fixed, a String of 2 GiB or more
loses its length, and with only magnus fixed, a gem passes Ruby 32-bit
lengths where it reads 64. Each gem whose `needs.yml` lists ferro-magnus takes the patched magnus
from ferro-magnus, and carries the Makefile's half. ferro-rb_sys and
ferro-bytes call Ruby's C API through rb-sys alone, so they carry only the
Makefile's half, which rb-sys's bindings need in every gem. ferro-std
builds neither crate, and needs neither half, and a gem that doesn't build
on Windows, as ferro-objc2 doesn't, leaves out the Makefile's half. Both go when magnus and
rb-sys release the fix.

### Long paths on Windows

Each gem's `extconf.rb` moves the build to a short folder when its
target folder is long, as its comment explains, because rb-sys's MinGW
archiver fails on long paths, and Windows doesn't start Cargo's build
script from one. Each gem that builds on Windows holds a copy of the change
("Builds").

### Precompiled gems

A gem may also be built precompiled, for one platform, so it installs
with no Rust. `tasks/platform_gem.rb` explains how. Each platform's gem
is built on that platform, never cross-built, since a cross build would
be a second way to build beside the one the gate proves on each
platform. The build compiles the other Rubies it holds extensions for
from source tarballs checked against a SHA-256, because one container
has to hold every Ruby a Linux gem compiles with, and the ready-made
builds would arrive unchecked: setup-ruby downloads its builds with no
checksum. The Ruby 4.1 the build runs on is Outfit's build, which mise
checks against the SHA-256 `mise.toml` pins ([`setup.md`](setup.md), "The
Ruby pins").

RubyGems compiles each gem in a folder of the build's own, which starts
empty. CI's builds name a folder instead, `FERRO_CARGO_TARGET`, and the
build gives each Ruby a folder below it, which every gem it builds shares
(`PlatformGem#cargo_target_for`). A Ruby has one because rb-sys's build
script binds the headers of the Ruby that compiles, so one Ruby's output
is not another's. The gems share it because a gem on another gem's shared
library builds that library's crates, and the crates below them, at the
owning gem's versions, features, and profile ("A gem that depends on
another gem"), so Cargo finds them compiled by a gem built before it: in
a build of ferro-idna and the 19 gems it needs, with Ruby 4.0 and 4.1 on
one Linux machine, a folder for each gem took 334 s and the shared folder
156 s. Cargo keeps two versions of a crate, or one built with other
features, apart in one folder, so gems whose lockfiles differ share it
safely. Cargo still compiles each gem's path packages, magnus and the
library crates among them, since RubyGems unpacks a gem's files with the
time it unpacks them.

The builds of two platforms, x64 and ARM64 Windows, keep that folder
between runs (the matrix's `cargo_cache`), so a run whose lockfiles are
unchanged compiles none of the crates' dependencies again; the other
three save too little for their size
([`gate.md`](gate.md), "The Actions caches"). The job caches the folder
under a key that holds what the output depends on beyond Cargo's own
tracking: platform, Rust, host Ruby, the list of other Rubies, every
gem's lockfile, and `tasks/platform_gem.rb`, which lays the folder out. Neither
Windows build reads libclang from the runner image: x64's is the PyPI
wheel `bin/windows-env` points bindgen at, as on every Windows machine,
and ARM64's the one mise installs. So the image is no input, and a key
that held it would leave a second copy of the cache behind each time
GitHub updates the image. There is no
fallback key, since the nearest cache would hold the output of other
dependencies. A platform with no cache compiles every dependency in every
run.

Every gem has a precompiled gem for each platform Ferro builds them for,
in every release, unless a license or a system library prevents it on
that platform, and a new gem has them from its first release. A gem that
lacks one on some platform says so in its README, with the reason and
what a source install takes there. A gem's README, CHANGELOG, and what
CI builds agree about which precompiled gems there are.

A gem's `precompiled:`, in its entry in `FERRO_GEMS`, lists the platforms
that CI builds its precompiled gems for. Every gem states the list, empty
for none, so whoever adds a gem states it there. It is a list, and not one
`true` or `false` for the gem, because a license or a system library can
hold back one platform's gem and not another's, and on a platform that a
release has no precompiled gem for, the gem installs from source.
`ci.yml`'s `choose_gems` job reads the lists from there, and each
platform's job builds the gems whose lists have its platform. A list in
`ci.yml` of the gems with precompiled gems lost, since a new gem could be
left off a second list. The gate, `rake gate:every_gem`,
doesn't build precompiled gems, so CI's run on `trunk` builds those of
each gem that what changed can affect, and of each gem it releases, and
the scheduled run every gem's ([`gate.md`](gate.md), "What a trunk run
checks"). A fault only a precompiled build shows then turns `trunk` red
before the release.

A gem that needs another (`FerroGem#needs`), as ferro-rb_sys needs
ferro-std, requires it ("A gem that depends on another gem"), so its
precompiled gem installs only beside one of the other gem's, and the build
checks the two together.
`package:native` of such a gem builds the needed gem's precompiled gem
first, from the same commit, as a Rake prerequisite. The build installs
that gem with each Ruby before the Ruby compiles, as RubyGems installs a
dependency before it compiles a gem, so ferro-rb_sys's `extconf.rb`
finds ferro-std's toolchain there, and it lets a Windows extension
import the DLLs that gem carries, as ferro-rb_sys's imports `std`'s.
`package:deliver` installs it with the gem, from the folder the gem is
in, and the smoke script loads both. A job builds all its gems in one
rake, so a needed gem that the run lists too builds once. A gem with a
precompiled gem for a platform needs only gems that have one for it, since
whoever installs its precompiled gem needs theirs too, so
`tasks/ferro_gems.rb` fails to load where one doesn't
(`FerroGem.check_precompiled`). `choose_gems` lists each gem after the gems
it needs, in `FERRO_GEMS`'s order.

Two other sources for the needed gem's precompiled gem lost:

- **Its release on GitHub, downloaded.** That is the very file a user
  installs beside the gem. But the build would need the network, a run
  that releases both gems has no such file yet, and ferro-rb_sys could
  have no precompiled build before ferro-std's first release.
- **A build from the release tag of a version the gem accepts.** It would
  be a second way to build beside the gate's packaging check, which builds
  the two from one commit, and a run that releases both has no such tag yet.
  `package:deliver` loads the gem with its dependencies' released gems after
  the build ("The version of a gem that only holds a library").

Each platform builds in a job of its own, the precompiled job's, but
arm64-darwin, which the macOS job builds after its checks, since a run
holds one macOS runner ([`gate.md`](gate.md), "The macOS job"). A build
inside a Linux or Windows gate job would set its runner up once, but it
would share that job's 60 minutes with a part of the gate, and the
builds of the 26 gems ferro-url needs outgrow what a part leaves
([`gate.md`](gate.md), "The precompiled builds").

The precompiled extension does not depend on which macOS image builds
it: its minimum macOS is Rust's default for the target, 11.0 on arm64,
whatever macOS the machine runs, and only `MACOSX_DEPLOYMENT_TARGET`
changes it. So arm64-darwin is built on `macos-latest` with the gate,
not on an older image.

#### Libraries of the system

ferro-tao's library of tao links the system's GTK 3, D-Bus, and the
libraries below them on Linux, as a source install does, and its precompiled
gem contains none of them. A gem whose `FerroGem` says `system_libraries`
lists each library that its Linux extensions and the library beside them link
in `LICENSE-DEPENDENCIES.md`, with its license, and quotes each version of
the LGPL among those licenses (`tasks/system_libraries.rb`), so whoever
distributes the gem passes on what the LGPL asks
([#656](https://github.com/setdef/Ferro/issues/656)). Only ferro-tao says
so.

`tasks/system_libraries.yml` gives each library's name and license, each
checked at the library's source, and a library that the list lacks fails the
build, so a release can't go out with a library that nobody has checked. The
LGPL's texts come from the RPM packages of those libraries in the build's
container. Copies of the texts in the repository lost, since `reuse lint`
fails on a text in `LICENSES/` that no file is under, and a download at build time lost,
since a release would then depend on a second server. A build of such a gem
on a system without RPM fails.

### The public API and the native layer

Ruby owns each gem's public API, with RDoc and RBS
([ADR 005](../adr/005.md)). Everything else, the `Native` module, each
module or class marked `:nodoc:`, and each internal helper, is a private
constant, and a method outside the public API is private, so a caller
who names one gets `NameError` or `NoMethodError` rather than code with
no compatibility promise.

## Versions and releases

Each gem's release tags carry its name, as `ferro-url/v0.11.4`, since
plain `v0.11.4` tags would collide between gems.

### Releasing through Cutter

[Cutter](https://github.com/setdef/Cutter) releases the gems and keeps
`trunk` green. Its documentation says how:

- [Why it releases the way it does](https://github.com/setdef/Cutter/blob/v3.4.0/docs/explanation/releases.md),
  and [how it picks a version](https://github.com/setdef/Cutter/blob/v3.4.0/docs/explanation/versions.md)
- [Several packages in one repository](https://github.com/setdef/Cutter/blob/v3.4.0/docs/how-to/release-packages.md)
- [How a job with nothing to do still lets a release out](https://github.com/setdef/Cutter/blob/v3.4.0/docs/how-to/leave-out-work.md)
- [How to stop a release](https://github.com/setdef/Cutter/blob/v3.4.0/docs/how-to/stop-a-release.md),
  and [how to release 1.0.0](https://github.com/setdef/Cutter/blob/v3.4.0/docs/how-to/release-1.0.md)
- [What to do when `trunk` is red](https://github.com/setdef/Cutter/blob/v3.4.0/docs/how-to/build-cop.md)

The rest of this section is what is particular to Ferro.

The READMEs don't give version numbers of the gems, since RubyGems and
Bundler find a gem's newest release, and those of the gems it requires, on
RubyGems.org. `.config/cutter.yml` has an entry for the `needs.yml` files. A line of another shape that gives a gem's version needs
an entry too, or it keeps the last release's number. `cutter lint --places`
lists the lines that the next release changes.

A run builds the files of each gem it releases, and of each gem that what
changed can affect. The `choose_gems` job takes the first from the
`versions` output of Cutter's `prepare` job, and works out the second. The
`package` job puts the files of the gems the run releases, and of no other,
in the release's artifact, each gem's in a folder named by its tag prefix,
such as `ferro-url/`. Building every gem's
files in every run lost: it would hold a macOS runner and four others in a
run that changes one gem, or none
([#324](https://github.com/setdef/Ferro/issues/324)).

Putting every gem the run builds in the artifact lost too. Cutter leaves out
the files of a package the run doesn't release, but refuses a file under no
package's prefix, and it reads the packages at the commit the run started
for. The run builds the commit `prepare` made, on `trunk`'s tip, which may
hold a gem added since, so that gem's files would stop the run's release.

A fixture's crate states version 0.0.0. Cutter finds the manifests in a
gem's folder that state the gem's last version, so a fixture that stated
the same one would move with the gem.

### A release that is taken back

Where a version doesn't come out, as when a job of its run fails, Cutter's
build cop takes the release's commit back ([when a version doesn't come
out](https://github.com/setdef/Cutter/blob/v3.4.0/docs/reference/release.md#when-a-version-doesnt-come-out)).
It does so though a later push added CHANGELOG entries beside the ones the
commit moved, where `git revert` would conflict, as in
[a95f458b](https://github.com/setdef/Ferro/commit/a95f458beeb3ef3a07a59c3675a4739bcac48c54).
`## [Unreleased]` can then have two headings of one kind, which Cutter
leaves so. It is one list, by CONTRIBUTING.md's "Writing things down", so
whoever sees them joins them. Until then, the build cop's revert of a broken commit whose entry
stands below the later heading conflicts
([setdef/Cutter#344](https://github.com/setdef/Cutter/issues/344)).

The build cop can't take the commit back where a later push changed a line
that the commit changed, or changed or added one next to it. A gem that
gains a dependency does that, with a line in its `needs.yml` and in
`Gemfile.lock` beside the versions that the commit raised
([#730](https://github.com/setdef/Ferro/issues/730),
[#738](https://github.com/setdef/Ferro/issues/738)). Then `trunk` waits for
a person to revert the commit.

Until Cutter finds that revert, it releases nothing. It counts a commit as
the revert only where both of these hold ([what counts as a
revert](https://github.com/setdef/Cutter/blob/v3.4.0/docs/reference/build-cop.md#what-counts-as-a-revert)):

- **Its message has the line `This reverts commit SHA.`,** as `git revert`
  writes it, with all 40 characters of the SHA.
- **It changes what the revert changes, and nothing else.** Cutter makes the
  revert on the commit's parent and compares the whole tree, so a CHANGELOG
  entry edited in the same commit is enough for it not to count.

Where the revert conflicts, no commit on top of `trunk` can meet the second.
So first revert the later commits whose lines are in the way, then revert
Cutter's, and then bring the later commits back, each in a commit of its own
and all in one push. Where an earlier commit has taken the changes out without
counting, git has nothing left to revert after the first step, and `git commit
--allow-empty` makes the commit, as in the revert of ferro-std 0.1.4
([#847](https://github.com/setdef/Ferro/issues/847)).

### Changing a workflow file

A push that edits, renames, or removes a file under `.github/workflows/`
while a release is under way doesn't stop that release. A release is under
way from when Cutter's `prepare` job pushes its `chore: release` commit
until a run tags that commit or the build cop takes it back. After such a
push, GitHub may refuse the run's token the release's tags, and Cutter then
makes them with the token of setdef's GitHub App ([what a GitHub App is
for](https://github.com/setdef/Cutter/blob/v3.4.0/docs/reference/github-app.md#what-its-for)),
as the build cop does for a revert or a `bisect/` branch that GitHub refuses
it.

The App's private key is the secret `RELEASE_APP_PRIVATE_KEY` of the
GitHub environment `release`, which only the branch `trunk`, branches that
match `**/release/*`, and tags that match `**/v[0-9]*` may use, and which
has no reviewer or wait timer. The App's ID is the repository's variable
`RELEASE_APP_ID`. These names, and the App, are the ones
[RDoculous's workflows](https://github.com/setdef/RDoculous/blob/v0.16.0/.github/workflows/ci.yml)
have, in place of the `cutter` environment and `CUTTER_APP_` names of
Cutter's guide. Whoever has the key can push to every repository that the
App is installed on, and change its workflows ([Cutter's account of
it](https://github.com/setdef/Cutter/blob/v3.4.0/docs/explanation/security.md#a-github-app)).

Releasing without an App lost. Nobody would have such a key to guard,
but a push to a workflow file could then stop a release, which for every
gem is another run of about three hours, and people would hold such pushes
back ([#746](https://github.com/setdef/Ferro/issues/746)).

### Publishing to RubyGems.org

Every gem goes to RubyGems.org, at every version, since a gem installs from
there only when RubyGems.org has each gem that it requires, at a release that
it accepts.

Cutter publishes the gems of a release in the order of `packages` in
`.config/cutter.yml`. `rake cutter:packages` writes that list from the
gemspecs, with each gem after those that it depends on, so a gem can be
installed from the moment it is there, and nobody works the order out by hand.
Gems that don't depend on each other are in the alphabet's order, so the list
changes only with a gem or a dependency. Cutter reads the
file from the commit that it releases, so the list is committed, and `rake
pins:check`, which every push runs, fails where it isn't what the task
writes. The task leaves the rest of the file as it is.
[Cutter's guide](https://github.com/setdef/Cutter/blob/v3.4.0/docs/how-to/push-gems.md)
says how to set a gem up, and how to push a version by hand.

A gem that RubyGems.org lacks is set up there only after every Ferro gem
it requires, which its `needs.yml` lists.

A version that goes up before a gem it requires doesn't install:
RubyGems.org saves the dependency with no gem, and its index leaves the
dependency out (`Dependency#use_existing_rubygem` and
`GemInfo#fetch_requirements_and_dependencies`). The required gem's first
push fills in the dependency in the database
(`Rubygem#update_unresolved`), but the index entry is written again only
when a version of the dependent gem is pushed or yanked
(`UploadInfoFileJob`). So give `cutter connect rubygems` the new gems'
names in that order: it sets them up in the order given, and without
names it goes by name, which puts some gems before the ones they
require.

The job runs in the repository's GitHub environment `rubygems`, which only
the branch `trunk`, branches that match `**/release/*`, and tags that match
`**/v[0-9]*` may use. GitHub matches each pattern by Ruby's
`File.fnmatch`, where `*` stops at a `/`, so `**/` is there to match the
gem's name at the start.

### Watching the crates

A daily workflow keeps one issue listing each bound crate, magnus, and
rb-sys that is behind its latest release. It only reports, and opens no
pull request: binding a release is a design task with tests, not a
lockfile bump. A failed request stops the run and leaves the issue as
it was, since reading an outage as "nothing is behind" would close it.

### The gem's version

The version of a gem with a Ruby API follows [Semantic
Versioning](https://semver.org/) for that API alone. A major release of the
crate that changes nothing a Ruby caller can see is a patch release of the
gem, and a patch release of the crate that removes or changes a bound item
is a breaking change of the gem.

A change is breaking when code that worked against the previous release
can raise where it did not, or get a different answer: a narrower `==`,
a frozen value where a mutable one was, an exception class that changes,
an argument the gem used to accept and now refuses. The CHANGELOG
heading an entry sits under and a `BREAKING CHANGE:` footer do not
decide it.

### The version of a gem that only holds a library

61 of the 77 gems only hold a library: the signatures they publish declare
no method (`FerroGem#library_only?`), and what uses them is the extensions of
other gems. Their versions are about those extensions
([ADR 011](../adr/011.md)). A release of such a gem is breaking where an
extension built on the release before can't run with it, which comes of any of
these:

- **Its libraries export other names.** Cargo hashes a crate's version,
  source, features, and profile, and those of every crate below it, into the
  names of its symbols, so a new release of the crate, or of one that its
  `Cargo.lock` locks below it, gives the library other names. A new rustc
  gives `std`'s library another file name as well.
- **The Rust that other gems compile against is different.** Names say
  nothing of a path package's code, so a change to `vendor/magnus.patch`
  could lay a type out another way under the names it had. A change to
  comments alone doesn't count.
- **It requires a breaking release of a gem below it.** An extension that
  uses a library uses those below it too, so one built with the old ones
  can't be in a process with the new. The requirements on the gem below aren't
  enough to keep the two sides apart, though Bundler and `gem install` go by
  them as they resolve. Without a bundle, RubyGems picks a release of each gem
  on its own as a program requires it. So where a new release of a library on
  magnus isn't breaking, `gem cleanup` removes the one before, which an older
  gem on both needs, since the new one meets that gem's requirement too. The
  older gem then raises `Gem::ConflictError`, a `LoadError`, as it loads
  (checked with stand-in gems on RubyGems 4.1.4). A gem that required a
  library before the gems below it would fail with no cleanup at all; none of
  Ferro's does.
- **Ruby that other gems call is gone, or answers something else.** As they
  load, gems call ferro-std's `DllFolders` and `LibraryFeatures`, and their
  `extconf.rb` calls its `FerroStdToolchain` and `FerroStdNeeds`, and
  ferro-rb_sys's `FerroRbSysLibraryCrate`. All are private, and no app calls
  them, but a gem that is released goes on calling them as they were.
- **It comes to have a Ruby API.** From that release on, its version is about
  the API, and a rebuilt crate doesn't make a release breaking. The gems
  released before accept every release up to the next breaking one, so this
  one has to be that, or they would take a later one that they can't run
  with. From then on, each gem that needs it requires its exact version.

So between two breaking releases, the names and the crates are the same, and
an extension is the same whichever of those releases it was built on.

Whoever makes a breaking change marks its CHANGELOG entry with
`**Breaking:**`, and CI checks that it is marked. On each platform,
`package:deliver` compares the precompiled gem that it built with the last
release's, from GitHub, since RubyGems.org may still lack that one
(`CompatibilityCheck`). It fails, with the gem's name and what is different,
where the next release would publish the gem: in a run that releases it, or
where its CHANGELOG lists something unreleased. For any other gem it prints
what it found, since a gem may be released later than the change that reached
its build.

The comparison is of whole lists of names, and a name that is only new counts
too. An install from source builds on the newest release that is installed,
and Bundler may have locked an older one
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"Finding the gems a gem needs"), so an extension could import the new name
from a library that lacks it. Each gem's last three releases as of 2027-01-01
were compared, one with the next, on all five platforms. The lists were the
same in 600 of 610 comparisons, and the other 10 were ferro-rb_sys 0.1.1,
whose build turned on features of libc and memchr, and ferro-magnus 0.1.3,
which has another release of magnus.

Three other ways to tell lost:

- **Loading the gems of the last release with the new library,** and nothing
  more. It shows only what Ferro's gems import, where a project's gem may
  import something else, and it doesn't say which of several new libraries is
  at fault.
- **A list of what goes into a build,** such as the lockfiles, the pins, and
  the features, compared between two commits. It would run before a push,
  with no build. But whoever changes how the gems build would have to keep the
  list whole, and a break would get through for each thing that it lacked.
- **A table of each library's names, kept in the repository.** Each platform
  has other names, so a contributor could write only one platform's.

No library exports the Ruby that one gem calls in another. So where that Ruby
changed, the check installs the last release of each gem that accepts the
new one, loads it, and runs its `extconf.rb`. For ferro-std that is 76 gems,
which took about two minutes on one Ruby on ARM64 macOS.

The check also loads each gem that is to be released with the oldest releases
that it accepts, and runs its `extconf.rb` with them, where those aren't the
ones that it was built with. That fails where a gem calls what a library
added after the oldest release it says it runs with, and where a gem would be
released before one that it needs.

### 1.0.0

A gem's README and RDoc are all a user of the installed gem has, so for
1.0.0 nothing they need sits only outside the gem's folder, and every
link that leaves the folder is absolute. A cross-reference within the
gem's reference, RDoc's `rdoc-ref:` form, shows as text in `ri`, so its
text names its target.

## Docs sites

Each gem has a docs site of its own, which
[RDoculous](https://github.com/setdef/RDoculous) builds from the gem's
folder and its releases' tags. At the repository's root, `rdoculous build`
builds every site, and a page that lists them, in `tmp/site/`. Whoever
publishes the docs needs RDoculous and a clone with its tags, and no script
of Ferro's.

What the sites share is in the `.config/rdoculous/config.kdl` at the root.
The file of that name in a gem's folder is for what differs: the gem's name,
its tags, and for some its oldest version. A gem without one doesn't get a
site.

The exclusions leave the public API, the README, and the CHANGELOG.
`rdoc` gives a page to every text file, so without them a site has one for
each Rust source, manifest, lockfile, and license text. The design
documents are for contributors, and `lib/`'s `internal/` folders and the
`native` and `internal` signature files declare what Ruby keeps private
([`gate.md`](gate.md), "Doc comments in sig/"). RDoculous applies today's
exclusions to every release, however old.

RDoculous's list has every gem in one run of names, where the few that a
Rubyist can call are lost among those that only carry a crate for the
others. So `gem-index` gives it a template that divides them. A gem is among
those to use from Ruby when its published signatures declare a method, so
nobody keeps a list of gems, and a gem that comes to bind its crate's items
moves by itself. Two other ways to tell them apart lost:

- **The words of each gem's summary.** RDoculous gives them to the template,
  but a summary written another way would move its gem without a word.
- **A setting in each gem's file.** RDoculous has none for this, and stops at
  a setting it doesn't know.

The template reads the signatures from the folder that the build started in,
and stops the build where that isn't the root. The list's Markdown copy and
its `llms.txt` have the gems in one run, since RDoculous takes a template for
the page alone.

RDoculous is pinned in `mise.docs.toml`, which only `MISE_ENV=docs`
reads:

```sh
MISE_ENV=docs mise x -- rdoculous build
```

In `mise.toml` it would be downloaded, about 48 MB, by every CI job and
by `bin/setup` in every checkout. RDoculous's reusable workflow for GitHub
Pages, whose pin is its pin of RDoculous too, lost: a build on a
contributor's computer would need a second pin.

Some releases have no page on their gem's site. RDoculous reads a release
from the gem's folder, so it leaves out those from before the folder was
renamed, such as ferro-global_hotkey's from `gems/global-hotkey`.

`.github/workflows/docs.yml` publishes the sites to the repository's GitHub
Pages, once a day and when someone starts it. It is a workflow of its own,
so that a failure there neither turns `trunk` red nor holds a release back,
though GitHub marks `trunk`'s tip with it. A run for each release's tag lost: GitHub starts no workflow for a tag that
another workflow pushed with its token, nor for more than three tags
pushed at once, and Cutter releases dozens of gems in one run.

RDoculous excludes files and not classes, so a release whose published
signatures declare its `Native` module, or another private one, would show
it. The `oldest-version` in the settings of ferro-arboard, ferro-idna,
ferro-rfd, ferro-time, and ferro-url starts each of those sites at the
first release after the last that did.

GitHub Pages takes a site of 1 GB at most, and to it the sites are one.
Built on Linux at 5019c011 with RDoculous 0.16.0, the sites of 77 gems are
364 MB as an archive that has each hard link as a file of its own, which is
how `actions/upload-pages-artifact` packs them. The scripts that draw math
and diagrams, 6.5 MB, are there once for all of them. A minor release adds
its version's docs, 0.8 MB for a gem on average and 14 MB for ferro-time.
Where the sites would pass the limit, the shared settings take `versions
"major"` in place of `versions "minor"`, which keeps the newest release of
each major version alone.

## Licenses

A gem's code takes the license of the crate it binds, so a binding is as
reusable as the code it binds. Code that is part of no crate, such as the
tooling in `tasks/`, is `MIT`.
Documentation follows the license of the code it documents, which is
permissive everywhere, so every document is `CC-BY-4.0`.

A compiled gem has the code of its crates in it, so it has their notices too,
whether it was precompiled or compiled from source
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"License notices").

Each gem under MIT has the license twice. `LICENSES/MIT.txt` is the SPDX
text, with `<year> <copyright holders>` in it: the REUSE Specification has
each license's text there, and [its
FAQ](https://reuse.software/faq/) says never to edit one. MIT asks whoever
passes a gem on to keep its copyright notice, and that text doesn't have one.
So `LICENSE-MIT`, at the gem's root, is the license with the gem's copyright
lines: Ferro's, and that of each author whose text a file of the gem quotes
under MIT. The REUSE tool passes over a file of that name. Filling in the
years and holders in `LICENSES/MIT.txt` lost to the FAQ, and a script that
makes the file as a gem is packaged lost since an app that takes the gem from
git wouldn't get it.

## Ruby versions

When a new Ruby ships, Ferro adds it and keeps the older ones until they
reach end of life; only then does the floor rise. No gem is known to
need a feature new in Ruby 4.0, so the floor could drop later: dropping
it never breaks anyone, while raising it does.
