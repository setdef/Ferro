<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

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
