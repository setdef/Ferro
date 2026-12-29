# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "test_helper"
require "dependent_extension"

# The lookup by number reaches AppKit, which only macOS has, so the file runs
# there and nowhere else.
return unless HandleSuite::PLATFORM == :macos

# An AppKitWindowHandle names its window by number, and the gem looks the
# window up on the main thread as it is used
# (gems/raw_window_handle/docs/contributors/design.md, "AppKit windows by
# number"). Each test runs in a child Ruby that makes, through Fiddle, an
# NSApplication with the Prohibited activation policy and an NSWindow it never
# orders front, so nothing appears on screen.
class TestAppkit < Minitest::Test
  include HandleSuite

  # Defines AppKit in the child: just enough Objective-C, through Fiddle,
  # to make an app and a window and to read them back.
  KIT = <<~RUBY
    require "fiddle"
    module AppKit
      OBJC = Fiddle.dlopen("/usr/lib/libobjc.A.dylib")
      KIT = Fiddle.dlopen("/System/Library/Frameworks/AppKit.framework/AppKit")
      SEL = Fiddle::Function.new(OBJC["sel_registerName"], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
      CLASS = Fiddle::Function.new(OBJC["objc_getClass"], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
      SEND = Fiddle::Function.new(OBJC["objc_msgSend"], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
      SEND_LONG = Fiddle::Function.new(OBJC["objc_msgSend"], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_LONG)
      SEND_WITH = Fiddle::Function.new(OBJC["objc_msgSend"],
        [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
      PROHIBITED = 2

      def self.send(object, selector, argument = nil)
        argument.nil? ? SEND.call(object, SEL.call(selector)) : SEND_WITH.call(object, SEL.call(selector), argument)
      end

      # The app, made with no Dock icon or menu bar.
      def self.app
        app = send(CLASS.call("NSApplication"), "sharedApplication")
        send(app, "setActivationPolicy:", PROHIBITED)
        app
      end

      # A window that is never ordered front, and so never shown.
      def self.window
        send(send(CLASS.call("NSWindow"), "alloc"), "init")
      end

      def self.number(window)
        SEND_LONG.call(window, SEL.call("windowNumber"))
      end

      def self.content_view(window)
        send(window, "contentView").to_i
      end

      def self.app_exists?
        !Fiddle::Pointer.new(KIT["NSApp"]).ptr.null?
      end

      LIBC = Fiddle.dlopen(nil)
      MUTEX_INIT = Fiddle::Function.new(LIBC["pthread_mutex_init"], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT)
      MUTEX_LOCK = Fiddle::Function.new(LIBC["pthread_mutex_lock"], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT)
      MUTEX_UNLOCK = Fiddle::Function.new(LIBC["pthread_mutex_unlock"], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT)
      DISPATCH_ASYNC = Fiddle::Function.new(LIBC["dispatch_async_f"],
        [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOID)

      # A pthread mutex, for holding the main queue: 64 bytes is
      # pthread_mutex_t on macOS.
      def self.mutex
        mutex = Fiddle::Pointer.malloc(64)
        MUTEX_INIT.call(mutex, nil)
        mutex
      end

      # Keeps the main queue busy until +mutex+, which this thread holds,
      # is unlocked: dispatch_async_f(dispatch_get_main_queue(), mutex,
      # pthread_mutex_lock).
      def self.block_main_queue_on(mutex)
        DISPATCH_ASYNC.call(LIBC["_dispatch_main_q"], mutex, LIBC["pthread_mutex_lock"])
      end

      # Runs the main run loop once, so that AppKit finishes what a close
      # left to it.
      def self.drain
        CORE.call(DEFAULT_MODE, 0.01, 0)
      end
      FOUNDATION = Fiddle.dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
      CORE = Fiddle::Function.new(FOUNDATION["CFRunLoopRunInMode"], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_DOUBLE, Fiddle::TYPE_INT], Fiddle::TYPE_INT)
      DEFAULT_MODE = Fiddle::Pointer.new(FOUNDATION["kCFRunLoopDefaultMode"]).ptr

      def self.running?
        (SEND_LONG.call(app, SEL.call("isRunning")) & 0xFF) == 1
      end
    end

    def refusal
      yield
      nil
    rescue ArgumentError, ThreadError => error
      "\#{error.class}: \#{error.message}"
    end
  RUBY

  def with_kit(script)
    in_child("require #{DependentExtension.path.dump}\nR = Ferro::RawWindowHandle\nD = FerroRawWindowHandleDependent\n#{KIT}\n#{script}")
  end

  def test_a_number_leads_to_the_windows_content_view
    debugs, view = with_kit(<<~RUBY)
      AppKit.app
      window = AppKit.window
      handle = R::AppKitWindowHandle.new(AppKit.number(window))
      raw = R::RawWindowHandle.from(handle)
      [[handle.debug, raw.debug, R::WindowHandle.borrow_raw(raw).debug, D.held(handle, nil).first], AppKit.content_view(window)]
    RUBY

    struct = "AppKitWindowHandle { ns_view: 0x#{view.to_s(16)} }"
    assert_equal [struct, "AppKit(#{struct})", "WindowHandle(AppKit(#{struct}))", "Some(Ok(WindowHandle(AppKit(#{struct}))))"], debugs
  end

  # Another gem gives Ruby its window by the view its crate has, and any gem
  # leads back to the same view.
  def test_a_view_becomes_its_windows_number_and_leads_back
    number, expected, text, view = with_kit(<<~RUBY)
      AppKit.app
      window = AppKit.window
      handle = D.view(AppKit.content_view(window))
      [handle.as_raw.to_a.first.window_number, AppKit.number(window), D.held(handle, nil).first, AppKit.content_view(window)]
    RUBY

    assert_equal expected, number
    assert_includes text, "ns_view: 0x#{view.to_s(16)} "
  end

  # The window may close between: its number then names no window.
  def test_a_window_closed_since_its_handle_was_made_is_refused
    before, after, number = with_kit(<<~RUBY)
      AppKit.app
      window = AppKit.window
      number = AppKit.number(window)
      handle = D.view(AppKit.content_view(window))
      before = refusal { D.held(handle, nil) }
      AppKit.send(window, "close")
      10.times { AppKit.drain }
      [before, refusal { D.held(handle, nil) }, number]
    RUBY

    assert_nil before
    assert_equal "ArgumentError: no window of this app has window number #{number}", after
  end

  # A view in no window, and one inside a window's content view, whose number
  # would lead back to another view.
  def test_a_view_that_is_no_windows_content_view_is_refused
    messages = with_kit(<<~RUBY)
      AppKit.app
      loose, inner = 2.times.map { AppKit.send(AppKit.send(AppKit::CLASS.call("NSView"), "alloc"), "init") }
      AppKit.send(AppKit.send(AppKit.window, "contentView"), "addSubview:", inner)
      [refusal { D.view(loose.to_i) }, refusal { D.view(inner.to_i) }]
    RUBY

    assert_equal ["ArgumentError: the NSView is not the content view of a window"] * 2, messages
  end

  def test_a_number_that_names_no_window_is_refused
    messages, number = with_kit(<<~RUBY)
      AppKit.app
      number = AppKit.number(AppKit.window) + 1000
      [[number, 0, -1, 2 ** 62].map { |each| refusal { D.held(R::AppKitWindowHandle.new(each), nil) } }, number]
    RUBY

    assert_equal [number, 0, -1, 2 ** 62].map { |each| "ArgumentError: no window of this app has window number #{each}" }, messages
  end

  def test_a_window_without_a_content_view_is_refused
    message, number = with_kit(<<~RUBY)
      AppKit.app
      window = AppKit.window
      AppKit.send(window, "setContentView:", Fiddle::NULL)
      [refusal { R::AppKitWindowHandle.new(AppKit.number(window)).debug }, AppKit.number(window)]
    RUBY

    assert_equal "ArgumentError: window number #{number} has no content view", message
  end

  # Without an NSApplication there is no window to find, and the lookup does
  # not make one, as +[NSApplication sharedApplication] would.
  def test_without_an_app_no_number_names_a_window
    message, app_exists = with_kit("[refusal { R::AppKitWindowHandle.new(1).debug }, AppKit.app_exists?]")

    assert_equal "ArgumentError: no window of this app has window number 1", message
    refute app_exists
  end

  def test_another_thread_without_a_running_app_is_refused
    messages = with_kit(<<~RUBY)
      AppKit.app
      window = AppKit.window
      handle = R::AppKitWindowHandle.new(AppKit.number(window))
      view = AppKit.content_view(window)
      Thread.new { [refusal { handle.debug }, refusal { D.view(view) }] }.value
    RUBY

    assert_equal [
"ThreadError: an AppKitWindowHandle is looked up on the main thread, " \
  "and no NSApplication runs to reach it from this one",
] * 2, messages
  end

  # Another thread reaches the window through the running app's main thread,
  # and holds no GVL while it waits. The proof is by order, not by rate: the
  # main queue stays blocked until a second Ruby thread unlocks a mutex, and
  # that thread waits to do so until debug has started. debug can finish only
  # if that thread ran meanwhile; a wait that held the GVL would never end,
  # and the child would be killed. Fiddle releases the GVL while
  # -[NSApplication run] runs, which never returns, so a thread writes the
  # answer and ends the child itself.
  def test_another_thread_waits_for_the_running_apps_main_thread_without_the_gvl
    order, debug, view = with_kit(<<~RUBY)
      app = AppKit.app
      window = AppKit.window
      Thread.new do
        sleep 0.1 until AppKit.running?
        order = Queue.new
        mutex = AppKit.mutex
        locked = Queue.new
        looking = Queue.new
        releaser = Thread.new do
          AppKit::MUTEX_LOCK.call(mutex)
          locked << true
          looking.pop
          sleep 0.1
          order << :released
          AppKit::MUTEX_UNLOCK.call(mutex)
        end
        locked.pop
        AppKit.block_main_queue_on(mutex)
        looking << true
        debug = R::AppKitWindowHandle.new(AppKit.number(window)).debug
        order << :debugged
        releaser.join
        $stdout.binmode.write(JSON.generate([[order.pop, order.pop], debug, AppKit.content_view(window)]))
        $stdout.flush
        exit!(0)
      end
      AppKit.send(app, "run")
    RUBY

    assert_equal %w[released debugged], order
    assert_equal "AppKitWindowHandle { ns_view: 0x#{view.to_s(16)} }", debug
  end
end
