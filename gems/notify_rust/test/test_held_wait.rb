# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A Ruby program can end a wait for the person with Timeout, with
# Thread#kill, and by exiting, whatever system it runs on, because the
# wait runs on a thread of the gem's that the calling thread leaves
# (wait_thread.rs; gems/notify_rust/docs/contributors/design.md, "A wait for
# the person on macOS and Windows"). The handle's own waits end when the
# toast does, which Windows does at once on a machine with no desktop
# session, so desktop/test_handle_wait_interrupt.rb cannot count on one
# there. These tests make the same call around a wait they release
# themselves, Native.hold_wait, a hook that only the repository's build has
# (the test-hooks feature, .agents/skills/bind-crate/SKILL.md, Test hooks).
# Each runs in a child, which test_helper's in_child kills if it cannot
# finish, so a wait that cannot end fails the test and does not hang the
# suite.
class TestHeldWait < Minitest::Test
  include NotifySuite

  # The hook, as a child spells it: Native is private.
  NATIVE = "Ferro::NotifyRust.const_get(:Native)"
  HOLD = "#{NATIVE}.__send__(:hold_wait)"

  def setup
    native = Ferro::NotifyRust.const_get(:Native)
    skip "this build waits for the person without wait_thread.rs" unless native.respond_to?(:hold_wait, true)
  end

  def test_a_held_wait_ends_when_released
    answer, = in_child(<<~RUBY)
      waiting = Thread.new { #{HOLD} }
      sleep 0.2
      #{NATIVE}.__send__(:release_waits)
      waiting.join(5) ? waiting.value : "waiting"
    RUBY

    assert_equal "released", answer
  end

  def test_a_timeout_ends_a_held_wait
    answer, = in_child(<<~RUBY)
      require "timeout"
      begin
        Timeout.timeout(0.3) { #{HOLD} }
        "returned"
      rescue Timeout::Error
        "timed out"
      end
    RUBY

    assert_equal "timed out", answer
  end

  def test_a_timeout_ends_a_held_wait_in_a_thread
    answer, = in_child(<<~RUBY)
      require "timeout"
      waiting = Thread.new do
        Timeout.timeout(0.3) { #{HOLD} }
        "returned"
      rescue Timeout::Error
        "timed out"
      end
      waiting.join(8) ? waiting.value : "waiting"
    RUBY

    assert_equal "timed out", answer
  end

  def test_thread_kill_ends_a_thread_in_a_held_wait
    answer, = in_child(<<~RUBY)
      waiting = Thread.new { #{HOLD} }
      sleep 0.3
      waiting.kill
      waiting.join(5) ? "ended" : "waiting"
    RUBY

    assert_equal "ended", answer
  end

  def test_exit_ends_a_thread_in_a_held_wait
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    answer, = in_child(<<~RUBY)
      Thread.new { #{HOLD} }
      sleep 0.3
      "main finished"
    RUBY
    seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_equal "main finished", answer
    assert_operator seconds, :<, 15, "the child took #{seconds.round(1)} s to exit"
  end
end
