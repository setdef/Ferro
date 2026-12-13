# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# The wait these tests interrupt is the X11 thread of the Linux manager,
# so the file runs on Linux and nowhere else.
return unless HotkeySuite::PLATFORM == :linux

# A Linux manager call waits for global-hotkey's X11 thread, which answers
# from a thread the manager started, and the crate cannot end that wait
# (x11/mod.rs:42-92). So the call runs on a thread of the gem's, and
# Timeout, Thread#kill, Thread#raise, a signal's handler, and the process's
# exit end the Ruby call (wait_thread.rs). Each test makes the wait last: a child stops
# the private X server, so no reply comes, or forks, so the child has no
# X11 thread at all.
class TestLinuxInterrupt < Minitest::Test
  include HotkeySuite

  def setup
    require_x_server
  end

  # How long a child that waits in a call may take to end, in seconds.
  END_LIMIT = 10

  # A child's first lines: a manager that has made one round trip to the
  # server, then the server stopped, so the next call waits for it.
  STOPPED = <<~RUBY
    G = Ferro::GlobalHotkey
    server = Integer(ENV.fetch("FERRO_XVFB_PID"))
    manager = G::GlobalHotKeyManager.new
    hotkey = G::Hotkey::HotKey.from_str("ctrl+alt+shift+F18")
    manager.register(hotkey)
    manager.unregister(hotkey)
    Process.kill(:STOP, server)
    now = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
  RUBY

  def teardown
    resume_x_server
  end

  def test_timeout_ends_a_waiting_call_and_the_manager_goes_on
    (outcome, elapsed, later), = stopped_child(<<~RUBY)
      require "timeout"
      started = now.call
      outcome = begin
        Timeout.timeout(1) { manager.register(hotkey) }
        "returned"
      rescue Timeout::Error
        "timed out"
      end
      elapsed = now.call - started
      Process.kill(:CONT, server)
      later = manager.unregister(hotkey)
      [outcome, elapsed, later]
    RUBY

    assert_equal "timed out", outcome
    assert_operator elapsed, :<, END_LIMIT
    assert_nil later, "the manager answers once the server does"
  end

  def test_thread_kill_ends_a_waiting_call
    ended, = stopped_child(<<~RUBY)
      waiting = Thread.new { manager.register(hotkey) }
      sleep 0.5
      waiting.kill
      !waiting.join(#{END_LIMIT}).nil?
    RUBY

    assert ended, "the killed thread stayed in the call"
  end

  def test_thread_raise_ends_a_waiting_call
    outcome, = stopped_child(<<~RUBY)
      waiting = Thread.new do
        manager.register(hotkey)
      rescue ArgumentError => e
        e.message
      end
      sleep 0.5
      waiting.raise(ArgumentError, "stop")
      waiting.join(#{END_LIMIT})&.value
    RUBY

    assert_equal "stop", outcome
  end

  def test_a_signals_handler_ends_a_waiting_call
    outcome, = stopped_child(<<~RUBY)
      Signal.trap(:USR1) { raise ArgumentError, "trapped" }
      Thread.new { sleep 0.5; Process.kill(:USR1, Process.pid) }
      begin
        manager.register(hotkey)
        "returned"
      rescue ArgumentError => e
        e.message
      end
    RUBY

    assert_equal "trapped", outcome
  end

  # An interrupt that raises nothing leaves the call waiting, and the call
  # still gets its answer once the server gives it.
  def test_a_trap_that_raises_nothing_leaves_the_call_waiting
    (before, after), = stopped_child(<<~RUBY)
      Signal.trap(:USR1) { nil }
      Thread.new do
        sleep 0.5
        Process.kill(:USR1, Process.pid)
        sleep 0.5
        Process.kill(:CONT, server)
      end
      started = now.call
      manager.register(hotkey)
      [now.call - started >= 1.0, manager.unregister(hotkey)]
    RUBY

    assert before, "the call returned before the server answered"
    assert_nil after
  end

  # Ruby's exit kills every other thread and waits for each to end, so a
  # thread in a call that could not be ended kept the process running.
  def test_the_process_exits_while_a_thread_waits_in_a_call
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    stopped_child(<<~RUBY)
      Thread.new { manager.register(hotkey) }
      sleep 0.5
      :left_waiting
    RUBY

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, END_LIMIT
  end

  # fork copies only the calling thread, so a forked child has no X11 thread
  # and no answer ever comes. The crate behaves so, and the gem raises no
  # error for it, but a signal ends the call.
  def test_a_forked_child_waiting_in_a_call_ends_on_a_signal
    ended, = in_child(<<~RUBY, XServer.env)
      G = Ferro::GlobalHotkey
      manager = G::GlobalHotKeyManager.new
      hotkey = G::Hotkey::HotKey.from_str("ctrl+alt+shift+F18")
      manager.register(hotkey)
      manager.unregister(hotkey)
      %w[INT TERM].to_h do |name|
        pid = fork do
          manager.register(hotkey)
          exit!(0)
        end
        sleep 1.5
        Process.kill(name, pid)
        waited = Thread.new { Process.wait2(pid) }
        if waited.join(#{END_LIMIT})
          [name, waited.value[1].termsig == Signal.list.fetch(name)]
        else
          Process.kill(:KILL, pid)
          waited.join
          [name, false]
        end
      end
    RUBY

    assert_equal({ "INT" => true, "TERM" => true }, ended)
  end

  private def stopped_child(script)
    in_child(STOPPED + script, XServer.env.merge("FERRO_XVFB_PID" => XServer.pid.to_s))
  end

  private def resume_x_server
    Process.kill(:CONT, XServer.pid) if XServer.pid
  rescue Errno::ESRCH
    nil
  end
end
