# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "windows_sys/version"

# Only the Ferro gems on Windows use windows-sys, so extconf.rb builds the
# extension there alone, and everywhere else the gem is its module and no
# more: a gem that needs it on Windows requires it on every system, with no
# condition of its own (docs/contributors/design/repository.md, "A crate
# that only some systems use").
if RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)
  # The extension and windows-sys's shared library run on the shared library
  # of std that ferro-std puts in the process, and the extension on the ones
  # of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
  # ferro-magnus put there.
  require "ferro/std"
  require "ferro/rb_sys"
  require "ferro/bytes"
  require "ferro/magnus"
  require "ferro/windows_link"
  require "ferro/windows_sys/ferro_windows_sys"

  Ferro::WindowsSys.private_constant :Native
end
