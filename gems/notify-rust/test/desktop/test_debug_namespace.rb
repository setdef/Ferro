# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# notify-rust built with debug_namespace, on the suite's session bus with
# dunst running: every call addresses de.hoodie.Notifications in place of
# org.freedesktop.Notifications (notify-rust 4.19.0 src/xdg/mod.rs:41-48),
# which dunst does not own, so the bus answers that no one serves it,
# where the default build reaches dunst (test_linux.rb).
class TestDebugNamespace < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  def setup
    skip_unless_platform(:linux)
    skip "needs a build with debug_namespace" unless NotifyRust::FEATURES.include?("debug_namespace")
    missing = Server.start
    skip "the notification server #{missing}" if missing
  end

  # dbus-daemon's error for a name no one owns and no service file
  # starts, as zbus words it.
  UNKNOWN = /ServiceUnknown.*The name de\.hoodie\.Notifications was not provided by any \.service files/

  def test_the_server_queries_address_de_hoodie_notifications
    assert_match UNKNOWN, assert_raises(NotifyRust::Error::Zbus) { NotifyRust.get_server_information }.message
    assert_match UNKNOWN, assert_raises(NotifyRust::Error::Zbus) { NotifyRust.get_capabilities }.message
  end

  def test_show_addresses_de_hoodie_notifications
    notification = NotifyRust::Notification.new.summary(name)

    assert_match UNKNOWN, assert_raises(NotifyRust::Error::Zbus) { notification.show }.message
    assert_match UNKNOWN, assert_raises(NotifyRust::Error::Zbus) { notification.show_async.value }.message
  end
end
