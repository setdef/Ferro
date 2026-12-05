<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

# Setup

Setup gives a checkout the tools the gate runs on: the Rubies, Rust, and
Python that `mise.toml` pins, the REUSE tool, the bundle, the Linux
packages CI installs, and, in a person's clone, the git hooks. This
document explains it to the people who change it: why one Ruby script
does it on every system, how the pre-push hook comes to run, which Rubies
the pins name and why, and how the hook runs Ruby 4.0's tests beside the
gate. AGENTS.md, "Commands", gives the commands, and
[`gate.md`](gate.md) explains the gate and the hook's checks.

## Two lines on every system

You type the same two lines in sh, cmd.exe, PowerShell, and Git Bash:

<!-- SPDX-SnippetBegin -->
<!--
  SPDX-SnippetCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
  SPDX-License-Identifier: MIT-0
-->
```sh
mise trust -q mise.toml
mise x -- ruby tasks/setup.rb
```
<!-- SPDX-SnippetEnd -->

`mise x` installs every tool `mise.toml` pins before Ruby starts, so git
and mise are the only tools you install by hand. They are two lines, not
one joined with `&&`, because Windows PowerShell 5.1 has no `&&`.
`bin/setup`, an sh script, and `bin/setup.cmd`, for cmd.exe and
PowerShell, hold the same two lines; there is no PowerShell twin.

Every step lives in one file, `tasks/setup.rb`, with Windows as branches
of the same code, so its tests run on Linux, macOS, and Windows alike. The
pattern is Tokra's (setdef/Tokra, `tasks/setup.rb`), which Fledge uses
too.

- **It needs only what Ruby ships,** since it runs before the bundle
  exists.
- **It runs every command from an argument list,** through one runner
  object, never a shell string, so a Windows Ruby starts each one by
  Windows' rules, and no step is a shell script. `bin/windows-env` and
  `bin/clang-headers` are Ruby, over `tasks/windows_env.rb` and
  `tasks/clang_headers.rb`, as `bin/linux-env` is over
  `tasks/linux_env.rb`. The tests hand `Setup`, `WindowsEnv`, and
  `ClangHeaders` a recorder in place of the runner and check the commands
  each would run.
- **It asks the system first.** A step runs, and prints its command, only
  when the answer is no, so with nothing missing it prints nothing and
  takes about a second. It asks nothing of you and never runs sudo, so a
  CI runner, a build machine, or the hook can run it before every check.
- **It stops at the first failure,** with that command's status, after
  the command and what it printed.
- **What it installs itself runs under a lock,** a `File#flock` on
  `ferro/setup.lock` in the cache folder, because two setups at once in
  one cache break mise's download store. The lock does not cover what
  `mise x` installs before the script starts.

The steps, in order: `mise install` when `mise ls --missing` lists
anything; on Windows, Rust's GNU host toolchain with Clippy and rustfmt;
the REUSE tool; on Windows, libclang and clang's headers; on a CI runner,
Bundler's `path` and `frozen` settings; `bundle install`, through
`bin/linux-env`, or `bin/windows-env` on Windows, when `bundle check` says
the bundle is not whole; and then the hooks, unless `--gate` is given.

## For a person, for the gate, and for CI

With no argument, setup is for a clone a person works in, and ends with
the hooks ("The hook's install"). With `--gate`, it installs only what the
gate needs and leaves the hooks alone, since a hook that wrote them would
write into whatever clone runs it; the pre-push hook runs it so. Any other
argument stops it with its usage before it installs anything.

On a CI runner (`CI=true`) it installs the bundle as `ci.yml` does, frozen
to `Gemfile.lock` in `vendor/bundle`, and installs no commit hook. A
bundle left half written, a gem's specification without its files, stops
Bundler from starting at all, so where Bundler cannot start, setup
removes `vendor/bundle` and installs it again.

The REUSE tool's version is written in `Setup::REUSE` and in each of
`ci.yml`'s "Install the REUSE tool" steps, the gate's and the
precompiled job's, and a test holds them equal. The container scripts
that build the Linux precompiled gems read it from `Setup::REUSE`, and a
test runs their command to check that it does.
Another holds the Windows toolchain's components to the ones `ci.yml`
installs.

