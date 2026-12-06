<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

# The Gate

The gate is every check a commit must pass before it reaches `trunk`:
`bundle exec rake`, across every gem. CONTRIBUTING.md, "Quality gates",
says what it holds and that it allows no error and no warning, and
AGENTS.md, "Commands", says which task runs what. This document explains
how the gate is put together, for the people who change the tooling: how
its checks are listed, how the tests that use the desktop are kept apart
from the rest, what the pre-push hook runs and refuses, and how the hook
cuts the gate down to what a push can affect. How a checkout gets the
tools the gate runs on, and the run on Ruby 4.0 beside it, are in
[`setup.md`](setup.md).

## The checks

`Impact::CHECKS` (`tasks/impact.rb`) lists the gate's checks in the order
they run, and the Rakefile's default task is built from its keys, after
`test:allow_desktop` ("The desktop tests"). Each check's entry also lists
the tasks that stand in for it when the hook checks only some gems, so a
check added to the gate is either cut by gem or run whole, never left out
of a selection ("What a push can affect"). `gate:<name>` runs one gem's
checks while you work, and runs the desktop tests too.

Some checks need a word on why they are built the way they are.

- **Warnings come from the output.** cargo build and cargo test print
  rustc's warnings and exit 0, and even `clippy -D warnings` lets some
  through: an unknown lint in a `[lints]` table reaches rustc as a
  command-line flag, and the `unknown_lints` lint ignores `-D warnings`,
  so a misspelled lint name can print `warning[E0602]` in a passing
  gate. `CargoOutput` (`tasks/cargo_output.rb`) runs each cargo step and
  fails on any line that starts a warning. The extension compile runs in a
  child rake, `compile:strict`, so that its output can be read the same
  way. Cargo replays a crate's warnings on a cached build, so a warning
  cannot hide behind a build that is up to date. CI's Rust setup sets
  `CARGO_TERM_COLOR=always`, which starts a warning with a color code
  instead of `warning`, so `CargoOutput` strips terminal styles before it
  matches.
- **A Steep error line fails the gate.** When Steep's code raises while it
  checks a file, it logs the error at the `FATAL` level, leaves that file
  unchecked, and still prints "No type error detected" and exits 0, so a
  gate that read only the exit status passed with the file unchecked.
  Steep also logs at the `ERROR` level, with the same exit, a comparison
  it cannot decide (a class method whose body Steep cannot show to
  return `instance`), and the lines of a crash's backtrace.
  `SteepOutput` (`tasks/steep_output.rb`) runs each Steep step and fails on
  any line Steep's logger writes at `FATAL` or `ERROR`, as `CargoOutput`
  does for warnings.
- **A block given to `super` is a lambda.** Steep 2.1.0 checks
  `super(...) { ... }` against the method it is in, not the superclass's,
  so a subclass whose `initialize` takes an argument fails on
  `super() { ... }` with a missing argument, and Steep then crashes while
  it reports that. `super(&-> (x) { ... })` is checked against the
  superclass, so such a call passes its block as a lambda.
- **A test that hangs is named.** A clipboard call that never returns
  would hang the run with nothing printed, since Minitest prints a test's
  name only once it finishes. Every test process loads
  `tasks/test_watchdog.rb`, which gives each test `FERRO_TEST_TIMEOUT`
  seconds (60 by default), timed by the thread that runs it, so tests
  that run in parallel are each timed. Past the limit it prints the name
  of every test that has run that long, with its thread's backtrace, then
  the other threads' backtraces, and ends the process. It counts
  Minitest's idle workers instead of listing them, and prints each late
  test's name again last, since the hook can show only the last 60 lines
  of a failed run on Ruby 4.0, which the workers' backtraces would fill.
  A native call that holds the
  GVL keeps the watchdog's thread from running, so a guard process, which
  needs no lock in the test process, kills it a little later, naming the
  test.
- **The tooling's tests fetch every platform's crates.** The packaging
  check's tests resolve fixture crates with `cargo metadata --offline`,
  which needs every platform's dependencies in Cargo's cache, and a
  compile downloads only the host's. So `test:tooling` depends on
  `package:fetch`.
- **Extensions load with `require`.** RubyGems 4.1.0.beta2, which Ruby
  4.1.0-preview1 ships, warns at `gem build` about each `require_relative`
  in a gem's `lib` that resolves to no file the gem packages
  (`Gem::SpecificationPolicy#validate_extension_require_relative`,
  `lib/rubygems/specification_policy.rb:499-523`), and the packaging check
  fails on any warning. A compiled extension is such a file: RubyGems
  builds it at install, and copies it into the gem's `lib` only until
  RubyGems 4.2. So each gem loads its extension with `require`, by its
  path under `lib`, which finds it in either place. RubyGems joins the
  path to the file's folder without resolving `..`, so it also warns about
  a `require_relative "../x"` of a file the gem does package; load such a
  file by its path under `lib` too. `test/tasks/test_extension_require.rb`
  applies RubyGems' rule on every Ruby, so the gate on Ruby 4.0 fails
  where a gem breaks it.
- **The packaging check builds the option set the gate was given.** The
  check exists to prove the gem a user installs, so under `FERRO_OPTIONS`
  it builds the package as an installer who chose those features would.
  A gem the check compiles again from its package (one with test hooks)
  gets the set's arguments on its `extconf.rb`, as
  `gem install ferro-x -- ...` gives them, so the smoke script, which
  reads `FERRO_OPTIONS` for the features it expects, finds that build. A
  gem whose repository build the check copies already has the set, since
  the compile task builds it.
- **`package:install` is not in the gate.** It installs every gem into an
  empty `GEM_HOME`, compiling each extension from its packaged sources,
  which takes minutes. Run it after a change to a gemspec, a
  `Cargo.toml`, or an `extconf.rb`, and before a release (AGENTS.md).

## Doc comments in sig/

A gem's doc comments go on the declarations in its `sig/`, the files
Steep and RBS parity already hold to the code, so each public item is
written in one place for its type and its contract. RDoc 8.1 reads `.rbs`
files (`lib/rdoc/parser/rbs.rb`), and RubyGems builds an installed gem's
RDoc and ri from its `require_paths` and `extra_rdoc_files`, so each
gemspec lists its signature files there. The repository's RDoc task, and
so the coverage check, reads the same files, so the gate counts what a
user's RDoc shows. RDoc before 8.0, such as RDoc 7.0.4, which Ruby
4.0.10 bundles, reads the doc comments in `.rbs` files but builds no page
for a module declared only there, and publishes a `new` for a private
`initialize`; Ferro builds nothing for it.

