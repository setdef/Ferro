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

`mise.toml` pins the Ruby Fledge builds with, and its comments say why
and where each pin comes from. The 4.1 pins live in `mise.toml` itself,
not in a second file under `MISE_ENV`: with a second file, every command
that builds for 4.1 would have to name it, and `mise x` fails on a
system that lacks a tool listed in such a file for another system.
Tokra and Fledge pin 4.1 the same way. Ruby 4.0, which the gate does
not run on, is the one pin laid over `mise.toml` (`mise.ruby40.toml`),
since only the hook's second run asks for it.

## Ruby 4.1 on Windows

mise's core Ruby has no Ruby 4.1 for Windows: there it installs
RubyInstaller's builds, and RubyInstaller's only build of 4.1 is its head
build, which it replaces every day, so no SHA-256 can pin it. Ferro's
Windows Ruby 4.1 is the one Fledge's Windows runtimes carry, Outfit's
default build from a release of outfit-rb/builds, which mise's http
backend installs from the URL and SHA-256 that `mise.toml` pins, the same
release Fledge pins, and moves with Fledge's pin. Keeping every release
with all its files is an approved requirement of Outfit's
(outfit-rb/builds#2), so the pin goes on resolving after newer releases.
The build is the default one, which Fledge's default runtimes take.

mise installs each release of the Ruby into a separate folder, which
`mise.toml` exports as `FERRO_WINDOWS_RUBY`, and `bin/windows-env` puts
that folder's `bin` first on `PATH` for the command it runs. The entry's
`bin_path` keeps the folder off mise's `PATH`, so `mise x -- ruby` is
RubyInstaller's Ruby 4.0 under either environment: it runs
`tasks/setup.rb` and `bin/windows-env`. `mise.ruby40.toml` keeps
`mise.toml`'s tools, so were Ruby 4.1 on mise's `PATH`, the hook's run on
Ruby 4.0 would have it there beside RubyInstaller's. Under
`mise.ruby40.toml`, `FERRO_WINDOWS_RUBY` is empty, and `bin/windows-env`
runs the tests on Ruby 4.0. That empty value reads tools, as
`mise.toml`'s does, because mise sets the values that read tools after the
plain ones: on mise 2026.12.2 on Windows, a plain empty value there left
`mise.toml`'s path in place.

Outfit's Windows rubies type a String's and an Array's lengths,
`rb_len_t`, as 64 bits, through a patch to Ruby's headers. A Ruby 4.1
that GCC or Clang builds with Ruby's defaults takes a 32-bit `long`
instead (`include/ruby/internal/value.h`), and both report the ABI
`4.1.0+8`. Ruby loads an extension compiled for one in the other without
an error, and the extension then reads wrong lengths. So a Windows
precompiled gem's Ruby 4.1 extension is for Outfit's build alone.

The gems compile with the MSYS2 `mise.toml` pins, as Fledge's developers
compile gems for Outfit's Ruby with theirs, so Ruby 4.0 and 4.1 compile
gems with one toolchain. On Windows x64, ferro-std, and ferro-rb_sys,
ferro-bytes, ferro-magnus, ferro-percent_encoding, ferro-form_urlencoded,
ferro-stable_deref_trait, ferro-writeable, ferro-zerofrom, ferro-litemap,
ferro-yoke, ferro-utf8_iter, ferro-zerovec, ferro-icu_properties_data,
ferro-zerotrie, ferro-tinystr, and ferro-potential_utf, which use
ferro-std's `std`, build for Rust's gnullvm target, which that MSYS2's
GCC can't link for, so the llvm-mingw `mise.toml` pins links their
libraries
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"Windows x64").
