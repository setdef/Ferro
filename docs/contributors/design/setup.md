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

mise has no Ruby 4.1 to install on Windows. RubyInstaller's only build
of it is its head build, which RubyInstaller replaces every day, so no
SHA-256 can pin it, and Fledge doesn't publish the Ruby its Windows
runtimes carry. So `tasks/windows_ruby.rb` builds that Ruby from the
files Fledge pins for it, whose pins `tasks/windows_ruby.yml` copies,
and `bin/windows-env` runs the bundle and the gate on it. Setup builds
it the first time, which takes more than 10 minutes; CI keeps it in a
cache ([`gate.md`](gate.md), "The Actions caches").

The Ruby goes in a folder of mise's cache, whose path mise exports as
`FERRO_WINDOWS_RUBY`, so every checkout on a computer shares one build.
The folder's name is a digest of the builder and its pins, so a change
to either builds a second Ruby beside the first, rather than over a Ruby
another checkout may be running. Two builds of one folder take turns
under a lock.

`mise x -- ruby` is RubyInstaller's Ruby 4.0 on Windows, under either
environment: it runs `tasks/setup.rb` and the builder, which run before
Ruby 4.1 exists, and `bin/windows-env`, which puts Ruby 4.1 first on
`PATH` for the command it runs. Under `mise.ruby40.toml`,
`FERRO_WINDOWS_RUBY` is empty, and `bin/windows-env` runs the tests on
Ruby 4.0. With the folder on mise's `PATH` (`_.path`), `mise x -- ruby`
would be Ruby 4.1, but mise adds the `_.path` entries of every file it
reads, so the hook's run on Ruby 4.0 would get Ruby 4.1 too, and mise
turns an empty entry into the checkout's root.

Two MSYS2s take part. The builder unpacks one from Fledge's pinned base
system and packages, each checked against its SHA-256 and its
signature, compiles Ruby in it, and deletes it. The gems compile with
the MSYS2 `mise.toml` pins, as a Fledge developer compiles gems against
Fledge's Ruby with an MSYS2 other than the one that built it, and that
MSYS2's bash, zstd, tar, and gpgv unpack and check the first. So the
cache holds the Ruby alone, and Ruby 4.0 and 4.1 compile gems with one
toolchain. On Windows x64, ferro-std's extension builds for Rust's gnullvm
target, which that MSYS2's GCC can't link for, so the llvm-mingw
`mise.toml` pins links it
([`gems/std/docs/contributors/design.md`](../../../gems/std/docs/contributors/design.md),
"Windows x64").

The Ruby carries no CA bundle, which Fledge adds for the apps it
packages. The gems the gate tests make no HTTPS request, and the ABI a
precompiled gem loads against does not depend on a bundle, so carrying
one would add licenses (curl.se's bundle is MPL-2.0, and Fledge's way of
pointing OpenSSL at it is BSD-2-Clause code) for nothing the gate
proves. RubyGems bundles certificates for rubygems.org, so `bundle
install` works on it, and a download from any other host, such as
GitHub, fails with "certificate verify failed". So a step that
downloads, such as `tasks/precompiled_rubies.rb install`, runs on
mise's Ruby 4.0, before CI puts Ruby 4.1 first on `PATH`.

The build deletes the folder it builds the libraries in, so it removes
the `--with-*-dir` options that name it from the `configure_args` in
`rbconfig.rb`, as Fledge's builder does: mkmf reads them back for every
extension's `dir_config`, and a gem that called `dir_config("openssl")`
would otherwise look in a folder that no longer exists.

The builder follows Fledge's `RuntimeBuilder::WindowsRuby`, with the
same configure options and libraries, and leaves out what only an app
needs: Fledge's edits of Ruby's source, except the one that lets OpenSSL
reach Winsock on ARM64, the `ruby.exe` Fledge compiles, and its
pruning. Fledge's builder is one part of the build of a whole
runtime, so Ferro's is separate code, with the pieces adapted from
Fledge marked in the source.
