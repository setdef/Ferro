# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The dialogs are AppKit's, which only macOS has, so the file runs there and
# nowhere else.
return unless RfdSuite::PLATFORM == :macos

# Real macOS dialogs that close themselves. While the dialog runs its modal
# loop on the main thread, another Ruby thread asks AppKit, through Fiddle,
# to run -[NSApplication abortModal] on the main thread, as rfd's dialog
# never would on its own. That thread runs only if the dialog released the
# GVL, so a dialog that held it would never close, and the watchdog would
# fail the test. Each runs in a child process, since an abort still queued
# when the dialog closes would close the next one. rfd's free message
# alert takes no abortModal, so its test leaves it to close with its child.
class TestMacosDialogs < Minitest::Test
  include RfdSuite

  # Defines AppKit.abort_modal_until in the child: sends abortModal to the
  # main thread every quarter second until the block's flag is set, and
  # counts the sends.
  APPKIT = <<~RUBY
    require "fiddle"
    module AppKit
      OBJC = Fiddle.dlopen("/usr/lib/libobjc.A.dylib")
      KIT = Fiddle.dlopen("/System/Library/Frameworks/AppKit.framework/AppKit")
      SEL = Fiddle::Function.new(OBJC["sel_registerName"], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
      SEND = Fiddle::Function.new(OBJC["objc_msgSend"],
        [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_CHAR],
        Fiddle::TYPE_VOIDP)

      def self.abort_modal_until(done)
        Thread.new do
          sends = 0
          until done.call
            sleep 0.25
            app = Fiddle::Pointer.new(KIT["NSApp"]).ptr
            next if app.null?

            SEND.call(app, SEL.call("performSelectorOnMainThread:withObject:waitUntilDone:"),
              SEL.call("abortModal"), nil, 0)
            sends += 1
          end
          sends
        end
      end
    end
  RUBY

  # Defines AppKit.run_with in the child: makes an app with no Dock icon
  # or menu bar (and, with +window+, an NSWindow it never orders front),
  # runs its event loop on the main thread, and calls the block there from
  # inside the loop, through an Objective-C method whose body is a Fiddle
  # closure. -[NSApplication run] never returns, so the block's value goes
  # to standard output as JSON, as in_child reads it, and the child exits.
  # Fiddle calls -run with the GVL released and takes it back to run the
  # closure.
  RUN_LOOP = <<~RUBY
    require "fiddle"
    require "fiddle/closure"
    module AppKit
      OBJC = Fiddle.dlopen("/usr/lib/libobjc.A.dylib")
      KIT = Fiddle.dlopen("/System/Library/Frameworks/AppKit.framework/AppKit")
      SEL = Fiddle::Function.new(OBJC["sel_registerName"], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
      CLASS = Fiddle::Function.new(OBJC["objc_getClass"], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
      SEND = Fiddle::Function.new(OBJC["objc_msgSend"], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP)
      SEND_LONG = Fiddle::Function.new(OBJC["objc_msgSend"],
        [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_LONG], Fiddle::TYPE_VOIDP)
      SEND_ON_MAIN = Fiddle::Function.new(OBJC["objc_msgSend"],
        [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_CHAR],
        Fiddle::TYPE_VOIDP)
      NEW_CLASS = Fiddle::Function.new(OBJC["objc_allocateClassPair"],
        [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T], Fiddle::TYPE_VOIDP)
      ADD_METHOD = Fiddle::Function.new(OBJC["class_addMethod"],
        [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_CHAR)
      REGISTER = Fiddle::Function.new(OBJC["objc_registerClassPair"], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOID)
      PROHIBITED = 2

      def self.run_with(window:, &block)
        app = SEND.call(CLASS.call("NSApplication"), SEL.call("sharedApplication"))
        SEND_LONG.call(app, SEL.call("setActivationPolicy:"), PROHIBITED)
        SEND.call(SEND.call(CLASS.call("NSWindow"), SEL.call("alloc")), SEL.call("init")) if window
        tick = Fiddle::Closure::BlockCaller.new(Fiddle::TYPE_VOID, [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP]) do
          $stdout.binmode.write(JSON.generate(block.call))
          $stdout.flush
          Process.exit!(0)
        end
        klass = NEW_CLASS.call(CLASS.call("NSObject"), "FerroRfdTick", 0)
        ADD_METHOD.call(klass, SEL.call("tick"), tick, "v@:")
        REGISTER.call(klass)
        target = SEND.call(SEND.call(klass, SEL.call("alloc")), SEL.call("init"))
        SEND_ON_MAIN.call(target, SEL.call("performSelectorOnMainThread:withObject:waitUntilDone:"),
          SEL.call("tick"), nil, 0)
        SEND.call(app, SEL.call("run"))
      end
    end
  RUBY

  # With a running app and a window, an AsyncFileDialog started on the main
  # thread begins a sheet and returns at once; the sheet finishes in a
  # completion handler on the main thread's run loop
  # (src/backend/macos/modal_future.rs:79-103), so a Future#value there
  # would wait on itself. It raises ThreadError at once instead
  # (ext/ferro_rfd_core/src/platform.rs, refuse_wait).
  def test_waiting_on_the_main_thread_for_a_sheet_raises_thread_error
    message, = in_child(<<~RUBY)
      #{RUN_LOOP}
      AppKit.run_with(window: true) do
        future = Ferro::Rfd::AsyncFileDialog.new.set_title("ferro-rfd test: this closes with its process").pick_file
        future.value
        "value returned"
      rescue ThreadError => e
        e.message
      end
    RUBY

    assert_equal "waiting on the main thread would deadlock: this dialog finishes on the main thread's run " \
      "loop, so start it on the main thread and wait for it on another (rfd src/lib.rs:79-86)", message
  end

  # With a running app and no window, rfd's AsyncFileDialog started off the
  # main thread has no sheet to begin and no main thread to fall back to,
  # and panics (src/backend/macos/modal_future.rs:104-119), which no check
  # beforehand finds. The gem catches the panic, which it knows by its
  # whole text, and raises ThreadError with it, as it does for the same
  # call with no running app.
  def test_rfds_off_main_panic_with_a_running_app_raises_thread_error
    (error_class, message), = in_child(<<~RUBY)
      #{RUN_LOOP}
      AppKit.run_with(window: false) do
        Thread.new do
          Ferro::Rfd::AsyncFileDialog.new.pick_file
          ["none"]
        rescue StandardError => e
          [e.class.name, e.message]
        end.value
      end
    RUBY

    assert_equal "ThreadError", error_class
    assert_equal "Fallback Sync Dialog Must Be Spawned On Main Thread (Why? If async dialog is unsupported in this " \
      "env, it also means that spawning dialogs outside of main thread is also inpossible", message
  end

  def test_a_sync_dialog_releases_the_gvl_and_returns_nil_when_aborted
    (result, sends), = in_child(<<~RUBY)
      #{APPKIT}
      done = false
      aborter = AppKit.abort_modal_until(-> { done })
      result = Ferro::Rfd::FileDialog.new.set_title("ferro-rfd test: this closes itself").pick_file
      done = true
      [result, aborter.value]
    RUBY

    assert_nil result
    assert_operator sends, :>=, 1
  end

  def test_pick_files_returns_nil_when_aborted
    (result,), = in_child(<<~RUBY)
      #{APPKIT}
      done = false
      aborter = AppKit.abort_modal_until(-> { done })
      result = Ferro::Rfd::FileDialog.new.pick_files
      done = true
      [result, aborter.value]
    RUBY

    assert_nil result
  end

  # Without a running application, rfd falls back to a modal there and
  # then, inside pick_folder (src/backend/macos/modal_future.rs:104-119),
  # printing a note; the Future is finished before value is called.
  def test_an_async_dialog_without_an_app_runs_when_started
    (sends_before_value, result), errors = in_child(<<~RUBY)
      #{APPKIT}
      done = false
      aborter = AppKit.abort_modal_until(-> { done })
      future = Ferro::Rfd::AsyncFileDialog.new.pick_folder
      done = true
      sends = aborter.value
      [sends, future.value]
    RUBY

    assert_operator sends_before_value, :>=, 1
    assert_nil result
    assert_includes errors, "I will fallback to sync dialog for you."
  end
end
