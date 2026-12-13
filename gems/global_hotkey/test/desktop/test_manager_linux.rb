# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# X11's grabs, which only Linux has, so the file runs there and nowhere
# else. The manager grabs keys on the suite's private X server.
return unless HotkeySuite::PLATFORM == :linux

# Registering real hotkeys with the private X server. Each test that
# registers in this process unregisters what it registered.
class TestManagerLinux < Minitest::Test
  include HotkeySuite
  include RegisteringTests

  Error = GlobalHotkey::Error
  Code = Hotkey::Code

  def setup
    require_x_server
    super
  end

  # 0.11.0 maps NumpadEnter and NumpadEqual to their keypad keysyms, and
  # Quote to the apostrophe, where 0.9.0 had none for the first two and
  # leftsinglequotemark for Quote (x11/mod.rs:383, :424-425). The private
  # X server's keymap has the three new keysyms and not the old one.
  def test_linux_registers_the_keypad_enter_and_equal_and_the_quote
    [Code::NumpadEnter, Code::NumpadEqual, Code::Quote].each do |code|
      assert_nil register(unusual(code)), code.to_s
    end
  end

  # A freed manager's Drop ends its X11 thread and closes its connection,
  # which releases its grabs, so another manager can grab the same keys.
  # The hotkey is one no test in this process grabs: an unregister here
  # may not have reached the X server yet (the next test).
  def test_linux_a_freed_managers_grab_is_released
    registered, = in_child(<<~RUBY, XServer.env)
      HOTKEY = Ferro::GlobalHotkey::Hotkey::HotKey.from_str("ctrl+alt+shift+super+F24")
      def grab
        Ferro::GlobalHotkey::GlobalHotKeyManager.new.register(HOTKEY)
        nil
      end
      grab
      other = Ferro::GlobalHotkey::GlobalHotKeyManager.new
      # Ruby's collector scans the stack conservatively, so the first
      # manager may outlive one GC; try again until a deadline.
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      begin
        GC.start
        sleep 0.2
        other.register(HOTKEY).inspect.tap { other.unregister(HOTKEY) }
      rescue Ferro::GlobalHotkey::Error::AlreadyRegistered => e
        retry if Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
        e.class.name
      end
    RUBY
    assert_equal "nil", registered
  end

  # global-hotkey's X11 unregister sends its ungrabs without waiting for
  # an answer (x11/mod.rs:211-215), and x11rb sends a request only when a
  # later one waits for its reply, so the X server releases the keys only
  # at that manager's next register. Until then another client cannot grab
  # them.
  def test_linux_an_unregister_reaches_the_x_server_with_the_next_register
    attempts, = in_child(<<~RUBY, XServer.env)
      hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.from_str("ctrl+alt+shift+super+F24")
      first = Ferro::GlobalHotkey::GlobalHotKeyManager.new
      second = Ferro::GlobalHotkey::GlobalHotKeyManager.new
      first.register(hotkey)
      first.unregister(hotkey)
      sleep 0.5
      attempt = lambda do
        second.register(hotkey).inspect.tap { second.unregister(hotkey) }
      rescue Ferro::GlobalHotkey::Error::AlreadyRegistered => e
        e.class.name
      end
      before = attempt.call
      # Any register flushes; this one grabs keys no test in the parent
      # process grabs, whose own unflushed ungrabs could still hold them.
      first.register(Ferro::GlobalHotkey::Hotkey::HotKey.from_str("ctrl+shift+F18"))
      [before, attempt.call]
    RUBY
    assert_equal ["Ferro::GlobalHotkey::Error::AlreadyRegistered", "nil"], attempts
  end

  # Another X client's grab of the same keys is X's BadAccess, which
  # global-hotkey reports as AlreadyRegistered (x11/mod.rs:153-169). The
  # key is one no other test class in this process grabs, since another
  # class's manager may not have sent its ungrab yet (the test above).
  def test_linux_another_managers_grab_is_already_registered
    hotkey = unusual(Code::KeyQ)
    register(hotkey)
    other = GlobalHotkey::GlobalHotKeyManager.new

    error = assert_raises(Error::AlreadyRegistered) { other.register(hotkey) }
    assert_equal [hotkey], error.to_a
  end

  # Without an X server global-hotkey's thread stops at once, and every
  # call returns as if it had worked (x11/mod.rs:31-53, 227-231).
  def test_linux_without_an_x_server_registering_returns
    value, = in_child(<<~RUBY, "DISPLAY" => ":9999", "WAYLAND_DISPLAY" => nil)
      hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.from_str("ctrl+alt+shift+super+F19")
      Ferro::GlobalHotkey::GlobalHotKeyManager.new.register(hotkey).inspect
    RUBY
    assert_equal "nil", value
  end
end
