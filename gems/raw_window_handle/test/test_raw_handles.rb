# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "test_helper"

# RawWindowHandle and RawDisplayHandle, the crate's enums, each with a class
# for each variant (raw-window-handle 0.6.2 src/lib.rs:112-210, :265-344).
class TestRawHandles < Minitest::Test
  include HandleSuite

  RAW = { RWH::RawWindowHandle => WINDOWS, RWH::RawDisplayHandle => DISPLAYS }.freeze

  def test_from_picks_the_variant_that_holds_the_struct
    RAW.each do |enum, handles|
      handles.each_key do |handle|
        raw = enum.from(handle)

        assert_instance_of enum.const_get(variant_of(handle)), raw
        assert_same handle, raw.deconstruct.first
        assert_equal [handle], raw.to_a
        assert_kind_of enum, raw
      end
    end
    assert_instance_of RWH::RawWindowHandle::AppKit, RWH::RawWindowHandle.from(APPKIT)
  end

  def test_each_variant_is_a_constant_of_its_enum_and_there_is_no_other
    windows = WINDOWS.keys.map { |handle| variant_of(handle).to_sym } << :AppKit

    assert_equal windows.sort, RWH::RawWindowHandle.constants(false).sort
    assert_equal DISPLAYS.keys.map { |handle| variant_of(handle).to_sym }.sort, RWH::RawDisplayHandle.constants(false).sort
  end

  def test_each_debugs_as_raw_window_handle_derives
    RAW.each do |enum, handles|
      handles.each { |handle, text| assert_equal "#{variant_of(handle)}(#{text})", enum.from(handle).debug }
    end
  end

  def test_a_pattern_tells_the_variants_apart
    found = case RWH::RawWindowHandle.from(RWH::XlibWindowHandle.new(5))
    in RWH::RawWindowHandle::Win32[_] then :win32
    in RWH::RawWindowHandle::Xlib[handle] then handle.window
    end

    assert_equal 5, found
  end

  def test_from_takes_the_borrowed_handle_too
    raw = RWH::RawWindowHandle.from(RWH::Win32WindowHandle.new(7))

    assert_same raw, RWH::RawWindowHandle.from(RWH::WindowHandle.borrow_raw(raw))
    assert_equal RWH::RawDisplayHandle.from(RWH::WebDisplayHandle.new), RWH::RawDisplayHandle.from(RWH::DisplayHandle.web)
  end

  # For each enum: a struct, its variant, another variant, and the borrowed
  # handle with the word its structs' names share.
  FROM_CASES = [
    [RWH::RawWindowHandle, RWH::Win32WindowHandle.new(7), :Win32, :Xlib, RWH::WindowHandle, "Window"],
    [RWH::RawDisplayHandle, RWH::DrmDisplayHandle.new(3), :Drm, :Web, RWH::DisplayHandle, "Display"],
  ].freeze

  # The crate's From of each struct answers its variant alone, so from of a
  # variant's class answers that variant or raises.
  def test_from_of_a_variant_answers_that_variant_or_raises
    FROM_CASES.each do |enum, struct, own, other, borrowed, kind|
      raw = enum.from(struct)
      sources = [struct, borrowed.borrow_raw(raw)]
      sources.each do |source|
        assert_instance_of enum.const_get(own), enum.const_get(own).from(source)
        error = assert_raises(TypeError) { enum.const_get(other).from(source) }
        assert_equal "wrong argument type #{struct.class} (expected Ferro::RawWindowHandle::#{other}#{kind}Handle)", error.message
      end
      assert_same raw, enum.const_get(own).from(sources.last)
    end
  end

  # A class method that makes a value answers an instance of its receiver.
  def test_from_of_a_subclass_of_a_variant_answers_the_subclass
    subclass = Class.new(RWH::RawWindowHandle::Win32)
    raw = RWH::RawWindowHandle.from(RWH::Win32WindowHandle.new(7))

    assert_instance_of subclass, subclass.from(RWH::Win32WindowHandle.new(7))
    assert_instance_of subclass, subclass.from(RWH::WindowHandle.borrow_raw(raw))
  end

  def test_only_the_variants_struct_is_taken
    error = assert_raises(TypeError) { RWH::RawWindowHandle::Win32.new(RWH::XlibWindowHandle.new(5)) }
    assert_equal "wrong argument type Ferro::RawWindowHandle::XlibWindowHandle (expected Ferro::RawWindowHandle::Win32WindowHandle)",
      error.message
    assert_raises(TypeError) { RWH::RawWindowHandle.from(RWH::WindowsDisplayHandle.new) }
    assert_raises(TypeError) { RWH::RawDisplayHandle.from(nil) }
    assert_raises(NoMethodError) { RWH::RawWindowHandle.new(RWH::Win32WindowHandle.new(7)) }
  end

  def test_equality_follows_the_variant_and_its_fields
    raw = RWH::RawWindowHandle.from(RWH::XlibWindowHandle.new(5))

    assert_equal raw, RWH::RawWindowHandle::Xlib.new(RWH::XlibWindowHandle.new(5))
    assert raw.eql?(RWH::RawWindowHandle::Xlib.new(RWH::XlibWindowHandle.new(5)))
    assert_equal raw.hash, RWH::RawWindowHandle::Xlib.new(RWH::XlibWindowHandle.new(5)).hash
    refute_equal raw, RWH::RawWindowHandle.from(RWH::XlibWindowHandle.new(6))
    refute_equal raw, RWH::RawWindowHandle.from(RWH::XcbWindowHandle.new(5))
    refute_equal raw, [RWH::XlibWindowHandle.new(5)]
    refute raw.eql?(RWH::XlibWindowHandle.new(5))
  end

  # The enums are Copy, so a copy is the value itself.
  def test_a_copy_is_the_value_itself
    raw = RWH::RawWindowHandle.from(RWH::XlibWindowHandle.new(5))

    assert_predicate raw, :frozen?
    assert_same raw, raw.dup
    assert_same raw, raw.clone
    error = assert_raises(ArgumentError) { raw.clone(freeze: false) }
    assert_equal "can't unfreeze Ferro::RawWindowHandle::RawWindowHandle::Xlib", error.message
  end

  def test_marshal_copies_it_frozen
    raw = RWH::RawWindowHandle.from(RWH::XlibWindowHandle.new(5))
    copy = Marshal.load(Marshal.dump(raw))

    assert_equal raw, copy
    assert_predicate copy, :frozen?
  end

  def test_an_appkit_window_debugs_only_where_appkit_is
    raw = RWH::RawWindowHandle.from(APPKIT)
    error = assert_raises(ArgumentError) { in_main_thread_debug(raw) }

    expected = (PLATFORM == :macos) ? "no window of this app has window number 4242" : "an AppKitWindowHandle names a view only on macOS"
    assert_equal expected, error.message
  end

  private def in_main_thread_debug(raw)
    # Minitest runs its tests on the main thread.
    assert_same Thread.main, Thread.current
    raw.debug
  end
end
