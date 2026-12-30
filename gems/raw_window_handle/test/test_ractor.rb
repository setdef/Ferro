# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "test_helper"

# A handle is a frozen object of Integers, so Ractors share it, one that
# stands for a pointer too, and the extension is marked Ractor-safe
# (docs/contributors/design/translation.md, "Sending to another Ractor"). On Windows the script runs in a child
# process, because of the Ruby 4.0 barrier bug that
# docs/contributors/design/translation.md describes ("Ruby 4.0's Ractor
# barrier on Windows").
class TestRactor < Minitest::Test
  include HandleSuite

  SCRIPT = <<~RUBY
    r = Ferro::RawWindowHandle
    raw = r::RawWindowHandle.from(r::Win32WindowHandle.new(7))
    shared = [raw, r::WindowHandle.borrow_raw(raw), r::DisplayHandle.windows, r::Win32WindowHandle.new(8), r::RawWindowHandle.from(r::WaylandWindowHandle.new(0x10))]
    [shared.all? { |value| Ractor.shareable?(value) }] +
      Ractor.new(shared.freeze) { |values| values.map(&:debug) << Ferro::RawWindowHandle::RawWindowHandle.from(Ferro::RawWindowHandle::XcbWindowHandle.new(5)).debug }.value
  RUBY

  def test_another_ractor_reads_a_shared_handle_and_makes_its_own
    answers = (PLATFORM == :windows) ? in_child(SCRIPT) : quietly { eval(SCRIPT, TOPLEVEL_BINDING) }

    assert_equal [
      true,
      "Win32(Win32WindowHandle { hwnd: 7, hinstance: None })",
      "WindowHandle(Win32(Win32WindowHandle { hwnd: 7, hinstance: None }))",
      "DisplayHandle(Windows(WindowsDisplayHandle))",
      "Win32WindowHandle { hwnd: 8, hinstance: None }",
      "Wayland(WaylandWindowHandle { surface: 0x10 })",
      "Xcb(XcbWindowHandle { window: 5, visual_id: None })",
    ], answers
  end

  private def quietly
    before = Warning[:experimental]
    Warning[:experimental] = false
    yield
  ensure
    Warning[:experimental] = before
  end
end
