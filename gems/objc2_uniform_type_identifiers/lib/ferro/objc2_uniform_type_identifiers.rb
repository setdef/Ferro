# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT
#++

require_relative "objc2_uniform_type_identifiers/version"

# Only the Ferro gems on macOS use objc2-uniform-type-identifiers, so
# extconf.rb builds the extension there alone, and everywhere else the gem is
# its module and no more: a gem that needs it on macOS requires it on every
# system, with no condition of its own
# (docs/contributors/design/repository.md, "A crate that only some systems
# use").
if RbConfig::CONFIG["host_os"].include?("darwin")
  # The extension and objc2-uniform-type-identifiers's shared library run on
  # the shared library of std that ferro-std puts in the process, the
  # extension on the ones of rb-sys, bytes, and magnus that ferro-rb_sys,
  # ferro-bytes, and ferro-magnus put there, and
  # objc2-uniform-type-identifiers's library on the ones of objc2, block2,
  # libc, bitflags, dispatch2, objc2-core-foundation, and objc2-foundation
  # that ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags,
  # ferro-dispatch2, ferro-objc2_core_foundation, and ferro-objc2_foundation
  # put there.
  require "ferro/std"
  require "ferro/rb_sys"
  require "ferro/bytes"
  require "ferro/magnus"
  require "ferro/objc2"
  require "ferro/block2"
  require "ferro/libc"
  require "ferro/bitflags"
  require "ferro/dispatch2"
  require "ferro/objc2_core_foundation"
  require "ferro/objc2_foundation"
  require "ferro/objc2_uniform_type_identifiers/ferro_objc2_uniform_type_identifiers"

  Ferro::Objc2UniformTypeIdentifiers.private_constant :Native
end
