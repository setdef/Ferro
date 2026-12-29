# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT
#++

require_relative "rustix/version"

# Only the Ferro gems on Linux use rustix, so extconf.rb builds the
# extension there alone, and everywhere else the gem is its module and no
# more: a gem that needs it on Linux requires it on every system, with no
# condition of its own (docs/contributors/design/repository.md, "A crate
# that only some systems use").
if RbConfig::CONFIG["host_os"].match?(/linux/)
  # The extension and rustix's shared library run on the shared library
  # of std that ferro-std puts in the process, and the extension on the ones
  # of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
  # ferro-magnus put there, and rustix's library on the ones of
  # bitflags that ferro-bitflags put there.
  require "ferro/std"
  require "ferro/rb_sys"
  require "ferro/bytes"
  require "ferro/magnus"
  require "ferro/bitflags"
  require "ferro/rustix/ferro_rustix"

  Ferro::Rustix.private_constant :Native
end
