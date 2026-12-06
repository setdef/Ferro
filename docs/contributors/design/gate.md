<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

# The Gate

The gate is every check a commit must pass before it reaches `trunk`:
`bundle exec rake`, across every gem. CONTRIBUTING.md, "Quality gates",
says what it holds, and AGENTS.md, "Commands", says which task runs
what. This document explains how the gate is put together, for the
people who change the tooling: why some checks are built as they are,
the rules RDoc's reading of signatures imposes, how the tests that use
the desktop are kept apart, what the pre-push hook refuses, and how the
hook cuts the gate down to what a push can affect. How a checkout gets
its tools, and the run on Ruby 4.0 beside the gate, are in
[`setup.md`](setup.md).

## The checks

`Impact::CHECKS` (`tasks/impact.rb`) lists the gate's checks, and the
Rakefile's default task is built from it. Each entry also lists the
tasks that stand in for the check when the hook checks only some gems,
so a check added to the gate is either cut by gem or run whole, never
left out of a selection.

Some checks are built in ways a reader would not expect.

- **Warnings come from the output.** cargo build and cargo test print
  rustc's warnings and exit 0, and even `clippy -D warnings` lets some
  through: an unknown lint in a `[lints]` table reaches rustc as a
  command-line flag, which `-D warnings` does not cover. So
  `CargoOutput` fails a cargo step on any line that starts a warning,
  and the extension compile runs in a child rake so its output can be
  read the same way. Cargo replays a crate's warnings on a cached build,
  so a warning cannot hide behind a build that is up to date.
- **A Steep error line fails the gate.** When Steep's code raises while
  it checks a file, it logs the error, leaves the file unchecked, and
  still prints "No type error detected" and exits 0. So `SteepOutput`
  fails on any line Steep logs at `FATAL` or `ERROR`.
- **A block given to `super` is a lambda.** Steep 2.1.0 checks
  `super(...) { ... }` against the method it is in, not the superclass's,
  and then crashes while it reports the mismatch, so such a call passes
  its block as `super(&-> (x) { ... })`, which Steep checks against the
  superclass.
- **A test that hangs is named.** Minitest prints a test's name only
  once it finishes, so a native call that never returns would hang the
  run with nothing printed. Every test process loads a watchdog that
  times each test by the thread that runs it, and past the limit prints
  the late tests and every thread's backtrace and ends the process. A
  native call that holds the GVL keeps the watchdog's thread from
  running, so a guard process outside the lock kills it a little later.
- **Extensions load with `require`.** RubyGems 4.1 warns at `gem build`
  about a `require_relative` in a gem's `lib` that resolves to no file
  the gem packages, and a compiled extension is such a file, since
  RubyGems builds it at install. The packaging check fails on any
  warning, so each gem loads its extension with `require`, by its path
  under `lib`. A tooling test applies RubyGems' rule on every Ruby, so
  the gate on Ruby 4.0 fails too.
- **`package:install` is not in the gate.** Compiling every gem from its
  packaged sources takes minutes; run it after a change to a gemspec, a
  `Cargo.toml`, or an `extconf.rb`, and before a release.

## Doc comments in sig/

A gem's doc comments go on the declarations in its `sig/`, the files
Steep and RBS parity already hold to the code, so each public item's
type and contract are written in one place ([ADR 005](../adr/005.md)).
RDoc 8.1 reads `.rbs` files, and RubyGems builds an installed gem's RDoc
and ri from the files its gemspec lists, so each gemspec lists its
signature files, and the coverage check reads the same files a user's
RDoc does.

RDoc 8.1 reads a `.rbs` file differently from a Ruby file, and the rules
for `sig/` follow from what it does:

- **The comments are Markdown.** RDoc sets every comment's format to
  Markdown and runs no directives, so RDoc markup renders wrong there,
  and `:nodoc:`, `:call-seq:`, and `:method:` mean nothing. RDoc shows
  each method's RBS signature where a call sequence would go.
- **A comment documents the declaration on the next line.** RDoc reads a
  comment a blank line away as nobody's, so SPDX snippet markers stand in a separate block, a blank line from any declaration, wrapped in
  `#--` and `#++`.
- **A `private` or `public` line is ignored.** RDoc would publish every
  method after one as public, so each private method or attribute says
  so itself: `private def name: ...`.
- **Everything declared is published.** RDoc publishes the extension's
  `Native` module, which is declared so Steep can check the Ruby that
  calls it, a class that Ruby marks `:nodoc:` once a signature declares
  it, a private constant, and every interface. So their declarations go
  in `native.rbs` and `internal.rbs` (or a platform's
  `native_linux.rbs`, `internal_linux.rbs`), which no RDoc reads. A Ruby
  method marked `:nodoc:` reappears from its declaration as a public,
  undocumented method, so a method nothing outside its class calls is
  private instead.

