# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "test_helper"

using Ferro::RawWindowHandle::HasRawWindowHandle
using Ferro::RawWindowHandle::HasRawDisplayHandle

# HasRawWindowHandle and HasRawDisplayHandle are implemented for every type
# with HasWindowHandle or HasDisplayHandle (raw-window-handle 0.6.2
# src/lib.rs:83-90, :230-237), which the refinements give every such object.
class TestDeprecatedTraits < Minitest::Test
  include HandleSuite

  RAW_WINDOW = RWH::RawWindowHandle.from(RWH::Win32WindowHandle.new(7))
  RAW_DISPLAY = RWH::RawDisplayHandle.from(RWH::DrmDisplayHandle.new(3))

  # A project's window, which has the methods of both traits.
  class Window
    def window_handle = Ferro::RawWindowHandle::WindowHandle.borrow_raw(RAW_WINDOW)

    def display_handle = Ferro::RawWindowHandle::DisplayHandle.borrow_raw(RAW_DISPLAY)
  end

  # The same, on an object that has none of Kernel's methods.
  class BareWindow < BasicObject
    def window_handle = ::Ferro::RawWindowHandle::WindowHandle.borrow_raw(RAW_WINDOW)

    def display_handle = ::Ferro::RawWindowHandle::DisplayHandle.borrow_raw(RAW_DISPLAY)
  end

  def test_every_object_with_the_handle_method_answers_the_raw_handle
    [Window.new, BareWindow.new].each do |window|
      assert_same RAW_WINDOW, window.raw_window_handle
      assert_same RAW_DISPLAY, window.raw_display_handle
    end
  end

  def test_it_warns_of_the_deprecation_where_it_is_called
    before = Warning[:deprecated]
    Warning[:deprecated] = true
    line = __LINE__ + 1
    _, warnings = capture_io { [BareWindow.new.raw_window_handle, Window.new.raw_display_handle] }

    assert_equal [
      "#{__FILE__}:#{line}: warning: TestDeprecatedTraits::BareWindow#raw_window_handle is deprecated: Use `HasWindowHandle` instead\n",
      "#{__FILE__}:#{line}: warning: TestDeprecatedTraits::Window#raw_display_handle is deprecated: Use `HasDisplayHandle` instead\n",
    ], warnings.lines
  ensure
    Warning[:deprecated] = before
  end

  def test_the_error_of_the_handle_method_passes_through
    window = Object.new
    def window.window_handle = raise(RWH::HandleError::Unavailable)
    def window.display_handle = raise(RWH::HandleError::NotSupported)

    assert_raises(RWH::HandleError::Unavailable) { window.raw_window_handle }
    assert_raises(RWH::HandleError::NotSupported) { window.raw_display_handle }
  end

  def test_an_object_without_the_handle_method_raises_no_method_error
    assert_equal :window_handle, assert_raises(NoMethodError) { Object.new.raw_window_handle }.name
    assert_equal :display_handle, assert_raises(NoMethodError) { Object.new.raw_display_handle }.name
  end
end
