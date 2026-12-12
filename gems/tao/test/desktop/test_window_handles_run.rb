# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# A window's raw handles (tao 0.38.0 src/window.rs:1431-1447), read in a
# child Ruby that has the window open, and checked against the system that
# owns the window: what the handle names must be that window, since a
# handle that names no window, or another's, would send a dialog's parent
# nowhere (docs/contributors/design/repository.md, "Window handles between
# gems").
class TestWindowHandlesRun < Minitest::Test
  include TaoSuite

  PRELUDE = <<~RUBY
    include Ferro::Tao
    event_loop = EventLoop.new
    window = WindowBuilder.new.with_title("ferro-tao handles").build(event_loop)
  RUBY

  # Windows: IsWindow says the HWND names a live window, GetWindowTextW
  # that it is the one built here, and the window's process and module that
  # tao's GWLP_HINSTANCE is the extension's own: tao takes it from the
  # linker's __ImageBase, which is the DLL that holds tao, not ruby.exe
  # (tao 0.38.0 src/platform_impl/windows/util.rs:401-414).
  WIN32 = <<~RUBY
    require "fiddle"
    user32 = Fiddle.dlopen("user32.dll")
    kernel32 = Fiddle.dlopen("kernel32.dll")
    function = ->(library, name, arguments, result = Fiddle::TYPE_INT) { Fiddle::Function.new(library[name], arguments, result) }
    is_window = function.(user32, "IsWindow", [Fiddle::TYPE_INTPTR_T])
    window_text = function.(user32, "GetWindowTextW", [Fiddle::TYPE_INTPTR_T, Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT])
    process_of = function.(user32, "GetWindowThreadProcessId", [Fiddle::TYPE_INTPTR_T, Fiddle::TYPE_VOIDP])
    module_handle = function.(kernel32, "GetModuleHandleW", [Fiddle::TYPE_VOIDP], Fiddle::TYPE_INTPTR_T)
    handle = window.window_handle
    buffer = Fiddle::Pointer.malloc(512)
    length = window_text.(handle.hwnd, buffer, 128)
    process = Fiddle::Pointer.malloc(4)
    process_of.(handle.hwnd, process)
    [is_window.(handle.hwnd), buffer[0, length * 2].force_encoding("UTF-16LE").encode("UTF-8"),
      process[0, 4].unpack1("L") == Process.pid, handle.hinstance == module_handle.("ferro_tao.so\\0".encode("UTF-16LE"))]
  RUBY

  # macOS: the app, found through objc_msgSend, answers the window with
  # the handle's number, and the window has the title it was built with.
  APPKIT = <<~RUBY
    require "fiddle"
    objc = Fiddle.dlopen("/usr/lib/libobjc.A.dylib")
    Fiddle.dlopen("/System/Library/Frameworks/AppKit.framework/AppKit")
    selector = Fiddle::Function.new(objc["sel_registerName"], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
    named = Fiddle::Function.new(objc["objc_getClass"], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
    send_none = Fiddle::Function.new(objc["objc_msgSend"], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
    send_long = Fiddle::Function.new(objc["objc_msgSend"], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_LONG], Fiddle::TYPE_VOIDP)
    app = send_none.(named.("NSApplication"), selector.("sharedApplication"))
    handle = window.window_handle
    found = send_long.(app, selector.("windowWithWindowNumber:"), handle.window_number)
    title = Fiddle::Pointer.new(send_none.(send_none.(found, selector.("title")), selector.("UTF8String")).to_i).to_s
    [found.to_i.zero?, title]
  RUBY

  # What the system says of the window, as each system tells it. Linux
  # binds nothing yet (docs/contributors/design.md, "A window's raw
  # handles").
  WITNESS = {
    windows: WIN32,
    macos: APPKIT,
    linux: "begin; window.window_handle; rescue NotImplementedError => e; e.class.name; end",
  }.freeze

  EXPECTED = {
    windows: [1, "ferro-tao handles", true, true],
    macos: [false, "ferro-tao handles"],
    linux: "NotImplementedError",
  }.freeze

  KINDS = {
    windows: %w[Ferro::Tao::Win32WindowHandle Ferro::Tao::WindowsDisplayHandle],
    macos: %w[Ferro::Tao::AppKitWindowHandle Ferro::Tao::AppKitDisplayHandle],
    linux: %w[NotImplementedError NotImplementedError],
  }.freeze

  # What a call raises after the window is dropped, and from another thread.
  DROPPED = { windows: "IOError", macos: "IOError", linux: "NotImplementedError" }.freeze
  OTHER_THREAD = { windows: "ThreadError", macos: "ThreadError", linux: "NotImplementedError" }.freeze

  private def run_scenario(script)
    answer_of(PRELUDE + script)
  end

  def test_the_window_handle_names_the_window_to_the_system
    assert_equal EXPECTED.fetch(PLATFORM), run_scenario("#{WITNESS.fetch(PLATFORM)}\n")
  end

  def test_the_handles_are_frozen_values_of_the_classes_the_system_has
    assert_equal [*KINDS.fetch(PLATFORM), true, true], run_scenario(<<~RUBY)
      handles = [:window_handle, :display_handle].map do |name|
        value = window.public_send(name)
        [value.class.name, value.frozen?]
      rescue NotImplementedError => e
        [e.class.name, true]
      end
      handles.transpose.flatten
    RUBY
  end

  def test_a_dropped_window_has_no_handles
    assert_equal [DROPPED.fetch(PLATFORM)] * 2, run_scenario(<<~RUBY)
      window.drop
      [:window_handle, :display_handle].map { |name| begin; window.public_send(name); rescue Exception => e; e.class.name; end }
    RUBY
  end

  def test_a_window_answers_its_handles_on_the_thread_that_built_it
    assert_equal [OTHER_THREAD.fetch(PLATFORM)] * 2, run_scenario(<<~RUBY)
      [:window_handle, :display_handle].map { |name| Thread.new { begin; window.public_send(name); rescue Exception => e; e.class.name; end }.value }
    RUBY
  end
end