RDoc 8.1 reads a `.rbs` file differently from a Ruby file, and the rules
for `sig/` follow from what it does. We checked each of these by
rendering samples with RDoc 8.1.0:

- **The comments are Markdown.** The parser sets every comment's format
  to Markdown and runs no directives. RDoc markup there renders wrong:
  `[name]` lists run together, `===` prints as text, and a `#--` line
  becomes a heading over the text it was meant to hide. So doc comments
  in `sig/` are Markdown: backticks for code, `###` headings, `name` then
  `:   description` for a list of parameters, `[text](url)` for a link.
  `:nodoc:`, `:call-seq:`, and `:method:` mean nothing there; RDoc shows
  each method's RBS signature where a call sequence would go.
- **RDoc reads a comment as the documentation of the declaration on the
  next line.** It reads a comment a blank line away as nobody's, so SPDX
  snippet markers stand in a block of their own, a blank line from any
  declaration, wrapped in `#--` and `#++` as in Ruby.
- **A `private` or `public` line is ignored.** RDoc would publish every
  method after one as public, and undocumented, so each private method
  or attribute says so itself: `private def name: ...`.
- **Everything declared is published.** The extension's `Native` module
  is declared so Steep can check the Ruby that calls it, and
  `private_constant` in Ruby does not hide it from RDoc. So its
  declarations live in files named `native.rbs`, or `native_linux.rbs`
  for one platform's part, which no RDoc reads. RDoc also publishes a
  class or module that Ruby marks `:nodoc:` once a signature declares it,
  since declaring it clears the mark (`RDoc::CodeObject#record_location`),
  a private constant only the extension defines, such as a gem's
  `PLATFORM`, and every interface, as a module. So the declarations of
  each class, module, or constant that Ruby marks `:nodoc:` or makes
  private, and of each interface, live in `internal.rbs`, or
  `internal_linux.rbs`, beside them. A Ruby method marked `:nodoc:`
  reappears from its declaration as a public, undocumented method, so a
  method nothing outside its class calls is private in Ruby and in `sig/`
  instead. A `:nodoc:` constant is hidden from the repository's RDoc, but
  not from the pages RubyGems writes (below). A `Data` class's `self.new`
  has a comment of its own, since Ruby's `Data.define` gives RDoc nothing
  to read there.

`docs:placement:<name>` (`tasks/doc_placement.rb`) keeps a gem to these
rules. It fails on a comment directly above a `def`, `class`, `module`,
constant, attribute, or alias in the gem's `lib/`, where RDoc would read
it as a second copy of the documentation, and on an RDoc directive
there. It also fails on a `private` or `public` line in the gem's `sig/`,
and on a `Native` module outside a native or internal file. A comment
inside a body, which says why the code is as it is, and a trailing
`# :nodoc:` pass.

RDoc 8.1 also lists some of what Ruby keeps private, and a reader who
calls it gets `NoMethodError`. It publishes a public `new` from every
`initialize` it reads, in `lib/` or in `sig/`, marked `private` or not,
and it lists an attribute that `lib/` makes private or protected
(`private attr_reader :name`) as public, while it hides a
`private attr_reader` in `sig/`. So a class whose `new` is private marks
its `def initialize` in `lib/` with a trailing `# :nodoc:` and declares it
in `internal.rbs`, and a private or protected attribute carries
`# :nodoc:` in `lib/` and is declared `private` in `sig/`, or in
`internal.rbs` if Ruby makes it protected, since RBS has no `protected`.
`docs:visibility:<name>` (`tasks/doc_visibility.rb`) checks the result.
It runs RDoc over the files the gemspec lists, with its `rdoc_options`,
as RubyGems does at install, loads the gem in a child process, and fails
on each method or attribute RDoc lists that Ruby makes private or
protected. A method Ruby does not define where the check runs is one
platform's API, and passes.

Every gem is held to this: RDoc reads its signatures, `docs:placement`
checks it, and its gemspec lists its signature files
(`test/tasks/test_gemspec_docs.rb`).

RubyGems builds an installed gem's RDoc and ri with RDoc's documentation
hook, which parses the gem's files and writes a page for every class and
module it read. It never calls `RDoc::Store#complete`, the step that
drops what `:nodoc:` marks, which a plain `rdoc` run calls
(`lib/rdoc/rubygems_hook.rb`, `generate`; `lib/rdoc/rdoc.rb`). So
`:nodoc:` hides a constant from the repository's RDoc and the coverage
check, and from nothing `gem install` writes: the pages appear for each
private constant, though a caller cannot name it. What the hook does
honor is a gemspec `rdoc_options` entry `--exclude`, which works per
file. So each gem defines every constant it keeps private in a separate
file under `lib/ferro/<name>/internal/`, reopening its public parent
there where the constant is nested, and its gemspec excludes that one
folder, `\Alib/ferro/<name>/internal/`, so that no list of files has to
be kept in step with `private_constant`. The declarations of each such
constant are in `internal.rbs`, which the gemspec leaves out of
`extra_rdoc_files`. `docs:pages:<name>` (`tasks/doc_pages.rb`) checks the
result. It runs the hook over the gem's gemspec, as RubyGems does at
install, renders the pages, loads the gem in a child process, and fails
on each page whose constant Ruby makes private. A page for a constant
Ruby does not define where the check runs is one platform's API, and
passes.

### The READMEs' commands for the reference

Bundler builds no RDoc for a gem it installs, and neither does `gem
install --no-document`, so each gem's README gives the commands that
build the pages for `ri` and the HTML from the gem's folder, one for a
gem `gem install` installed and one for Bundler's. Ruby finds the folder
and changes into it, so one line runs the same in bash, zsh, and Windows
PowerShell 5.1, and stops with an error when the gem is not installed:

```sh
ruby -e 'Dir.chdir(Gem::Specification.find_by_name(ARGV.shift).gem_dir); exec RbConfig.ruby, *%w[-S rdoc], *ARGV' ferro-<name> --ri ...
```

The first argument names the gem and the rest are RDoc's. When the gem
is not installed, `find_by_name` raises `Gem::MissingSpecError`, the
command ends with an error, and RDoc never starts. A `cd` into the gem's
folder, as `cd "$(gem contents ferro-<name> --show-install-dir)"; ruby
-S rdoc ...`, would have to be joined to the build with `;`, because
Windows PowerShell 5.1 has no `&&`, and then a gem that is not found
leaves an empty name for `cd`, the shell stays where it is, and RDoc
reads every file of the current folder (35,604 from a home folder).
Ruby's `-e`
needs no joiner, and the one command line is what each shell passes
through.

