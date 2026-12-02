# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# A manager made on a Ruby Thread that has ended, when Ruby runs its threads
# on a pool of native threads (M:N scheduling: RUBY_MN_THREADS=1 for the main
# Ractor, and always for a thread of a non-main Ractor). The Ruby thread ends,
# but the native thread it ran on stays in the pool, so the thread-local that
# owned.rs uses to learn that a thread has ended (`ENDED`) is never destroyed,
# the manager the collector frees waits in the graveyard for an owner that
# never comes back, and every later GlobalHotKeyManager.new raises OsError.
# test_manager_owner_thread.rb has the same test with Ruby's default
# scheduling, where the thread's native thread exits, and it passes.
class TestManagerOwnerThreadMn < Minitest::Test
  include HotkeySuite

  SCRIPT = <<~RUBY
    mods = Ferro::GlobalHotkey::Hotkey::Modifiers
    hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.new(
      mods::CONTROL | mods::ALT | mods::SHIFT | mods::META, Ferro::GlobalHotkey::Hotkey::Code::F19
    )
    klass = Ferro::GlobalHotkey::GlobalHotKeyManager
    Thread.new { klass.new.register(hotkey); nil }.join
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
    collected = false
    until collected || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      GC.start(full_mark: true, immediate_sweep: true)
      collected = ObjectSpace.each_object(klass).none?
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

  def test_macos_a_manager_whose_mn_thread_ended_and_was_freed_makes_room_for_a_new_one
    skip_unless_platform(:macos)

    result, = in_child(SCRIPT, "RUBY_MN_THREADS" => "1")
    skip "the collector kept the manager" if result == "not collected"
    assert_equal "ok", result
  end

  def test_macos_a_manager_whose_ractor_ended_and_was_freed_makes_room_for_a_new_one
    skip_unless_platform(:macos)

    result, = in_child(<<~RUBY)
      klass = Ferro::GlobalHotkey::GlobalHotKeyManager
      Ractor.new do
        g = Ferro::GlobalHotkey
        m = g::Hotkey::Modifiers
        hotkey = g::Hotkey::HotKey.new(m::CONTROL | m::ALT | m::SHIFT | m::META, g::Hotkey::Code::F19)
        g::GlobalHotKeyManager.new.register(hotkey)
        nil
      end.value
      mods = Ferro::GlobalHotkey::Hotkey::Modifiers
      hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.new(
        mods::CONTROL | mods::ALT | mods::SHIFT | mods::META, Ferro::GlobalHotkey::Hotkey::Code::F19
      )
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      collected = false
      until collected || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        GC.start(full_mark: true, immediate_sweep: true)
        collected = ObjectSpace.each_object(klass).none?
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
end
