# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Outside a desktop run, showing a notification raises instead of reaching
# this session (docs/contributors/design/gate.md, "The tripwire"), except on
# Linux while the process talks to the suite's own server. The first test
# reads each method's owner, so it shows nothing even where a guard is
# missing.
class TestDesktopGuard < Minitest::Test
  include NotifySuite

  def test_outside_a_desktop_run_showing_a_notification_is_refused
    names = DESKTOP.map { |owner, name, _| [owner, name] }

    assert_includes names, [Ferro::NotifyRust::Notification, :show]
    assert_includes names, [Ferro::NotifyRust::Notification, :show_async] if PLATFORM == :linux && Ferro::NotifyRust::FEATURES.include?("z")
    names.each { |owner, name| assert Desktop.guarded?(owner, name), "#{owner}##{name}" }
  end

  # The suite's own server lets a Linux test show notifications, and
  # only while the process's bus is that server's. Other systems have no such
  # server, so only Linux defines the test.
  if PLATFORM == :linux
    def test_on_linux_showing_needs_the_suites_own_server
      require_server
      address = ENV.fetch("DBUS_SESSION_BUS_ADDRESS")
      ENV["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=/nonexistent/bus"

      error = assert_raises(Desktop::Outside) { Ferro::NotifyRust::Notification.new.summary(name).show }
      assert_match(/\ANotification#show shows a notification on this session, /, error.message)
    ensure
      ENV["DBUS_SESSION_BUS_ADDRESS"] = address if address
    end
  end
end
