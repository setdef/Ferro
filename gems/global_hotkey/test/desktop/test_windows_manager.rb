# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# The window these tests cover is the manager's Win32 window, which only
# Windows has, so the file runs there and nowhere else.
return unless HotkeySuite::PLATFORM == :windows

# A Windows manager used from a thread other than the one that made it
# (gems/global_hotkey/docs/contributors/design.md, "The Windows manager and
# Send" and "Dropping a manager"). Each test
# runs in a child whose main thread makes the manager. Win32 fails a
# hotkey call on a window another thread made, so global-hotkey answers an
# error and the hotkey stays as it was. A manager the collector frees on
# another thread keeps its hotkeys until its owner next calls the native
# layer, and loses them then.
class TestWindowsManager < Minitest::Test
  include HotkeySuite

  Error = GlobalHotkey::Error

  # The child's setup: Win32's view of a hotkey, apart from the
  # manager's. RegisterHotKey with no window registers a hotkey for the
  # calling thread, and Windows fails it with error 1409 while another
  # window holds the same modifiers and key, so it shows whether the
  # manager's window still holds them.
  PRELUDE = <<~RUBY
    require "fiddle"
    require "fiddle/import"

    module User32
      extend Fiddle::Importer
      dlload "user32.dll"
      extern "int RegisterHotKey(void*, int, unsigned int, unsigned int)"
      extern "int UnregisterHotKey(void*, int)"
    end

    G = Ferro::GlobalHotkey
    HOTKEY = G::Hotkey::HotKey.from_str("ctrl+alt+shift+F24")

    # Whether some window holds HOTKEY: MOD_ALT | MOD_CONTROL | MOD_SHIFT
    # and VK_F24 (winuser.h).
    def held?
      free = User32.RegisterHotKey(nil, 1, 0x7, 0x87) != 0
      User32.UnregisterHotKey(nil, 1) if free
      !free
    end

    # The class and message of the error +block+ raises on a second
    # thread, or nil.
    def raised_elsewhere(&block)
      Thread.new { block.call }.value
      nil
    rescue G::Error => e
      [e.class.name.split("::").last, e.message]
    end
  RUBY

  private def run_child(script)
    in_child(PRELUDE + script)
  end

  # RegisterHotKey fails for a window another thread made, with error 1408,
  # ERROR_WINDOW_OF_OTHER_THREAD, which global-hotkey returns as OsError
  # (windows/mod.rs:105-115).
  def test_register_and_register_all_from_another_thread_are_os_errors_and_register_nothing
    (register, register_all, held), = run_child(<<~RUBY)
      manager = G::GlobalHotKeyManager.new
      register = raised_elsewhere { manager.register(HOTKEY) }
      register_all = raised_elsewhere { manager.register_all([HOTKEY]) }
      [register, register_all, held?]
    RUBY

    assert_equal "OsError", register.first
    assert_match(/\(os error 1408\)\z/, register.last)
    assert_equal register, register_all
    refute held, "the failed calls registered the hotkey"
  end

  # UnregisterHotKey fails for such a window too, and global-hotkey
  # reports it as FailedToUnRegister (windows/mod.rs:129-145). The hotkey
  # stays registered, and its owner thread still unregisters it.
  def test_unregister_and_unregister_all_from_another_thread_fail_and_unregister_nothing
    (unregister, unregister_all, held, again, after), = run_child(<<~RUBY)
      manager = G::GlobalHotKeyManager.new
      manager.register(HOTKEY)
      unregister = raised_elsewhere { manager.unregister(HOTKEY) }
      unregister_all = raised_elsewhere { manager.unregister_all([HOTKEY]) }
      held = held?
      again = begin
        manager.register(HOTKEY)
      rescue G::Error => e
        e.class.name.split("::").last
      end
      manager.unregister(HOTKEY)
      [unregister, unregister_all, held, again, held?]
    RUBY

    assert_equal "FailedToUnRegister", unregister.first
    assert_match(/\AFailed to unregister hotkey: HotKey \{/, unregister.last)
    assert_equal unregister, unregister_all
    assert held, "the failed calls unregistered the hotkey"
    assert_equal "AlreadyRegistered", again
    refute after, "the owner thread could not unregister it"
  end

  # Ruby frees the manager on the thread that sweeps it, here a second
  # thread. Win32's DestroyWindow cannot destroy another thread's window,
  # so Owned (ext/ferro_global_hotkey/src/owned.rs) keeps the manager until
  # its owner thread next calls the native layer, and the window and its
  # hotkey stay until then. A fiber makes the manager so that no stale
  # reference on the stack keeps it alive, and a WeakMap shows the
  # collector freed it.
  def test_a_manager_the_collector_frees_on_another_thread_keeps_its_hotkey_until_its_owner_calls
    (freed, during, after), = run_child(<<~RUBY)
      weak = ObjectSpace::WeakMap.new
      Fiber.new do
        manager = G::GlobalHotKeyManager.new
        weak[manager.instance_variable_get(:@manager)] = true
        manager.register(HOTKEY)
      end.resume
      freed = Thread.new do
        20.times.any? do
          GC.start(full_mark: true, immediate_sweep: true)
          weak.keys.empty?
        end
      end.value
      during = held?
      G::GlobalHotKeyManager.new
      [freed, during, held?]
    RUBY

    assert freed, "the collector did not free the manager"
    assert during, "the hotkey was released off the owner's thread"
    refute after, "the owner's next native call did not release the hotkey"
  end
end
