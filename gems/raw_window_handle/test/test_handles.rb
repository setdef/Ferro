# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "test_helper"

# A class for each of raw-window-handle 0.6.2's structs, on every system, each
# a frozen Data with the crate's fields.
class TestHandles < Minitest::Test
  include HandleSuite

  # The fields of each struct, in the order Rust declares them.
  WINDOW_FIELDS = {
    UiKit: %i[ui_view ui_view_controller],
    AppKit: %i[window_number],
    Orbital: %i[window],
    OhosNdk: %i[native_window],
    Xlib: %i[window visual_id],
    Xcb: %i[window visual_id],
    Wayland: %i[surface],
    Drm: %i[plane],
    Gbm: %i[gbm_surface],
    Win32: %i[hwnd hinstance],
    WinRt: %i[core_window],
    Web: %i[id],
    WebCanvas: %i[obj],
    WebOffscreenCanvas: %i[obj],
    AndroidNdk: %i[a_native_window],
    Haiku: %i[b_window b_direct_window],
  }.freeze
  DISPLAY_FIELDS = {
    UiKit: [],
    AppKit: [],
    Orbital: [],
    Ohos: [],
    Xlib: %i[display screen],
    Xcb: %i[connection screen],
    Wayland: %i[display],
    Drm: %i[fd],
    Gbm: %i[gbm_device],
    Windows: [],
    Web: [],
    Android: [],
    Haiku: [],
  }.freeze

  def test_every_struct_has_a_class_with_its_fields
    WINDOW_FIELDS.each { |kind, fields| assert_equal fields, RWH.const_get("#{kind}WindowHandle").members, kind }
    DISPLAY_FIELDS.each { |kind, fields| assert_equal fields, RWH.const_get("#{kind}DisplayHandle").members, kind }
  end

  def test_the_gem_has_no_other_handle_class
    names = RWH.constants.grep(/(?:Window|Display)Handle\z/) - %i[WindowHandle DisplayHandle RawWindowHandle RawDisplayHandle HasRawWindowHandle HasRawDisplayHandle]

    assert_equal (WINDOW_FIELDS.keys.map { |kind| :"#{kind}WindowHandle" } + DISPLAY_FIELDS.keys.map { |kind| :"#{kind}DisplayHandle" }).sort,
      names.sort
  end

  # raw-window-handle's text for the struct, its derived Debug.
  def test_each_debugs_as_raw_window_handle_derives
    WINDOWS.merge(DISPLAYS).each do |handle, text|
      assert_equal text, handle.debug
      assert_match(/\A#<data /, handle.inspect)
    end
  end

  # Each new of the crate fills the optional field (src/windows.rs:83-88,
  # src/unix.rs:71-76, :145-150, src/uikit.rs:111-116, src/haiku.rs:73-78).
  def test_an_optional_field_has_the_crates_default
    assert_equal RWH::Win32WindowHandle.new(hwnd: 7, hinstance: nil), RWH::Win32WindowHandle.new(7)
    assert_equal RWH::XlibWindowHandle.new(window: 7, visual_id: 0), RWH::XlibWindowHandle.new(7)
    assert_equal RWH::XcbWindowHandle.new(window: 7, visual_id: nil), RWH::XcbWindowHandle.new(7)
    assert_equal RWH::UiKitWindowHandle.new(ui_view: 7, ui_view_controller: nil), RWH::UiKitWindowHandle.new(7)
    assert_equal RWH::HaikuWindowHandle.new(b_window: 7, b_direct_window: nil), RWH::HaikuWindowHandle.new(7)
    assert_raises(ArgumentError) { RWH::Win32WindowHandle.new }
    assert_raises(ArgumentError) { RWH::XlibDisplayHandle.new(display: nil) }
  end

  def test_a_handle_is_a_frozen_value
    handle = RWH::Win32WindowHandle.new(7)

    assert_predicate handle, :frozen?
    assert_equal handle, RWH::Win32WindowHandle.new(7)
    refute_equal handle, RWH::Win32WindowHandle.new(8)
    assert_equal 9, handle.with(hinstance: 9).hinstance
  end

  # Rust's types hold these as NonZero numbers and NonNull pointers.
  def test_a_zero_that_rust_cannot_hold_raises_range_error
    [
      -> { RWH::Win32WindowHandle.new(0) },
      -> { RWH::Win32WindowHandle.new(7, 0) },
      -> { RWH::XcbWindowHandle.new(0) },
      -> { RWH::XcbWindowHandle.new(7, 0) },
      -> { RWH::WaylandWindowHandle.new(0) },
      -> { RWH::UiKitWindowHandle.new(7, 0) },
      -> { RWH::WaylandDisplayHandle.new(0) },
      -> { RWH::XlibDisplayHandle.new(0, 0) },
    ].each do |make|
      error = assert_raises(RangeError, &make)
      assert_equal "number would be zero for non-zero type", error.message
    end
  end

  def test_a_number_outside_its_field_raises_range_error
    [
      -> { RWH::XcbWindowHandle.new(2 ** 32) },
      -> { RWH::WaylandWindowHandle.new(2 ** 64) },
      -> { RWH::WaylandWindowHandle.new(-1) },
      -> { RWH::DrmWindowHandle.new(-1) },
      -> { RWH::DrmDisplayHandle.new(2 ** 31) },
      -> { RWH::AppKitWindowHandle.new(2 ** 64) },
    ].each { |make| assert_raises(RangeError, &make) }
  end

  # Every field of the crate's structs is an integer or a pointer, so nothing
  # but an Integer is one, and a Float must not be truncated into another
  # window's number.
  def test_a_field_that_is_no_integer_raises_type_error
    convertible = Object.new
    def convertible.to_int = 7
    [1.9, Rational(15, 2), convertible, "0x10"].each do |value|
      error = assert_raises(TypeError) { RWH::Win32WindowHandle.new(value) }
      assert_equal "wrong argument type #{value.class} (expected Integer)", error.message
      assert_raises(TypeError) { RWH::XlibWindowHandle.new(7, value) }
      assert_raises(TypeError) { RWH::DrmDisplayHandle.new(value) }
    end
    assert_raises(TypeError) { RWH::Win32WindowHandle.new(nil) }
    assert_raises(TypeError) { RWH::XlibDisplayHandle.new(nil, nil) }
  end

  def test_a_changed_copy_is_checked_too
    assert_raises(TypeError) { RWH::Win32WindowHandle.new(7).with(hwnd: 7.5) }
    assert_raises(RangeError) { RWH::XcbDisplayHandle.new(nil, 0).with(screen: 2 ** 31) }
  end

  # An AppKit window's Debug shows its view, which only macOS can look up
  # (test_appkit.rb).
  def test_an_appkit_window_has_debug_only_on_macos
    assert_equal PLATFORM == :macos, APPKIT.respond_to?(:debug)
  end
end
