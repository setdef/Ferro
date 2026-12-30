# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "through_another_gem"
require_relative "test_errors_macos"
require_relative "test_gvl"
require_relative "test_handle_descriptors"
require_relative "test_linux"
require_relative "test_linux_dbus"
require_relative "test_linux_without_server"
require_relative "test_macos"
require_relative "test_notification"
require_relative "test_notification_linux"
require_relative "test_ractor"
require_relative "test_user_notifications"

# The gem's tests of what reaches notify-rust and leaves the desktop alone, run
# again through another gem's extension (ThroughAnotherGem), each on the system
# and in the build that defines its class.
%i[
  TestMacosErrors
  TestGvl
  TestHandleDescriptors
  TestLinux
  TestLinuxDbusNotifications
  TestLinuxWithoutServer
  TestMacOS
  TestNotification
  TestNotificationLinux
  TestRactor
  TestUserNotifications
].each do |name|
  next unless Object.const_defined?(name)

  Object.const_set(:"#{name}ThroughAnotherGem", Class.new(Object.const_get(name)) { include ThroughAnotherGem })
end
