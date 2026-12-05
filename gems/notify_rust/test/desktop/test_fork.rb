# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A forked child shows a notification as its parent did, or gives way to an
# interrupt. Ruby programs fork after loading their libraries and after
# using them (a preloading server, a daemonizing command). notify-rust
# makes a connection for each notification and its handle owns it, and
# zbus runs a connection on zruntime's process-wide runtime, whose helper
# thread a fork does not copy, so a child forked while a handle is alive
# has no thread to run the connection's tasks
# ("Forking" in gems/notify_rust/docs/contributors/design.md). That thread
# outlives the last handle for a moment, while zbus winds the connection's
# tasks down, so a parent that closed its handle waits for the thread to
# leave before it forks.
class TestFork < Minitest::Test
  include NotifySuite

  # How long a child may take, in seconds, before the parent kills it.
  LIMIT = 20

  # How long a parent may wait, in seconds, for zruntime's thread to leave
  # after its last handle closed. It leaves within a millisecond, so a
  # wait this long means the thread stays and the test is right to fail.
  LEAVE_LIMIT = 10

  def setup
    skip_unless_platform(:linux)
    skip "zbus's tests; this build sends through dbus-rs alone" unless Ferro::NotifyRust::FEATURES.include?("z")
    require_server
  end

  # Runs +body+ in a child forked from a parent that did +before+, and
  # returns whether the child exited by itself within LIMIT (a child still
  # running then is killed) and what it answered.
  private def forked(before, body)
    in_child(<<~RUBY).first
      notify = Ferro::NotifyRust
      require "timeout"
      # Whether a thread of this process is zruntime's helper
      # (zruntime 0.2.4 src/driver.rs:559, THREAD_NAME), which Linux names.
      def helper_alive? = Dir.children("/proc/self/task").any? { |id| File.read("/proc/self/task/\#{id}/comm").strip == "zruntime" rescue false }
      def await_helper_gone = Timeout.timeout(#{LEAVE_LIMIT}) { sleep 0.001 while helper_alive? }
      parent_handle = begin
        #{before}
      end
      reader, writer = IO.pipe
      pid = fork do
        reader.close
        answer = begin
          #{body}
        rescue Exception => e # rubocop:disable Lint/RescueException
          "raised \#{e.class}"
        end
        writer.write(answer)
        writer.close
        exit(0)
      end
      writer.close
      answer = nil
      waiter = Thread.new { answer = reader.read }
      if waiter.join(#{LIMIT}) && Process.wait2(pid)[1].success?
        ["exited", answer]
      else
        Process.kill(:KILL, pid)
        Process.wait(pid)
        ["hung", answer]
      end
    RUBY
  end

  # notify-rust's blocking show hangs in such a child (4.19.0 with zbus
  # 6.5.0), so the gem's show must end for an interrupt, and the child
  # must exit with it.
  def test_a_show_in_a_child_forked_while_a_handle_lives_ends_for_timeout
    outcome = forked(
      'notify::Notification.new.summary("parent").show',
      'Timeout.timeout(3) { notify::Notification.new.summary("child").show }; "shown"'
    )

    assert_equal ["exited", "raised Timeout::Error"], outcome
  end

  # Process exit kills the other threads and waits for each to finish, so
  # a show still waiting must give way to that too.
  def test_a_child_forked_while_a_handle_lives_exits_while_a_show_waits
    outcome = forked(
      'notify::Notification.new.summary("parent").show',
      'Thread.new { notify::Notification.new.summary("child").show }; sleep 1; "exiting"'
    )

    assert_equal %w[exited exiting], outcome
  end

  def test_a_show_in_a_child_forked_after_the_parent_closed_its_handle_shows
    outcome = forked(
      'h = notify::Notification.new.summary("parent").show; h.close; await_helper_gone; h',
      'Timeout.timeout(10) { notify::Notification.new.summary("child").show }.class.name'
    )

    assert_equal ["exited", "Ferro::NotifyRust::NotificationHandle"], outcome
  end
end