## The hook's install

Setup writes a stub into the clone's shared hooks folder
(`git rev-parse --git-common-dir`), which git reads from every worktree.
The stub runs `.githooks/pre-push` from whichever worktree pushes, and
exits 0 when that file is absent or not executable there, as in a
checkout of a commit that predates the hook, so a push from one is not
checked. A marker line (`Setup::MARKER`) says the stub is Ferro's: setup
replaces only a stub with that line, or writes one where there is none,
and says so and leaves alone any other hook it finds, so a hook you keep
there survives.

Setup writes a stub rather than pointing `core.hooksPath` at
`.githooks/`, because pre-commit refuses to install under
`core.hooksPath`. Where you have set it yourself, git runs the hooks in
that folder and never the clone's, so setup still writes the stub and
says what follows: a push runs the gate only if the pre-push hook in
that folder hands off to the stub, and pre-commit's hook is not
installed.

Off CI and off Windows, setup then runs `pre-commit install`, for the
commit hook's `bundle check`. `mise.toml` lists pre-commit only for
Linux and macOS, since mise can install it on Windows only through pipx.

The hook runs setup's two lines itself, with `--gate`, rather than
`bin/setup`: it already stands in the checkout's root, and nothing then
depends on a script's mode bits, which a Windows checkout may not keep.
Running setup in every hook costs about a second when nothing is
missing, against a gate of minutes. Skipping it when a stamp of the
lockfiles says nothing changed would save that second at the risk of a
stamp that is wrong.

## Linux packages without root

The gems compile through bindgen, which loads libclang, and clang then
looks for its own headers, `stdbool.h` among them, beside libclang.
ferro-rfd links libwayland-client. The tests drive Xvfb with xdotool and
xmodmap and read notifications through dunst, and CI's Wayland pass
needs sway, Xwayland, and wl-clipboard, whose wl-paste ferro-arboard's
tests read the Wayland clipboard with. CI installs all of these with sudo, in
`ci.yml`'s "Install display servers" step. A stock Ubuntu 24.04 or 26.04
install has no `libclang-dev`, none of clang's headers, and no xdotool,
dunst, or sway (`dpkg-query -W` on each), so without root nothing
compiles, and without those programs ferro-global_hotkey's and
ferro-notify_rust's tests skip, and the hook would pass while checking
less than CI does.

