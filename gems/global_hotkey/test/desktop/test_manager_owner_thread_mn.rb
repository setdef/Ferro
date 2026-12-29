# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# These tests cover the manager Carbon's handler belongs to, which only
# macOS has, so the file runs there and nowhere else.
return unless HotkeySuite::PLATFORM == :macos

# A manager made on a Ruby Thread that has ended, when Ruby runs its threads
# on a pool of native threads (M:N scheduling: RUBY_MN_THREADS=1 for the main
# Ractor, and always for a thread of a non-main Ractor). The Ruby thread ends
# but the native thread it ran on stays in the pool, so nothing that watches
# a native thread end would see the manager's owner go. On macOS owned.rs
# does not watch: the manager is dropped by the next native call on any
# thread (`Binding::Deferred`), which frees Carbon's handler whether or not
# its maker still runs, so a new GlobalHotKeyManager can be made afterwards.
# test_manager_owner_thread.rb has the same test with Ruby's default
# scheduling, where the thread's native thread exits.
class TestManagerOwnerThreadMn < Minitest::Test
  include HotkeySuite

  SCRIPT = <<~RUBY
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

  def test_macos_a_manager_whose_mn_thread_ended_and_was_freed_makes_room_for_a_new_one
    result, = in_child(SCRIPT, "RUBY_MN_THREADS" => "1")
    skip "the collector kept the manager" if result == "not collected"
    assert_equal "ok", result
  end

  def test_macos_a_manager_whose_ractor_ended_and_was_freed_makes_room_for_a_new_one
    result, = in_child(<<~RUBY)
      klass = Ferro::GlobalHotkey::GlobalHotKeyManager
      native = Ferro::GlobalHotkey.const_get(:Native)::Manager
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
end