The Bundler line is `ruby -rbundler/setup -e '...'` with the build wrapped
in `Bundler.with_unbundled_env { exec ... }`. With Bundler set up,
`find_by_name` sees only the gems Bundler resolved, so a gem that is not
in the bundle raises. (A gem from a git or path source was not tried.)
Without the wrapper the RDoc stub fails, since `rdoc` is not in the
bundle (`can't find executable rdoc for gem rdoc`); the wrapper restores
the environment from before Bundler, and `exec` then runs the Ruby's own
RDoc. The line avoids `bundle exec`: `bundle` is a batch file on Windows,
so cmd.exe reads its arguments, and splits the exclude pattern at its
`|`, which failed in PowerShell 5.1 with `'internal)[' is not recognized
as an internal or external command`.

The code has no `"` or `'`: PowerShell 5.1 passes a double quote inside
a single-quoted string to a program without escaping it, and the program
drops it, so the command takes the gem's name from `ARGV` and writes the
words `-S rdoc` as `%w[-S rdoc]`. The one argument that needs quotes, the
exclude pattern, is quoted, which every shell handles. A
single-quoted string means nothing to cmd.exe, where the commands fail,
so they are for bash, zsh, and PowerShell,
as the READMEs say. PowerShell 7 was not tried. In PowerShell a bare `ri`
is an alias of `Remove-Item`.

`ruby -S` also keeps the RDoc that comes with macOS out. macOS has Ruby
2.6 and RDoc 6.1.2.1 in `/usr/bin`, and a shell whose `PATH` has
`/usr/bin` ahead of the Ruby that holds the gem runs that `rdoc` for a
bare `rdoc`. RDoc 6.1 has no parser for `.rbs`: its `Simple` parser
registers for every name (`lib/rdoc/parser/simple.rb:10`,
`parse_files_matching(//)`), and
`RDoc::Parser.can_parse_by_name` keeps it for a file with no modeline
(`lib/rdoc/parser.rb:120-136`), so RDoc 6.1 reads each signature file as
plain text while its Ruby parser reads `lib/`. The reference it builds
lists every class `lib/` defines and none of the documentation, which is
all in `sig/`: on macOS 27.2.1, for ferro-global_hotkey, RDoc 6.1.2.1
reported 404 items, all undocumented, and RDoc 8.1.0 reported 411, all
documented, from the same command. `ruby -S rdoc` runs the first `rdoc`
on `PATH` as a script of the `ruby` that runs it (`ruby.c`, the `-S`
search in `process_options`, lines 2478-2491 at v4.1.0-preview1), and
`/usr/bin/rdoc`, like the `rdoc` RubyGems writes for any Ruby's RDoc
gem, is a RubyGems stub that loads `rdoc` through
`Gem.activate_bin_path`, which activates the RDoc gem of the running
Ruby. So the command runs that Ruby's RDoc whichever `rdoc` comes first
on `PATH`, provided it starts RDoc as `RbConfig.ruby -S rdoc`. With
`/usr/bin` first, `ruby -S rdoc --version` printed 8.1.0 where `rdoc
--version` printed 6.1.2.1, and so did `ruby -e 'exec "rdoc", "--version"'`,
which is why the commands do not `exec "rdoc"`.