`bin/linux-env` runs a command with that step's packages in place. Setup
runs `bundle install` through it, so the packages are fetched during
setup, whose log the hook shows if a download fails, and the hook runs
the gate through it. It runs the command unchanged off Linux, where there
is no `dpkg-query` (off Debian's family), where `dpkg-query` says every
package is installed (as on CI), and inside itself (`FERRO_LINUX_ENV` is
set). Otherwise `LinuxEnv` (`tasks/linux_env.rb`):

1. asks `apt-get --simulate --no-install-recommends install` what an
   install would bring, at the versions the system's package lists name,
   which needs no root;
2. fetches each with `apt-get download`, which checks every file against
   the package lists and the lists against the distribution's signed
   `InRelease` files, as an install does;
3. unpacks each with `dpkg-deb -x` under `tmp/linux-env/`, moving what a
   package ships in `/bin`, `/sbin`, or `/lib` into `usr/` on a system
   whose `/bin`, `/sbin`, and `/lib` link there;
4. joins the system's `/usr` and `/etc` with the unpacked ones in a tree
   of symbolic links, where an unpacked file wins over the system's;
5. runs the command under bubblewrap, with the trees bound over `/usr` and
   `/etc`.

Every file then sits where its package put it, so bindgen finds libclang
where it looks by default, libclang finds clang's headers beside itself,
and the tests find their programs on `PATH`. The first build also makes
what the packages' install scripts would have made, where it unpacked the
files for it: GLib's compiled schemas and gdk-pixbuf's loader cache.

A build is kept under a key that digests the package list, dpkg's status
file, and the checkout's path, so a second run reuses it, and installing
a system package or changing `ci.yml`'s list builds again, downloading
only what is new. A lock keeps two runs in one checkout from building at
once. The list includes sway, xwayland, and wl-clipboard, which only CI's
Wayland pass uses: one list, read from one place, keeps the hook and CI from
drifting.

Other ways were weighed. Pointing bindgen at GCC's headers
(`BINDGEN_EXTRA_CLANG_ARGS="-I$(gcc -print-file-name=include)"`) needs a
libclang the machine may not have, and clang parsing GCC's `stdbool.h`
works by accident. libclang from PyPI's wheel with clang's headers from
LLVM's source release, as Windows does ("Windows"), brings no xdotool,
xmodmap, or dunst. An overlay filesystem, fuse-overlayfs, or a whole root
filesystem each fails or costs more, as Tokra's [plan
068](https://github.com/setdef/Tokra/blob/trunk/doc/contributors/plan/068.md)
records.

Two traps remain. The package lists are the system's: once a mirror no
longer has the versions they name, `apt-get download` fails and says so,
and `sudo apt-get update` mends it. And on a Linux outside Debian's
family, `bin/linux-env` runs the command as it is, so install the
packages the way that system does.

## Windows

`mise.toml`'s Ruby on Windows is RubyInstaller's, a MinGW build, and
rb-sys refuses to build for it with Rust's MSVC target. So setup installs
the GNU host toolchain of `mise.toml`'s Rust, with CI's components, and
`bin/windows-env` (`WindowsEnv`) runs a command with what CI's Windows job
sets for Rust and bindgen: that toolchain, bindgen's MinGW target and
MSYS2 sysroot, libclang from PyPI's libclang wheel, which setup installs
into mise's Python, and clang's headers. The wheel holds libclang without
the headers clang finds beside a full LLVM, so `bin/clang-headers`
(`ClangHeaders`) unpacks them from LLVM's clang source release of the
wheel's version, checked against a SHA-256, into Ferro's folder of your
cache. Setup and the hook run `bundle install` and the gate through
`bin/windows-env`; run anything else the same way, as
`mise x -- ruby bin/windows-env ...`.

The tests of the hook start an sh script, which Ruby cannot start on
Windows, so they skip there.

## The Ruby pins

`mise.toml` pins the Ruby Fledge builds with, on every system:
4.1.0-preview1 from jdx/ruby on Linux and macOS, and on Windows
RubyInstaller's head build of 2026-11-10 (ruby 4.1.0dev), with the two
DLLs it lacks and the MSYS2 that compiles gems for it, and the variables
`ridk enable` would set. Fledge packages apps with that Ruby, Tokra apps
run on it, and Tokra builds on Ferro's gems, so the gate, the pre-push
hook, and a person's setup all run on it. The check a push makes then
covers the Ruby the gems' users run, on Windows above all, where the
gems' soundness differs from Ruby 4.0 ([`repository.md`](repository.md),
"Builds"). Precompiled gems are built on the same Ruby, and the Platform
gems workflow reads it from `mise.toml`. For the precompiled gem of Windows
on ARM64, `mise.toml` also pins that day's ARM64 build, its zlib package, and
the MSYS2 for ARM64 (CLANGARM64), with the variables in
`.config/mise/windows-arm64.env`; only CI's precompiled job uses them,
since the gate and the hook run on no ARM64 Windows machine
([`repository.md`](repository.md), "Precompiled gems").

The 4.1 pins live in `mise.toml` itself, not in a second file under
`MISE_ENV`. With a second file, every command that builds for 4.1 would
have to name it, and `mise x` fails on a system that lacks a tool listed
in such a file for another system. Tokra and Fledge pin 4.1 in their
`mise.toml` the same way. `mise.toml`'s comments say where each pin
comes from and when the Windows head build goes.

`Gemfile.lock` says `BUNDLED WITH 4.0.24`, and Ruby runs that Bundler.
Bundler 4.0.11 reads `Pathname::SEPARATOR_PAT` when it resolves a path
source (`bundler/source/path.rb:223`), and every gem in Ferro's Gemfile
is a path source. Ruby 4.0.10 defines that constant
(`pathname_builtin.rb:310-316`) and Ruby 4.1.0-preview1 does not, so
Bundler 4.0.11 raises `NameError` on 4.1. Bundler 4.0.24 reads
`Pathname#absolute?` instead (`bundler/source/path.rb:224`), which both
Rubies have.