RDoc 8.1 also lists some of what Ruby keeps private: a public `new` from
every `initialize`, and an attribute `lib/` makes private, though it
hides a `private attr_reader` in `sig/`. So a class whose `new` is
private marks its `initialize` in `lib/` with `# :nodoc:` and declares
it in `internal.rbs`, and a private attribute carries `# :nodoc:` in
`lib/` and is declared `private` in `sig/`, or in `internal.rbs` if Ruby
makes it protected, since RBS has no `protected`.

RubyGems builds an installed gem's RDoc through RDoc's documentation
hook, which never drops what `:nodoc:` marks, so a `:nodoc:` constant
gets a page in every installed gem though no caller can name it. The
hook does honor a gemspec's `--exclude`, which works per file. So each
gem defines every constant it keeps private in a file under
`lib/ferro/<name>/internal/`, and its gemspec excludes that one folder,
so no list of files has to be kept in step with `private_constant`.

`docs:placement:<name>`, `docs:visibility:<name>`, and
`docs:pages:<name>` hold each gem to these rules, the last two by
running RDoc as RubyGems does and loading the gem to compare.

### The READMEs' commands for the reference

Bundler and `gem install --no-document` build no RDoc, so each gem's
README gives one command line that builds the gem's `ri` and HTML pages
from its installed folder. Its shape is odd for reasons a reader will
want to undo:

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
  builds a reference with no documentation in it. A bare `rdoc`, or
  `exec "rdoc"`, can find that one first on `PATH`; `ruby -S rdoc` runs
  the RDoc of the Ruby that holds the gem whichever `rdoc` comes first.

The commands fail in cmd.exe, where a single-quoted string means
nothing, so the READMEs give them for bash, zsh, and PowerShell.

## The desktop tests

Ferro's gems bind the clipboard, dialogs, notifications, and global
hotkeys, and their tests drive the real thing. Run where you work, they
write your clipboard, show you notifications and file panels, and
register hotkeys for your session. So the tests that use the desktop run
apart from the rest, and only when the gate, or you, says they may.

### Which tests use the desktop

A test uses the desktop when it changes what the session's person has or
sees: the session's clipboard, a notification, a dialog or window, a
hotkey, or keys pressed. That is a matter of what each test calls, not
of its gem. A test that does these things on a display, bus, or server
the suite starts for itself does not use the desktop, and such a server
must keep off the session's display too.

Desktop tests live in each gem's `test/desktop/`. A directory marks
them, not a list or a marker in each file, so the path says what a test
file is wherever you meet it, and a new file joins its kind by where it
is written. A file that mixes the two kinds is split, the desktop half
in a class whose name says what it uses, so no two classes in a gem
share a name.

### The tasks and the variable

`FERRO_DESKTOP=1` lets a test process use the desktop. A desktop task
runs its tests only when the variable is 1 in the rake that runs it, and
a core task removes it from its test process, whatever your shell
exported. The gate sets it as its first step. So `rake test`,
`test:<name>`, and every core task open nothing wherever you run them,
and only the gate, or a task you give the variable yourself, uses your
desktop. A desktop task does not set the variable itself, because then
every `rake test:<name>` at your desk would write your clipboard.

### No desktop session

A Mac can run a process outside any login session, as a build machine's
daemon does. There is no window server there, so arboard answers every
clipboard call with `ClipboardNotSupported` and a file panel never
opens. The desktop tasks ask launchd once, on macOS only, and skip every
test in the process there, naming the reason, before its setup runs.
Desktop tests that would pass with no session, such as a hotkey
registered with nobody to press it, skip too, since what they check is
the session's. On Linux the gate starts a display, so a missing
one is a broken setup, which the tests report.

### The tripwire

A desktop test filed among the core tests would reach your desktop the
first time someone ran the core tasks. So each gem's test helper wraps
the gem's ways onto the desktop with `Desktop.guard`, and outside a
desktop process each raises `Desktop::Outside`, saying what it would
have done and where the test belongs. A block lets a guarded method run
while it answers true, which is how a stand-in the suite starts, such as
ferro-notify_rust's private dunst, opens a way again. ferro-rfd has no
guard, because its core tests call its dialog methods on purpose, where
rfd refuses them or a stand-in answers, and its desktop tests open their
panels in child processes.

## The pre-push hook

The gate runs before a push, not at each commit, so that a commit can stay one step and the work still lands checked. A commit runs only
`bundle check`. [`setup.md`](setup.md), "The hook's install", says how
git comes to run `.githooks/pre-push`.