A check of the RDoc version in the project's tasks would protect only
the project's builds, and sending macOS readers to the pages `gem
install` builds would leave Bundler's users with none, so the READMEs
give `ruby -S` on every system and say in a sentence what macOS's
`rdoc` builds.

## The desktop tests

Ferro's gems bind the clipboard, dialogs, notifications, and global
hotkeys, and their tests drive the real thing. Run where you work, they
write your clipboard, show you notifications and file panels, and
register hotkeys for your session. So the tests that use the desktop run
apart from the rest, and only when the gate, or you, says they may.

### Which tests use the desktop

A test uses the desktop when it changes what the session's person has or
sees: it writes or opens the session's clipboard, shows a notification, a
dialog, or a window, registers a hotkey with the session, or presses keys
in it. That is a matter of what each test calls, not of its gem. A test
that does these things on a display, bus, or server the suite starts for
itself, such as the private Xvfb of ferro-global_hotkey's Linux tests,
does not use the desktop. Nor does a test that makes an app or a window
that never shows, as ferro-rfd's AppKit parent tests do. A server the
suite starts must keep off the session's display too: ferro-notify_rust's
Linux tests start dunst on a private bus and give it a private Xvfb to
draw on, since on the session's display it would show its notifications
to the person there.

Desktop tests live in each gem's `test/desktop/`. A file that mixes the
two kinds is split, and its desktop half goes to a file of the same name
under `test/desktop/`, in a class whose name says what it uses
(`TestClipboardError` beside `TestError`), so no two classes in a gem
share a name. A directory marks them, not a list in `tasks/ferro_gems.rb`
or a marker in each file: the path says what a test file is wherever you
meet it, in a diff or a backtrace, and a new file joins its kind by where
it is written, with nothing else to update.

### The tasks and the variable

`tasks/test.rake` finds each gem's desktop tests by their folder. For each
gem, `test:core:<name>` runs its Rust tests and its Ruby tests outside
`test/desktop/`, `test:desktop:<name>` runs the ones inside, and
`test:<name>` runs both; `test:core`, `test:desktop`, and `test` do the
same across every gem, and `test:core` includes the tooling's tests.

`FERRO_DESKTOP=1` lets a test process use the desktop. A desktop task runs
its tests only when the variable is 1 in the rake that runs it, and
otherwise runs nothing and says how to run them. A core task removes the
variable from its test process, whatever your shell exported. The gate's
first step, `test:allow_desktop`, sets it, in the default task, in each
`gate:<name>`, and in `gate:affected`. So `rake test`, `test:<name>`, and
every core task open nothing wherever you run them, and only the gate, or
a task you give the variable yourself, uses your desktop.

A desktop task does not set the variable in the process it runs, because
then every `rake test:<name>` at your desk would write your clipboard.
CI's Wayland pass runs `rake test:ruby`, not the gate, so it sets the
variable in its step.

### No desktop session

A Mac can run a process outside any login session, as a build machine's
daemon does: `launchctl managername` prints `System` there, not `Aqua`.
There is no window server, so arboard answers every clipboard call with
`ClipboardNotSupported`, and a file panel never opens.
`Desktop.session_unavailable_reason` (`tasks/desktop.rb`) asks launchd
once, on macOS only. The desktop tasks load
`Desktop.skip_each_test_without_a_session`, which makes every test in the
process skip there, naming the session, before its setup runs, so a
teardown that needs what setup made does not run either.

Some desktop tests would pass with no session: global-hotkey registers its
hotkeys with nobody to press them, and mac-notification-sys reports an
undelivered notification as dismissed after two seconds. They skip too,
since what they check is the session's.

Off macOS the probe finds nothing missing. On Linux the gate brings its
own display under `xvfb-run`, and a missing one is a broken setup, which
the tests report. Windows has no such probe.

### The tripwire

A desktop test filed among the core tests would reach your desktop the
first time someone ran the core tasks. So each gem's test helper calls
`Desktop.guard` on the gem's ways onto the desktop (`Clipboard.new` in
ferro-arboard, `GlobalHotKeyManager.new` in ferro-global_hotkey, and
showing a notification in ferro-notify_rust), and outside a desktop
process each raises `Desktop::Outside`, saying what it would have done
and where the test belongs. Given a block, the guard lets the method run
while the block answers true, which is how a stand-in the suite starts
opens a way again: ferro-notify_rust's Linux tests show notifications
once the process talks to the suite's dunst. The guard wraps the method
in the test process alone: it is never installed in a desktop process,
and it does not reach a child process a test starts. ferro-rfd has no
guard, because its core tests call its dialog methods on purpose, where
rfd refuses them or a stand-in zenity answers, and its desktop tests
open their panels in children. Each guarded gem has a test that checks,
by the method's owner, that its helper guards what it should, without
calling it.

## The pre-push hook

The gate runs before a push, not at each commit, so that a commit can be
small and the work still lands checked (AGENTS.md, "Committing"). A
commit runs only `bundle check`, through pre-commit
(`.pre-commit-config.yaml`). `.githooks/pre-push` runs the gate on the
commit you push, and [`setup.md`](setup.md), "The hook's install", says
how git comes to run it.

### What it runs, and for which pushes

The hook reads the ref lines git hands it, and runs the gate only for a
line whose remote side is a branch, `refs/heads/...`, and that does not
delete it. A tag push runs nothing, so `rake release:<name>:tag`, which
pushes only a tag, is not held up by the gate. A push that moves no branch
sets nothing up either.

Once the push passes the hook's refusals, the hook sets the checkout up
with `tasks/setup.rb --gate` ([`setup.md`](setup.md)), writing what setup
prints to `tmp/pre-push-setup.log` and showing its last 40 lines if it
fails. Then it runs `rake gate:affected[BASE]` through `mise x --`, so the
tools are `mise.toml`'s whether or not mise is activated, and at the same
time the tests on Ruby 4.0 ([`setup.md`](setup.md), "Ruby 4.0 beside the
gate"). It waits for both, a failed gate too, so that nothing still runs
in a checkout the next push would move, and exits with the gate's status,
or else the other run's.

Setup also fetches the repository's release tags, which the tooling's
tests read, and the hook sets `FERRO_PRE_PUSH=1` so that the test that
needs them fails where it would skip with none ([`setup.md`](setup.md),
"The tags").

- **On Linux** the gate runs as CI's first pass runs it, under
  `xvfb-run --auto-servernum`, through `bin/linux-env`, which brings CI's
  packages where the machine lacks them ([`setup.md`](setup.md)). The hook
  unsets `WAYLAND_DISPLAY`, because arboard built with
  `wayland-data-control` (a `FERRO_OPTIONS` set; the default build ignores
  the variable) takes a Wayland desktop before the X display `xvfb-run`
  gives it, and the tests would then write the desktop's clipboard. CI's
  second pass, the Ruby tests under Wayland, stays CI's; it runs
  ferro-arboard's default build with an Xwayland server beside the
  compositor, and then builds arboard with `wayland-data-control` for every
  gem's tests with no X server.
- **On Windows** the gate runs through `mise x -- ruby bin/windows-env`,
  which sets what CI's earlier steps set for Rust and bindgen, with
  `A=--verbose`, so each test prints its name and time, and the last name
  a stopped run printed names the test it stopped in.
- **Elsewhere** it runs `bundle exec rake` through `mise x --` alone.

From a worktree, git hands a hook `GIT_DIR` and its kin, which point every
git command at that worktree's repository. The hook unsets them once it
has found the working tree, or a test in the gate that makes a repository
of its own would write into yours. `test/test_helper.rb` still drops
`GIT_INDEX_FILE`, for a run from any other hook.

### What it refuses

The gate tests the working tree, so the hook refuses a push, before it
sets anything up:

- when any branch in it would get a commit other than the one checked
  out, whatever the branch's local name;
- when the working tree has changes, staged or not;
- when the working tree has a file git does not track and does not
  ignore, because the tests and the compiler read it, and a file you
  forgot to add would pass here and be missing from the push.

It also refuses a push when a ref it checked has moved by the time the
gate ends. git gives the hook the commit each ref points at when the push
starts, but over https git hands its remote helper the ref's name, such as
`HEAD`, and the helper resolves it again after the hook passes, so a
commit made while the gate ran would go out unchecked. That is also why
AGENTS.md says to push a commit by its full ID. Where the hook runs on a
copy of the commit without the ref, as in a detached checkout, there is
nothing to look up again.

A failed gate fails the push with its status.

## What a push can affect

The whole gate checks every gem and takes minutes. Several contributors
push to `trunk` at once, so `trunk` often moves while the hook runs, the
push is refused, and the contributor rebases and runs it again. Most
pushes change one gem, or only documents, and the checks of the gems a
push leaves alone repeat what CI already ran on the commit it lands on.
So the hook runs `rake gate:affected[BASE]`, which `Impact`
(`tasks/impact.rb`) cuts to what the push changes. A person who runs
`bundle exec rake` still runs every check.

### The base

BASE is the commit the push replaces on the remote: the remote side of
git's ref line, the remote's `trunk` as git last saw it. A push that lands
fast-forwards that commit, so the diff from it is exactly what the push
adds, and every file the diff leaves alone is as it was in a commit CI
checked in full.

The hook gives the gate no base, and the gate runs every check, when the
push creates a branch (the remote side is all zeros) or when its branches
replace different commits. `Impact.between` also runs every check when
BASE is not a commit in the clone, or `HEAD` does not descend from it,
since a push that does not fast-forward it changes more than the diff
shows.

### The rules

`Impact` sorts each path that `git diff --name-only --no-renames` prints,
so a file moved out of a gem counts for that gem as well as for its new
place:

| Path | What the gate runs |
|---|---|
| `gems/<name>/vendor/**` | every check |
| `gems/<name>/**`, for a gem in `FERRO_GEMS` | that gem's checks |
| `gems/<other>/**`, for any other folder | every check |
| `docs/**`, `.agents/**`, `.claude/**`, and `README.md`, `AGENTS.md`, `CLAUDE.md`, `CONTRIBUTING.md`, `SECURITY.md` at the root | no gem's checks |
| a file in `tasks/` that `Impact::TASK_FILES` lists | the checks it lists, for every gem |
| `rbs_exceptions.rb`, `clippy_exceptions.rb` at the root | the checks `Impact::EXCEPTION_FILES` lists (RBS parity, for the first), for every gem |
| `Gemfile.lock`, where only the lines of gems `Impact` knows changed | for one of these gems, its checks; for a gem in `Impact::TOOL_GEMS`, the checks it lists, for every gem |
| anything else | every check |

A check that runs "for every gem" runs as the whole gate runs it, and
RuboCop then inspects every file, not only the changed ones.

Every push, whatever it changes, runs the checks no gem owns: the
tooling's tests, RuboCop over the files the push changes, `reuse lint`
and RDoc coverage over the whole repository, the pin check, and the bans
on `untyped` and on Clippy allows. RDoc and REUSE each take about two
seconds over the whole repository, so they are not cut. A gem's checks
are the gate's checks cut to that gem: its strict compile, its Rust and
Ruby tests (the desktop tests included), Steep, RBS validation and
parity, the placement of its doc comments, Clippy and rustfmt, and the
packaging check. A push that changes a gem's folder also checks the
gem's option sets ("Option sets beside the gate"), which the whole gate
leaves to CI's `options` job.
`test/tasks/test_gate_affected.rb` loads the Rakefile and fails when a
selection of one gem misses a task of that gem's that the whole gate
reaches, or one of the gem's option sets that change the code on the
system it runs on.

The pin check compares the gems' lockfiles and `rb_sys` requirements, and
the bytes of every file of the vendored magnus copies
(`docs/contributors/design/repository.md`, "A crate patched in `vendor/`").
It reads the files git tracks, so the copies a gem's build leaves are not
compared.

### Why each rule is sound

- **A gem's own files.** No gem requires another (`Gemfile`, each
  gemspec), each is its own Cargo workspace with its own `Cargo.lock`, and
  Steep checks each gem as a target of its own (`Steepfile`). A change
  inside `gems/<name>/` reaches another gem's checks only through a check
  that reads every gem, and those run on every push.
- **Vendored crates.** Every gem carries the same patched magnus
  ([`repository.md`](repository.md), "Builds"), so a change to one copy is
  meant for every gem's, and the gate runs every check.
- **An unknown folder under `gems/`.** A gem not yet in `FERRO_GEMS` has
  no tasks, and a push that adds one changes `tasks/ferro_gems.rb` too,
  which runs every check anyway.
- **A file in `tasks/`.** Rake loads every task file into every rake, but
  a file's code runs in a check only when the check's tasks are defined
  there, or call what it defines. `TASK_FILES` lists, for each file, the
  checks whose code it holds; the gate runs those for every gem, beside
  the checks every push runs. `test/tasks/test_gate_affected.rb` derives
  the same list from the Rakefile and fails when `TASK_FILES` gives a file
  fewer checks. It loads the Rakefile, recording each file in `tasks/`
  that defines, enhances, or clears each task, so a task Minitest, RDoc,
  or rb_sys defines for a file counts for it too. Then it follows each
  check's tasks through their prerequisites, and through the child rakes
  `compile:strict` and `rdoc:check` start, to the files that define them.
  From there it follows, by name, each constant a file uses and each
  method it calls without a receiver to the file that defines it, each
  `require_relative`, and each file a string loads, as a test process's
  `require "tasks/desktop"` does, along with what a gem's tests load
  from `tasks/`. Matching by name finds more than a call graph would,
  which only widens a check: `rbs_parity.rb` reaches Steep because
  `rbs.rake` defines Steep's tasks beside the parity check's. A file the
  list leaves out reaches every check: one every check uses
  (`ferro_gems.rb`, and `package_check.rb`, which it loads), one that
  chooses what the gate runs (`impact.rb`, `gate.rake`), one that sets up
  what every check runs in (`setup.rb`, `linux_env.rb`, `windows_env.rb`,
  `clang_headers.rb`), and any new file.
- **The exception files.** Only tasks read `clippy_exceptions.rb` and
  `rbs_exceptions.rb`: the ban on Clippy allows loads the first, and the ban
  on `untyped` and the RBS parity check, which takes it as `--allow`, load
  the second. Both bans run on every push, so a change to the first reaches
  no check beyond them, and a change to the second adds the parity check,
  for every gem, since an exception can excuse a method in any gem's
  signatures. `test/tasks/test_gate_affected.rb` finds each file's readers
  by the tasks whose blocks name it, and fails when `EXCEPTION_FILES` leaves
  out a check that reaches one, apart from those that run on every push.
- **`Gemfile.lock`.** `Impact::Lockfile` files each line of the lock
  under the gem it locks, and each dependency line under the gem that has
  the dependency, so `Impact` compares the two versions of the file gem by
  gem. A changed line that locks no gem (a platform, a requirement in
  `DEPENDENCIES`, a source, Bundler's version) reaches every check. A
  changed line of one of this repository's gems reaches that gem's
  checks: a release changes the gem's version there, and no other gem
  depends on it. A gem in `TOOL_GEMS` reaches the checks that run RuboCop
  or Steep, which depend on it. Any other gem reaches every check, since a
  gem's build, its tests, or the rake that runs them can load it.
  `test/tasks/test_gate_affected.rb` fails when `TOOL_GEMS` lists a gem
  that is a default gem of the running Ruby (Bundler hands its locked
  version to any process that requires it), that the Rakefile loads
  (beyond `rubocop/rake_task`, which defines RuboCop's tasks and loads
  RuboCop only when they run), that a gem's code or tests or a task
  requires, or that a gem in the Gemfile depends on when `TOOL_GEMS` lists
  no check that runs that gem. A gem new to the lock reaches every check
  until someone adds it to `TOOL_GEMS`, and the test then holds it to the
  same rules. The hook runs the test on Ruby 4.0 as well as on the Ruby
  the gate runs, so a default gem of either stays out.
- **Documents.** No task, gemspec, or test reads `docs/`, the root's
  Markdown, or the skills, except the tooling's tests (`test/skills/`),
  RuboCop, which reads the skills' Ruby, and REUSE, all of which run on
  every push. RDoc reads `README.md` as its main page but counts only the
  gems' code for coverage.
- **RuboCop over changed files.** RuboCop's cops judge one file at a time,
  so a file the push leaves alone gets the verdict it got in the commit the
  push lands on. A change to RuboCop's configuration (`.rubocop.yml`,
  `vendor/goodcop/`) is outside every gem and the documents, so it runs
  every check. `rubocop:changed` gives RuboCop only the files a whole run
  would inspect (`--force-exclusion --only-recognized-file-types`), and
  none when none changed, since RuboCop given no files inspects them all.
- **Everything else.** The rest of the tooling, the bundle, the pins,
  the hook, CI, the tests under `test/`, the licenses, and REUSE's
  configuration are what every check runs on, so a change to any of them,
  or to a path no rule matches, runs every check.

### Checks that run beside the others

The hook's two runs, `gate:affected` and `test:affected`, start the
tooling's tests in separate processes before their other checks, and
wait for those processes after them (`Beside`, `tasks/beside.rb`). Every push
runs the tooling's tests, and they read the tooling, not what the gems
build, so they need not wait for the compiles and the gems' tests, nor
those for them. Run one at a time, they take about 45 seconds on a Linux
build machine and 220 on a Windows one, and every push runs them on both
Rubies, so they set the time of the whole hook. Each run therefore
splits them among shards, processes that each run every Nth test of
each class by name (`TestShard`, `tasks/test_shard.rb`), given
`FERRO_TEST_SHARD=INDEX/COUNT`. A shard runs the command `test:tooling`
runs, not a rake: a rake would load the Rakefile and fetch every gem's
crates again in each shard, which cost each shard about twelve seconds
before its first test on Windows with Ruby 4.0. The run fetches the
crates once, before it starts the shards. A run starts one shard for
every two processors, from one to eight, since the two runs start theirs
at once.
Splitting by test rather than by file spreads a slow file's tests, such
as those of the pre-push hook, over every shard. A class whose tests
share a setup that costs more than they do runs whole in one shard
instead (`TestShard.whole`): `TestCompile` and `TestDesktopTasks` each
read one child process that loads the Rakefile, which takes about five
seconds on Windows with Ruby 4.0 beside the hook's other checks, and
spread over the shards each shard that ran one of their tests loaded it
again. A shard takes the
variable out of its environment before its tests run, so a suite that a
test starts in a separate process runs whole. `rake test:tooling` run by
itself, as the whole gate and CI run it, takes no shard and runs every
test in one process.

`gate:affected` also runs the checks that read only what git tracks,
`Impact::STATIC` (RuboCop, Steep, RDoc coverage, the placement of doc
comments, and the pin check), in a separate rake, `lint:static`, beside
the compiles and the tests. REUSE stays with the rest: it lists the
files git ignores once, as it starts, so it would take an extension a
compile wrote after that for a file without a license. RBS stays too,
since its parity check loads the compiled extension. `lint:static` is
not one of the gate's tasks and does not allow the desktop tests, since
it runs none.

Both runs also start each gem's tests that leave the desktop alone,
`test:core:<name>`, in a separate rake for each gem once the gem is
compiled, and go on with the other checks, the desktop tests among them.
Each gem's tests read only that gem, and one after another they would set
the time of a run that tests every gem. `gate:affected` compiles first,
as the whole gate does, with `compile:strict`; `test:affected`, which has
no strict compile, compiles each gem before starting its tests.

A rake prints each process's output when it waits for it, and the checks
that run after a failed one print more, so a failure would sit hundreds of
lines before the end of the run, where the hook shows what a log ends
with. A process that failed is therefore printed again, less Ruby's
warnings, as the rake ends, under "Failed beside the other checks:"
(`Beside.report`).

A compiled gem is taken as compiled from then on, in the rake that
compiled it and in the rakes it starts (`compile:assume:<name>`), so a
later task that compiles the gem, as every gem's tests and RBS parity do,
does nothing. Otherwise each would configure the extension again and
install it into the gem's `lib/`: rb_sys's `rb_sys:env:default`, which
every extension's configure step depends on, is a task and not a file,
so Rake takes it as newer than any Makefile. On Windows that cost about
two seconds a gem in each rake, and the install would write an extension
that a test beside it has loaded.

Each child rake writes what it prints to a separate log
(`tmp/test-tooling-1.log` and on, `tmp/lint-static.log`, and
`tmp/test-core-<name>.log`), and the run shows the logs once the children
end, so their output does not interleave. A failure in any fails the run,
once all have ended.

The checks that run beside each other share nothing that could make one
flaky. The tooling's tests use no desktop, build in temporary folders,
and only read the checkout; the static checks only read it. Each gem's
core tests read that gem's extension, which nothing writes once it is
compiled, and use no desktop, so they run beside the desktop tests,
which still run one after another in the rake the hook started. Cargo's
locks keep the shards' `cargo fetch` from racing each other or a build,
and the gems' Rust tests from racing each other in `target/`. The whole
gate, `bundle exec rake`, still runs its checks one at a time.

### Tests under the hook's load

The hook's two runs start the tooling's shards, every gem's compile, and
each gem's tests at once, and a push that hit the 60-second limit of
`TestWatchdog` did so in tests that take under a second alone
(`TestPrePushHook`, `TestRelease`, `TestSetup`, `TestPackageCheck`, a
`ferro-notify_rust` test that waits for its stand-in's `ready` file) or a
few seconds (`TestNestedRubocop`). Such a test starts many short
processes, and each is slower the more the machine has to do. So a test
that starts a process starts the narrowest one, and makes what it starts
from once.

- **A child Ruby starts with `RUBYOPT=--disable-gems`** where it runs
  only core Ruby, as the stand-ins `TestPrePushHook` runs and the
  commands `TestSetup` hands the real runner do. The rake that runs the
  tests has `-rbundler/setup` in `RUBYOPT`, which every Ruby it starts
  loads along with RubyGems: sampled during the hook's load, a start took
  0.2 to 0.7 s of CPU against 0.02 to 0.05 s without them.
- **A starting repository is made once** per test class and copied
  (`TestPrePushHook.base_repository`), not made again by each test.
- **A wait for a child ends by the clock,** not after a count of sleeps,
  and well under the watchdog's limit.
- **A check of what RBS reads runs in the test's own process, one test
  for each build, and covers what a choice changes.** `TestFeatureSigs`
  validated each build of each gem with feature signatures (seven) in
  one test, with a child `rbs validate` for each, which loads the bundle
  and validates every class of Ruby's own and of the gem. It now builds,
  in the process, the classes the feature's files declare, which is where
  RBS finds a method declared twice, and checks their types, each build
  in a test of its own, so each has the watchdog's limit and its own
  shard. On a Linux build machine the one test took 4.2 s alone on Ruby
  4.1 and 6.1 s on Ruby 4.0, and with ten busy loops per processor added
  214 s and 77 s, past the limit. Each build's test takes 0.1 to 0.25 s
  alone and at most 3.4 s under that load on Ruby 4.0, and the whole
  file 18 s. The gate's `rbs:validate` still validates every declaration
  of each option set.

- **A test that makes the collector run at every allocation stresses only
  the call it checks.** `ferro-notify_rust`'s test that an `ImageError`
  keeps its source alive ran 400 calls with `GC.stress` on, a full mark
  of the heap for each allocation: 3.9 s alone, and killed at the child's
  40 s limit with ten busy loops per processor added. It stresses the
  call that raises, six times, and takes 0.1 s alone and 2.6 s under that
  load; with the fix it checks reverted, it still fails.

Measured on a Linux build machine, from the checkout before and after
these changes, on one run of the hook's whole load with a busy loop per
processor added ten times over (a load average of 165 on 16 processors):
the slowest `TestPrePushHook` test took 14.2 s and then 1.8 s, the
slowest `TestSetup` test 3.0 s and then 1.1 s, `TestNestedRubocop`
28.1 s and then 11.3 s, and the notify-rust server test 3.8 s and then
0.7 s. Alone, the 38 tests of `TestPrePushHook` took 8.9 s together and
then 2.0 s. `TestRelease` (0.12 s alone, 1.7 s at most under that load)
and `TestPackageCheck` (0.6 s alone for the reuse test, 12.9 s under that
load) did not change. No test of these reached the limit under CPU load
alone, so the failures on a push were stalls that a loop of busy
processes does not cause, such as memory pressure when two runs share a
machine; the changes make each test start fewer processes for a stall to
hit.

### Tests that hold gigabytes

Some tests check a String of 2 GiB, the shortest one a 32-bit long cannot
hold, or of 2 GiB less a byte, the longest it can. Each makes it in a
child process, since the fault it looks for ends the process. A String
built from zero bytes (`String#*` of one) takes its buffer from calloc
and writes none of it, so most children hold only what the gem writes,
about 20 MB. Some hold the gem's copies of it: 2 to 8 GB in ferro-rfd's
text case, ferro-url's non-UTF-8 prefix, append, byte_serialize and path
segment cases, and ferro-arboard's Windows image tests. The gate starts
each gem's tests in a rake of its own, and the hook runs the gate and the
tests on Ruby 4.0 at once, so four of these children, and the test
processes beside them, could hold that together, on top of the compiles.
Runs of the hook measured 22 to 33 GB at their peak, more than a machine
with 21 GB has, and the system ended test processes there. With the lock
the peak was 14 GB, set by ferro-url's Rust tests and the Ruby tests'
own processes.

A test whose child holds gigabytes takes a lock first,
`TestWatchdog.exclusive_memory` (`tasks/test_watchdog.rb`, which every
test process loads), and holds it until the child ends. The lock is
`flock` on a file, `tmp/memory.lock`, so it frees itself when its holder
ends, killed or not. The hook gives both of its runs the one path
(`FERRO_MEMORY_LOCK`), since the run on Ruby 4.0 has a checkout of its
own. So at most one such child runs in the whole gate. The test's time
limit does not run while it waits for the lock: the watchdog stops the
test's clock and starts it again once the lock is taken, so the wait does
not end the test that waits. A child that holds megabytes does not take
the lock.

The rule for a new test: one whose child holds 1 GB or more, whether it
makes the String or the gem copies it, runs inside
`TestWatchdog.exclusive_memory`, and the String it starts from is built
from zero bytes where the test allows. Holding that much in the test
process would keep it for the rest of that gem's tests, so the test
starts a child. The sizes stay: a shorter String, on a Ruby with 64-bit
lengths, would miss the boundary of a 32-bit length, which these tests
exist to check. The lock does not reach a Rust test, which runs in its
own process: ferro-url's Rust test of a 4 GiB String is outside it.

A test process holds nothing for the check that a Ruby's lengths are wider
than 32 bits: `String.new(capacity: 2 ** 62)` raises RangeError where a
long is 32 bits and NoMemoryError where lengths are wider, and allocates
nothing. Asking for 2**31 bytes gave the same answer but cost 2 GiB, which
the process kept (on Ruby 4.0, for good), each time any test asked.

### Option sets beside the gate

A gem's option sets build code that its default build leaves out
([`cargo-features.md`](cargo-features.md)), so a change to the gem can
break a set while every check of the default build passes. So
`gate:affected` also checks the option sets of each gem whose folder the
push changes, with the tasks CI's `options` job runs for each set and
the same `FERRO_OPTIONS` (`OptionSetCheck`, `tasks/option_set_check.rb`).
It does so when the push runs every check too, since a push that renames
a gem changes `tasks/ferro_gems.rb` as well as the gem's folder.

A set does not build in the gate's checkout. `FERRO_OPTIONS` chooses it
as Rake loads the Rakefile, so one rake builds one set of a gem. A set's
build writes the gem's extension into the gem's `lib`, where the gate's
tests load the default build, and each gem's tests start Ruby processes
with that `lib` on their load path by name. So each set builds in a
separate checkout, a git worktree under `tmp/option-sets/<gem>/<set>`,
which the gate moves to the commit it checks, as the hook moves
`tmp/ruby-4.0`. The set's rakes use the repository's bundle, whose path
the gate hands Bundler in full, since Bundler reads a relative one
against the Gemfile's folder. They build in a separate target folder:
Cargo writes a library's final file to one path in a target folder
whatever its features, and `make`, following rb_sys's Makefile, copies
it from there once Cargo returns, so two builds of one gem in one target
folder could each copy the other's. A checkout stays between pushes, so
only its first build compiles every dependency.

The gate starts each set's checks that leave the desktop alone (its
Rust and Ruby tests, RBS validation, Steep, and RBS parity) in a
separate rake, before the gate's compiles, since a set takes longer than
the gate's checks of the same gem. It runs each set's desktop tests
itself, one set after another, once the gate's desktop tests are done,
since two desktop runs at once would race for the clipboard and for the
windows on one display. Each set's rake writes to
`tmp/options-<gem>-<set>.log`, which the gate shows when it waits for
the set.

A set that keeps the default build's signature files and Ruby
(`FerroGem#feature_sigs`, `FerroGem#absent_code`) skips RBS validation
and Steep, which would read the files the gate's checks of the gem
read and give the same answer. Steep takes seconds of every processor, and
with four sets of one gem beside the rest it set the time of the hook.
RBS parity still runs, since it loads the set's extension.

The gate checks a set on each system where the set's features change the
code (`FerroGem#option_platforms`), and CI's job for the set runs on one
of them. usage-lib's, time's, and kdl's features change code on every
system.
The others choose code for one system, and on another build what the
default build does. rfd's GTK backends, notify-rust's dbus-rs, and
arboard's Wayland clipboard are compiled only for Linux and the BSDs
(rfd 0.18.0 `Cargo.toml:91-134`; notify-rust 4.19.0
`Cargo.toml:115-117`; arboard 3.7.0 `src/platform/mod.rs:1-2`,
`src/platform/linux/mod.rs:8`), rfd's `common-controls-v6` only for
Windows (rfd 0.18.0 `Cargo.toml:39`, `:228`), and notify-rust's
`preview-macos-un` only for macOS (notify-rust 4.19.0
`Cargo.toml:153-155`). A hook on another system leaves such a set to
CI's job for it; the gate's Clippy still builds it there.

### Time per kind of change

We timed the hook's two runs from their start to the end of the slower,
with setup done and the checkout built at the commit before, for one
change of each kind, at 0f615e4a. A change to one gem's code adds a
comment to its crate, so its extension compiles again; a change to
`rbs_exceptions.rb` or a task file adds a comment too. Each time is the
second of two runs of the same change. On Linux the machine had 24
processors, and on Windows 32 threads; other work ran beside both.

| Change | Linux | Windows |
|---|---|---|
| One gem's code: ferro-usage_lib | 80 s | 133 s |
| One gem's code: ferro-idna | 20 s | 204 s |
| A document | 18 s | 272 s |
| `rbs_exceptions.rb` | 26 s | 187 s |
| `tasks/test.rake` | 51 s | 142 s |
| Every check (`tasks/ferro_gems.rb`, say) | 113 s | 175 s |

Two runs of one kind of change differ by up to about 30 seconds on Linux
and 130 on Windows, and on Windows the times follow the other work on the
machine more than the kind of change: a document took longer than any
gem's code. A release changes one gem's files and its lines in
`Gemfile.lock`, which `Impact` sorts as a change to that gem's code.

The kinds' checks decide how much a quiet machine takes. A change to one
gem waits for the gem's compile, then its Rust tests and Clippy, which
share Cargo's lock on `target/`. A change to a document, which runs no
gem's checks, takes about 18 seconds on Linux, all of it the tooling's
tests. A change that reaches every check, timed again task by task, took
80 seconds on Linux: the compiles end 32 seconds in and the tests 61
seconds in; REUSE and Clippy then take 6 seconds, and the package check 13. On
Windows the same run took 177 seconds: the compiles end at 54 seconds, the
tests on Ruby 4.0 at 98, and then each gem's RBS parity, `docs:visibility`,
and `docs:pages` checks, REUSE, and Clippy run one after another for about
35 seconds before the package check, which takes 42. The tooling's tests set the time of the kinds that run no compile.

The gems with option sets were timed again for the sets beside the gate,
the same way, on a Linux build machine with 16 processors and other work
beside, at b9ad8697 ("before") and with the sets ("after"):

| Change | Sets the hook checks | Before | After | First push after |
|---|---|---|---|---|
| ferro-usage_lib's code | 4 | 28 s | 44 s | 89 s |
| ferro-notify_rust's code | 4 | 24 s | 28 s | 100 s |
| ferro-rfd's code | 3 | 19 s | 22 s | 71 s |

"First push after" is the first of the two runs, which made each set's
checkout and compiled its dependencies there; a checkout's target folder
then holds 0.5 to 2 GB. A ferro-usage_lib change now waits for its sets'
compiles, about 17 seconds each, all four at once beside the gate's, and
then for Steep on the three sets that change its signature files, about
11 seconds each. When every set still ran Steep, a ferro-notify_rust
change took 100 seconds on a 24-processor machine with other work
beside, against 44 seconds before, since five Steeps ran at once. On Windows, with 32 threads and other work beside, a ferro-rfd
change took 125 seconds with its `common-controls-v6` set, and a
ferro-usage_lib change about 150 seconds with its four sets, against 131
before.

### What the selection leaves to CI

CI runs the whole gate on every commit, on Linux, macOS, and Windows, on
every supported Ruby, with each option set and the Wayland pass. The
selection leaves to CI the gems a push does not touch, and a changed
gem's option sets that change no code on the hook's system ("Option sets
beside the gate"). A failure there
that the push did not cause, such as a new toolchain or a system package
that changed under the gate, is a red `trunk` like any other, fixed or
reverted at once.

CI runs on `trunk` one run at a time. Every push to `trunk` shares one
concurrency group without `cancel-in-progress`, so GitHub lets a run in
progress finish and keeps only the newest push waiting behind it. A run
verifies the newest commit pushed while the run before it ran, and
every commit below it. A group of its own for each commit would give each
commit a run, but pushes arrive faster than the runners clear them, so
the queue grows and no run finishes; a release tag needs a commit whose
run passed. A run for a release tag has its tag for its group, so no
push to `trunk` replaces it while it waits, since that run releases the
gem ([`repository.md`](repository.md), "Releasing through Cutter"). A
pull request keeps a group of its own ref, where a newer push cancels
the older run.

The tooling's tests run on every push, though most of them read only the
tooling: `Impact` does not sort them by the files each one reads.
