# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# These tests cover the manager Carbon's handler belongs to, which only
# macOS has, so the file runs there and nowhere else.
return unless HotkeySuite::PLATFORM == :macos

# A manager made on a Thread that has ended, then freed by the collector.
# A Rust manager dropped when its thread's scope ends unregisters its hotkeys
# and removes Carbon's handler (macos/mod.rs:312-330), so a new manager can
# be made afterwards. A manager's Carbon handler and hot keys belong to the
# process, not to the thread that made it, so on macOS owned.rs drops the
# manager at the next native call on any thread (`Binding::Deferred`),
# whether or not its owner thread has ended. Only on Windows, whose window
# ends with its thread, does a manager whose owner has ended never drop.
#
# The collector takes any word on a running thread's stack that looks like an
# object for a reference, and a call can leave one there, so a manager made on
# the main thread is made in a fiber, whose stack goes when the fiber ends.
# The Ruby manager holds a native one, which the collector can keep after
# it, so each test waits for both.
class TestManagerOwnerThread < Minitest::Test
  include HotkeySuite

  # The control: the same, with the manager made on the main thread, which
  # passes, so the failure below is the ended thread's.
  def test_macos_control_a_manager_made_on_the_main_thread_and_freed_makes_room
    result, = in_child(<<~RUBY)
      mods = Ferro::GlobalHotkey::Hotkey::Modifiers
      hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.new(
        mods::CONTROL | mods::ALT | mods::SHIFT | mods::META, Ferro::GlobalHotkey::Hotkey::Code::F19
      )
      klass = Ferro::GlobalHotkey::GlobalHotKeyManager
      native = Ferro::GlobalHotkey.const_get(:Native)::Manager
      Fiber.new { klass.new.register(hotkey); nil }.resume
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      collected = false
      until collected || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        GC.start(full_mark: true, immediate_sweep: true)
        collected = [klass, native].all? { |kind| ObjectSpace.each_object(kind).none? }
      end
      if !collected
        "not collected"
      else
        begin
          klass.new.register(hotkey)
          "ok"
        rescue => e
          e.class.name + ": " + e.message
        end
      end
    RUBY
    skip "the collector kept the manager" if result == "not collected"
    assert_equal "ok", result
  end

  def test_macos_a_manager_whose_thread_ended_and_was_freed_makes_room_for_a_new_one
    result, = in_child(<<~RUBY)
      mods = Ferro::GlobalHotkey::Hotkey::Modifiers
      hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.new(
        mods::CONTROL | mods::ALT | mods::SHIFT | mods::META, Ferro::GlobalHotkey::Hotkey::Code::F19
      )
      klass = Ferro::GlobalHotkey::GlobalHotKeyManager
      native = Ferro::GlobalHotkey.const_get(:Native)::Manager
      Thread.new { klass.new.register(hotkey); nil }.join
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      collected = false
      until collected || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        GC.start(full_mark: true, immediate_sweep: true)
        collected = [klass, native].all? { |kind| ObjectSpace.each_object(kind).none? }
      end
      if !collected
        "not collected"
      else
        begin
          klass.new.register(hotkey)
          "ok"
        rescue => e
          e.class.name + ": " + e.message
        end
      end
    RUBY
    skip "the collector kept the manager" if result == "not collected"
    assert_equal "ok", result
  end

  # Several rounds in one process: each manager made on a thread that ended
  # is dropped by the next native call, on the main thread, while it runs,
  # and the manager that call makes is freed the same way before the next
  # round's thread makes one.
  def test_macos_managers_of_ended_threads_are_dropped_round_after_round
    result, = in_child(<<~RUBY)
      mods = Ferro::GlobalHotkey::Hotkey::Modifiers
      hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.new(
        mods::CONTROL | mods::ALT | mods::SHIFT | mods::META, Ferro::GlobalHotkey::Hotkey::Code::F19
      )
      klass = Ferro::GlobalHotkey::GlobalHotKeyManager
      native = Ferro::GlobalHotkey.const_get(:Native)::Manager
      left = -> { ObjectSpace.each_object(klass).any? || ObjectSpace.each_object(native).any? }
      collect = lambda do
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
        until !left.call || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
          GC.start(full_mark: true, immediate_sweep: true)
        end
        !left.call
      end
      make = lambda do
        klass.new.register(hotkey)
        nil
      rescue => e
        e.class.name + ": " + e.message
      end
      outcome = "ok"
      5.times do |round|
        failure = Thread.new { make.call }.value
        failure ||= (collect.call ? Fiber.new(&make).resume : "not collected")
        failure ||= (collect.call ? nil : "not collected")
        if failure
          outcome = failure == "not collected" ? failure : "round " + round.to_s + ": " + failure
          break
        end
      end
      outcome
    RUBY
    skip "the collector kept the manager" if result == "not collected"
    assert_equal "ok", result
  end
end
