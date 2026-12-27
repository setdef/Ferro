# Setup

Setup gives a checkout the tools the gate runs on, and, in a person's
clone, the git hooks. `tasks/setup.rb`, `tasks/linux_env.rb`,
`tasks/windows_env.rb`, and `tasks/clang_headers.rb` explain each step.
This document explains the choices of form that no one of them shows.

## One Ruby script on every system

Setup is two lines in every shell, `mise trust -q mise.toml` and then
`mise x -- ruby tasks/setup.rb`, because `mise x` installs every pinned
tool before Ruby starts, so git and mise are all a person installs by
hand. They stay two lines, not one joined with `&&`, because Windows
PowerShell 5.1 has no `&&`.

Every step is Ruby, with Windows as branches of the same code, rather
than a shell script for Unix and another for Windows. So one set of
tests covers every system's steps, and each runs on Linux, macOS, and
Windows alike. For the same reason `bin/linux-env`, `bin/windows-env`,
and `bin/clang-headers` are Ruby, and every command starts from an
argument list, which a Windows Ruby starts by Windows' rules, where a
shell string would reach cmd.exe. The pattern is Tokra's
(setdef/Tokra, `tasks/setup.rb`), which Fledge uses too.

The hook runs setup on every push, about a second when nothing is
missing. Skipping it when a stamp of the lockfiles says nothing changed
would save that second, at the risk of a stamp that is wrong.

## Cargo by hand

Run `bin/setup` in a clone before you run Cargo in a gem's folder. Git
holds neither the patched crates under a gem's `vendor/` nor the copies of
other gems' library crates ([`repository.md`](repository.md), "A crate
patched in `vendor/`"), and `bin/setup` writes both. A copy stays as
`rake crates` last wrote it, so run `mise x -- bundle exec rake crates`
again after you pull, or after you change a patch or a library crate.

Start Cargo as the gate does, so that it gets the pinned toolchain and,
where the system needs them, the build tools. In a gem's folder, that is
`mise x -- cargo` on macOS, `mise x -- ../../bin/linux-env cargo` on
Linux, and `mise x -- ruby ../../bin/windows-env cargo` on Windows.

## Linux packages without root

The gems compile through bindgen, and their tests drive Xvfb, xdotool,
and dunst, none of which a stock Ubuntu install has. Without them the
hook would pass while checking less than CI does. `bin/linux-env` brings
`ci.yml`'s packages without root and runs a command with them laid over
`/usr` and `/etc` by bubblewrap, so every file sits where its package
put it, and bindgen, libclang, and the tests need no search paths.

Other ways were weighed. Pointing bindgen at GCC's headers needs a
libclang the machine may not have, and clang parsing GCC's `stdbool.h`
works by accident. libclang from PyPI with clang's headers from LLVM's
source, as on Windows, brings no xdotool or dunst. An overlay
filesystem, fuse-overlayfs, or a whole root filesystem each fails or
costs more, as Tokra's [plan
068](https://github.com/setdef/Tokra/blob/trunk/doc/contributors/plan/068.md)
records.

## The Ruby pins

`mise.toml` pins the toolchains, and its comments say why and where each
pin comes from. Ruby 4.1 is Outfit's build of Ruby 4.1.0 on every system,
one release of outfit-rb/builds, so every job on Ruby 4.1 takes its Ruby
from one source; the jobs on Ruby 4.0 test a Ruby built the usual way
([#577](https://github.com/setdef/Ferro/issues/577)). mise's GitHub
backend installs it, checking the release's attestation beside the SHA-256
`mise.toml` pins. Keeping every release with all its files is an approved
requirement of Outfit's (outfit-rb/builds#2), so the pin goes on resolving
after newer releases.

Outfit's rubies set floors for a computer that runs the gate. The one for
macOS needs macOS 26 or later on Apple silicon, and the one for x86_64
Linux needs glibc 2.28 or later. On ARM64 Linux, `mise.toml` takes the
opt-in ruby, since the default one needs glibc 2.39 and the precompiled
gem for ARM64 Linux is built in manylinux_2_28
([`repository.md`](repository.md), "Precompiled gems"). The opt-in ruby
also has GMP and libxcrypt, so there `Integer::GMP_VERSION` is defined and
`String#crypt` takes more kinds of salt than on the other systems.

The 4.1 pin lives in `mise.toml` itself, not in a second file under
`MISE_ENV`: with a second file, every command that builds for 4.1 would
have to name it, and `mise x` fails on a system that lacks a tool listed in
such a file for another system. Ruby 4.0, which the hook leaves to CI, is
the one pin laid over `mise.toml` (`mise.ruby40.toml`), since only CI's
Windows jobs on 4.0 and a contributor who runs the tests on it ask for
it. On Linux and macOS, Ruby 4.1 stays
installed under that file, and mise puts Ruby 4.0 ahead of it on `PATH`.
Taking 4.1 off `PATH` there would mean writing its tool again in
`mise.ruby40.toml`, which replaces the whole entry, so the Windows pins
would have to be written twice.

## Ruby 4.1 on Windows

mise installs each release of Outfit's ruby into a separate folder, which
`mise.toml` exports as `FERRO_WINDOWS_RUBY`, and `bin/windows-env` puts
that folder's `bin` first on `PATH` for the command it runs. The entry's
`bin_path` keeps the folder off mise's `PATH`, so `mise x -- ruby` is
RubyInstaller's Ruby 4.0 under either environment: it runs
`tasks/setup.rb` and `bin/windows-env`. `mise.ruby40.toml` keeps
`mise.toml`'s tools, so were Ruby 4.1 on mise's `PATH`, a run on Ruby 4.0
would have it there beside RubyInstaller's. Under
`mise.ruby40.toml`, `FERRO_WINDOWS_RUBY` is empty, and `bin/windows-env`
runs the tests on Ruby 4.0. That empty value reads tools, as
`mise.toml`'s does, because mise sets the values that read tools after the
plain ones: on mise 2026.12.2 on Windows, a plain empty value there left
`mise.toml`'s path in place.

Outfit's Windows rubies type a String's and an Array's lengths,
`rb_len_t`, as 64 bits, through a patch to Ruby's headers. A Ruby 4.1
that GCC or Clang builds with Ruby's defaults takes a 32-bit `long`
instead (`include/ruby/internal/value.h`), and both report the ABI
`4.1.0`. Ruby loads an extension compiled for one in the other without
an error, and the extension then reads wrong lengths. So a Windows
precompiled gem's Ruby 4.1 extension is for Outfit's build alone.

The gems compile with the MSYS2 `mise.toml` pins, as Fledge's developers
compile gems for Outfit's Ruby with theirs, so Ruby 4.0 and 4.1 compile
gems with one toolchain. On Windows x64, ferro-std and each gem whose
`needs.yml` lists it, which use its `std`, build for Rust's gnullvm
target, which that MSYS2's GCC can't link for, so the llvm-mingw
`mise.toml` pins links their libraries

([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"Windows x64").
