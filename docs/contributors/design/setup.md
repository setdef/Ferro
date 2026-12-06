<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

# Setup

Setup gives a checkout the tools the gate runs on, and, in a person's
clone, the git hooks. This document explains why it is one Ruby script
on every system, how the pre-push hook comes to run, which Rubies the
pins name, and how the hook runs Ruby 4.0's tests beside the gate.
AGENTS.md, "Commands", gives the commands, and [`gate.md`](gate.md)
explains the gate and the hook's checks.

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

Every step lives in `tasks/setup.rb`, with Windows as branches of the
same code, so its tests run on Linux, macOS, and Windows alike. The
pattern is Tokra's (setdef/Tokra, `tasks/setup.rb`), which Fledge uses
too.

- **It needs only what Ruby ships,** since it runs before the bundle
  exists.
- **It runs every command from an argument list,** never a shell string,
  so a Windows Ruby starts each one by Windows' rules. For the same
  reason `bin/linux-env`, `bin/windows-env`, and `bin/clang-headers` are
  Ruby, not shell scripts.
- **It asks the system first,** and runs a step only when something is
  missing, so with nothing missing it prints nothing and takes about a
  second. It never prompts or runs sudo, so a CI runner, a build
  machine, or the hook can run it before every check.
- **It installs under a lock,** because two setups at once in one cache
  break mise's download store. The lock does not cover what `mise x`
  installs before the script starts.

`--gate` installs only what the gate needs and leaves the hooks alone,
since a hook that wrote hooks would write into whatever clone runs it.
On a CI runner setup installs the bundle frozen, as `ci.yml` does. A
bundle left half written stops Bundler from starting at all, so where
Bundler cannot start, setup removes `vendor/bundle` and installs it
again.

## The hook's install

Setup writes a stub into the clone's shared hooks folder, which git
reads from every worktree, and the stub runs `.githooks/pre-push` from
whichever worktree pushes. A marker line says the stub is Ferro's, so
setup replaces only a stub with that line and leaves any other hook you keep
there alone.

It writes a stub rather than pointing `core.hooksPath` at `.githooks/`,
because pre-commit refuses to install under `core.hooksPath`. Where you
have set it yourself, git never runs the clone's hooks, so a push runs
the gate only if the pre-push hook there hands off to the stub, and setup
says so.

The stub exits 0 when `.githooks/pre-push` is absent or not executable,
as in a checkout of a commit that predates the hook, so a push from such
a checkout is not checked.

pre-commit, for the commit hook's `bundle check`, is installed off
Windows only, since mise can install it on Windows only through pipx.

The hook runs setup's two lines itself, rather than `bin/setup`, so
nothing depends on a script's mode bits, which a Windows checkout may
not keep. It runs setup on every push: about a second when nothing is
missing, against a gate of minutes. Skipping it when a stamp of the
lockfiles says nothing changed would save that second at the risk of a
stamp that is wrong.

## Linux packages without root

The gems compile through bindgen, which loads libclang, and clang then
looks for clang's headers beside libclang. The tests drive Xvfb with
xdotool and read notifications through dunst, and CI's Wayland pass
needs sway, Xwayland, and wl-clipboard. A stock Ubuntu install has none
of clang's headers and none of those programs, so without root nothing
compiles, some gems' tests skip, and the hook would pass while checking
less than CI does.

`bin/linux-env` runs a command with the packages of `ci.yml`'s "Install
display servers" step in place, without root. It downloads them with
`apt-get download`, which checks every file against the distribution's
signed package lists as an install does, unpacks them under `tmp/`, and
runs the command under bubblewrap with the unpacked files bound over
`/usr` and `/etc`. Every file then sits where its package put it, so
bindgen, libclang, and the tests find what they look for at its default
path, with no search paths to configure. One list, read from `ci.yml`,
keeps the hook and CI from drifting. It runs the command unchanged where
every package is installed already, as on CI, and off Debian's family.

