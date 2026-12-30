# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "test_helper"
require "delegate"
require "dependent_extension"

# Another Ferro gem's extension, built in a workspace of its own against
# raw-window-handle's shared library, takes this gem's handles as
# raw-window-handle's own types and gives Ruby its own, by the library's
# conversions (gems/raw_window_handle/docs/contributors/design.md, "A gem that
# uses ferro-raw_window_handle"). test/fixtures/dependent stands for it.
class TestSharing < Minitest::Test
  include HandleSuite

  require DependentExtension.path

  D = FerroRawWindowHandleDependent

  # Handles of a project's own, named for raw-window-handle's structs.
  module Elsewhere
    Win32WindowHandle = Data.define(:hwnd, :hinstance)
    AppKitWindowHandle = Data.define(:ns_view)
    MirWindowHandle = Data.define(:surface)
    XlibDisplayHandle = Data.define(:display, :screen)
  end

  # Handles that lack display, and one that hands it on to what it wraps, as
  # Delegator does every method but Kernel's.
  module Lacking
    XlibDisplayHandle = Data.define(:screen)
    WaylandDisplayHandle = Class.new(SimpleDelegator)
  end

  class MyWin32 < RWH::Win32WindowHandle
  end

  # ferro-dispatch2 puts every library but raw-window-handle's in the process.
  def test_the_extension_without_ferro_raw_window_handle_finds_no_raw_window_handle
    includes = LIBS.flat_map { |lib| ["-I", lib] }
    script = %(\nrequire "ferro/magnus"\nrequire "ferro/dispatch2"\nrequire #{DependentExtension.path.dump})
    _, errors, status = Open3.capture3(UNBUNDLED.merge("PATH" => HandleSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: script)

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  def test_the_extension_imports_the_library_ferro_raw_window_handle_carries
    assert_includes File.binread(DependentExtension.path), HandleSuite.dylib
  end

  # The struct itself, in its variant, and as window_handle answers it.
  private def forms(handle, raw, borrowed)
    inner = raw.from(handle)
    [handle, inner, borrowed.borrow_raw(inner)]
  end

  def test_every_window_handle_crosses_with_every_field_and_comes_back
    WINDOWS.each do |handle, text|
      forms(handle, RWH::RawWindowHandle, RWH::WindowHandle).each do |form|
        crossed, back = D.cross_window(form)

        assert_equal "#{variant_of(handle)}(#{text})", crossed
        assert_equal RWH::WindowHandle.borrow_raw(RWH::RawWindowHandle.from(handle)), back
      end
    end
  end

  def test_every_display_handle_crosses_with_every_field_and_comes_back
    DISPLAYS.each do |handle, text|
      forms(handle, RWH::RawDisplayHandle, RWH::DisplayHandle).each do |form|
        crossed, back = D.cross_display(form)

        assert_equal "#{variant_of(handle)}(#{text})", crossed
        assert_equal RWH::DisplayHandle.borrow_raw(RWH::RawDisplayHandle.from(handle)), back
      end
    end
  end

  # An AppKit window's number is no raw handle until it is looked up.
  def test_an_appkit_window_crosses_by_its_number
    crossed, back = D.cross_window(APPKIT)

    assert_nil crossed
    assert_equal APPKIT, back.as_raw.to_a.first
  end

  def test_a_projects_own_class_crosses_by_the_name_of_its_struct
    text, back = D.cross_window(Elsewhere::Win32WindowHandle.new(hwnd: 7, hinstance: nil))

    assert_equal "Win32(Win32WindowHandle { hwnd: 7, hinstance: None })", text
    assert_equal RWH::Win32WindowHandle.new(7), back.as_raw.to_a.first
    assert_equal "Win32(Win32WindowHandle { hwnd: 8, hinstance: Some(9) })", D.cross_window(MyWin32.new(8, 9)).first
    assert_equal "Xlib(XlibDisplayHandle { display: None, screen: 2 })", D.cross_display(Elsewhere::XlibDisplayHandle.new(nil, 2)).first
  end

  def test_what_is_no_handle_raises_type_error
    unnamed = Data.define(:hwnd, :hinstance).new(7, nil)
    [Elsewhere::MirWindowHandle.new(1), unnamed, 7, nil, RWH::WindowsDisplayHandle.new].each do |value|
      error = assert_raises(TypeError) { D.cross_window(value) }
      assert_equal "wrong argument type #{value.class} (expected a window handle)", error.message
    end
    error = assert_raises(TypeError) { D.cross_display(BasicObject.new) }
    assert_equal "wrong argument type BasicObject (expected a display handle)", error.message
  end

  # A project's class checks nothing as it is made, so the gem that reads it
  # does, as the gem's classes do in new.
  def test_a_projects_own_class_is_held_to_the_crates_types
    error = assert_raises(TypeError) { D.cross_window(Elsewhere::Win32WindowHandle.new(hwnd: 7.5, hinstance: nil)) }
    assert_equal "wrong argument type Float (expected Integer)", error.message
    assert_raises(TypeError) { D.cross_display(Elsewhere::XlibDisplayHandle.new(nil, Rational(1, 2))) }
    assert_raises(RangeError) { D.cross_window(Elsewhere::Win32WindowHandle.new(hwnd: 0, hinstance: nil)) }
  end

  def test_a_handle_that_lacks_a_field_raises_no_method_error
    error = assert_raises(NoMethodError) { D.cross_window(Elsewhere::AppKitWindowHandle.new(0x10)) }

    assert_equal :window_number, error.name
  end

  # Ruby's Kernel#display would answer for the field: it prints the object and
  # answers nil, which an Xlib display takes for its pointer.
  def test_a_handle_that_lacks_display_does_not_answer_with_ruby_s
    [Lacking::XlibDisplayHandle.new(screen: 0), Lacking::WaylandDisplayHandle.new(Object.new)].each do |handle|
      error = nil
      printed, = capture_io { error = assert_raises(NoMethodError) { D.cross_display(handle) } }

      assert_empty printed
      assert_equal :display, error.name
      assert_same handle, error.receiver
      assert_equal "undefined method 'display' for an instance of #{handle.class}", error.message
    end
  end

  # A handle with no pointer in it is one a crate may follow.
  def test_a_handle_without_a_pointer_is_lent_as_the_crates_own
    window, display = D.held(RWH::Win32WindowHandle.new(7), RWH::DisplayHandle.windows)

    assert_equal "Some(Ok(WindowHandle(Win32(Win32WindowHandle { hwnd: 7, hinstance: None }))))", window
    assert_equal "Some(Ok(DisplayHandle(Windows(WindowsDisplayHandle))))", display
    assert_equal %w[None None], D.held(nil, nil)
  end

  POINTERS = /\b0x/

  # No Integer in any field reaches a crate as a pointer it may follow.
  def test_every_handle_with_a_pointer_is_refused_where_a_crate_may_follow_it
    windows = WINDOWS.select { |_, text| text.match?(POINTERS) }
    displays = DISPLAYS.select { |_, text| text.match?(POINTERS) }

    assert_equal [10, 4], [windows.size, displays.size]
    windows.each_key { |handle| assert_refused(handle) { D.held(handle, nil) } }
    displays.each_key { |handle| assert_refused(handle) { D.held(nil, handle) } }
    (WINDOWS.keys - windows.keys).each { |handle| assert_match(/\ASome\(Ok/, D.held(handle, nil).first) }
    (DISPLAYS.keys - displays.keys).each { |handle| assert_match(/\ASome\(Ok/, D.held(nil, handle).last) }
  end

  private def assert_refused(handle, &)
    error = assert_raises(ArgumentError, &)
    assert_match(/\A#{variant_of(handle)}\(.*\) holds an address, and nothing can check that an Integer is one\z/, error.message)
  end

  def test_a_window_of_the_extensions_is_a_window_handle_in_ruby
    handle = D.window(7)

    assert_instance_of RWH::WindowHandle, handle
    assert_equal RWH::Win32WindowHandle.new(7), handle.as_raw.to_a.first
    assert_equal RWH::DisplayHandle.windows, D.display
  end

  def test_a_window_with_no_handle_raises_the_crates_error
    error = assert_raises(RWH::HandleError::Unavailable) { D.window(0) }

    assert_equal "the underlying handle is not available", error.message
  end

  def test_an_error_crosses_and_comes_back
    [RWH::HandleError::NotSupported, RWH::HandleError::Unavailable].each do |variant|
      name, back = D.cross_error(variant.new)

      assert_equal variant.name.split("::").last, name
      assert_instance_of variant, back
    end
    assert_raises(TypeError) { D.cross_error(StandardError.new) }
  end

  def test_a_panic_in_the_work_is_a_ruby_exception
    error = assert_raises(RuntimeError) { D.panics(RWH::Win32WindowHandle.new(7)) }

    assert_equal "the work with a raw-window-handle handle panicked: boom", error.message
  end

  # A panic that reaches magnus is Ruby's fatal, which ends the process.
  def test_a_panic_in_a_handle_method_is_a_ruby_exception
    %i[panicking_window panicking_display].each do |method|
      error = assert_raises(RuntimeError) { D.public_send(method) }

      assert_equal "the work with a raw-window-handle handle panicked: boom", error.message
    end
  end

  # The work can end only if another Ruby thread runs meanwhile.
  def test_other_threads_run_during_the_work
    releaser = Thread.new do
      sleep 0.05
      D.release
    end

    assert D.wait_for_release(RWH::Win32WindowHandle.new(7)), "the work held the GVL"
    releaser.join
  end

  # An interrupt that is pending as the work ends takes effect.
  def test_an_interrupt_during_the_work_takes_effect
    waiter = Thread.new { D.wait_for_release(RWH::Win32WindowHandle.new(7)) }
    waiter.report_on_exception = false
    sleep 0.05
    waiter.raise(IOError, "stop")
    D.release

    assert_equal "stop", assert_raises(IOError) { waiter.value }.message
  end
end
