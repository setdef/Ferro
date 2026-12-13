<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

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
duplicate the standard library or a popular gem, such as `serde_json`.
Two technical limits decide what can be split between gems.

1. **A Rust value cannot enter another gem's Rust API.** magnus checks
   every wrapped object against the type record of the gem that wrapped
   it, so handing one gem's wrapped object to another gem's method
   raises `TypeError` ([ADR 003](../adr/003.md)). Plain Ruby values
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

A crate whose own API names another crate's types has that crate's gem
as a dependency, since a Rust caller of the crate always has the other
crate. urlpattern's API takes and answers url's `Url` and `ParseError`, so
ferro-urlpattern depends on ferro-url in its gemspec, takes a
`Ferro::Url::Url` through its public interface, and answers
`Ferro::Url::ParseError`. The two native layers still share nothing, since
a wrapped value never crosses ([ADR 003](../adr/003.md)): a `Url` crosses
as its text, which url parses back exactly. The gem locks url at the
version ferro-url binds, and a test fails when the two locks differ, so
that the text means one thing on both sides.

The dependent's README installs both gems from the dependent's own
release tag, since a tag's tree holds the dependency at the version the
release was made with, and Cutter writes only a gem's own tag into the
lines that hold it ("Releasing through Cutter"). A line that named the
dependency's own tag would stay where it was as the dependency releases,
and could install a ferro-url that the dependent's lock of url doesn't
match. Cutter's settings declare both lines under the dependent's
package, and a test fails when the README names two tags.

The tooling follows the dependency: a `FerroGem` names the gems it
`needs`, a change to a needed gem checks the gems that need it, the needed
gem compiles first, RBS and Steep read its signatures with the gem's own,
which name its types, and the packaging check builds the two together
([`gate.md`](gate.md), "What a push can affect"). A gem takes a dependency
only for this reason: where two crates merely work together, each gem
takes the other's value as a plain Ruby value.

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
because an installed source gem compiles from its packaged files alone,
so `workspace = true` inheritance and a root lockfile would not ship.

For the same reason, whatever several gems share in their build, each
carries a copy of: the patched magnus, which the repository holds once
("A crate patched in `vendor/`"), the changes to `extconf.rb`, the code
that reads offered features. A reader who sees the same copy in
every gem will want one shared file, and none can exist.

### Exact crate versions

