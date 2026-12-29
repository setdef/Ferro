# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

return unless NotifySuite::PLATFORM == :macos

# dyld binds a function an extension imports when it is first called, unless
# the linker was told to bind at load, when it leaves dyld nothing to bind
# lazily. A library that lacks a name then raises LoadError as Ruby requires
# the extension, rather than ending the process at the first call
# (gems/rb_sys/docs/contributors/design.md, "A gem that uses ferro-rb_sys").
class TestMacosLinking < Minitest::Test
  # A Mach-O load command that lists what dyld binds (<mach-o/loader.h>):
  # LC_DYLD_INFO and LC_DYLD_INFO_ONLY.
  DYLD_INFO = [0x22, 0x80000022].freeze

  # The size in bytes of the lazy binding list of each such command in the
  # Mach-O file +path+: the header takes 32 bytes, its fifth word counting the
  # commands, and each command starts with its number and its size.
  private def lazy_binding_sizes(path)
    data = File.binread(path)
    offset = 32
    Array.new(data.unpack1("L<", offset: 16)) do
      command, size = data.unpack("L<2", offset:)
      lazy = data.unpack1("L<", offset: offset + 36) if DYLD_INFO.include?(command)
      offset += size
      lazy
    end.compact
  end

  def test_the_extension_leaves_dyld_nothing_to_bind_lazily
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_notify_rust.") && !path.end_with?(".rb") }

    assert_equal [0], lazy_binding_sizes(extension)
  end
end