The hook runs the gate only for a ref line that moves a branch, so a tag
push, such as `rake release:<name>:tag` makes, is not held up by it. It
runs the gate and the tests on Ruby 4.0 at once and waits for both, a
failed gate too, so nothing still runs in a checkout the next push would
move.

On Linux the gate runs as CI's first pass does, under `xvfb-run`,
through `bin/linux-env`, with `WAYLAND_DISPLAY` unset, because arboard
built with `wayland-data-control` would take a Wayland desktop before
the X display `xvfb-run` gives it, and the tests would write the
desktop's clipboard. CI's Wayland pass stays CI's. From a worktree, git
hands a hook `GIT_DIR` and its kin, so the hook unsets them once it has
found the working tree, or a test that makes a repository would write into yours.

### What it refuses

The gate tests the working tree, so the hook refuses a push, before it
sets anything up, when a branch would get a commit other than the one
checked out, when the working tree has changes, and when it has a file
git neither tracks nor ignores, which the tests and the compiler would
read though the push lacks it.

It also refuses a push when a ref it checked has moved by the time the
gate ends. git gives the hook the commit each ref points at when the
push starts, but over https it hands its remote helper the ref's name,
such as `HEAD`, and the helper resolves it again after the hook passes,
so a commit made while the gate ran would go out unchecked. That is also
why AGENTS.md says to push a commit by its full ID.

## What a push can affect

The whole gate checks every gem and takes minutes. Several contributors
push to `trunk` at once, so `trunk` often moves while the hook runs, and
the contributor rebases and runs it again. Most pushes change one gem,
or only documents, and the checks of the gems a push leaves alone repeat
what CI already ran on the commit it lands on. So the hook runs
`rake gate:affected[BASE]`, which `Impact` cuts to what the push changes.
`bundle exec rake` still runs every check.

### The base

BASE is the commit the push replaces on the remote. A push that lands
fast-forwards it, so the diff from it is exactly what the push adds, and
every file the diff leaves alone is as it was in a commit CI checked in
full. A push that creates a branch, replaces different commits on
different branches, or does not descend from BASE gets every check,
since its diff from BASE does not show all it changes.

### Why each rule is sound

`Impact` sorts each changed path, and runs every check for a path no
rule matches. Every push runs the checks no gem owns, the tooling's
tests and the checks over the whole repository among them.

- **A gem's files run that gem's checks.** No gem requires another,
  each is a Cargo workspace, and Steep checks each as a separate target, so a change inside `gems/<name>/` reaches another gem's
  checks only through a check that reads every gem, and those run on
  every push.