Each gem's `Cargo.toml` requires the crate it binds as `=x.y.z`. Cargo
reads a bare `x.y.z` as `^x.y.z`, which admits every later compatible
release, and a gem's API mirrors one release of its crate. Moving to
another is a deliberate change that reads that release's source. The
lockfile holds the version only while the build passes `--locked`, so
without the `=`, a `cargo update`, or an install that replaces
`--locked` (`RB_SYS_EXTRA_CARGO_ARGS`, in each gem's README), would
bind a release nobody has read.

### A crate patched in `vendor/`

A gem that needs a change a crate has not released takes the crate,
patched, from its `vendor/` folder, with `[patch.crates-io]` or as a
path dependency. The repository holds each such crate once, as a git
submodule of the crate's repository at its release tag,
`vendor/<submodule>`, with Ferro's change beside it as
`vendor/<submodule>.patch`, so the change reads as one diff against the
release. `vendor/patched_crates.rb` writes the patched crate into the
`vendor/` folder of each gem that takes it, which git ignores and the
gemspec lists: magnus into every gem's `vendor/magnus_<gem>`, and
time-macros, a folder of time's repository, into ferro-time's
`vendor/time_macros_time`. Its comments say how, and why each folder
is named for its gem.

Cargo reads a path package only from a folder, and an installed source
gem compiles from its packaged files alone. So whatever builds a gem in
a checkout writes the folder before Cargo runs, and every package
includes it:

- The Rakefile writes each gem's folders as it loads, since rb_sys's
  extension task asks Cargo for each gem's metadata then. That covers
  the gate and every rake, the pre-push hook's worktree for Ruby 4.0 and
  each option set's worktree among them; a linked worktree reads the
  submodule's commit from the main checkout, so it doesn't fetch it.
- Bundler checks a git source out, with its submodules when the Gemfile
  line says `submodules: true`, and builds the extension in that
  checkout, so each gem's `extconf.rb` writes the gem's folders first.
  Without `submodules: true`, `extconf.rb` stops and says the line needs
  it. Bundler's copy of a git source in `vendor/cache` keeps the
  submodule's files but no git folder, and Bundler installs from it
  without git, so there the writer applies the patch to a copy of those
  files in Ruby.
- `gem install` of a source gem, and `gem pristine`, unpack the package,
  which includes the folders, and `extconf.rb` writes nothing there,
  since an installed gem has no checkout around it.
- Each gemspec lists the patched crate's `Cargo.toml` whether or not the
  folder exists, so `gem build` fails where nothing wrote it. The tasks
  that build a gem in a worktree of another commit, the precompiled
  build's and `Release#push!`, write the folders there first, and CI's
  job that builds the source gems runs the writer before `gem build`.
- A precompiled gem builds from the source gem.

A gem's build runs the writer, so it is `MIT-0`, whatever license the
gem has, where the rest of the tooling is `AGPL-3.0-or-later`. In a
patch, the crate's lines keep the crate's license, and Ferro's lines are
under the crate's license or `MIT-0`, so the crate's maintainers can
take the change; `REUSE.toml` records both.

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

Ruby 4.1 types the C API's lengths as `rb_len_t`, which RubyInstaller's
builds make 64 bits wide where `long` is 32. The fix has two halves in
every gem: the patched magnus passes and reads lengths as `rb_len_t`,
and `extconf.rb` keeps RbConfig's case-only duplicate keys out of the
Makefile, so bindgen binds `rb_len_t` at its true width. Each half's
comments explain it. They go together: with only the Makefile fixed,
magnus does not compile, and with only magnus fixed, a gem passes Ruby
32-bit lengths where it reads 64. Both go when magnus and rb-sys release
the fix.

### Long paths on Windows

Each gem's `extconf.rb` moves the build to a short folder when its
target folder is long, as its comment explains, because rb-sys's MinGW
archiver fails on long paths. Each gem holds a copy of the change,
since an installed gem holds only the gem's files.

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
Windows the Ruby 4.1 the build runs on is built from source as well,
from the files Fledge builds its Windows runtimes' Ruby from
([`setup.md`](setup.md), "Ruby 4.1 on Windows").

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
Ruby, the list of other Rubies, every gem's lockfile, and, on x64
Windows, the runner image, since bindgen reads libclang from the LLVM it
ships. ARM64 Windows' libclang is the one mise installs, so a runner
image is no input to it, and a key that held it would leave a second
copy of the cache behind each time GitHub updates the image. There is no
fallback key, since the nearest cache would hold the output of other
dependencies. A tag's run asks for the same key as
the trunk run of its commit, so it builds from that cache, except on x64
Windows once GitHub has updated the runner image since: that tag's run
finds no cache and compiles every dependency. A platform with no cache
compiles every dependency in every run.

A gem has precompiled gems when `ci.yml`'s `choose_gems` job lists it;
nothing else declares it, since every gem's `FerroGem` already holds what
the build reads. The gate, `bundle exec rake`, builds none, so CI's run
on `trunk` builds each gem's that what changed can affect, and the
scheduled run every gem's ([`gate.md`](gate.md), "What a trunk run
checks"). A fault only a precompiled build shows then turns `trunk` red
and holds back the release of that run, where a release made from a pushed
tag would stop at the tag and use its version up.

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
CHANGELOG lists something new. A check that holds a release back, such as
a failed job, leaves its entries under Unreleased for the next passing
run, and makes no tag, so no version is used up.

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
gem's entries in its `Cargo.lock` and in the root `Gemfile.lock`, and
each line of the README that holds the release's tag or gem file.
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
reusable as the code it binds. Code that is part of no crate follows
RatatuiRuby's split: shared code apps link at runtime would be
`LGPL-3.0-or-later`, so an app could use it without taking on copyleft,
and Ferro has none; tooling apps never link is `AGPL-3.0-or-later`.
Documentation follows the license of the code it documents, which is
why a gem's documents are `CC-BY-4.0` and the rest `CC-BY-SA-4.0`.

## Ruby versions

When a new Ruby ships, Ferro adds it and keeps the older ones until they
reach end of life; only then does the floor rise. No gem is known to
need a feature new in Ruby 4.0, so the floor could drop later: dropping
it never breaks anyone, while raising it does.