`min_version` is the oldest mise that trusts the config it loads, which
a fresh checkout or a CI runner needs, since `mise.toml`'s `[env]` is a
template. CI's Windows 4.1 job installs that mise.

Ruby 4.0 stays supported: every gemspec requires `>= 4.0`, and CI runs
it on every system, through setup-ruby. CI runs `4.1` through setup-ruby
on Linux and macOS, where it resolves to 4.1.0-preview1. setup-ruby has
no 4.1 it can pin on Windows, so that job takes `mise.toml`'s Ruby and
MSYS2 through jdx/mise-action, and `.github/scripts/windows-ruby-env.sh`
gives the job the rest of what setup-ruby gives it.
[`repository.md`](repository.md), "Ruby versions", says when a Ruby joins
or leaves.

## Ruby 4.0 beside the gate

The hook runs the gate on Ruby 4.1. Were CI the only run on Ruby 4.0,
after the push, code and tests that assume 4.1 would reach `trunk`. So
the hook also runs, at the same time as the gate,
`rake test:affected[BASE]` on Ruby 4.0: the tooling's tests and those of
each gem the push changes, or `rake test` when the gate runs every check
([`gate.md`](gate.md), "What a push can affect"). The push waits for the
slower of the two.

- **The pin.** `mise.ruby40.toml`, laid over `mise.toml` by
  `MISE_ENV=ruby40`, pins Ruby 4.0.10 on every system and installs the
  Windows head build nowhere, so on Windows RubyInstaller's 4.0.10 is the
  Ruby on the path. Everything else stays, so setup needs no change: its
  `mise install` and `mise x` read the overlay. The pin is the last patch
  of 4.0, the one CI's `4.0` resolves to; change it when 4.0 has a newer
  one.
- **A checkout of its own.** The two Rubies compile each gem's extension
  into the same `lib` folder and the same `target/`, so the run on 4.0
  has its own checkout, `tmp/ruby-4.0`, a git worktree that the hook
  moves to the commit pushed. It stays between pushes, so its build is
  reused after the first.
- **No desktop tests.** The run on 4.0 unsets `FERRO_DESKTOP`, so its
  desktop tasks run nothing. The desktop tests use the session's
  clipboard, windows, and hotkeys, which two runs at once would race for,
  so a desktop test that differs on Ruby 4.0 is seen by CI alone.
- **Its own log.** What it prints goes to `tmp/pre-push-ruby-4.0.log`, and
  if it fails, you get the failed checks the rake reported as it ended
  (`Beside.report`; [`gate.md`](gate.md), "Checks that run beside the
  others"), or the last 60 lines when it reported none. It runs setup for 4.0 after the
  gate's setup is done, so the two share nothing still being installed.

## The tags

`test/tasks/test_changelog_links.rb` fails when a CHANGELOG links a
release tag that does not exist, and it can only look at the tags the
checkout has. A checkout on a build machine has none, and may have no
`origin`, so the test skipped there and ran only in CI, which fetches the
tags (`.github/workflows/ci.yml`); a CHANGELOG with a dead link then
reached `trunk` and turned it red. So setup fetches them, in a person's
run, the hook's, and CI's alike: a build machine sets `CI=true` on a
checkout with no tags, so CI is no sign that they are there, and where
CI's checkout has them the fetch changes nothing.

- **From where.** From the remote the push goes to, which the hook names
  in `FERRO_PUSH_REMOTE`, when the checkout has a remote of that name;
  else from `origin`; else from the repository's URL, which a checkout
  with no remote falls back to. A name the checkout lacks is never used,
  since it may be a URL with a credential in it, and setup prints what it
  fetches.
- **A request on the network.** Setup says on standard error where it
  fetches from, never lets git ask for a password
  (`GIT_TERMINAL_PROMPT=0`), and ends the fetch after
  `Setup::FETCH_TIMEOUT` seconds (`Setup::Shell#stream`'s `timeout:`).
- **A failed fetch does not stop setup.** A checkout that has its tags
  already goes on, and one that has none fails the test, below.
- **Skip or fail.** The hook sets `FERRO_PRE_PUSH=1` for everything it
  runs, and the test fails, where it would skip in a clone with no tags,
  when that or `CI=true` is set. A skip there would hide the check again.
