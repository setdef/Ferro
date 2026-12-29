# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "core_foundation_sys/version"

# Only the Ferro gems on macOS use core-foundation-sys, so extconf.rb builds
# the extension there alone, and everywhere else the gem is its module and no
# more: a gem that needs it on macOS requires it on every system, with no
# condition of its own (docs/contributors/design/repository.md, "A crate that
# only some systems use").
if RbConfig::CONFIG["host_os"].include?("darwin")
  # The extension and core-foundation-sys's shared library run on the shared
  # library of std that ferro-std puts in the process, and the extension on
  # the ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
  # ferro-magnus put there.
  require "ferro/std"
  require "ferro/rb_sys"
  require "ferro/bytes"
  require "ferro/magnus"
  require "ferro/core_foundation_sys/ferro_core_foundation_sys"

  Ferro::CoreFoundationSys.private_constant :Native
end