Other ways were weighed. Pointing bindgen at GCC's headers needs a
libclang the machine may not have, and clang parsing GCC's `stdbool.h`
works by accident. libclang from PyPI with clang's headers from LLVM's
source, as on Windows, brings no xdotool or dunst. An overlay
filesystem, fuse-overlayfs, or a whole root filesystem each fails or
costs more, as Tokra's [plan
068](https://github.com/setdef/Tokra/blob/trunk/doc/contributors/plan/068.md)
records.

Two traps remain. The package lists are the system's: once a mirror no
longer has the versions they name, `apt-get download` fails and says so,
and `sudo apt-get update` mends it. And on a Linux outside Debian's
family, install the packages the way that system does.

## Windows

`mise.toml`'s Ruby on Windows is RubyInstaller's, a MinGW build, and
rb-sys refuses to build for it with Rust's MSVC target. So setup
installs the GNU host toolchain of `mise.toml`'s Rust, and
`bin/windows-env` runs a command with what CI's Windows job sets for
Rust and bindgen. bindgen's libclang comes from PyPI's libclang wheel,
which holds no clang headers, so `bin/clang-headers` unpacks them from
LLVM's clang source release of the wheel's version, checked against a
SHA-256. Run anything that builds the gems on Windows as
`mise x -- ruby bin/windows-env ...`.

The tests of the hook start an sh script, which Ruby cannot start on
Windows, so they skip there.

## The Ruby pins

`mise.toml` pins the Ruby Fledge builds with, on every system:
4.1.0-preview1 on Linux and macOS, and RubyInstaller's head build of
Ruby's master on Windows. Fledge packages apps with that Ruby, Tokra
apps run on it, and Tokra builds on Ferro's gems, so the gate, the
pre-push hook, and a person's setup all run on it, and a push is checked
on the Ruby the gems' users run. That matters most on Windows, where
the gems' soundness differs from Ruby 4.0
([`repository.md`](repository.md), "magnus and rb-sys on Ruby 4.1").
`mise.toml` also pins the ARM64 Windows build that only CI's precompiled
job uses ([`repository.md`](repository.md), "Precompiled gems").

The 4.1 pins live in `mise.toml` itself, not in a second file under
`MISE_ENV`. With a second file, every command that builds for 4.1 would
have to name it, and `mise x` fails on a system that lacks a tool listed
in such a file for another system. Tokra and Fledge pin 4.1 the same
way. `mise.toml`'s comments say where each pin comes from.

Every gem in Ferro's Gemfile is a path source, so the bundle needs a
Bundler that checks a path source with `Pathname#absolute?`, as Bundler
4.0.22 and 4.1.0.beta2 do. An older one, such as 4.0.4, reads
`Pathname::SEPARATOR_PAT` there instead, a constant Ruby 4.0.10 defines
and Ruby 4.1.0-preview1 does not, so it raises `NameError` on 4.1.

Ruby 4.0 stays supported: every gemspec requires `>= 4.0`, and CI runs
it on every system. setup-ruby has no 4.1 it can pin on Windows, so
CI's Windows 4.1 job takes `mise.toml`'s Ruby through mise instead.
[`repository.md`](repository.md), "Ruby versions", says when a Ruby
joins or leaves.

## Ruby 4.0 beside the gate

The hook runs the gate on Ruby 4.1. Were CI the only run on Ruby 4.0,
after the push, code and tests that assume 4.1 would reach `trunk`. So
the hook also runs the tests the push affects on Ruby 4.0, at the same
time as the gate ([`gate.md`](gate.md), "What a push can affect").

- **The pin** is `mise.ruby40.toml`, laid over `mise.toml` by
  `MISE_ENV=ruby40`, so setup needs no change. Its Ruby is the last
  patch of 4.0, the one CI's `4.0` resolves to.
- **A separate checkout,** `tmp/ruby-4.0`, a git worktree the hook
  moves to the commit pushed, because the two Rubies compile each gem's
  extension into the same `lib` folder and the same `target/`.
- **No desktop tests,** since two runs at once would race for the
  session's clipboard, windows, and hotkeys. A desktop test that differs
  on Ruby 4.0 is seen by CI alone.

## The tags

A tooling test fails when a CHANGELOG links a release tag that does not
exist, and it can see only the tags the checkout has. A checkout on a
build machine has none, and sets `CI=true`, so the test would skip there,
and a dead link would reach `trunk` before CI, which fetches the tags,
saw it. So setup fetches the tags in every run, from the remote the push
goes to, and the test fails rather than skips under the hook or CI.

Setup fetches only from a remote the checkout has, never from a name it
lacks, since that may be a URL with a credential in it. A failed fetch
does not stop setup: a checkout that has its tags goes on, and one that
has none fails the test.
