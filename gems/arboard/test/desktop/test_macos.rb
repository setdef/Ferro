# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# NSPasteboard, which only macOS has to read back what arboard wrote, so the
# file runs there and nowhere else.
return unless ClipboardSuite::PLATFORM == :macos

# What arboard writes to macOS's pasteboard beside the contents.
class TestMacosClipboard < Minitest::Test
  include ClipboardSuite

  # Reads the pasteboard's types with AppKit, to see what arboard wrote.
  private def pasteboard_types
    script = 'ObjC.import("AppKit"); $.NSPasteboard.generalPasteboard.types.js.map(t => t.js).join("\n")'
    IO.popen(["osascript", "-l", "JavaScript", "-e", script], err: File::NULL, &:read).split("\n")
  end

  # arboard marks excluded contents with org.nspasteboard.ConcealedType
  # (src/platform/osx.rs:410-422), a type of NSPasteboard, which only macOS
  # has to read it back.
  def test_macos_exclude_from_history_conceals_the_contents
    clipboard.set.text("visible")
    refute_includes pasteboard_types, "org.nspasteboard.ConcealedType"

    clipboard.set.exclude_from_history.text("concealed")
    assert_includes pasteboard_types, "org.nspasteboard.ConcealedType"
  end
end
