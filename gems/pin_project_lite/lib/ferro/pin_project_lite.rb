# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require_relative "pin_project_lite/version"

# Only the Ferro gems on Linux and macOS use pin-project-lite, so extconf.rb builds the
# extension there alone, and everywhere else the gem is its module and no
# more: a gem that needs it on Linux and macOS requires it on every system, with no
# condition of its own (docs/contributors/design/repository.md, "A crate
# that only some systems use").
if RbConfig::CONFIG["host_os"].match?(/linux|darwin/)
  # The extension and pin-project-lite's shared library run on the shared library
  # of std that ferro-std puts in the process, and the extension on the ones
  # of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
  # ferro-magnus put there.
  require "ferro/std"
  require "ferro/rb_sys"
  require "ferro/bytes"
  require "ferro/magnus"
  require "ferro/pin_project_lite/ferro_pin_project_lite"

  Ferro::PinProjectLite.private_constant :Native
end
