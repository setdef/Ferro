# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Ferro::NotifyRust.handle_action waits for a signal that may never come,
# as NotificationHandle#wait_for_action does, and a Ruby program can end
# either wait: by Thread#kill, by Timeout, and by exiting. The gem runs
# notify-rust's wait on a thread of its own, so the Ruby call ends while
# that thread dies with the process, as a Rust program's does
# (docs/contributors/design/gems/notify_rust.md, "A wait for the person on
# Linux"). Each test runs a child Ruby, which test_helper's in_child kills
# if it cannot finish, so a wait that cannot end fails the test and does
# not hang the suite. No notification has the id 4242, so only the
# interrupt or the exit can end the wait.
class TestHandleActionInterrupt < Minitest::Test
  include NotifySuite

  def test_a_timeout_ends_handle_action
    skip_unless_platform(:linux)
    require_server
    answer, = in_child(<<~RUBY)
      require "timeout"
      begin
        Timeout.timeout(1) { Ferro::NotifyRust.handle_action(4242) { |response| response } }
        "returned"
      rescue Timeout::Error
        "timed out"
      end
    RUBY

    assert_equal "timed out", answer
  end

  def test_thread_kill_ends_a_thread_waiting_in_handle_action
    skip_unless_platform(:linux)
    require_server
    answer, = in_child(<<~RUBY)
      waiting = Thread.new { Ferro::NotifyRust.handle_action(4242) { |response| response } }
      sleep 0.5
      waiting.kill
      waiting.join(5) ? "ended" : "waiting"
    RUBY

    assert_equal "ended", answer
  end

  def test_exit_ends_a_thread_waiting_in_handle_action
    skip_unless_platform(:linux)
    require_server
    answer, = in_child(<<~RUBY)
      Thread.new { Ferro::NotifyRust.handle_action(4242) { |response| response } }
      sleep 0.5
      "main finished"
    RUBY

    assert_equal "main finished", answer
  end
end
