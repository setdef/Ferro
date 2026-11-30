# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# The Linux manager against the suite's private X server, in a child, as
# the manager tests in test/desktop/ cannot be on macOS and Windows.
class TestLinuxManager < Minitest::Test
  include HotkeySuite

  def setup
    skip_unless_platform(:linux)
    require_x_server
  end

  # A Linux register waits for global-hotkey's X11 thread, which waits for
  # the X server (x11/mod.rs:42-53, :113-186), and runs with the GVL
  # released (manager.rs, WAITS; doc/contributors/design/gems/global_hotkey.md,
  # "Manager calls on Linux"). The child stops
  # the private server, so its register waits for it, and a second thread
  # wakes the server after 0.3 s. With the GVL released that thread runs
  # and the register returns; with it held, nothing wakes the server, and
  # the child is killed.
  def test_a_register_waiting_for_the_x_server_lets_other_threads_run
    (elapsed, woke), = in_child(<<~RUBY, XServer.env.merge("FERRO_XVFB_PID" => XServer.pid.to_s))
      G = Ferro::GlobalHotkey
      server = Integer(ENV.fetch("FERRO_XVFB_PID"))
      manager = G::GlobalHotKeyManager.new
      hotkey = G::Hotkey::HotKey.from_str("ctrl+alt+shift+F18")
      manager.register(hotkey)
      manager.unregister(hotkey)
      woke = false
      Process.kill(:STOP, server)
      waker = Thread.new do
        sleep 0.3
        woke = true
        Process.kill(:CONT, server)
      end
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      manager.register(hotkey)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      waker.join
      manager.unregister(hotkey)
      [elapsed, woke]
    RUBY

    assert woke, "the waker never ran"
    assert_operator elapsed, :>=, 0.3, "the register returned before the server woke"
  ensure
    resume_x_server
  end

  # global-hotkey's manager is not Clone, so no Rust caller can copy one,
  # and a manager stays with the Ractor that made it
  # (doc/contributors/design/gems/global_hotkey.md, "Ractors"): sending one,
  # copied or moved, raises, and
  # the manager still works. Ruby 4.0 refuses with TypeError, since the
  # class has no allocator; Ruby 4.1 with Ractor::Error, since it has no
  # Marshal hook to copy the manager with.
  def test_a_manager_stays_with_its_ractor
    outcomes, = in_child(<<~RUBY, XServer.env)
      G = Ferro::GlobalHotkey
      manager = G::GlobalHotKeyManager.new
      outcomes = [false, true].map do |move|
        Ractor.new { Ractor.receive }.send(manager, move:)
        :sent
      rescue TypeError, Ractor::Error
        :refused
      end
      hotkey = G::Hotkey::HotKey.from_str("ctrl+alt+shift+F17")
      manager.register(hotkey)
      manager.unregister(hotkey)
      outcomes
    RUBY

    assert_equal %w[refused refused], outcomes
  end

  # global-hotkey's X11 backend looks the key up before it looks for a
  # registration (x11/mod.rs:198-208), so a key with no keysym in its table,
  # such as Fn, or one the server's keymap lacks, such as F20 on the
  # suite's server, is FailedToUnRegister whether or not it was
  # registered, from unregister and unregister_all alike.
  def test_unregistering_a_key_the_x_server_cannot_map_fails
    outcomes, = in_child(<<~RUBY, XServer.env)
      G = Ferro::GlobalHotkey
      manager = G::GlobalHotKeyManager.new
      mods = G::Hotkey::Modifiers::CONTROL | G::Hotkey::Modifiers::ALT
      [G::Hotkey::Code::Fn, G::Hotkey::Code::F20].flat_map do |key|
        hotkey = G::Hotkey::HotKey.new(mods, key)
        [-> { manager.unregister(hotkey) }, -> { manager.unregister_all([hotkey]) }].map do |call|
          call.call.inspect
        rescue G::Error::FailedToUnRegister => e
          [e.class.name, e.to_a.first == hotkey]
        end
      end
    RUBY

    assert_equal [["Ferro::GlobalHotkey::Error::FailedToUnRegister", true]] * 4, outcomes
  end

  private def resume_x_server
    Process.kill(:CONT, XServer.pid) if XServer.pid
  rescue Errno::ESRCH
    nil
  end
end
