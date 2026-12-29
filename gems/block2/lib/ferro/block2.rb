# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require_relative "block2/version"

# Only the Ferro gems on macOS use block2, so extconf.rb builds the extension
# there alone, and everywhere else the gem is its module and no more: a gem
# that needs it on macOS requires it on every system, with no condition of
# its own (docs/contributors/design/repository.md, "A crate that only some
# systems use").
if RbConfig::CONFIG["host_os"].include?("darwin")
  # The extension and block2's shared library run on the shared library of
  # std that ferro-std puts in the process, the extension on the ones of
  # rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
  # ferro-magnus put there, and block2's library on the one of objc2 that
  # ferro-objc2 puts there.
  require "ferro/std"
  require "ferro/rb_sys"
  require "ferro/bytes"
  require "ferro/magnus"
  require "ferro/objc2"
  require "ferro/block2/ferro_block2"

  Ferro::Block2.private_constant :Native
end
