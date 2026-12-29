# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT
#++

require_relative "objc2_core_foundation/version"

# Only the Ferro gems on macOS use objc2-core-foundation, so extconf.rb builds
# the extension there alone, and everywhere else the gem is its module and no
# more: a gem that needs it on macOS requires it on every system, with no
# condition of its own (docs/contributors/design/repository.md, "A crate that
# only some systems use").
if RbConfig::CONFIG["host_os"].include?("darwin")
  # The extension and objc2-core-foundation's shared library run on the
  # shared library of std that ferro-std puts in the process, the extension
  # on the ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes,
  # and ferro-magnus put there, and objc2-core-foundation's library on the
  # ones of objc2, block2, libc, bitflags, and dispatch2 that ferro-objc2,
  # ferro-block2, ferro-libc, ferro-bitflags, and ferro-dispatch2 put there.
  require "ferro/std"
  require "ferro/rb_sys"
  require "ferro/bytes"
  require "ferro/magnus"
  require "ferro/objc2"
  require "ferro/block2"
  require "ferro/libc"
  require "ferro/bitflags"
  require "ferro/dispatch2"
  require "ferro/objc2_core_foundation/ferro_objc2_core_foundation"

  Ferro::Objc2CoreFoundation.private_constant :Native
end
