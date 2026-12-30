# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "test_helper"

# WindowHandle and DisplayHandle, what window_handle and display_handle answer
# (raw-window-handle 0.6.2 src/borrowed.rs).
class TestBorrowedHandles < Minitest::Test
  include HandleSuite

  RAW_WINDOW = RWH::RawWindowHandle.from(RWH::Win32WindowHandle.new(7))
  RAW_DISPLAY = RWH::RawDisplayHandle.from(RWH::DrmDisplayHandle.new(3))

  # Each class with the raw handle one holds, one like it, another, and the
  # methods of its traits.
  KINDS = {
    RWH::WindowHandle => [RAW_WINDOW, RWH::RawWindowHandle.from(RWH::Win32WindowHandle.new(8)), :window_handle, :raw_window_handle],
    RWH::DisplayHandle => [RAW_DISPLAY, RWH::RawDisplayHandle.from(RWH::DrmDisplayHandle.new(4)), :display_handle, :raw_display_handle],
  }.freeze

  def test_it_lends_the_raw_handle_it_was_made_of
    KINDS.each do |kind, (raw, _)|
      handle = kind.borrow_raw(raw)

      assert_same raw, handle.as_raw
      assert_same raw, handle.as_ref
      assert_same raw, handle.borrow
    end
  end

  def test_it_answers_itself_as_the_handle_it_is
    KINDS.each do |kind, (raw, _, method, _)|
      handle = kind.borrow_raw(raw)

      assert_same handle, handle.public_send(method)
    end
  end

  def test_the_deprecated_trait_warns_and_answers_the_raw_handle
    KINDS.each do |kind, (raw, _, method, deprecated)|
      answer = nil
      _, warning = capture_io { with_deprecations { answer = kind.borrow_raw(raw).public_send(deprecated) } }

      assert_same raw, answer
      trait = "Has#{method.to_s.split('_').map(&:capitalize).join}"
      assert_match(/#{kind}##{deprecated} is deprecated: Use `#{trait}` instead/, warning)
    end
  end

  # Without the refinements, the deprecated traits are on the crate's own
  # types alone (test_deprecated_traits.rb has them with the refinements).
  def test_the_deprecated_traits_reach_other_objects_only_through_their_refinements
    window = Struct.new(:window_handle, :display_handle).new(RWH::WindowHandle.borrow_raw(RAW_WINDOW), RWH::DisplayHandle.windows)

    assert_raises(NoMethodError) { window.raw_window_handle }
    assert_raises(NoMethodError) { window.raw_display_handle }
  end

  private def with_deprecations
    before = Warning[:deprecated]
    Warning[:deprecated] = true
    yield
  ensure
    Warning[:deprecated] = before
  end

  def test_it_debugs_as_raw_window_handle_writes_it
    assert_equal "WindowHandle(Win32(Win32WindowHandle { hwnd: 7, hinstance: None }))", RWH::WindowHandle.borrow_raw(RAW_WINDOW).debug
    assert_equal "DisplayHandle(Drm(DrmDisplayHandle { fd: 3 }))", RWH::DisplayHandle.borrow_raw(RAW_DISPLAY).debug
  end

  def test_equality_follows_the_raw_handle
    KINDS.each do |kind, (raw, other, _)|
      handle = kind.borrow_raw(raw)

      assert_equal handle, kind.borrow_raw(raw)
      assert handle.eql?(kind.borrow_raw(raw))
      assert_equal handle.hash, kind.borrow_raw(raw).hash
      refute_equal handle, kind.borrow_raw(other)
      refute_equal handle, raw
      refute handle.eql?(raw)
    end
  end

  def test_a_copy_is_the_value_itself
    KINDS.each do |kind, (raw, _)|
      handle = kind.borrow_raw(raw)

      assert_same handle, handle.dup
      assert_same handle, handle.clone
      assert_raises(ArgumentError) { handle.clone(freeze: false) }
      assert_equal handle, Marshal.load(Marshal.dump(handle))
    end
  end

  def test_only_a_raw_handle_makes_one
    error = assert_raises(TypeError) { RWH::WindowHandle.borrow_raw(RWH::Win32WindowHandle.new(7)) }
    assert_equal "wrong argument type Ferro::RawWindowHandle::Win32WindowHandle (expected Ferro::RawWindowHandle::RawWindowHandle)",
      error.message
    assert_raises(TypeError) { RWH::DisplayHandle.borrow_raw(RAW_WINDOW) }
    assert_raises(NoMethodError) { RWH::WindowHandle.new(RAW_WINDOW) }
  end

  # The crate's constructors of the displays that hold nothing
  # (DisplayHandle::uikit and the rest).
  def test_each_empty_display_has_its_constructor
    { uikit: "UiKit", appkit: "AppKit", orbital: "Orbital", ohos: "Ohos", windows: "Windows", web: "Web", android: "Android", haiku: "Haiku" }
      .each do |method, name|
        assert_equal "DisplayHandle(#{name}(#{name}DisplayHandle))", RWH::DisplayHandle.public_send(method).debug
      end
  end
end
