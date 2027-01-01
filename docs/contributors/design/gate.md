# The Gate

The gate is every check a commit on `trunk` has to pass, across every gem:
`rake gate:every_gem`, which CI runs, in parts, after the push. The pre-push
hook runs the few checks nearest what a push changes, and `bundle exec rake`
runs the same ones on your checkout ("What the hook leaves to CI"). Each check's code says what it does and
why; `tasks/impact.rb` lists them, and `.githooks/pre-push` says what the
hook runs and refuses. This document holds what spans those files: the
rules RDoc's reading of signatures sets for every gem, how the desktop
tests are kept apart, and what keeps the hook's shortcuts sound.

## The checks

The tooling has no tests, since a fault in a Rake task, the workflow, or
the hook shows when it runs. Tests of it lost: they had more lines than the
tooling, took 28 to 54 s of the hook's time on every push, and turned
`trunk` red for faults in the tests while every gem was sound
([#601](https://github.com/setdef/Ferro/issues/601)).

One trap shapes gem code rather than the tooling. Steep 2.1.0 checks
`super(...) { ... }` against the method it is in, not the superclass's,
and then crashes while it reports the mismatch, which `SteepOutput`
turns into a failed gate. So a call to `super` with a block passes the
block as a lambda, `super(&-> (x) { ... })`, which Steep checks against
the superclass.

### The checks that run on Linux alone

A CI job on Windows or macOS leaves out the checks that read only files git
tracks and the locked gems (`Impact::SAME_EVERYWHERE`). Linux runs each of
them on both Rubies, and reads there what every platform and every build
has, so another system could show only the tool itself failing on it. On
Windows they took about 44 minutes of
[run 52602548013](https://github.com/setdef/Ferro/actions/runs/52602548013).

- **Steep and RBS validation** read a gem's whole `sig/` and `lib/` on every
  system, the files of every platform among them (`Steepfile`,
  `FerroGem#sig_inputs`). They leave out only the files that the build at
  hand lacks for its option set, never another platform's, which RBS parity
  alone leaves out. The standard library's signatures come from the locked
  `rbs`, or from a gem that ships with Ruby, which differs by Ruby and not
  by system.
- **RuboCop** reads each file alone. The one setting that differs by system,
  `Layout/EndOfLine`, is off on Windows (`.rubocop.yml`).
- **RDoc coverage and `docs:placement`** parse the files of `lib/` and
  `sig/`, and don't load the gem.
- **The scans** for `untyped`, for Clippy allows, and for heap containers
  search the text of every signature or Rust file, whatever `cfg` a file is
  under.
- **rustfmt** formats the file of each `mod` declaration, whatever `cfg` the
  declaration is under.
- **REUSE and the pin check** read the headers and the lockfiles.

An option set's Steep and RBS validation run on Linux alone too, where Linux
checks the set (`OptionSetCheck`), since the files a set's build lacks follow
from the set and not from the system.

`docs:visibility` and `docs:pages` are not among these checks: they load the
gem and compare what RDoc lists with what Ruby made public or private. The
checks that compile, load, or test a gem aren't either, nor is the
packaging check, which loads one from its package.

### The documentation checks on other systems

`docs:visibility` and `docs:pages` pass over a name Ruby doesn't define, so
another system can show something new only where a gem defines there what it
defines nowhere on Linux. CI runs both for every gem on Linux, and on
Windows or macOS only for a gem that documents something for that system
alone (`Impact::DOCUMENTS`, `FerroGem#documented_alone_on?`): a signature
file that no other system's build reads, or a binding that no other system
builds. That rests on RBS parity, which runs on every system a gem builds on
and fails for a method that the signatures there don't declare, so a public
method that one system alone has is in a signature file of that system.
Running both for every gem on Windows lost, since they took about 21 minutes
of a run there.

### The documentation checks of an option set

A default build leaves undefined what only an option set's build has, such as
ferro-notify_rust's `UNUserNotificationCenter` API, so the two checks of the
default builds pass over it. An option set's check runs both where its build
reads a signature file that no earlier run does, neither a default build's on
any system nor a set's before it, in the order of Linux, macOS, and Windows
and then of the gem's sets (`FerroGem#documenting_sets_on`). Each set costs
one run at most, and a set like another, as `d_vendored` is like `d`, costs
none. The files come from `feature_sigs`, and from the signature platform of
the set's build, which `option_sig_platforms` gives, since only the built
extension can say it otherwise. Both checks in every set's check lost: most
sets document nothing that the default build doesn't.

A change to the documentation checks alone doesn't check the option sets, as a
change to the tests does (`Impact::OPTION_SET_CHECKS`): a set's check can't
run them without the set's tests. The scheduled run checks every set.

## Ruby objects on the heap

Ruby's garbage collector finds an object from the Ruby thread's stack, from
the roots it was told of, and from what a marked object holds, and not from
a block that a Rust container allocates. magnus's README puts the rule on
every gem's author: keep Ruby objects on the stack, never in a `Vec`,
`HashMap`, or `Box`. Two checks keep it, because neither sees what the other
does ([#306](https://github.com/setdef/Ferro/issues/306)).

- **Clippy refuses magnus's `BoxValue`,** the type, and `BoxValue::new`,
  through `disallowed-types` and `disallowed-methods` in the `clippy.toml`
  beside each extension crate's `Cargo.toml`. Clippy matches a path by the
  item it resolves to, so a renamed or re-imported `BoxValue` is refused
  too. `BoxValue` keeps its object alive by registering the object's
  address with the collector, so a `Vec` of them frees nothing early, and
  the source check leaves it to Clippy. Clippy refuses it because the
  registration is unsafe under Ractors on Ruby 4.0.9:
  `rb_gc_register_address` and `rb_gc_unregister_address` edit the VM-wide
  `global_object_list` with no lock (`gc.c:3444-3488` at v4.0.9), and
  ferro-kdl's Ractors that read typed structs at once corrupted it, and
  the next collection crashed in `rb_vm_mark` (`60f75689`). Ruby
  4.1.0-preview1 adds a mutex (`gc.c:4276-4320`).
- **`rake rust:on_stack:<name>` reads each gem's Rust** and fails on a
  heap container (`Vec`, `Box`, `HashMap`, and the others in
  `RubyObjectsOnHeap::CONTAINERS`) whose written-out type arguments name a
  magnus type that holds a Ruby object. Clippy has no rule for a type
  argument. The set of magnus types comes from the patched magnus the gem's
  `Cargo.toml` takes, its own copy or, for a gem that uses ferro-magnus's
  library, the copy of ferro-magnus's: every type that
  implements `ReprValue`, less the immediates, and a short list of other
  types that hold a Ruby object. A name counts only when the file imports
  it from magnus, since `Time`, `Mutex`, and `Error` are other crates' too.
  A gem whose `Cargo.lock` locks no magnus, as ferro-rb_sys's, has none of
  these types to hold.

The source check reads text, so a container whose type is inferred, such as
`let mut found = Vec::new()` and `collect::<Vec<_>>()`, passes it, as do the
other places `tasks/ruby_objects_on_heap.rb` lists. It also fails a
container that is safe, because the type holding it marks every object in
it (`DataTypeFunctions::mark`). It has no list of exceptions. No gem
needs one today.

## Doc comments in sig/

A gem's doc comments go on the declarations in its `sig/`, the files
Steep and RBS parity already hold to the code, so each public item's
type and contract are written in one place ([ADR 005](../adr/005.md)).
RDoc 8.1 reads them, and RubyGems builds an installed gem's RDoc from
the files its gemspec lists, so each gemspec lists its signature files.
RDoc reads a `.rbs` file differently from a Ruby file, and the rules for
a gem follow from what it does:

- **The comments are Markdown.** RDoc runs no directives there, so RDoc
  markup renders wrong, and `:nodoc:`, `:call-seq:`, and `:method:` mean
  nothing.
- **A comment documents the declaration on the next line.** A comment a
  blank line away is nobody's, so SPDX snippet markers stand in a separate
  block, a blank line from any declaration, wrapped in `#--` and
  `#++`. A comment that goes from ported text to Ferro's own has to end
  the snippet inside itself, where `#--` and `#++` show as text, so that
  line is `[//]: # (SPDX-SnippetEnd)`, a Markdown link definition that
  nothing uses and RDoc leaves out of HTML and `ri`.
- **A `private` or `public` line is ignored,** so each private method or
  attribute says so itself: `private def name: ...`.
- **Everything declared is published:** the extension's `Native` module,
  every interface, a private constant, and a class Ruby marks `:nodoc:`.
  Their declarations go in `native.rbs` and `internal.rbs` (or a
  platform's `native_linux.rbs`, `internal_linux.rbs`), which no RDoc
  reads. A method marked `:nodoc:` in `lib/` reappears from its
  declaration as public, so a method nothing outside its class calls is
  private instead.
- **Ruby's privacy is not RDoc's.** RDoc lists a public `new` for every
  `initialize`, and an attribute `lib/` makes private. So a class whose
  `new` is private marks its `initialize` `# :nodoc:` in `lib/` and
  declares it in `internal.rbs`, and a private attribute carries
  `# :nodoc:` in `lib/` and is declared `private` in `sig/`, or in
  `internal.rbs` if it is protected, since RBS has no `protected`.
- **Private constants live in one folder.** RubyGems' RDoc hook never
  drops what `:nodoc:` marks, but honors a gemspec's `--exclude`, which
  works per file. So each gem defines every constant it keeps private
  under `lib/ferro/<name>/internal/`, and its gemspec excludes that
  folder, with no list of files to keep in step with `private_constant`.

### The READMEs' commands for the reference

Bundler and `gem install --no-document` build no RDoc, so each gem's
README gives one command line that builds the gem's `ri` and HTML pages
from its installed folder, on every Ruby the gems support
([#374](https://github.com/setdef/Ferro/issues/374)). Its shape is odd
for reasons a reader will want to undo:

- **Ruby finds the folder and changes into it.** A shell `cd "$(gem
  contents ...)"` would have to be joined to the build with `;`, since
  Windows PowerShell 5.1 has no `&&`, and then a gem that is not found
  leaves the shell where it is, and RDoc reads every file there.
- **The code holds no quotes.** PowerShell 5.1 passes a double quote
  inside a single-quoted string to a program unescaped, and the program
  drops it, so the gem's name comes from `ARGV` and `-S rdoc` is written
  `%w[-S rdoc]`.
- **The Bundler line avoids `bundle exec`.** `bundle` is a batch file on
  Windows, so cmd.exe splits the exclude pattern at its `|`. It runs
  under `Bundler.with_unbundled_env` instead, since `rdoc` is not in the
  bundle.
- **RDoc starts as `RbConfig.ruby -S rdoc`.** macOS ships Ruby 2.6 and
  RDoc 6.1 in `/usr/bin`, which reads `.rbs` files as plain text and so
  builds a reference with no documentation in it. A bare `rdoc` can find
  that one first on `PATH`; `ruby -S rdoc` runs the RDoc of the Ruby
  that holds the gem.
- **The same line on every Ruby, after a one-time `gem install rdoc`
  on Ruby 4.0.** Ruby 4.0.10 bundles RDoc 7.0.4, which has no parser for
  `.rbs` files of its own. The rbs gem it bundles, 3.10.0, registers one
  through `lib/rdoc/discover.rb`, and that parser makes methods,
  attributes, and constants with no file, since it never calls
  `record_location`, and gives a constant's comment a module for its
  location. RDoc 7.0.4's `ri` generator then ends with `undefined method
  'relative_name' for nil` or `no implicit conversion of
  RDoc::NormalModule into String`, and `ri` finds nothing in the store
  ([#219](https://github.com/setdef/Ferro/issues/219),
  [#374](https://github.com/setdef/Ferro/issues/374)). Ruby 4.1
  bundles RDoc 8.2.0, which builds the pages. So each README's Ruby 4.0
  paragraph tells the reader to run `gem install rdoc -v ">= 8.1"`
  once, before the command, and says what a reader who skips it sees:
  the command ends with "RDoc had a problem", and `ri` answers "Nothing
  known about" the gem's classes. The failed build leaves half-written
  pages, and `ri` raises `TypeError` ("no implicit conversion of
  RDoc::NormalModule into String", in `Constant#marshal_load`) on them
  even after RDoc 8.1 has built over them, so the paragraph says to
  delete the folder the build named. The version is in double quotes
  because `>` redirects in bash, zsh, and PowerShell 5.1, and double
  quotes keep it an argument in all three. The install compiles rbs 4, so it needs a
  C compiler. It goes into Ruby's gem folder, which is what `gem install`
  is for: checked on Ruby 4.0.10 on Linux, with RDoc 8.1 there, `gem
  install` of a gem with documents succeeds. With RDoc 8.1 in another
  `GEM_HOME`, as `--user-install` makes it, `gem install` with documents
  ends with `wrong number of arguments` at
  `rdoc-8.1.0/lib/rdoc/markup/formatter.rb:46`, since the `gem` command
  has loaded RDoc 7.0.4 by then, and the paragraph says to install the
  gem with `--no-document`. Other ways lost:
  - **A command that installs RDoc itself**, with `gem install rdoc -v
    >=8.1 --conservative` into a temporary `GEM_HOME` before `rdoc`.
    It works on Ruby 4.0 and 4.1 on Linux, macOS, and Windows, and
    leaves the reader's gems alone, but it downloads RDoc and compiles
    rbs 4 on every run on Ruby 4.0, and it makes each of the 44 command
    lines, in 11 READMEs, about 160 characters longer.
  - **A patch to the plugin's parser, run inside the command or from a
    `lib/rdoc/discover.rb` in each gem.** It reaches into code private to
    RDoc and rbs and takes more than one patch, as #219 found, and RDoc
    loads a `discover.rb` in every RDoc process of whoever installs a
    Ferro gem.
  - **Handing RDoc no signature files on RDoc below 8.** The reference
    would hold no documentation, since the doc comments are in `sig/`.
  - **A dependency on `rdoc` in each gemspec.** Every install would
    compile rbs 4, for readers who never build the reference.

The commands fail in cmd.exe, where a single-quoted string means
nothing, so the READMEs give them for bash, zsh, and PowerShell.

## The desktop tests

Ferro's gems bind the clipboard, dialogs, notifications, and global
hotkeys, and their tests drive the real thing. `tasks/desktop.rb` says
how the tests that would reach your desktop are kept apart.

A test uses the desktop when it changes what the session's person has or
sees: the clipboard, a notification, a dialog or window, a hotkey, or
keys pressed. That depends on what each test calls, not on its gem. A
test that does these things on a display, bus, or server its suite
starts for itself does not use the desktop. A directory, each gem's
`test/desktop/`, marks the ones that do, rather than a list or a marker
in each file, so a file's path says what it is and a new file joins its
kind by where it is written. A file that mixes the two kinds is split, the desktop half in a class
whose name says what it uses, so no two classes in a gem share a name.

### The tasks and the variable

Only the gate sets `FERRO_DESKTOP=1`. A desktop task does not set it
itself, because then every `rake test:<name>` at your desk would write
your clipboard. On Linux the gate starts a display, so there a missing
one is a broken setup, which the tests report rather than skip.

### The tripwire

Each gem's test helper wraps the gem's ways onto the desktop with
`Desktop.guard`, so a desktop test filed among the core tests fails
instead of reaching your desktop. ferro-rfd has no guard: its core tests
call its dialog methods on purpose, where rfd refuses them or a stand-in
answers, and its desktop tests open their panels in child processes.

## The slow tests

The pre-push hook has about a minute for every check a push reaches,
and a few tests take longer than that alone: a test of the longest
String a crate takes builds Strings of gigabytes, and ferro-idna's two
such classes took 315 s and 94 s on Linux with other work
beside them. Each gem keeps such tests in its `test/slow/`, as it
keeps its desktop tests in `test/desktop/`, so a file's path says which
kind it is. `rake test`,
CI's gate jobs and macOS job, and an option set's check run them after
the gem's core tests. The hook's task, `gate:affected`, sets
`FERRO_FAST_TIER=1` before any test runs, and a
slow task then runs nothing and says why. So CI runs a gem's slow tests
on every push that reaches the gem, and the hook leaves them to it.

A test file goes in `test/slow/` when its tests take more than about ten
seconds alone. The hook runs a gem's tests beside
every compile, and in the measurements on
[#97](https://github.com/setdef/Ferro/issues/97) that load made a gem's
tests take 1.6 to 12 times as long as alone, so a file of ten seconds can
take the hook's whole minute.

On macOS the slow tests of ferro-idna, ferro-url, and ferro-form_urlencoded
don't run, since a run there can't show anything that Linux's and Windows'
don't, and they took 5.6 minutes of the macOS job in [run
52735457613](https://github.com/setdef/Ferro/actions/runs/52735457613). The
longest String of a Ruby whose lengths are 32 bits, as Ruby 4.0's are on
Windows, is the one that Ruby goes wrong on. On macOS and Linux lengths are 64
bits, and the tests pass a String of 2**31 bytes, which such a Ruby treats as
any other. ferro-url's other slow test takes url's `u32` offsets past their
end, by the same arithmetic on every system. No `cfg` for macOS is in what
these tests call, in the gems, in the crates they bind, or in the crates
below them, and the Ruby has no branch for it but the one on 32-bit lengths,
which Linux takes alike. ferro-usage_lib's slow tests do run there, since the
stack that its `test_stack.rb` fills differs by system.

The hook opts out, rather than CI opting in, so that a task that never
sets the variable runs the slow tests: a slow test can run where it
needn't, never nowhere. Other ways lost:

- **A marker in each test, or a list of slow classes.** Minitest has no
  tags, so the core task would load each file to filter its tests, and a
  list would have to follow every rename.
- **A CI job of their own.** It would repeat the setup and the compile
  that the gem's gate job has already done, as a job for each option set
  did ("Option sets in CI").
- **Shorter inputs.** A test of the longest String a crate takes proves
  what it proves only at that length.

## The fixtures' builds

The tests of each gem that holds a crate's shared library compile a
fixture against the library, as another gem's extension would be
compiled (`test/fixtures/dependent`). Each fixture is compiled from the crates
that the gem is, rb-sys, bindgen, and the crate it binds among them, which was
nearly all of the time such a gem's tests took. So Cargo builds the fixtures in
the target folder that the gem's compile built in, its `build.build-dir`, and
compiles only the fixture, while each fixture's extension goes into a target
folder of its own (`tasks/fixture_builds.rb`). For ferro-dpi, the fixture then
took 2.1 s on Linux.

Cargo takes rb-sys as built only while the variables that its build script
reads are the same, and rb_sys's Makefile sets about 250 of them. With one
different, Cargo compiled rb-sys and every crate above it again for the
fixture, and again for the next compile. So the tests get those variables as
`make` gives them, and `make` gets `RUBY` as the tests set it.

The extension is the one a build in an empty folder makes. For
ferro-bitflags and ferro-dpi, it was the same byte for byte on Linux as a build
from nothing, after a change to the fixture and to the library with the files'
times set two days back. So were the extension and the libraries of each gem.

Other ways lost:

- **A folder of the fixtures' own, for one rake.** The first gem's fixture
  compiles again everything that the gem's compile has just compiled, 32 s of
  the 67 that the hook took for ferro-tao on Linux with everything compiled.
- **A folder of their own, kept between runs.** The first run for a gem
  compiles everything twice all the same, and the folder is as large as the
  gate's.

## The pre-push hook

The hook runs before a push, not at each commit, so that a commit can
stay one step and the work still lands checked.

`bundle exec rake` runs the same task, `gate:affected`, while you work. The task
compares the checkout with a base, so it sees what you haven't committed, and
each new file that git doesn't ignore. The hook refuses a push from a checkout
with either, so for the hook the checkout is the commit you push. Two other ways
lost:

- **Every check of every gem as the default task.** Whoever ran `rake` got
  the checks that CI runs after the push, 82 minutes of them in [run
  52735457613](https://github.com/setdef/Ferro/actions/runs/52735457613)'s
  macOS job, which leaves out the ones Linux alone shows.
- **A task apart from the hook's.** What the two run would drift.

## What a push can affect

`Impact` sorts the files a push changes into the gems and checks they can
reach, so that CI's run checks what the push can affect and nothing more
("What a trunk run checks"). The hook runs fewer checks than that.

### What the hook leaves to CI

`HookChecks` says what the hook runs. It is little, because `trunk` moves
while a push is checked: a tooling change that ran every gem's checks took 8
to 10 minutes in the hook and lost the race for `trunk` again and again
([#97](https://github.com/setdef/Ferro/issues/97)). A change that breaks
something the hook didn't check turns `trunk` red in CI's run after the
push, and is reverted, which costs less than every push waiting minutes.
Other ways lost:

- **Clippy in CI alone.** It takes as long as a compile, but it catches what
  a careless change gets wrong, and each such mistake would turn `trunk`
  red.
- **A time limit in the hook, or a test of how long it takes.** Either adds
  work and removes none.
- **Every check `Impact` chooses, made faster.** Compiling and testing
  the gems a change reaches, through the gems that need them, took the
  hook 100 to 900 s, however the work was spread out.
- **A rule of `Impact` for each kind of tooling change.** A rule can
  narrow a change to the checks whose code it holds, but such a change
  still runs that check for every gem.
- **Every gem whose folder the push changes.** A push that moved
  memchr in about 20 gems' lockfiles compiled and tested each of them,
  and its hook took 261 s.
- **Every changed gem up to a limit, and none past it.** A push just past
  the limit would learn nothing about its gems before it lands, and one
  just under it would still take several gems' time.
- **The first changed gem in the gate's order.** For a push that edits
  one gem and touches others' lockfiles, it can check a gem whose only
  change is its lockfile and leave the edited gem to CI.
- **The tests on Ruby 4.0 beside the gate,** in a second checkout.
  They compiled every changed gem a second time, where
  CI's jobs on Ruby 4.0 run them after the push
  ([#597](https://github.com/setdef/Ferro/issues/597)).

### The license check and RDoc coverage

CI runs `reuse lint` and RDoc coverage over the whole repository, and the time
of each grows with the gems. In two runs in empty workspaces on Windows,
`reuse lint` took 15 and 100 s and RDoc coverage 14 and 23 s, where the hook
has a minute ([#601](https://github.com/setdef/Ferro/issues/601)). The hook
runs `reuse lint-file` on each file the push changes, on the licensed file
where a `.license` file changes, and RDoc coverage on the gem it checks. So
these pass the hook and fail in CI:

- a push that deletes a license text that a file it leaves alone is under, or
  that leaves a text in `LICENSES/` that no file is under;
- a change to `REUSE.toml` that leaves a file the push doesn't change without a
  license or a copyright notice;
- a license fault in a push with no base ("The base"), since the hook can't tell
  which files such a push changes;
- an undocumented item in a changed gem other than the one the hook checks, or
  in a gem the push doesn't change, as after an RDoc upgrade.

### The base

For the hook, BASE is the commit the push replaces on the remote. A push that
lands fast-forwards it, so the diff from it is exactly what the push adds. A
new branch replaces no commit, and neither does your checkout, so for them BASE
is the commit where the work left `origin/trunk`, as you last fetched it. A push
that does not descend from BASE, or a clone with no `origin/trunk`, gets the
repository's checks alone, and CI checks every gem of a branch other than
`trunk`.

### The gems a push doesn't change

The hook tests one gem, and that gem loads the extension of every gem it
needs, 52 for ferro-tao. With nothing changed in them, running `extconf.rb` and
`make` for each still took 25 s on Linux and 180 s on Windows. So a strict
compile records, for each gem, a digest of what its build read and of what it
left in the gem's `lib/`, and the next one passes over each gem whose record
still holds (`CompileRecord`). A gem's digest includes those of the gems it
needs, so a change to one compiles every gem above it again.

A gem passed over is what a compile from an empty folder would make:

- **The record compares bytes.** Cargo tells that a file changed by its time,
  and a changed file can have an old one. So a strict compile gives each file
  that differs from the record the time of now before Cargo reads it, and every
  file of a gem that has no record.
- **Only a strict compile writes a record,** and only once it has passed. It
  drops the old one before it starts. So neither a warning nor a failed compile
  can hide behind one.
- **A record covers what the build leaves,** so a `lib/` that another build has
  written since, as one with an option set, is compiled again.

What a build reads outside the repository and the variables in the record, such
as a system library's headers, it doesn't cover, and neither does Cargo.

CI starts from a checkout with no record, so it compiles every gem.

### Checks that run beside the others

The hook runs checks that share nothing in separate processes at once.
That is safe only while each one beside the others reads what nothing
else writes: the static checks read only the
checkout, and each gem's core tests read an extension nothing writes
once it is compiled, and use no desktop. The gem's Rust tests, Clippy, and the
other checks that read its Rust or its signatures read no extension, and Cargo
builds what they need in the target folder's `debug`, apart from the compile's
`release`, so they start with the compile and not after it. A check added beside
the others must keep to that, or it becomes flaky in a way no single run shows.

The hook runs a Steep for the one gem it checks (`SteepOutput.gem_run`),
since a Steep process spends its time loading signatures and checks little
once it has. Steep loads the signatures of every target again for each
target (Steep 2.1.0, `TypeCheckService#update_signature`), so that run has
one target, the gem's, with the gems it needs as a group of it that Steep
reads and doesn't check (`Steepfile`). With a target for each needed gem,
ferro-urlpattern, which then needed 26, took 11.4 s on macOS, against 3.6 s, and
ferro-smallvec, which needs 4, took 3.3 s against 2.6. Three other ways
lost. One Steep over every gem, as `gate:every_gem`
runs it, has each worker load every gem's target, and took 260 to 450 s
of a hook run that ran every check
([#97](https://github.com/setdef/Ferro/issues/97)). One Steep given a
`--group` for each gem has each of its workers load every one of those
gems' targets. Rake's `multitask` runs three more tasks at once than the
machine has processors (Rake 13.4.2), each a Steep that loads its gem's
signatures, and raises at the first failed task it waits for, while
others may still run.

### Tests under the hook's load

The hook starts the compile of the gem it checks
and that gem's tests at once, so a test that starts processes runs on a
busy machine. Such a test starts the narrowest process it can, with
`RUBYOPT=--disable-gems` where the child runs only core Ruby; makes what
it starts from once per class and copies it; ends a wait by the clock,
well under the watchdog's limit, not after a count of sleeps; checks in
the test's process what it can check there; and keeps `GC.stress` to the
one call it checks.

Memory bounds the number of gems tested at once. A gem's
`cargo test` builds its crates in the test profile, which the gate's
compile did not, and each Cargo starts up to a compiler for each
processor. With every gem's tests started at once, the compilers alone
held about 25 GB
([#97](https://github.com/setdef/Ferro/issues/97)). So the rakes that
run the gems' tests share slots (`Beside.slots`), one for each four
processors, from two to eight. Two other ways lost:

- **A jobserver shared by every Cargo** would bound the compilers and
  not the test processes, and rake would have to make one for each
  system, a named pipe or on Windows a semaphore.
- **`CARGO_BUILD_JOBS`** bounds one Cargo's compilers, and the number of
  Cargos would still grow with the gems.

The disk is shared as well. The compiles the hook starts write for
minutes, and a process that creates or truncates a file on the saturated
disk waits for it. In runs of the full gate on Linux, a stand-in that
wrote a log waited 28 s and then 45 s while Ruby, which had started in 2
ms, waited for it, and creating a file took up to 91 s
(setdef/Ferro#334). So a gem's test whose child writes files keeps them in
`/dev/shm`, which is memory, where a script may run there, as
`TestLinuxDialogs` does with its fake zenity and the logs.

A gem's test may ask `cargo tree` what each system builds, as
ferro-arboard's `TestLockfile` does, and it asks offline, though the
gem's compile downloaded only the crates this machine builds. So rake
runs `cargo fetch` on the gem's lockfile before its core tests
(`package:fetch:<gem>`), where no test's time is running. That one fetch
covers the workspaces of the gems it needs, since its lockfile locks
every registry crate theirs do. Fetching
in each of those workspaces too lost: ferro-arboard's 27 fetches took 3 s
on macOS with every crate downloaded, and longer where the gems' tests
wait for each other's lock, against 0.15 s for one.

### Option sets beside the gate

A gem's option sets build code its default build leaves out
([`cargo-features.md`](cargo-features.md)), so a change to the gem can
break a set while every default check passes. The hook checks a set
beside the gate when the push changes a file only that set's build has,
on a system where the set changes the code (`OptionSetCheck`), and leaves
the rest to CI.

## What a trunk run checks

A CI run on `trunk`, for a push or a dispatch, cuts its work by `Impact`'s
rules: a gem's checks, its option sets, its precompiled builds, and its
tests under Wayland run when what changed can affect them, and everything
runs for each gem when what changed is shared
([#324](https://github.com/setdef/Ferro/issues/324)). It checks the commit
that Cutter's `prepare` job gives, which in a run that releases has the new
versions and dated CHANGELOGs, so what changed includes each gem the run
releases.
A gem's native code reaches another gem's at run time only where it uses
that gem's copy of a crate, as ferro-rb_sys's uses ferro-std's `std`
([`repository.md`](repository.md), "Which crates, in which gem"), and
each gem whose copy a gem uses is among the gems it needs
(`FerroGem#needs`). `Impact` sorts each file into one gem's or
everyone's, with a gem that loads another checked when the other's
code changes, and not its tests or documents (`Impact::OWN_FILES`), so
a run for a push that changes one gem holds no runner for the others.

Any other run checks every gem. The build cop's trials are such runs: it
tries a commit on a branch below `bisect/`, and counts a job as passed only
when the job ran there, so a trial can't leave out the gem whose check
failed on `trunk`.

### Each gem's base

The hook diffs from one commit, the one the push replaces, which CI has
already run on. A run cannot do the same: the run before it may have
left a gem out, so its commit need not be one on which that gem's
checks ran. So each gem has a base of its own, the newest commit on which
a run checked that gem in full and passed, and the run diffs each gem
from its own (`Impact.since`). A run that left the gem out is never its
base, so each gem is always compared with a commit on which its checks
ran. A change to what every gem shares checks each gem whose base
is older than the change, and a gem checked since then is not checked
for it again.

A check that one diff runs for every gem, as a change to
`tasks/test.rake` runs the tests, runs for every gem in that run, but
the run records only the gems it checked in full. So until each gem's
next full check, every run repeats that check for every gem. The
scheduled run ends it within a day; a record of each check of each gem
would end it sooner, at the cost of a second kind of record.

CI does work for a gem that the gate does not, and `Impact` holds two
rules for it. A change to a file of `tasks/` that only the precompiled
builds load (`Impact::PRECOMPILED`) runs no check of the gate's, so in
the hook it runs none, but in CI it builds every gem's precompiled gems.
And a change that runs a gem's tests or signature checks for every gem
checks every gem's option sets (`Impact::OPTION_SET_CHECKS`), since a
set's check runs those for its gem.

`Impact` compares `ci.yml` job by job, as it compares `Gemfile` gem by
gem. The hook runs the gate through rake, not through `ci.yml`, and reads
only the gate job's step that installs the Linux packages. So a change to
a job that runs none of the gate's checks, and that no job running them
needs, gets the checks every push runs and that job's work in CI
(`Impact::CI_JOBS`): a change to the options job checks every gem's
option sets in CI, and one to the precompiled job builds every gem's
precompiled gems. A change to the gate job, to `choose_gems`, which
chooses what every job checks, to `prepare`, which gives the commit they
check, or to anything outside the jobs runs every check in CI, and so does
a change to a script in `.github/scripts/`, which only those jobs run, or
to a task only those jobs run
(`Impact#ci_reason`). In the hook such a change gets only the checks every
push runs, since a run of every check there would read none of what
changed. Those tasks have a file of their own, `tasks/ci.rake`, because
`Impact` sorts a file of `tasks/` whole: to compare `tasks/gate.rake` task
by task, as it compares `ci.yml` job by job, it would need a model of what
each piece of Ruby in the file reaches. A change to the step that installs the
Linux packages, which `bin/linux-env` brings for the hook, runs every
check in both. A change to the release or package job runs in CI only for
the gems the run checks for other reasons, so a fault it causes for one
gem's files shows at that gem's next check or at the scheduled run.

### The records

A run on `trunk` that passes records the gems it checked: the package
job, which starts only once every gate, options, and precompiled job
passed, keeps
an artifact named `checked` and the hex of a bitmap, with a bit for each
of those gems at its record number (`FerroGem#record_number`). `checked
5` records the gems numbered 0 and 2. The next run's `choose_gems` job lists
the repository's 300 newest artifacts in three requests to GitHub's API, and
`tasks/checked_runs.rb` takes, for each gem, the record of a run on
`trunk` whose commit is the newest the run builds on. GitHub's listing
gives each artifact's run, branch, and commit, and its order follows
when each artifact was made, not the commits, so the script takes the
newest commit by the order `git rev-list` prints. That commit is the one
GitHub started the run for, and the commit the run checked builds on it, so
a diff from it misses nothing. A run leaves at most eight artifacts: this
record, the gems of each of the five platforms, the release's files, and
the one that Cutter's `prepare` job leaves its release job. So the 300
reach back at least 37 runs.

A gem with no record among those artifacts gets every check: one whose
records expired, are older than the 300 newest artifacts, or belong only
to runs that failed. So does every gem when the first request fails, with
a warning, since a failed request is GitHub's outage, not a fault of
`trunk`, and checking a gem in full is always sound.

The records are artifacts because the alternatives each cost more:

- **A commit status for each gem** needs `statuses: write`, and finding
  a gem's base would take one request for each commit back to it.
- **A ref that CI moves for each gem** needs `contents: write` in every
  run, and a run that writes to the repository.
- **The Actions cache** keeps one entry for each step that saves one, and
  GitHub evicts entries once a repository's caches pass its size limit,
  which Ferro's build caches already reach.
- **One artifact for each gem** takes one upload step for each gem, since
  an upload step keeps one artifact.

A name that holds every gem a run checked lets the listing answer which
gems each of the newest runs checked.

GitHub takes an artifact name of at most 256 characters, so the name
can't list the gems' short names: the names of the gems a full run checks
pass that limit
([run 52037646362](https://github.com/setdef/Ferro/actions/runs/52037646362)).
A bitmap holds four gems in each character. A gem's bit is at a number
of its own, not at its place in `FERRO_GEMS`, whose dependency order
moves as gems are added, and a number is never given to a second gem,
since a kept record would read as checking it. Other ways to shorten the
name lost:

- **The gems not checked, when that list is shorter.** With 92 gems, a
  run that checks about half of them passes the limit either way.
- **No record when the name is too long.** It is sound, but most runs
  would record nothing as gems are added.
- **Several artifacts.** Each takes an upload step, and their number
  grows with the gems.
- **The list inside the artifact's file.** Reading it takes a download
  for each run, where the listing costs no request beyond the one.

### The scheduled run

Once a day a run checks every gem on `trunk`'s tip, whatever changed. A
change from outside any commit, such as a runner image GitHub moves or a
Ruby patch setup-ruby picks, reaches gems no push changes, and that run
turns `trunk` red for it. It renews every gem's record too, so no
gem's base is older than the last scheduled run that passed. It has a
concurrency group of its own, since a push to `trunk` would cancel a
run waiting in `trunk`'s group, and a day of steady pushes would leave
every gem unchecked in full.

Such a fault in a gem no push changes shows at the next scheduled run, or
at a run that releases the gem. A red scheduled run is a person's to act
on, since the build cop judges `trunk` by the runs of pushes and
dispatches.
A run for each push that checked every gem would have shown it sooner,
at a cost in slots and build-minutes on every push
([#323](https://github.com/setdef/Ferro/issues/323)).

A run that is not on `trunk`, such as a pull request's, records nothing.

## Option sets in CI

The option sets are checked in `options`, which runs `rake
gate:option_sets[BASES,PART]` on Linux and Windows, or in the macOS job
("The macOS job"): the `OptionSetCheck` of
each set whose `option_platforms` lists that system, and no other check.
The job checks the sets of each gem the run checks, and of every gem when
what changed reaches a check a set's own check runs for its gem, its
tests or its signature checks (`Impact#option_set_gems`).

A job runs its sets one after another (`OptionSetCheck.run_all`), so no
set's tests run while anything else in the job compiles or tests. A
set's tests, its signature checks, and then its desktop tests run in
turn, in one rake. A set that fails does not stop the others, so one run
reports every failed set.

The hook, which runs a set beside the gate, starts a second rake for the set's
desktop tests, after the gate's own.

The sets of one gem share a checkout and a target folder in a job, so the
gems that gem needs compile for its first set alone, and Cargo compiles
again only the crates whose features a set changes. For ferro-usage_lib,
which needs 18 gems, a later set compiled 6 crates in place of 134 to 139,
and took 86 s in place of 128 on a Linux machine. A checkout for each set
lost for that reason: a job then compiled every needed gem once for each
set, and the hook alone, which checks sets at once, gives each its own.

A set's checks load what a build from nothing makes. In sets of
ferro-usage_lib built after another in the shared checkout, the extension,
the library, and the record of its features were the same byte for byte on
Linux and macOS as in a build from nothing. On Windows two to four bytes of
the extension and of the library differed, at the places where two builds
from nothing differ too. One trap
remains. Cargo names a gem's library file without its features, and counts a
build it made before as fresh though another set's has replaced the file
since. So no set builds twice in one checkout: a job deletes a gem's
checkout before the gem's first set (`OptionSetCheck.run_all`).

### The systems that check an option set

A set is checked on Linux, and on another system only where its build has
something that no other run reaches there: a crate that the default build
lacks, or Rust that takes a path of that system's. The default build runs on
every system, with its linker, its loader, and all the code a set leaves as it
is, and Clippy compiles the gem's Rust with each set on every system, but for
the sets that add none (`unlinted_sets`). What each set compiles comes from `cargo tree` for
each target, and the paths from a search of the crates' source and the gem's
for a `cfg` that names a system.

- **ferro-time's `large-dates`** runs on all three. time converts the longer
  years to the system's clock, whose range is shorter on Windows, and asks the
  system for their offsets, with `localtime_r` on macOS and Linux and with
  Windows' own functions there.
- **ferro-usage_lib's `validation`** runs on all three. It alone brings crates
  that the default build lacks, among them `stacker`, which asks each system
  for the stack left, and `psm`, whose code is assembly for each, and it links
  ferro-libc's library.
- **ferro-usage_lib's other five** run on Linux alone. Cargo compiles the same
  crates for them, with the same features, as for the default build or fewer,
  but for usage-lib and the gem's three. `no-default-features`, `cli-help`,
  `markdown`, and `manpage` only take renderers out, and what usage-lib puts in
  their place answers a constant text (`src/parse.rs:4721-4729`).
  `unstable_choices_env` adds to usage-lib a read of a variable with
  `std::env::var` (`src/spec/choices.rs:301-325`), as the default build reads
  an argument's (`src/parse.rs:4108`).
- **ferro-kdl's `v1`** runs on all three. It brings kdl 4.7.1 and the crates
  below it, and links two libraries that the default build doesn't,
  ferro-memchr's and ferro-once_cell's, which only macOS's linker records
  (`gems/kdl/test/test_linking.rb`). **`v1-fallback`** brings no crate beyond
  `v1`'s, and neither kdl nor the gem has code for one system, so it runs on
  Linux alone.
- **The sets of ferro-arboard, ferro-notify_rust, and ferro-rfd** choose a
  backend that one system has, and run there. ferro-notify_rust's
  `d_vendored-only` runs nowhere. Its Rust is `d-only`'s, since each `cfg` that
  names `d_vendored` takes `d` in its place, but for its line in `FEATURES`, and
  it links the libdbus that
  `d_vendored` builds, so those two sets check all it has.

A crate's release, or a change to a gem, that gives a set a path of one
system's puts that system in the set's `option_platforms`. Checking each set on
every system lost: on macOS the six sets that run elsewhere took 20 of the 82
minutes of [run
52735457613](https://github.com/setdef/Ferro/actions/runs/52735457613).

### The parts of the option sets

Each system's sets are dealt among its jobs, three on Linux and two on
Windows: each job takes every COUNT-th set from the
INDEX-th (`OptionSetCheck.part`, the `part` of each matrix entry), so
that one gem's sets, which take about as long as each other, go to
different jobs. In [run
52735457613](https://github.com/setdef/Ferro/actions/runs/52735457613), which
checked every set, a set took up to 7.3 minutes on Linux, and the longest took
about 11 on Windows, where a gem's first set in a job compiles the gems it
needs. Added up by those times, the longest job takes at most 24 minutes on
Linux, for six of 16 sets, and 18 on Windows, for two of four, under the 26.5
minutes a part has ("Parts of the gate"). With two jobs on Linux, one would
take about 30. A system whose sets pass 26.5 takes one more part. The hook
takes no part: it checks the sets whose files a push changes, beside the gate.

Five other layouts lost. Three failed on GitHub's runners:

- **A job for each set** repeated the checkout, packages, and toolchains
  once per set, and the number of jobs in a run grew with each set a gem
  offered, while GitHub runs only so many of an organization's jobs at
  once.
- **The sets beside the gate inside each gate job** made that job take
  about twice as long: Windows Ruby 4.0's "Run the gate" step took 2244
  to 2708 seconds against 1122, passed its 45-minute limit, and a kdl
  test under the load passed the test watchdog's limit
  (setdef/Ferro#332).
- **One job for each system that built and tested as many sets at once
  as the runner has processors** made tests that take under a second
  pass the watchdog's 60 seconds on Windows, three times in three runs
  (setdef/Ferro#333, setdef/Ferro#335).

So the sets never go back into a gate job, to a job for each set, or to
sets that run together. Two more lost for making room:

- **One checkout for the sets of every gem in a job.** ferro-notify_rust
  needs ferro-time, and a set of ferro-time builds the same library file
  with other features, so ferro-notify_rust's sets could load it.
- **A longer limit** would leave the job's time growing with each set a
  gem offers, toward any limit, where parts divide it.

The jobs keep no cache of the sets' builds: each gem has a target folder
of its own, so a cache would hold the same dependencies once per gem.

## Parts of the gate

Each gate job on Linux and Windows takes one part of the gate. In
`ci.yml`'s matrix, `part` is a job's index and `parts` how many jobs a
system takes on one Ruby: four on Linux and ten on Windows. macOS takes
no parts ("The macOS job"). `rake
gate:since[BASES,PART]` runs one part when it has a `PART`
(`INDEX/COUNT`), and the whole gate when it has none.

Every job of a run that checks every gem has to finish within its limits
on a runner 1.7 times slower than usual
([#490](https://github.com/setdef/Ferro/issues/490)): in two runs on
`trunk` in a row, the phases of the Windows Ruby 4.0 job took 1.4 to 1.7
times as long as in a run before them (c1c97b8d against d082a03e,
[run 49119822813](https://github.com/setdef/Ferro/actions/runs/49119822813)). So a part's
share of the gate takes under 26.5 minutes, 45 divided by 1.7, at the
usual speed, and the steps after it leave the job's 60 minutes the same
room.

The figures come from a run that checked 39 gems, 24 of which only hold a
crate for other gems' extensions, as ferro-memchr does, at e8d010ab
([52412046521](https://github.com/setdef/Ferro/actions/runs/52412046521),
attempt 2), with four parts on Linux and ten on Windows. Its gate step
took 4.9 to 11.4 minutes in a Linux part and 5.9 to 16.0 in a Windows one.
A gem that only holds a library took far less than one that binds a
crate's items, so the figures count the two kinds apart
(`FerroGem#library_only?`).

A part's minutes add up from four figures for each system:

| Minutes | Linux | Windows |
| - | - | - |
| What a part does once, whichever gems it takes | 1.0 | 2.0 |
| Compiling and packaging each gem of the part, and each gem those need | 0.05 | 0.12 |
| The other checks of each gem that only holds a library | 0.25 | 1.0 |
| The other checks of each other gem, or the repository's | 2.5 | 4.5 |

They come from the timestamps in the run's logs:

- **A gem that only holds a library, where a part compiles it,** took on
  average about 1 s of Cargo's time on Linux and 3 s on Windows, and as
  much again of rake's. Its packaging check took about 1 s on Linux; the
  Windows logs don't show that check's time alone.
- **A gem that only holds a library** took, after its compile, 4 to 19 s on
  Linux, but for the first of a part, whose tests compile what the fixtures
  share. On Windows its tests took 14 s on average, and its other checks
  about 38 s.
- **Each other gem** took 4 to 189 s after its compile on Linux, and on
  Windows its tests took 3 to 136 s.

A gem whose crate this system's Ferro gems don't use, as ferro-objc2's is on
Linux and Windows
([`repository.md`](repository.md), "A crate that only some systems use"),
counts as any other gem that only holds a library. Only its compile is
missing there, 2 s of a library's time on Linux and 6 s of about a minute on
Windows by the list above, and its tests still build a fixture. A figure of
its own would save a part less than a run's times vary by.

The figure for the other gems, and for what a part does once, are large
enough that the sum reaches the minutes of every part on both Rubies. The
parts of the run that took longest have the least to spare, so a run
whose parts take longer than these sums calls for new figures.

A gem that needs many others costs each part that takes it a compile of
each, which the figures count. By these figures, four parts on Linux and
ten on Windows have room for 80 gems: 61 that only hold a library, the 37
added needing 8 gems each, and 19 others, the 4 added needing 60 each. For
a gem added past the room, whichever kind it is, a system
takes one more part: one more index in `part` that its excludes leave, and
its `parts` one higher. A gem that comes to bind its crate's items counts
as the other kind from then on.

`GatePart` deals the work out as `OptionSetCheck.part` deals out option
sets, every COUNT-th unit from the INDEX-th, over the repository's
checks as one unit, then each gem that binds a crate's items, and then
each that only holds a library, both in the order of `FERRO_GEMS`. So
part 0 has the repository's checks, no part gets more of the longer gems
than its share, and adding a library leaves every other kind of gem in
its part. `Impact#tasks_for` turns a part into
tasks: each check's per-gem task for each gem of the part that the check
runs for, which is every gem of the part where the check runs whole and
a full impact runs every check, and the tasks that read the whole
repository once, in part 0. The parts of one impact, over every gem, run
what `Impact#tasks` runs and no task twice, so a new gem joins a part by its
place in `FERRO_GEMS`, and `ci.yml` doesn't need a list of gems. After the
gate, each Linux part runs its share of the Wayland pass ("The Wayland
pass").

A part runs each check's per-gem form, as the hook does for a selection,
and for Steep in every run, where `gate:every_gem` runs one RBS
validation and one Steep for every gem. So a part loads the core
signatures once for each gem. The one validation of every gem's
signatures runs as well where the change can reach it, in a part, and in
the hook where the push changes a gem's signatures (`Impact::TOGETHER`).

The compiles and the packaging checks are the exceptions, since each
reaches the gems a gem needs. A part compiles its gems, and the gems they
need, together, those that don't need each other at once, as the hook does. One packaging check covers a part's gems at the part's end,
and each gem's smoke script still sees only the gems its gemspec
declares, so a gem that leaves one out fails whichever gems are checked
with it. The check resolves each package's lockfile offline, so rake first
fetches the crates that the part's gems, and the gems they need, lock, and
no other gem's. A compile, a test run, and a packaging check for each gem alone
each did the work of every gem it needs again: in [run
52193220076](https://github.com/setdef/Ferro/actions/runs/52193220076),
one Windows part ran `extconf.rb` 62 times for 25 extensions, one Linux
part 141 times for 30, and the packaging checks took about a minute of a
Linux part and 8 minutes of the macOS job. The time a gem adds to a run would
grow with the number of gems it needs. The macOS job does the same
(`run_checks`, `tasks/ci.rake`).

Each part also repeats the job's setup, and compiles the gems its gems
need, such as ferro-std, ferro-rb_sys, ferro-bytes, and ferro-magnus,
which every part of a system compiles again. A run holds 29 gate jobs
and 5 options jobs, more than the 20 jobs at once that GitHub runs for
the organization ([#338](https://github.com/setdef/Ferro/issues/338)),
so some wait for others to end. A run that checks one gem holds every
part too, and the parts without that gem end after their setup.

Each part keeps a separate cache of Cargo's output, since it compiles
the gems it takes ("The Actions caches"). The matrix gives every system
ten indexes and excludes those past its count. GitHub adds the keys of
an include entry with only an `os` to each of that system's jobs, which
gives each its `parts` (actions/runner, `MatrixBuilder.cs`).

Five other layouts lost:

- **A longer limit** than 45 minutes. It would leave the step's time
  growing with every gem and check added, toward any limit.
- **Ruby 4.0 running only the checks whose result can differ by Ruby
  version.** That turns off a check on Ruby 4.0, where the gate runs
  every check on each Ruby it supports.
- **A job for each gem.** It multiplies the setup of each job, the
  checkout, the toolchains, and the bundle, as a job for each option
  set did.
- **Parts counted from the gems a run checks,** in a matrix the
  `choose_gems` job writes. A run that checks one gem would hold one job
  for each system and Ruby, where it holds 29. But each run's jobs, their
  names, and their caches would follow from code in that job, with none
  of them in `ci.yml`, and a cache for each count of parts.
- **Each gem weighed by its time,** beyond its kind. A gem's time doesn't
  follow from the size of its files: ferro-time has the most test code,
  about 19,000 lines, and its tests took 55 s on Linux, while ferro-idna's
  3,600 lines took 163 s. Times that earlier runs recorded would need a
  record of each gem kept and read back, as each gem's base is.
- **Fewer checks for a gem that only holds a library.** On macOS
  its tests show what no other system does: the library's install name, and
  the extension's search path and `-bind_at_load`. And one such gem can't
  stand for the others, though they differ in little but their names, since
  its lockfile, features, and paths make the names its dependents import.

A list of gem names in `ci.yml` also lost: a gem added to `FERRO_GEMS`
would fall out of every part until someone added it there.

## The Wayland pass

The gate's tests run on an X11 display on Linux, and each Linux part then
runs tests again on a Wayland compositor. The pass takes the gems whose
tests the run runs and that can reach a display server
(`FerroGem#display`): ferro-arboard, ferro-global_hotkey,
ferro-notify_rust, ferro-rfd, ferro-tao, and ferro-x11rb.

For any other gem, the pass would repeat the gate's result. What the pass
changes for a test is `DISPLAY`, `WAYLAND_DISPLAY`, `XDG_RUNTIME_DIR`, and
ferro-arboard's build. A search of the source of every crate each gem
locks, and of the gems' own code and tests, found `DISPLAY` and
`WAYLAND_DISPLAY` read only in those six gems and the crates they lock,
or by the C libraries that ferro-tao links, GTK and GDK. ferro-x11rb is
among them for x11rb-protocol, which reads `DISPLAY` when x11rb connects
with no display named. Of the gems left
out, only ferro-dirs reads `XDG_RUNTIME_DIR`, and its tests set or unset
that variable themselves (`gems/dirs/test/test_xdg.rb`).

A gem is left out only when its `FerroGem` has `display: false`, so a gem
nobody has looked at takes the pass. A gem left out that comes to name a
display server's variable or link such a library, itself or through a
crate it locks, loses its `display: false`. Other ways lost:

- **A list of the gems that take the pass.** A gem added to `FERRO_GEMS`
  and not to the list would never take it, and nothing would say so.
- **The search alone, with no `display`.** A crate that reaches a display
  in a way the search doesn't know would leave its gem out with nobody
  having looked at it.
- **The gems with tests in `test/desktop/`.** A gem's core tests reach a
  display server too, one that the suite starts, as ferro-global_hotkey's
  do.

## The macOS job

GitHub runs at most 5 of the organization's jobs on macOS at once, for
every setdef repository's runs
([#338](https://github.com/setdef/Ferro/issues/338)). So a run of any
of Ferro's workflows holds one macOS runner at most: the gate matrix's
`macos-latest` entry, a job of its own on Ruby 4.1
([#490](https://github.com/setdef/Ferro/issues/490)). It runs only what
a check on Linux or Windows can't show, `rake gate:macos[BASES]`, and
then builds the arm64-darwin precompiled gems:

- **For each gem the run checks,** the checks whose result can differ by
  system: the strict compile, the tests with the desktop tests, and with the
  slow tests of a gem whose slow tests can show something there ("The slow
  tests"), RBS parity, Clippy, and the packaging check
  (`MacosChecks::SYSTEM`).
- **`docs:visibility` and `docs:pages`,** for each gem that documents
  something for macOS alone, as ferro-notify_rust does ("The documentation
  checks on other systems").
- **The option sets that can show something on macOS** ("The systems that
  check an option set").

A gem that macOS doesn't build (`FerroGem#built_on?`), as ferro-rustix, takes
none of these checks there, and a run that reaches no other gem holds no Mac.
Nothing of it compiles on macOS, so the strict compile and Clippy have nothing
of it to read. Its tests and RBS parity take the paths they take on Windows,
which doesn't build it either: its tests of what `extconf.rb` and its Ruby do
on macOS pass `host_os` in, and its sharing test builds a dependent without
the crate. The packaging check builds, unpacks, and loads the package without
running `extconf.rb`, and loads no extension, as on Windows.

Code shows something only on macOS where it takes a path there that it
takes nowhere else. Eight bound crates, and `std`, have code under a
macOS cfg: arboard, dirs, global-hotkey, libc, notify-rust, rfd, tao,
and time. A ninth, objc2, is built on macOS alone
([`repository.md`](repository.md), "A crate that only some systems use"). Each gem that holds or uses a shared library gives it a macOS
install name or search path in a build script, and the tests of each gem
that holds one build a dependent against it. And every extension meets the system's linker and
loader. The checks that read only what git tracks never run here ("The
checks that run on Linux alone").
Steep alone took 30 of the 95 minutes the three macOS Ruby 4.1 parts
spent in the gate in run
[51859414205](https://github.com/setdef/Ferro/actions/runs/51859414205).

The gate runs on Ruby 4.0 too on Linux and Windows, and the
arm64-darwin build compiles and loads its gems' extensions with Ruby 4.0
as well as 4.1, so the job runs on 4.1 alone, the Ruby `mise.toml` pins,
which that build runs on.

The `choose_gems` job tells whether the run calls for any of it
(`MacosChecks#any?`, its `macos` output). When it doesn't, and the run
doesn't build an arm64-darwin gem, the job runs on Linux with every gate
step skipped, so the run doesn't start a Mac or wait
in a queue for one. That is how setdef/Fledge's `ci.yml` runs a leg its plan
calls for nothing on (setdef/Fledge#307, requirement 17). The job still
starts, since Cutter releases nothing from a run with a skipped job.

One job takes a run's every check only macOS can show, so a gem added
lengthens it. In [run
52735457613](https://github.com/setdef/Ferro/actions/runs/52735457613), which
checked every gem there, that step took 82.3 minutes: 11 to compile and
package the gems, 9.8 for the other checks of the 52 that only hold a library,
22.5 for those of the 17 others, and 39 for ten option sets. Without the slow
tests and the six sets that a run on macOS shows nothing with, those times add
up to 56 minutes, or 96 on a runner 1.7 times slower. So count 0.35 minutes
for each library, 1.2 for each other gem, and 19 for the four sets. With 80
gems, 61 of them libraries, that is 63 minutes, or 107 on the slower runner,
within the step's limit of 110. The job's 180 leaves the arm64-darwin build 70
("The precompiled builds"). For a gem
or set that takes the slower run past the step's limit, the limit
rises, or the job's work is cut, since a second macOS job is what the rule
forbids.

Other layouts lost:

- **Parts on macOS, as on Linux and Windows.** A run held 8 macOS jobs,
  more than the 5 GitHub runs at once. In runs
  [51853201728](https://github.com/setdef/Ferro/actions/runs/51853201728)
  and 51859414205, three of them waited for a runner until their
  60-minute limit and ended canceled with no step run.
- **The packaging check of a gem that macOS doesn't build.** The job
  would hold a Mac, and compile the gems that gem needs, to load a package
  with no extension, which Windows loads already.
- **The whole gate on macOS in one job.** Ruby 4.1's gate alone took 95
  minutes in parts, most of it on checks whose result can't differ by
  system.
- **Both Rubies on macOS.** It doubles the job for a difference Linux
  and Windows already show.
- **Only the test classes that reach a macOS path,** as #338 suggests.
  A library gem's tests took 15 to 38 s on macOS, of which
  its Ruby tests took under a second, so a choice of classes would save
  little.
- **The checks beside each other in the job, as the hook runs them.**
  Tests slowed by work beside them passed the watchdog's limit on CI's
  runners (#333, #335).

## The precompiled builds

CI builds, for each platform, the precompiled gems of each gem whose
`FerroGem` lists the platform ([`repository.md`](repository.md),
"Precompiled gems"). The macOS
job builds arm64-darwin's after its checks, since a run holds one macOS
runner ("The macOS job"), and the precompiled job builds each other
platform's in a job of its own, so no Linux or Windows part shares its 60
minutes with a build. A change that each of those gems' builds reads, such
as one to ferro-std, builds all of them on every platform, so each build
has room for all of them on a runner 1.7 times slower.

In runs 52193220076 and 52202502606, which built 27 and 28 gems, a gem
that only holds a library and any other gem took, in minutes on average:

| Platform | Each library | Each other gem |
| - | - | - |
| x86_64-linux-gnu | 0.25 | 1.0 |
| aarch64-linux-gnu | 0.16 | 0.6 |
| x64-mingw-ucrt | 0.56 | 1.6 |
| aarch64-mingw-ucrt | 0.64 | 1.65 |
| arm64-darwin | 0.33 | 0.97 |

The aarch64-mingw-ucrt figures are those of the slower run, and
arm64-darwin's are from the first alone, since the second's macOS job
never got a runner.

A gem with no extension on a platform counts there as a library all the
same. Its build there only packs, installs, and loads it, so the platform has
more room than these figures give it.

The figures don't include the check of each gem with the releases people have
([`repository.md`](repository.md), "The version of a gem that only holds a
library"), which came after those runs. On ARM64 macOS it took under a second
for most gems, once their last releases were downloaded, 20 s for a gem that
it also loaded with 23 older ones, and about two minutes for ferro-std where
Ruby that other gems call had changed.

With a few minutes of each job's setup, the gems with precompiled gems, at
1.7 times those figures, have to fit within its job's room: the
precompiled job's limit, 120 minutes on Windows and 60 on Linux, or what
the macOS job's 180 minutes leave after its checks' 110. A gem added
past the room raises the limit.

## The Actions caches

GitHub keeps 10 GB of caches for a repository, deletes the least
recently used entry past that, and deletes an entry a week after its last
use. A cache whose key changes (a new lockfile, a new runner image)
leaves its old entry beside the new one for that week, so the budget is
the caches a run writes plus a second copy of the ones a lockfile change
replaces, under 10 GB. A cache evicted for want of room is a miss in the
next run, so a budget that is exceeded makes the caches that remain
unreliable too.

| Cache | Holds | Key | Entries | Size each |
| - | - | - | - | - |
| `v0-rust` (Swatinem/rust-cache) | Cargo's dependencies in the gate's shared target folder | operating system, Ruby, the part of the gate, lockfiles | 29 | 85 to 86 MB |
| `precompiled-cargo` | Cargo's output of each Ruby for one platform, which every gem shares | platform, Rust, host Ruby, the list of Rubies, lockfiles, `tasks/platform_gem.rb` | 2 | 420 to 460 MB |
| `precompiled-rubies` | The Rubies built from source for one platform | platform, container image, the list of Rubies | 3 | 105 to 155 MB |
| `setup-ruby-bundler-cache`, `bundle` | The bundle | operating system, Ruby, `Gemfile.lock` | 5 | 15 to 25 MB |

The `options` jobs keep no cache of the sets' builds ("Option sets in
CI"), so none is in the table. Together the caches are about 4.0 GB,
each row at the largest size it gives. A lockfile change replaces the
first two rows and the bundles, about 3.5 GB, so a run that changes one
brings the total to about 7.5 GB. A cache
or a platform added comes out of what is left.

A cache stays when a hit shortens its job by more than it costs the job
to restore and save it, and by enough for its size. A hit's saving is the
sum of the times Cargo prints when each build finishes in a job's log,
compared with the same job's miss, or the time of the step that makes
what the cache holds. The caches that were left out saved too little:

- **mise's, the `jdx/mise-action` default.** It held 140 to 150 MB on
  Linux and 540 to 670 MB on Windows, once for each system and Ruby. On
  Windows x64 a hit restored in 22 s what a miss installed in 21 s, and
  saved in 14 s more; on Linux a hit took 3 s and a miss 6 s to install and
  4 s to save; on ARM64 Windows a hit saved about 48 s. Each `mise-action`
  step sets `cache: false`.
- **The Rubies of the Windows builds.** RubyInstaller's archives unpack in
  about 6 s, and the cache step that restores them took 5 to 11 s. The
  other platforms' Rubies take 80 to 250 s to build from source, so
  they stay.
- **Cargo's output on the Linux glibc builds and on arm64-darwin.** A hit
  saved 70 to 150 s of Cargo's time on aarch64 glibc, and 110 to 220 s of
  the build on arm64-darwin, against 205 to 240 s on aarch64 Windows, for
  caches of the same size. The x86_64 glibc build has had no hit, and a
  miss costs it 207 to 254 s of Cargo's time. Only the platforms whose
  builds the matrices mark with `cargo_cache` keep one, since a cache for
  the rest would not fit the budget.

The runner image is in no Cargo cache's key
([`repository.md`](repository.md), "Precompiled gems"): in the key of a
Linux build it left a second 470 MB copy behind each time GitHub updated
the image, for a build that runs in a pinned container.

## The README's CI badge

GitHub's workflow badge shows the newest finished run on `trunk`, counts
a canceled run as failing, and has no setting to skip one. A run waiting
behind the one in progress is canceled when a newer push arrives
(`ci.yml`, the comment above `concurrency`), so the newest finished run
is often a canceled one and the badge reads "failing" while no run
fails. shields.io's GitHub Actions badge copies GitHub's. So the
README's badge is badgen.net's checks badge for `trunk`'s tip, which
counts a canceled check run as passing (`pages/api/github.ts` in
badgen/badgen.net). It reads "pending" while the tip's run builds, and
"failing" only when a check failed. Its label reads "checks" unless the
URL says `?label=CI`, which the README's does.

The badge reads one check run, the job named `CI`, which runs once every
job that checks or builds has ended, unless someone canceled the run. The
job fails when one of them failed, and passes otherwise. Badgen's badge for
every check run of a commit would serve the README worse in two ways:

- **It reads the first 30 check runs alone.** Badgen asks GitHub for one
  page of them, at GitHub's default size of 30, and a run that checks
  every gem makes more ("Parts of the gate"). With a name, Badgen asks
  GitHub for the check runs of that name alone
  (`/github/checks/:owner/:repo/:ref/:check_name+`).
- **It reads the release too,** and a release that GitHub interrupts says
  nothing of what the commit does.

The `CI` job passes when GitHub canceled another job, such as one that
never got a runner. With no job that failed, GitHub ends the run as
canceled, and the build cop runs its jobs again. A `CI` job that failed for
the canceled one would make it a failed run, and the build cop would look
for a commit that broke the `CI` job. For the same reason, each step that
may hang has a limit below its job's: GitHub counts a step past its limit
as failed, and a job past its limit as canceled.

Cutter's release job starts after the `CI` job, as after every other.
