# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A Ruby caller that shows a notification and drops its handle, as a Rust
# caller does by letting the handle go out of scope, must be able to do so
# as often as it likes: notify-rust closes the handle's D-Bus connection
# when the handle drops, so a Rust loop of `Notification::show()` holds
# one connection at a time.
class TestHandleDescriptors < Minitest::Test
  include NotifySuite

  def setup
    skip_unless_platform(:linux)
    # dbus-rs words a lack of descriptors as LimitsExceeded, which the bus
    # daemon gives to other limits too, so a build without zbus does not
    # retry (doc/contributors/design/gems/notify_rust.md, "Descriptors on
    # Linux").
    skip "needs a build with zbus" unless Ferro::NotifyRust::FEATURES.include?("z")
    require_server
  end

  def test_showing_many_notifications_and_dropping_their_handles_does_not_run_out_of_descriptors
    address = ENV.fetch("DBUS_SESSION_BUS_ADDRESS")
    outcome, = in_child(<<~RUBY, "DBUS_SESSION_BUS_ADDRESS" => address)
      Process.setrlimit(:NOFILE, 256)
      failures = Hash.new(0)
      600.times do |i|
        Ferro::NotifyRust::Notification.new.summary("n\#{i}").show
      rescue Ferro::NotifyRust::Error => e
        failures[e.message[-45..]] += 1
      end
      failures
    RUBY

    assert_empty outcome
  end
end