- **Vendored crates run every check.** Every gem carries the same
  patched magnus ([`repository.md`](repository.md), "A crate patched in
  `vendor/`"), so a change to one copy is meant for every gem's.
- **An unknown folder under `gems/` runs every check.** A new gem has no
  tasks yet, and the push that adds one changes `tasks/ferro_gems.rb`,
  which runs every check anyway.
- **A file in `tasks/` runs the checks whose code it holds.** Rake loads
  every task file into every rake, but a file's code runs in a check only
  when the check's tasks are defined there or call what it defines.
  `Impact::TASK_FILES` lists those checks for each file, and a tooling
  test derives the same list from the Rakefile, following each check's
  tasks and the constants and methods they reach by name, and fails when
  the list gives a file fewer. Matching by name finds more than a call
  graph would, which only widens a check. A file that sets up what every
  check runs in, or chooses what the gate runs, reaches every check.
- **The exception files** reach the checks that load them, and a tooling
  test finds those by the tasks that name them.
- **`Gemfile.lock` is compared gem by gem.** A changed line of one of
  Ferro's gems, as a release makes, reaches that gem's checks; one of a
  lint tool's gems listed in `Impact::TOOL_GEMS` reaches the checks that
  run the tool; anything else reaches every check, since a gem's build,
  tests, or rake can load it. A tooling test keeps `TOOL_GEMS` to gems no
  build, test, or rake loads.
- **Documents run no gem's checks.** No task, gemspec, or test reads
  `docs/`, the root's Markdown, or the skills, except the checks that
  run on every push.
- **RuboCop runs over the changed files.** Its cops judge one file at a
  time, so a file the push leaves alone keeps the verdict it had. A
  change to RuboCop's configuration runs every check.

A push that changes a gem's folder also checks the gem's option sets
("Option sets beside the gate"). A tooling test fails when a selection
of one gem misses a task of that gem's that the whole gate reaches.

### Checks that run beside the others

The hook's two runs start the checks that share nothing beside each
other instead of one after another, since one after another the
tooling's tests on both Rubies, then each gem's tests, set the time of
the whole hook:

- The tooling's tests read the tooling, not what the gems build, so they
  run in shards beside the compiles, split by test rather than by file
  so a slow file's tests spread over every shard. A class whose tests
  share a costly setup runs whole in one shard. A shard runs Minitest
  directly, not a rake, since a rake would load the Rakefile and fetch
  every crate again in each shard.
- The checks that read only what git tracks run in a separate rake.
  REUSE stays out of it, because it lists ignored files once as it
  starts, and would take an extension compiled after that for a file
  without a license.
- Each gem's core tests start in a separate rake once the gem is
  compiled, since they read only that gem.

They share nothing that could make one flaky: the tooling's tests and
the static checks only read the checkout, and each gem's core tests read
an extension nothing writes once it is compiled, and use no desktop, so
they run beside the desktop tests. Cargo's locks keep the Rust builds
and tests from racing in `target/`. A compiled gem is taken as compiled
from then on, in its rake and the rakes it starts, because rb_sys's
`rb_sys:env:default` is a task and not a file, so Rake would otherwise
configure and install the extension again, over one a test beside it has
loaded.

A rake prints a process's output when it waits for it, so a failure
would sit far above the end of the log the hook shows. So the processes
that failed are printed again as the rake ends.

### Tests under the hook's load

The hook starts the tooling's shards, every gem's compile, and every
gem's tests at once, so a test that starts processes runs on a busy
machine, and each process it starts is slower there. So such a test
starts the narrowest process it can, with `RUBYOPT=--disable-gems` where
the child runs only core Ruby; makes what it starts from once per class
and copies it; ends a wait by the clock, well under the watchdog's
limit, not after a count of sleeps; checks in the test's process what it can check there; and keeps `GC.stress` to the one call it checks.

### Tests that hold gigabytes

Some tests check a String of 2 GiB, the shortest a 32-bit length cannot
hold, or of 2 GiB less a byte. Each makes it in a child process, since
the fault it looks for ends the process. Some children hold the gem's
copies too, gigabytes each, and the hook runs several test processes at
once on two Rubies, so together they held more than a build machine has.

So a test whose child holds 1 GB or more runs inside
`TestWatchdog.exclusive_memory`, a `flock` on one file that both of the
hook's runs share, so at most one such child runs in the whole gate. A
lock on a file frees itself when its holder dies. The test's time limit
stops while it waits for the lock. The sizes stay, because a shorter
String would miss the boundary these tests exist to check, and the
String is built from zero bytes where the test allows, so calloc gives
it memory that is never written. The lock does not reach a Rust test,
which runs in a separate process.

To learn whether a Ruby's lengths are wider than 32 bits, a test asks
for `String.new(capacity: 2 ** 62)`, which raises `RangeError` where a
length is 32 bits and `NoMemoryError` where it is wider, and allocates
nothing.

### Option sets beside the gate

A gem's option sets build code its default build leaves out
([`cargo-features.md`](cargo-features.md)), so a change to the gem can
break a set while every default check passes. So `gate:affected` also
checks the option sets of each gem whose folder the push changes, with
the tasks CI's `options` job runs.

Each set builds in a separate checkout, a git worktree under
`tmp/option-sets/`, because `FERRO_OPTIONS` chooses a set as Rake loads
the Rakefile, and a set's build writes the gem's extension into the
gem's `lib`, where the gate's tests load the default build. Each uses a
separate target folder too, since Cargo writes a library to one path
whatever its features, and two builds of one gem would copy each
other's. A checkout stays between pushes, so only its first build
compiles every dependency. A set's desktop tests run after the gate's,
one set at a time, since two desktop runs at once would race for the
clipboard. A set whose signature files are the default build's skips
RBS validation and Steep, which would give the same answer.

The hook checks a set only on a system where its features change the
code (`FerroGem#option_platforms`), since elsewhere it builds what the
default build does, and leaves the others to CI.

### What the selection leaves to CI

CI runs the whole gate on every commit, on Linux, macOS, and Windows, on
every supported Ruby, with each option set and the Wayland pass. A
failure there that the push did not cause, such as a toolchain that
changed under the gate, is a red `trunk` like any other.

CI runs on `trunk` one run at a time, in one concurrency group without
`cancel-in-progress`, so a run verifies the newest commit pushed while
the run before it ran, and every commit below it. A group for each
commit would give each commit a run, but pushes arrive faster than the
runners clear them, so the queue would grow and no run would finish,
and a release tag needs a commit whose run passed. A release tag's run
has a separate group, so no push to `trunk` replaces it.

`Impact` does not sort the tooling's tests by the files each reads, so
every push runs them all.
