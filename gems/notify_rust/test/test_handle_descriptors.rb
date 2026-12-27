# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Handles that hold a D-Bus connection exist on Linux only, so the file runs
# there and nowhere else.
return unless NotifySuite::PLATFORM == :linux

# A Ruby caller that shows a notification and drops its handle, as a Rust
# caller does by letting the handle go out of scope, must be able to do so
# as often as it likes: notify-rust closes the handle's D-Bus connection
# when the handle drops, so a Rust loop of `Notification::show()` holds
# one connection at a time.
class TestHandleDescriptors < Minitest::Test
  include NotifySuite

  def setup
    require_server
  end

  def test_showing_many_notifications_and_dropping_their_handles_does_not_run_out_of_descriptors
    assert_empty failures_of_a_loop_of_shows({})
  end

  # A build with both stacks shows through zbus unless DBUSRS is set, so
  # this is the one test of dbus-rs's connection there. A build with one
  # stack has no second connection to test.
  if ZBUS && DBUS_RS
    def test_showing_many_notifications_through_dbus_rs_does_not_run_out_of_descriptors
      assert_empty failures_of_a_loop_of_shows("DBUSRS" => "1")
    end
  end

  # Each shown handle holds one descriptor until a collection frees it, so
  # 200 shows under a limit of 64 run out several times over. More shows
  # prove nothing more, and each is a round trip to dunst, which draws it.
  private def failures_of_a_loop_of_shows(env)
    address = ENV.fetch("DBUS_SESSION_BUS_ADDRESS")
    outcome, = in_child(<<~RUBY, env.merge("DBUS_SESSION_BUS_ADDRESS" => address))
      Process.setrlimit(:NOFILE, 64)
      failures = Hash.new(0)
      200.times do |i|
        Ferro::NotifyRust::Notification.new.summary("n\#{i}").show
      rescue Ferro::NotifyRust::Error => e
        failures["\#{e.class}: \#{e.message}"] += 1
      end
      failures
    RUBY
    outcome
  end
end
